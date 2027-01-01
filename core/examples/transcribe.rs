//! Prints what the core hears in WAV files (16 bit, mono, 16 kHz).
//! usage: cargo run --release -p saylet-core --example transcribe -- <folder of downloaded models> en,hi a.wav b.wav
use saylet_core::{Engine, Settings};
use std::{path::Path, sync::Arc, time::Instant};

fn main() -> Result<(), String> {
    let a: Vec<String> = std::env::args().skip(1).collect();
    let [models, langs, files @ ..] = &a[..] else { return Err("usage: transcribe <models> <languages> <wav>...".into()) };
    let langs: Vec<String> = langs.split(',').map(String::from).collect();
    let refs: Vec<&str> = langs.iter().map(String::as_str).collect();
    let dir = std::env::temp_dir().join("saylet-models");
    let e = Arc::new(Engine::new(&dir, 4));
    for f in e.missing(&refs)? {
        e.install(f, &Path::new(models).join(f))?;
    }
    e.prepare(&refs)?;
    // with the feature `large`, and its file in the models folder
    let large = Path::new(models).join(saylet_core::large::FILE);
    if saylet_core::large::AVAILABLE && large.is_file() {
        e.install(saylet_core::large::FILE, &large)?;
        e.use_large(true)?;
    }
    let s = Settings { langs, remove_fillers: true, spoken_commands: true, latin: true, dictionary: std::env::var("DICT").unwrap_or_default(), ..Default::default() };
    for f in files {
        let b = std::fs::read(f).map_err(|e| format!("{f}: {e}"))?;
        let at = b.windows(4).position(|w| w == b"data").ok_or("not a WAV file")? + 8;
        let pcm: Vec<f32> = b[at..].chunks_exact(2).map(|c| i16::from_le_bytes([c[0], c[1]]) as f32 / 32768.0).collect();
        let t = Instant::now();
        let d = e.transcribe(&pcm, &s)?;
        println!("{f}\t{:.1}s\t{}ms\t{}\t{}", pcm.len() as f32 / 16000.0, t.elapsed().as_millis(), d.lang, d.text);
    }
    Ok(())
}
