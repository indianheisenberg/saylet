//! End to end with real models. Needs models/ (scripts/fetch_models.sh en,hi); fails when they are missing.
use saylet_core::{Engine, Settings};
use std::path::PathBuf;

fn root() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("..")
}

fn wav(name: &str) -> Vec<f32> {
    let b = std::fs::read(root().join("core/tests/data").join(name)).unwrap();
    let at = b.windows(4).position(|w| w == b"data").unwrap() + 8;
    b[at..].chunks_exact(2).map(|c| i16::from_le_bytes([c[0], c[1]]) as f32 / 32768.0).collect()
}

fn settings<'a>(langs: &'a [&'a str], dictionary: &'a str) -> Settings<'a> {
    Settings { langs, dictionary, remove_fillers: true, spoken_breaks: true }
}

#[test]
fn installs_and_transcribes() {
    let dir = std::env::temp_dir().join(format!("saylet-test-{}", std::process::id()));
    let e = Engine::new(&dir, 4);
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
