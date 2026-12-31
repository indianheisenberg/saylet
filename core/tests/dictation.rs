//! End to end with real models. Needs models/ (scripts/fetch_models.sh en,hi); fails when they are missing.
use saylet_core::{Engine, Session, Settings};
use std::path::PathBuf;
use std::sync::Arc;

fn root() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("..")
}

fn wav(name: &str) -> Vec<f32> {
    let b = std::fs::read(root().join("core/tests/data").join(name)).unwrap();
    let at = b.windows(4).position(|w| w == b"data").unwrap() + 8;
    b[at..].chunks_exact(2).map(|c| i16::from_le_bytes([c[0], c[1]]) as f32 / 32768.0).collect()
}

fn settings(langs: &[&str], dictionary: &str) -> Settings {
    Settings { langs: langs.iter().map(|l| l.to_string()).collect(), dictionary: dictionary.into(), remove_fillers: true, spoken_commands: true, latin: true }
}

#[test]
fn installs_and_transcribes() {
    let dir = std::env::temp_dir().join(format!("saylet-test-{}", std::process::id()));
    let e = Arc::new(Engine::new(&dir, 4));
    let missing = e.missing(&["en", "hi"]).unwrap();
    assert_eq!(missing.len(), 5);
    for f in &missing {
        e.install(f, &root().join("models").join(f)).unwrap();
    }
    assert!(e.missing(&["en", "hi"]).unwrap().is_empty());

    let jfk = wav("jfk.wav");
    let t = std::time::Instant::now();
    e.prepare(&["en", "hi"]).unwrap();
    println!("load: {:?}", t.elapsed());
    let t = std::time::Instant::now();
    let d = e.transcribe(&jfk, &settings(&["en"], "")).unwrap();
    println!("{:?} for {:.1} s: {d:?}", t.elapsed(), jfk.len() as f32 / 16000.0);
    assert!(d.text.to_lowercase().contains("ask not what your country can do for you"), "{}", d.text);

    // detected among several
    let d = e.transcribe(&jfk, &settings(&["hi", "en"], "")).unwrap();
    assert_eq!(d.lang, "en");
    // the dictionary applies
    let d = e.transcribe(&jfk, &settings(&["en"], "fellow Americans => friends")).unwrap();
    assert!(d.text.contains("friends"), "{}", d.text);
    // silence, and a tap on the key
    for n in [0, 800, 32000] {
        for l in [&["en"][..], &["en", "hi"]] {
            assert_eq!(e.transcribe(&vec![0.0; n], &settings(l, "")).unwrap().text, "");
        }
    }
    // while it is spoken, in the pieces a microphone gives, twice at a time
    let whole = e.transcribe(&jfk, &settings(&["en"], "")).unwrap();
    let live = |langs: &[&str]| {
        let s = Session::begin(e.clone(), settings(langs, ""));
        jfk.chunks(1600).for_each(|c| s.push(c));
        let d = s.finish().unwrap();
        assert!(s.finish().is_err());
        d
    };
    std::thread::scope(|t| {
        t.spawn(|| assert_eq!(live(&["en"]), whole));
        t.spawn(|| assert_eq!(live(&["hi", "en"]), whole));
    });
    // cancelled, and one that can't start
    let s = Session::begin(e.clone(), settings(&["en"], ""));
    s.push(&jfk);
    drop(s);
    assert!(Session::begin(e.clone(), settings(&["fr"], "")).finish().is_err());
    e.set_low_memory(true);
    assert_eq!(e.transcribe(&jfk, &settings(&["hi", "en"], "")).unwrap(), whole);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn refuses_a_damaged_download() {
    let dir = std::env::temp_dir().join(format!("saylet-bad-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let bad = dir.join("x.gz");
    std::fs::write(&bad, b"nope").unwrap();
    let e = Engine::new(dir.join("models"), 1);
    assert!(e.install("silero_vad.onnx.gz", &bad).unwrap_err().contains("damaged"));
    assert!(e.missing(&["en"]).unwrap().contains(&"silero_vad.onnx.gz"));
    std::fs::remove_dir_all(dir).unwrap();
}
