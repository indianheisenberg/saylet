//! Recognizes WAV files (16 bit, mono, 16 kHz) with Saylet's core and prints one line for each:
//! file, seconds of audio, milliseconds of waiting, language, text.
//! usage: saylet-benchmark <models folder> <languages> <whole|live> <list.tsv>
//! whole: the clip is handed over in one piece. live: it arrives at speaking speed, as from a microphone, and the
//! wait is counted from the moment the last sound has arrived.
use saylet_core::Session;
use saylet_core::{Engine, Settings};
use std::{path::Path, sync::Arc, thread::sleep, time::{Duration, Instant}};

fn main() -> Result<(), String> {
    let a: Vec<String> = std::env::args().skip(1).collect();
    let [models, langs, mode, list] = &a[..] else { return Err("see the top of main.rs".into()) };
    let langs: Vec<String> = langs.split(',').map(String::from).collect();
    let refs: Vec<&str> = langs.iter().map(String::as_str).collect();
    let e = Arc::new(Engine::new(std::env::temp_dir().join("saylet-benchmark"), 4));
    for f in e.missing(&refs)? {
        e.install(f, &Path::new(models).join(f))?;
    }
    e.prepare(&refs)?;
    let s = Settings { langs, remove_fillers: true, spoken_commands: false, latin: false, ..Default::default() };
    for line in std::fs::read_to_string(list).map_err(|e| e.to_string())?.lines() {
        let f = line.split('\t').next().unwrap();
        let b = std::fs::read(f).map_err(|e| format!("{f}: {e}"))?;
        let at = b.windows(4).position(|w| w == b"data").ok_or("not a WAV file")? + 8;
        let pcm: Vec<f32> = b[at..].chunks_exact(2).map(|c| i16::from_le_bytes([c[0], c[1]]) as f32 / 32768.0).collect();
        let (wait, d) = if mode == "live" {
            let session = Session::begin(e.clone(), s.clone());
            let start = Instant::now();
            for (i, c) in pcm.chunks(1600).enumerate() {
                let due = Duration::from_secs_f32((i * 1600 + c.len()) as f32 / 16000.0);
                sleep(due.saturating_sub(start.elapsed()));
                session.push(c);
            }
            let t = Instant::now();
            let d = session.finish()?;
            (t.elapsed(), d)
        } else {
            let t = Instant::now();
            let d = e.transcribe(&pcm, &s)?;
            (t.elapsed(), d)
        };
        println!("{f}\t{:.2}\t{}\t{}\t{}", pcm.len() as f32 / 16000.0, wait.as_millis(), d.lang, d.text.replace(['\n', '\t'], " "));
    }
    let status = std::fs::read_to_string("/proc/self/status").unwrap_or_default();
    if let Some(l) = status.lines().find(|l| l.starts_with("VmHWM")) {
        eprintln!("{l}");
    }
    Ok(())
}
