//! The optional larger model, for speech that mixes Hindi and English: whisper.cpp, built by engine/large. Only in
//! builds with the feature `large`.

pub const FILE: &str = "hinglish-apex-q5_0.bin";

/// Whether this build can use it.
pub const AVAILABLE: bool = cfg!(feature = "large");

pub(crate) use inner::Large;

#[cfg(feature = "large")]
mod inner {
    use std::ffi::{CStr, CString, c_char, c_int, c_void};
    use std::path::Path;
    use std::sync::Mutex;

    unsafe extern "C" {
        fn saylet_large_load(path: *const c_char) -> *mut c_void;
        fn saylet_large_run(model: *mut c_void, pcm: *const f32, n: c_int, threads: c_int) -> *mut c_char;
        fn saylet_large_free_text(text: *mut c_char);
        fn saylet_large_free(model: *mut c_void);
    }

    pub(crate) struct Large(Mutex<*mut c_void>);
    // SAFETY: the model may be used from any thread, one at a time, which the Mutex sees to.
    unsafe impl Send for Large {}
    unsafe impl Sync for Large {}

    impl Large {
        pub(crate) fn load(path: &Path) -> Result<Large, String> {
            let p = CString::new(path.to_string_lossy().as_bytes()).map_err(|e| e.to_string())?;
            let m = unsafe { saylet_large_load(p.as_ptr()) };
            if m.is_null() { Err("The larger model couldn't be loaded".into()) } else { Ok(Large(Mutex::new(m))) }
        }

        pub(crate) fn run(&self, pcm: &[f32], threads: usize) -> Result<String, String> {
            let m = self.0.lock().unwrap_or_else(|e| e.into_inner());
            let t = unsafe { saylet_large_run(*m, pcm.as_ptr(), pcm.len() as c_int, threads as c_int) };
            if t.is_null() {
                return Err("The larger model failed".into());
            }
            let s = unsafe { CStr::from_ptr(t) }.to_string_lossy().trim().to_string();
            unsafe { saylet_large_free_text(t) };
            Ok(s)
        }
    }

    impl Drop for Large {
        fn drop(&mut self) {
            unsafe { saylet_large_free(*self.0.get_mut().unwrap_or_else(|e| e.into_inner())) };
        }
    }
}

#[cfg(not(feature = "large"))]
mod inner {
    pub(crate) struct Large;
    impl Large {
        pub(crate) fn load(_: &std::path::Path) -> Result<Large, String> {
            Err("This version of Saylet has no support for the larger model".into())
        }
        pub(crate) fn run(&self, _: &[f32], _: usize) -> Result<String, String> {
            Err("no larger model".into())
        }
    }
}
