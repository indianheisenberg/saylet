//! The C API (include/saylet_core.h).
#![allow(clippy::missing_safety_doc)]

use std::ffi::{CStr, CString, c_char};
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::path::Path;
use std::sync::Arc;

use crate::{Dictated, Engine, History, Session, Settings, catalog, update};

fn json(s: &str) -> String {
    serde_json::Value::from(s).to_string()
}

fn out(s: String) -> *mut c_char {
    CString::new(s.replace('\0', "")).unwrap_or_default().into_raw()
}

/// Runs `f` and answers with its JSON object, or {"error": ...}. A panic must not cross into C.
fn answer(f: impl FnOnce() -> Result<String, String>) -> *mut c_char {
    let r = catch_unwind(AssertUnwindSafe(f)).unwrap_or_else(|_| Err("internal error".into()));
    out(r.unwrap_or_else(|e| format!("{{\"error\":{}}}", json(&e))))
}

unsafe fn str<'a>(p: *const c_char) -> &'a str {
    if p.is_null() { "" } else { unsafe { CStr::from_ptr(p) }.to_str().unwrap_or("") }
}

fn list(s: &str) -> Vec<&str> {
    s.split(',').map(str::trim).filter(|l| !l.is_empty()).collect()
}

type Shared = Arc<Engine>;

