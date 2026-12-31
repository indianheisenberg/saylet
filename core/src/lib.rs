//! Saylet's shared core: which model files a language needs, installing them, and turning a recording into the text
//! to type. Every app (macOS, Windows, Android, iOS) goes through this crate, directly or by the C API in `ffi`.

pub mod catalog;
pub mod ffi;
pub mod text;

use std::collections::HashMap;
use std::fs;
use std::io::Read;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};

pub use text::Dictionary;
use tinyasr::{DEFAULT_BEAM, Files, Models, Transcription, lid};

const VAD: &str = "silero_vad.onnx";
const LID: &str = "tinylid.bin";
const PARA: &str = "tinypar.tpar";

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

pub struct Settings<'a> {
    /// The languages the user speaks. With several, the spoken one is detected per dictation.
    pub langs: &'a [&'a str],
    pub dictionary: &'a str,
    pub remove_fillers: bool,
    pub spoken_breaks: bool,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Dictated {
    /// Empty when nothing was said.
    pub text: String,
    pub lang: String,
}

/// Loads models from one folder as they are needed and keeps them. Can be shared between threads.
pub struct Engine {
    dir: PathBuf,
    threads: usize,
    packs: Mutex<HashMap<&'static str, Arc<Models>>>,
    lid: Mutex<Option<Arc<lid::Model>>>,
}

impl Engine {
    /// `dir`: where the installed (unpacked) model files are. `threads`: the number of performance cores.
    pub fn new(dir: impl Into<PathBuf>, threads: usize) -> Engine {
        Engine { dir: dir.into(), threads: threads.clamp(1, 8), packs: Mutex::default(), lid: Mutex::default() }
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

    fn read(&self, name: &str) -> Result<Vec<u8>, String> {
        fs::read(self.dir.join(name)).map_err(|e| format!("{name}: {e}"))
    }

    fn models(&self, lang: &str) -> Result<Arc<Models>, String> {
        let pack = pack_of(lang).ok_or_else(|| format!("unknown language: {lang}"))?;
        let mut packs = self.packs.lock().unwrap_or_else(|e| e.into_inner());
        if let Some(m) = packs.get(pack) {
            return Ok(m.clone());
        }
        let asr = fs::read(self.path(pack)).map_err(|e| format!("{pack}: {e}"))?;
        let mut m = Models::load(Files { asr: &asr, vad: &self.read(VAD)? })?;
        m.set_para(Some(&self.read(PARA)?))?;
        m.set_threads(self.threads);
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

    /// Loads what `langs` needs now, so the first dictation doesn't wait. Packs of other languages are let go.
    pub fn prepare(&self, langs: &[&str]) -> Result<(), String> {
        let keep: Vec<_> = langs.iter().filter_map(|l| pack_of(l)).collect();
        self.packs.lock().unwrap_or_else(|e| e.into_inner()).retain(|p, _| keep.contains(p));
        for l in langs {
            self.models(l)?;
        }
        if langs.len() > 1 {
            self.lid()?;
        }
        Ok(())
    }

    /// The text of a recording (mono, 16 kHz, [-1, 1]).
    pub fn transcribe(&self, pcm: &[f32], s: &Settings) -> Result<Dictated, String> {
        let lang = match s.langs {
            [] => return Err("no language chosen".into()),
            [one] => one.to_string(),
            many => match self.lid()?.detect(pcm, many) {
                Some((l, _)) => l,
                None => return Ok(Dictated { text: String::new(), lang: many[0].to_string() }),
            },
        };
        let m = self.models(&lang)?;
        let dict = Dictionary::parse(s.dictionary);
        let mut t = Transcription::new(&m, &lang, DEFAULT_BEAM)?;
        let phrases: Vec<&str> = dict.phrases.iter().map(String::as_str).collect();
        t.set_context_phrases(&phrases, tinyasr::DEFAULT_CONTEXT_SCORE);
        t.push(pcm);
        // The last word is lost if the key is let go right at its end: give the model some silence after it.
        t.push(&[0.0; 8000]);
        t.finish();
        let mut text = String::new();
        for w in t.flatten() {
            if !w.join && !text.is_empty() && !text.ends_with('\n') {
                text.push(' ');
            }
            text.push_str(&w.text);
        }
        Ok(Dictated { text: text::clean(&text, &lang, &dict, s.remove_fillers, s.spoken_breaks), lang })
    }
}
