//! Saylet's shared core: which model files a language needs, installing them, and turning a recording into the text
//! to type. Every app (macOS, Windows, Android, iOS) goes through this crate, directly or by the C API in `ffi`.

pub mod catalog;
pub mod ffi;
pub mod history;
pub mod large;
pub mod latin;
mod session;
pub mod text;
pub mod update;

use std::collections::HashMap;
use std::fs;
use std::io::Read;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};

pub use history::{Entry, History};
pub use text::Dictionary;
pub use session::Session;
use tinyasr::{Models, lid};

const VAD: &str = "silero_vad.onnx";
const LID: &str = "tinylid.bin";
const PARA: &str = "tinypar.tpar";

/// The languages in every app from the start.
pub const BUILT_IN: &[&str] = &["en", "hi"];

/// The languages that the apps offer to add: widely spoken ones, not everything in the catalog.
pub const MORE: &[&str] = &[
    "ar", "bn", "zh", "fr", "de", "gu", "id", "it", "ja", "kn", "ko", "ml", "mr", "pt", "pa", "es", "ta", "te", "tr", "ur", "vi",
];

/// What the apps show: (code, English name, pack file, built in), the built-in ones first.
pub fn offered() -> Vec<(&'static str, &'static str, &'static str, bool)> {
    let all = BUILT_IN.iter().map(|c| (c, true)).chain(MORE.iter().map(|c| (c, false)));
    all.filter_map(|(code, built_in)| catalog::LANGUAGES.iter().find(|l| l.0 == *code).map(|l| (l.0, l.1, l.2, built_in))).collect()
}

/// The pack file (as downloaded, `.gz`) that recognizes `lang`.
pub fn pack_of(lang: &str) -> Option<&'static str> {
    catalog::LANGUAGES.iter().find(|l| l.0 == lang).map(|l| l.2)
}

/// Every file (as downloaded, `.gz`) that dictating in `langs` needs.
pub fn files_for(langs: &[&str]) -> Result<Vec<&'static str>, String> {
    let mut v = vec!["silero_vad.onnx.gz", "tinypar.tpar.gz"];
    if langs.len() > 1 {
        v.push("tinylid.bin.gz");
    }
    for l in langs {
        let p = pack_of(l).ok_or_else(|| format!("unknown language: {l}"))?;
        if !v.contains(&p) {
            v.push(p);
        }
    }
    Ok(v)
}

#[derive(Clone, Default, Debug)]
pub struct Settings {
    /// The languages the user speaks. With several, the spoken one is detected per dictation.
    pub langs: Vec<String>,
    /// See [`Dictionary`]. Snippets go here too, as replacements.
    pub dictionary: String,
    pub remove_fillers: bool,
    pub spoken_commands: bool,
    /// Write languages of the Devanagari script in Latin letters.
    pub latin: bool,
}

#[derive(Debug, Clone, PartialEq, Default)]
pub struct Dictated {
    /// Empty when nothing was said.
    pub text: String,
    pub lang: String,
    /// The user only said "scratch that": take back the dictation before this one.
    pub undo: bool,
}

/// Loads models from one folder as they are needed and keeps them. Can be shared between threads.
pub struct Engine {
    dir: PathBuf,
    threads: usize,
    packs: Mutex<HashMap<&'static str, Arc<Models>>>,
    lid: Mutex<Option<Arc<lid::Model>>>,
    low_memory: AtomicBool,
    large: Mutex<Option<Arc<large::Large>>>,
}

impl Engine {
    /// `dir`: where the installed (unpacked) model files are. `threads`: the number of performance cores.
    pub fn new(dir: impl Into<PathBuf>, threads: usize) -> Engine {
        Engine { dir: dir.into(), threads: threads.clamp(1, 8), packs: Mutex::default(), lid: Mutex::default(), low_memory: AtomicBool::new(false), large: Mutex::default() }
    }

    fn path(&self, gz: &str) -> PathBuf {
        self.dir.join(gz.trim_end_matches(".gz"))
    }