unsafe fn engine<'a>(e: *const Shared) -> Result<&'a Shared, String> {
    unsafe { e.as_ref() }.ok_or_else(|| "no engine".into())
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn saylet_engine_new(models_dir: *const c_char, threads: u32) -> *mut Shared {
    Box::into_raw(Box::new(Arc::new(Engine::new(unsafe { str(models_dir) }, threads as usize))))
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn saylet_engine_free(e: *mut Shared) {
    if !e.is_null() {
        drop(unsafe { Box::from_raw(e) });
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn saylet_string_free(s: *mut c_char) {
    if !s.is_null() {
        drop(unsafe { CString::from_raw(s) });
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn saylet_languages() -> *mut c_char {
    answer(|| {
        let l: Vec<_> = crate::offered().into_iter().map(|(c, n, f, b)| format!("{{\"code\":{},\"name\":{},\"file\":{},\"built_in\":{b}}}", json(c), json(n), json(f))).collect();
        Ok(format!("{{\"languages\":[{}]}}", l.join(",")))
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn saylet_missing(e: *const Shared, langs: *const c_char) -> *mut c_char {
    answer(|| {
        let missing = unsafe { engine(e)? }.missing(&list(unsafe { str(langs) }))?;
        let f: Vec<_> = catalog::FILES.iter().filter(|f| missing.contains(&f.0))
            .map(|(n, size, _)| format!("{{\"name\":{},\"bytes\":{size},\"url\":{}}}", json(n), json(&format!("{}{n}", catalog::BASE_URL)))).collect();
        Ok(format!("{{\"files\":[{}]}}", f.join(",")))
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn saylet_install(e: *const Shared, name: *const c_char, gz_path: *const c_char) -> *mut c_char {
    answer(|| {
        unsafe { engine(e)? }.install(unsafe { str(name) }, Path::new(unsafe { str(gz_path) }))?;
        Ok("{}".into())
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn saylet_prepare(e: *const Shared, langs: *const c_char) -> *mut c_char {
    answer(|| {
        unsafe { engine(e)? }.prepare(&list(unsafe { str(langs) }))?;
        Ok("{}".into())
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn saylet_engine_set_low_memory(e: *const Shared, on: u32) {
    if let Ok(e) = unsafe { engine(e) } {
        e.set_low_memory(on != 0);
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn saylet_large_status(e: *const Shared) -> *mut c_char {
    answer(|| {
        let e = unsafe { engine(e)? };
        let (url, _, bytes) = catalog::LARGE;
        Ok(serde_json::json!({"available": crate::large::AVAILABLE, "installed": e.has_large(),
            "file": {"name": crate::large::FILE, "bytes": bytes, "url": url}}).to_string())
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn saylet_large_use(e: *const Shared, on: u32) -> *mut c_char {
    answer(|| unsafe { engine(e)? }.use_large(on != 0).map(|_| "{}".into()))
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn saylet_large_remove(e: *const Shared) -> *mut c_char {
    answer(|| unsafe { engine(e)? }.remove_large().map(|_| "{}".into()))
}

unsafe fn settings(langs: *const c_char, dictionary: *const c_char, flags: u32) -> Settings {
    Settings {
        langs: list(unsafe { str(langs) }).into_iter().map(String::from).collect(),
        dictionary: unsafe { str(dictionary) }.into(),
        remove_fillers: flags & 1 != 0,
        spoken_commands: flags & 2 != 0,
        latin: flags & 4 != 0,
    }
}

unsafe fn samples<'a>(pcm: *const f32, n: usize) -> &'a [f32] {
    if pcm.is_null() { &[] } else { unsafe { std::slice::from_raw_parts(pcm, n) } }
}

fn dictated(d: Dictated) -> String {
    format!("{{\"text\":{},\"lang\":{},\"undo\":{}}}", json(&d.text), json(&d.lang), d.undo)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn saylet_transcribe(e: *const Shared, pcm: *const f32, n: usize, langs: *const c_char, dictionary: *const c_char, flags: u32) -> *mut c_char {
    answer(|| unsafe { engine(e)?.transcribe(samples(pcm, n), &settings(langs, dictionary, flags)) }.map(dictated))
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn saylet_session_begin(e: *const Shared, langs: *const c_char, dictionary: *const c_char, flags: u32) -> *mut Session {
    match unsafe { engine(e) } {
        Ok(e) => Box::into_raw(Box::new(Session::begin(e.clone(), unsafe { settings(langs, dictionary, flags) }))),
        Err(_) => std::ptr::null_mut(),
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn saylet_session_push(s: *const Session, pcm: *const f32, n: usize) {
    if let Some(s) = unsafe { s.as_ref() } {
        s.push(unsafe { samples(pcm, n) });
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn saylet_session_finish(s: *const Session) -> *mut c_char {
    answer(|| unsafe { s.as_ref() }.ok_or("no session")?.finish().map(dictated))
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn saylet_session_free(s: *mut Session) {
    if !s.is_null() {
        drop(unsafe { Box::from_raw(s) });
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn saylet_update_find(release: *const c_char, asset: *const c_char, current: *const c_char) -> *mut c_char {
    answer(|| {
        let Some(u) = (unsafe { update::find(str(release), str(asset), str(current)) })? else { return Ok("{}".into()) };
        Ok(serde_json::json!({"version": u.version, "notes": u.notes, "url": u.url, "signature_url": u.signature_url, "bytes": u.bytes}).to_string())
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn saylet_update_verify(path: *const c_char, signature: *const c_char) -> *mut c_char {
    answer(|| {
        let data = std::fs::read(unsafe { str(path) }).map_err(|e| format!("The update couldn't be read: {e}"))?;
        if !update::verify(&data, unsafe { str(signature) }, update::PUBLIC_KEY) {
            return Err("The update isn't signed by Saylet, so it wasn't installed".into());
        }
        Ok("{}".into())
    })
}

unsafe fn history<'a>(h: *const History) -> Result<&'a History, String> {
    unsafe { h.as_ref() }.ok_or_else(|| "no history".into())
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn saylet_history_open(path: *const c_char) -> *mut History {
    Box::into_raw(Box::new(History::new(unsafe { str(path) })))
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn saylet_history_free(h: *mut History) {
    if !h.is_null() {
        drop(unsafe { Box::from_raw(h) });
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn saylet_history_add(h: *const History, text: *const c_char, lang: *const c_char, app: *const c_char, ms: u64) -> *mut c_char {
    answer(|| {
        let e = unsafe { history(h)?.add(str(text), str(lang), str(app), ms) }?;
        serde_json::to_string(&e).map_err(|e| e.to_string())
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn saylet_history_list(h: *const History, query: *const c_char, skip: usize, limit: usize) -> *mut c_char {
    answer(|| {
        let l = unsafe { history(h)?.list(str(query), skip, limit) }?;
        Ok(format!("{{\"entries\":{}}}", serde_json::to_string(&l).map_err(|e| e.to_string())?))
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn saylet_history_delete(h: *const History, id: u64) -> *mut c_char {
    answer(|| unsafe { history(h) }?.delete(id).map(|_| "{}".into()))
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn saylet_history_prune(h: *const History, days: u32) -> *mut c_char {
    answer(|| unsafe { history(h) }?.prune(days).map(|_| "{}".into()))
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn saylet_history_stats(h: *const History, utc_offset_minutes: i32) -> *mut c_char {
    answer(|| serde_json::to_string(&unsafe { history(h) }?.stats(utc_offset_minutes)?).map_err(|e| e.to_string()))
}
