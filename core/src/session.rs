//! A dictation while it is spoken: finished sentences are recognized as they come, so little is left to do at the end.

use std::sync::mpsc::{Receiver, Sender, channel};
use std::sync::{Arc, Mutex};
use std::thread::JoinHandle;

use tinyasr::{DEFAULT_BEAM, Models, Transcription, Word};

use crate::large::Large;
use crate::{Dictated, Dictionary, Engine, Settings, latin, text};

/// The app's own name is always in the dictionary.
const NAME: &str = "Saylet";
/// How strongly the dictionary's words are preferred. At the engine's own 1.3, made-up names were still missed; 4 found
/// most of them and changed nothing else in the test sentences.
const CONTEXT_SCORE: f32 = 4.0;

/// How much is heard before the language is decided, when the user speaks several.
const DETECT: usize = 4 * 16_000;

/// The recognition itself, on the thread that calls it.
pub(crate) struct Pass {
    engine: Arc<Engine>,
    settings: Settings,
    dictionary: Dictionary,
    heard: Vec<f32>, // until the language is known
    /// `Transcription` borrows from the models it runs on, which the `Arc` beside it keeps in place.
    running: Option<Running>,
    words: Vec<Word>,
    /// The larger model hears it all again at the end.
    large: Option<(Arc<Large>, Vec<f32>)>,
}

struct Running {
    t: Transcription<'static>, // declared before `_models`: dropped first
    lang: String,
    _models: Arc<Models>,
}

impl Pass {
    pub(crate) fn new(engine: Arc<Engine>, settings: Settings) -> Pass {
        let dictionary = Dictionary::parse(&format!("{}\n{NAME}", settings.dictionary));
        let large = engine.large().map(|l| (l, Vec::new()));
        Pass { engine, settings, dictionary, heard: Vec::new(), running: None, words: Vec::new(), large }
    }

    fn begin(&mut self) -> Result<(), String> {
        let langs: Vec<&str> = self.settings.langs.iter().map(String::as_str).collect();
        let lang = match langs[..] {
            [] => return Err("no language chosen".into()),
            [one] => one.to_string(),
            // nothing heard for sure (a faint whisper, or silence): the user's first language
            _ => self.engine.lid()?.detect(&self.heard, &langs).map_or(langs[0].to_string(), |d| d.0),
        };
        let models = self.engine.models(&lang)?;
        // SAFETY: the models live on the heap, are never changed, and `_models` keeps them alive longer than `t`.
        let m: &'static Models = unsafe { &*Arc::as_ptr(&models) };
        let mut t = Transcription::new(m, &lang, DEFAULT_BEAM)?;
        let phrases: Vec<&str> = self.dictionary.phrases.iter().map(String::as_str).collect();
        t.set_context_phrases(&phrases, CONTEXT_SCORE);
        t.push(&std::mem::take(&mut self.heard));
        self.running = Some(Running { t, lang, _models: models });
        Ok(())
    }

    fn drain(&mut self) {
        if let Some(r) = &mut self.running {
            while let Some(w) = r.t.next() {
                self.words.extend(w);
            }
        }
    }

    pub(crate) fn push(&mut self, pcm: &[f32]) -> Result<(), String> {
        if let Some((_, all)) = &mut self.large {
            all.extend_from_slice(pcm);
        }
        match &mut self.running {
            Some(r) => r.t.push(pcm),
            None => {
                self.heard.extend_from_slice(pcm);
                if self.settings.langs.len() > 1 && self.heard.len() < DETECT {
                    return Ok(());
                }
                self.begin()?;
            }
        }
        self.drain();
        Ok(())
    }

    pub(crate) fn finish(mut self) -> Result<Dictated, String> {
        if self.running.is_none() {
            self.begin()?;
        }
        if let Some(r) = &mut self.running {
            // The last word is lost if the key is let go right at its end: give the model some silence after it.
            r.t.push(&[0.0; 8000]);
            r.t.finish();
        }
        self.drain();
        let mut lang = self.running.as_ref().map(|r| r.lang.clone()).unwrap_or_default();
        let mut out = String::new();
        for w in &self.words {
            if !w.join && !out.is_empty() && !out.ends_with('\n') {
                out.push(' ');
            }
            out.push_str(&w.text);
        }
        let s = &self.settings;
        if let Some((large, all)) = &self.large {
            // It makes words up when nothing was said, so the small model decides that. And if it fails, there is
            // still the small one's text.
            if !out.trim().is_empty() && matches!(lang.as_str(), "en" | "hi") {
                if let Ok(t) = large.run(all, self.engine.threads) {
                    (out, lang) = (t, "en".into()); // it writes Latin letters, with English words and commands
                }
            }
        }
        let (mut out, undo) = text::clean(&out, &lang, s.remove_fillers, s.spoken_commands);
        if s.latin && latin::applies(&lang) {
            out = latin::write(&out);
        }
        Ok(Dictated { text: self.dictionary.replace(&self.dictionary.spell(&out)), lang, undo })
    }
}

enum Message {
    Audio(Vec<f32>),
    Finish,
}

/// A [`Pass`] on a thread of its own: pushing audio never waits.
pub struct Session {
    // A Mutex only so that a Session can be shared; it is never contended for long.
    to: Mutex<Option<Sender<Message>>>,
    thread: Mutex<Option<JoinHandle<Result<Dictated, String>>>>,
}

fn run(mut p: Pass, from: Receiver<Message>) -> Result<Dictated, String> {
    loop {
        // everything that has come meanwhile, at once
        let mut audio = Vec::new();
        let mut last = from.recv();
        loop {
            match last {
                Ok(Message::Audio(a)) => audio.extend(a),
                Ok(Message::Finish) => {
                    p.push(&audio)?;
                    return p.finish();
                }
                Err(_) => return Ok(Dictated::default()), // dropped: cancelled
            }
            match from.try_recv() {
                Ok(m) => last = Ok(m),
                Err(_) => break,
            }
        }
        p.push(&audio)?;
    }
}

impl Session {
    pub fn begin(engine: Arc<Engine>, settings: Settings) -> Session {
        let (to, from) = channel();
        let thread = std::thread::spawn(move || run(Pass::new(engine, settings), from));
        Session { to: Mutex::new(Some(to)), thread: Mutex::new(Some(thread)) }
    }

    /// More of the recording (mono, 16 kHz, [-1, 1]), in pieces of any size.
    pub fn push(&self, pcm: &[f32]) {
        if let Some(to) = &*self.to.lock().unwrap_or_else(|e| e.into_inner()) {
            let _ = to.send(Message::Audio(pcm.to_vec())); // an error waits for finish
        }
    }

    /// The end of the recording: waits for the rest of the text. Dropping the session instead cancels it.
    pub fn finish(&self) -> Result<Dictated, String> {
        if let Some(to) = self.to.lock().unwrap_or_else(|e| e.into_inner()).take() {
            let _ = to.send(Message::Finish);
        }
        let t = self.thread.lock().unwrap_or_else(|e| e.into_inner()).take().ok_or("this dictation is over")?;
        t.join().map_err(|_| "internal error".to_string())?
    }
}
