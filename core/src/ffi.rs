//! The C API (include/saylet_core.h).
#![allow(clippy::missing_safety_doc)]

use std::ffi::{CStr, CString, c_char};
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::path::Path;

use crate::{Engine, Settings, catalog};

fn json(s: &str) -> String {
    let mut o = String::from("\"");
    for c in s.chars() {
        match c {
            '"' => o.push_str("\\\""),
            '\\' => o.push_str("\\\\"),
            c if (c as u32) < 0x20 => o.push_str(&format!("\\u{:04x}", c as u32)),
            c => o.push(c),
        }
    }
    o.push('"');
    o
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

unsafe fn engine<'a>(e: *const Engine) -> Result<&'a Engine, String> {
    unsafe { e.as_ref() }.ok_or_else(|| "no engine".into())
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn saylet_engine_new(models_dir: *const c_char, threads: u32) -> *mut Engine {
    Box::into_raw(Box::new(Engine::new(unsafe { str(models_dir) }, threads as usize)))
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn saylet_engine_free(e: *mut Engine) {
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
        let l: Vec<_> = catalog::LANGUAGES.iter().map(|(c, n, f)| format!("{{\"code\":{},\"name\":{},\"file\":{}}}", json(c), json(n), json(f))).collect();
        Ok(format!("{{\"languages\":[{}]}}", l.join(",")))
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn saylet_missing(e: *const Engine, langs: *const c_char) -> *mut c_char {
    answer(|| {
        let missing = unsafe { engine(e)? }.missing(&list(unsafe { str(langs) }))?;
        let f: Vec<_> = catalog::FILES.iter().filter(|f| missing.contains(&f.0))
            .map(|(n, size, _)| format!("{{\"name\":{},\"bytes\":{size},\"url\":{}}}", json(n), json(&format!("{}{n}", catalog::BASE_URL)))).collect();
        Ok(format!("{{\"files\":[{}]}}", f.join(",")))
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn saylet_install(e: *const Engine, name: *const c_char, gz_path: *const c_char) -> *mut c_char {
    answer(|| {
        unsafe { engine(e)? }.install(unsafe { str(name) }, Path::new(unsafe { str(gz_path) }))?;
        Ok("{}".into())
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn saylet_prepare(e: *const Engine, langs: *const c_char) -> *mut c_char {
    answer(|| {
        unsafe { engine(e)? }.prepare(&list(unsafe { str(langs) }))?;
        Ok("{}".into())
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn saylet_transcribe(e: *const Engine, pcm: *const f32, n: usize, langs: *const c_char, dictionary: *const c_char, flags: u32) -> *mut c_char {
    answer(|| {
        let pcm = if pcm.is_null() { &[] } else { unsafe { std::slice::from_raw_parts(pcm, n) } };
        let s = Settings {
            langs: &list(unsafe { str(langs) }),
            dictionary: unsafe { str(dictionary) },
            remove_fillers: flags & 1 != 0,
            spoken_breaks: flags & 2 != 0,
        };
        let d = unsafe { engine(e)? }.transcribe(pcm, &s)?;
        Ok(format!("{{\"text\":{},\"lang\":{}}}", json(&d.text), json(&d.lang)))
    })
}