    /// The files (as in the catalog) still to download for `langs`.
    pub fn missing(&self, langs: &[&str]) -> Result<Vec<&'static str>, String> {
        Ok(files_for(langs)?.into_iter().filter(|f| !self.path(f).is_file()).collect())
    }

    /// Checks a downloaded `.gz` against the catalog and unpacks it into the models folder.
    pub fn install(&self, name: &str, gz: &Path) -> Result<(), String> {
        use sha2::{Digest, Sha256};
        if name == large::FILE {
            return self.install_large(gz);
        }
        let (_, _, sha) = catalog::FILES.iter().find(|f| f.0 == name).ok_or_else(|| format!("unknown model file: {name}"))?;
        let bytes = fs::read(gz).map_err(|e| format!("{}: {e}", gz.display()))?;
        let got: String = Sha256::digest(&bytes).iter().map(|b| format!("{b:02x}")).collect();
        if got != *sha {
            return Err(format!("{name}: the download is damaged, please try again"));
        }
        let mut raw = Vec::new();
        flate2::read::GzDecoder::new(&bytes[..]).read_to_end(&mut raw).map_err(|e| format!("{name}: {e}"))?;
        fs::create_dir_all(&self.dir).map_err(|e| format!("{}: {e}", self.dir.display()))?;
        // a half-written file must never look installed
        let (to, tmp) = (self.path(name), self.path(name).with_extension("part"));
        fs::write(&tmp, raw).and_then(|_| fs::rename(&tmp, &to)).map_err(|e| format!("{}: {e}", to.display()))
    }

    /// The larger model isn't packed, and too big to hold in memory.
    fn install_large(&self, file: &Path) -> Result<(), String> {
        use sha2::{Digest, Sha256};
        let fail = |e: std::io::Error| format!("{}: {e}", large::FILE);
        let mut hash = Sha256::new();
        std::io::copy(&mut fs::File::open(file).map_err(fail)?, &mut hash).map_err(fail)?;
        if hash.finalize().iter().map(|b| format!("{b:02x}")).collect::<String>() != catalog::LARGE.1 {
            return Err(format!("{}: the download is damaged, please try again", large::FILE));
        }
        fs::create_dir_all(&self.dir).map_err(fail)?;
        let (to, tmp) = (self.dir.join(large::FILE), self.dir.join("large.part"));
        fs::copy(file, &tmp).and_then(|_| fs::rename(&tmp, &to)).map_err(fail)
    }

    /// Whether the larger model is installed.
    pub fn has_large(&self) -> bool {
        self.dir.join(large::FILE).is_file()
    }

    /// Loads the larger model and uses it from now on, or lets go of it. It serves English and Hindi, also mixed.
    pub fn use_large(&self, on: bool) -> Result<(), String> {
        let mut slot = self.large.lock().unwrap_or_else(|e| e.into_inner());
        if !on {
            *slot = None;
        } else if slot.is_none() {
            *slot = Some(Arc::new(large::Large::load(&self.dir.join(large::FILE))?));
        }
        Ok(())
    }

    /// Lets go of the larger model and deletes its file.
    pub fn remove_large(&self) -> Result<(), String> {
        self.use_large(false)?;
        match fs::remove_file(self.dir.join(large::FILE)) {
            Err(e) if e.kind() != std::io::ErrorKind::NotFound => Err(format!("{}: {e}", large::FILE)),
            _ => Ok(()),
        }
    }

    fn large(&self) -> Option<Arc<large::Large>> {
        self.large.lock().unwrap_or_else(|e| e.into_inner()).clone()
    }

    fn read(&self, name: &str) -> Result<Vec<u8>, String> {
        fs::read(self.dir.join(name)).map_err(|e| format!("{name}: {e}"))
    }

    fn models(&self, lang: &str) -> Result<Arc<Models>, String> {
        let pack = pack_of(lang).ok_or_else(|| format!("unknown language: {lang}"))?;
        let mut packs = self.packs.lock().unwrap_or_else(|e| e.into_inner());
        if let Some(m) = packs.get(pack) {
            return Ok(m.clone());
        }
        if self.low_memory.load(Ordering::Relaxed) {
            packs.clear(); // before the next is loaded
        }
        let mut m = Models::load_file(self.path(pack), self.dir.join(VAD)).map_err(|e| format!("{pack}: {e}"))?;
        m.set_para(Some(&self.read(PARA)?))?;
        m.set_threads(self.threads);
        // The model's own thresholds (0.5, 0.35) take much of a whisper for silence.
        let (on, off) = m.vad_thresholds();
        m.set_vad_thresholds(on.min(0.05), off.min(0.02));
        let m = Arc::new(m);
        packs.insert(pack, m.clone());
        Ok(m)
    }

    fn lid(&self) -> Result<Arc<lid::Model>, String> {
        let mut slot = self.lid.lock().unwrap_or_else(|e| e.into_inner());
        if let Some(m) = &*slot {
            return Ok(m.clone());
        }
        let mut m = lid::Model::from_bytes(&self.read(LID)?)?;
        m.set_vad(&self.read(VAD)?)?;
        m.set_threads(self.threads);
        Ok(slot.insert(Arc::new(m)).clone())
    }

    /// Keeps only one language pack in memory, for places with a tight limit (iPhone keyboards). Changing the language
    /// then takes a moment.
    pub fn set_low_memory(&self, on: bool) {
        self.low_memory.store(on, Ordering::Relaxed);
    }

    /// Loads what `langs` needs now, so the first dictation doesn't wait. Packs of other languages are let go.
    pub fn prepare(&self, langs: &[&str]) -> Result<(), String> {
        let keep: Vec<_> = langs.iter().filter_map(|l| pack_of(l)).collect();
        self.packs.lock().unwrap_or_else(|e| e.into_inner()).retain(|p, _| keep.contains(p));
        let ahead = if self.low_memory.load(Ordering::Relaxed) { 1 } else { langs.len() };
        for l in &langs[..ahead.min(langs.len())] {
            self.models(l)?;
        }
        if langs.len() > 1 {
            self.lid()?;
        }
        Ok(())
    }

    /// The text of a recording (mono, 16 kHz, [-1, 1]).
    pub fn transcribe(self: &Arc<Self>, pcm: &[f32], s: &Settings) -> Result<Dictated, String> {
        let mut p = session::Pass::new(self.clone(), s.clone());
        p.push(pcm)?;
        p.finish()
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn offers_major_languages_only() {
        let l = super::offered();
        assert_eq!(l.len(), super::BUILT_IN.len() + super::MORE.len()); // each is in the catalog
        assert_eq!(l.iter().filter(|l| l.3).map(|l| l.1).collect::<Vec<_>>(), ["English", "Hindi"]);
        assert!(l[2..].windows(2).all(|w| w[0].1 < w[1].1), "by name");
    }
}
