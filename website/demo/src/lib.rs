//! The apps' recognition for a browser, without files or threads: the worker in `public/engine.js` hands over the
//! unpacked models, then the audio of each dictation. Everything is called from that one worker.

use std::cell::RefCell;

use saylet_core::{latin, text};
use tinyasr::{DEFAULT_BEAM, Files, Models, Transcription};

#[derive(Default)]
struct State {
    running: Option<(Transcription<'static>, String)>,
    words: String,
    answer: String,
}

thread_local!(static STATE: RefCell<State> = RefCell::default());

impl State {
    fn drain(&mut self) {
        let Some((t, _)) = &mut self.running else { return };
        while let Some(words) = t.next() {
            for w in words {
                if !w.join && !self.words.is_empty() && !self.words.ends_with('\n') {
                    self.words.push(' ');
                }
                self.words.push_str(&w.text);
            }
        }
    }
}

/// Room for `n` bytes, aligned for f32. Given back by the function that it is passed to.
#[unsafe(no_mangle)]
pub extern "C" fn room(n: usize) -> *mut u32 {
    Box::into_raw(vec![0u32; n.div_ceil(4)].into_boxed_slice()).cast()
}

/// SAFETY: `p` must come from `room(n)` and not have been taken yet.
unsafe fn take(p: *mut u32, n: usize) -> Box<[u32]> {
    unsafe { Box::from_raw(std::ptr::slice_from_raw_parts_mut(p, n.div_ceil(4))) }
}

fn bytes(b: &[u32], n: usize) -> &[u8] {
    // SAFETY: the allocation holds at least n bytes, and any bytes are valid u8
    unsafe { std::slice::from_raw_parts(b.as_ptr().cast(), n) }
}

fn load(asr: &[u8], vad: &[u8], para: &[u8]) -> Result<*const Models, String> {
    let mut m = Models::load(Files { asr, vad })?;
    m.set_para(Some(para))?;
    let (on, off) = m.vad_thresholds();
    m.set_vad_thresholds(on.min(0.05), off.min(0.02)); // as in the apps, for quiet speech
    Ok(Box::leak(Box::new(m))) // one per language, kept until the page is closed
}

/// The models of a language pack, or 0 with the reason in `answer`. Takes its arguments.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn load_models(asr: *mut u32, asr_n: usize, vad: *mut u32, vad_n: usize, para: *mut u32, para_n: usize) -> *const Models {
    let (a, v, p) = unsafe { (take(asr, asr_n), take(vad, vad_n), take(para, para_n)) };
    load(bytes(&a, asr_n), bytes(&v, vad_n), bytes(&p, para_n)).unwrap_or_else(|e| {
        STATE.with_borrow_mut(|s| s.answer = e);
        std::ptr::null()
    })
}

/// Starts a dictation, in Hindi or else in English. A dictation that is still running is dropped.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn begin(models: *const Models, hindi: bool) -> bool {
    let lang = if hindi { "hi" } else { "en" };
    // SAFETY: from `load_models`, which leaks them
    let t = Transcription::new(unsafe { &*models }, lang, DEFAULT_BEAM);
    STATE.with_borrow_mut(|s| {
        s.words.clear();
        match t {
            Ok(t) => s.running = Some((t, lang.into())),
            Err(e) => (s.running, s.answer) = (None, e),
        }
        s.running.is_some()
    })
}

/// More audio (mono, 16 kHz, [-1, 1]): `n` samples. Takes `pcm`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn push(pcm: *mut u32, n: usize) {
    let samples: Vec<f32> = unsafe { take(pcm, n * 4) }.iter().map(|b| f32::from_bits(*b)).collect();
    STATE.with_borrow_mut(|s| {
        if let Some((t, _)) = &mut s.running {
            t.push(&samples);
        }
        s.drain();
    });
}

/// Ends the dictation. Its text is then in `answer`.
#[unsafe(no_mangle)]
pub extern "C" fn finish() {
    STATE.with_borrow_mut(|s| {
        if let Some((t, _)) = &mut s.running {
            t.push(&[0.0; 8000]); // as in the apps: the last word is lost without some silence after it
            t.finish();
        }
        s.drain();
        let lang = s.running.take().map(|r| r.1).unwrap_or_default();
        let (out, _) = text::clean(&s.words, &lang, true, true);
        s.answer = if latin::applies(&lang) { latin::write(&out) } else { out };
    });
}

#[unsafe(no_mangle)]
pub extern "C" fn answer() -> *const u8 {
    STATE.with_borrow(|s| s.answer.as_ptr())
}

#[unsafe(no_mangle)]
pub extern "C" fn answer_len() -> usize {
    STATE.with_borrow(|s| s.answer.len())
}
