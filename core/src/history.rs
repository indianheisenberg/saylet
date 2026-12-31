//! Past dictations, in one file on the device: a JSON object per line, oldest first. Several processes may use the
//! same file (on iPhone the app and its keyboard do), so nothing is kept in memory.

use std::fs::{self, File, OpenOptions};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Entry {
    /// Unique, and growing with time.
    pub id: u64,
    /// Milliseconds since 1970.
    pub time: u64,
    pub text: String,
    pub lang: String,
    /// The app it was typed into, or "".
    #[serde(default)]
    pub app: String,
    /// How long was spoken, in milliseconds.
    #[serde(default)]
    pub ms: u64,
}

#[derive(Debug, PartialEq, Serialize)]
pub struct Stats {
    pub words: u64,
    /// Words per minute spoken.
    pub wpm: u32,
    /// Days in a row with a dictation, up to today or yesterday.
    pub streak: u32,
}

pub struct History {
    path: PathBuf,
}

fn now() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_millis() as u64).unwrap_or(0)
}

fn fail(e: impl std::fmt::Display) -> String {
    format!("The history couldn't be saved: {e}")
}

/// Only the user may read it.
fn file(path: &Path, append: bool) -> std::io::Result<File> {
    let mut o = OpenOptions::new();
    // read: Windows refuses to lock a file that was opened only to append
    o.create(true).read(true).append(append).write(true).truncate(!append);
    #[cfg(unix)]
    std::os::unix::fs::OpenOptionsExt::mode(&mut o, 0o600);
    o.open(path)
}

impl History {
    pub fn new(path: impl Into<PathBuf>) -> History {
        History { path: path.into() }
    }

    /// Oldest first. Lines that can't be read (a write cut off by a crash) are skipped.
    fn read(&self) -> Result<Vec<Entry>, String> {
        match fs::read(&self.path) {
            Ok(b) => Ok(b.split(|c| *c == b'\n').filter_map(|l| serde_json::from_slice(l).ok()).collect()),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(Vec::new()),
            Err(e) => Err(format!("The history couldn't be read: {e}")),
        }
    }

    /// Writers take turns, also those of other processes. Let go when the file is dropped.
    fn lock(&self) -> Result<File, String> {
        if let Some(dir) = self.path.parent() {
            fs::create_dir_all(dir).map_err(fail)?;
        }
        let f = file(&self.path.with_extension("lock"), true).map_err(fail)?;
        f.lock().map_err(fail)?;
        Ok(f)
    }

    pub fn add(&self, text: &str, lang: &str, app: &str, ms: u64) -> Result<Entry, String> {
        let _turn = self.lock()?;
        let time = now();
        let id = self.read()?.last().map_or(0, |e| e.id + 1).max(time);
        let e = Entry { id, time, text: text.into(), lang: lang.into(), app: app.into(), ms };
        // starts with a line break too, so a line that was cut off can't swallow this one
        let line = format!("\n{}\n", serde_json::to_string(&e).map_err(fail)?);
        file(&self.path, true).and_then(|mut f| f.write_all(line.as_bytes())).map_err(fail)?;
        Ok(e)
    }

    /// Newest first: those whose text or app contains `query` (any case), `limit` of them after skipping `skip`.
    pub fn list(&self, query: &str, skip: usize, limit: usize) -> Result<Vec<Entry>, String> {
        let q = query.trim().to_lowercase();
        let hit = |e: &Entry| q.is_empty() || e.text.to_lowercase().contains(&q) || e.app.to_lowercase().contains(&q);
        Ok(self.read()?.into_iter().rev().filter(hit).skip(skip).take(limit).collect())
    }

    fn keep(&self, f: impl Fn(&Entry) -> bool) -> Result<(), String> {
        let _turn = self.lock()?;
        let all = self.read()?;
        let mut out = String::new();
        let mut left = 0;
        for e in all.iter().filter(|e| f(e)) {
            out.push_str(&serde_json::to_string(e).map_err(fail)?);
            out.push('\n');
            left += 1;
        }
        if left == all.len() {
            return Ok(());
        }
        let tmp = self.path.with_extension("part");
        file(&tmp, false)
            .and_then(|mut f| f.write_all(out.as_bytes()).and_then(|_| f.sync_all()))
            .and_then(|_| fs::rename(&tmp, &self.path))
            .map_err(fail)
    }

    pub fn delete(&self, id: u64) -> Result<(), String> {
        self.keep(|e| e.id != id)
    }

    /// Deletes what is older than `days`; 0 deletes everything.
    pub fn prune(&self, days: u32) -> Result<(), String> {
        let from = now().saturating_sub(days as u64 * 86_400_000);
        self.keep(|e| days > 0 && e.time >= from)
    }

    /// Of what is in the history. `utc_offset`: the user's time zone, in minutes east of UTC.
    pub fn stats(&self, utc_offset: i32) -> Result<Stats, String> {
        Ok(stats(&self.read()?, now(), utc_offset))
    }
}

fn stats(all: &[Entry], now: u64, utc_offset: i32) -> Stats {
    let count = |e: &Entry| e.text.split_whitespace().count() as u64;
    let day = |t: u64| (t as i64 + utc_offset as i64 * 60_000).div_euclid(86_400_000);
    let timed = all.iter().filter(|e| e.ms > 0);
    let (words, ms) = timed.fold((0, 0), |(w, m), e| (w + count(e), m + e.ms));
    let days: std::collections::BTreeSet<i64> = all.iter().map(|e| day(e.time)).collect();
    let today = day(now);
    let mut d = if days.contains(&today) { today } else { today - 1 };
    let mut streak = 0;
    while days.contains(&d) {
        streak += 1;
        d -= 1;
    }
    Stats { words: all.iter().map(count).sum(), wpm: (words * 60_000).checked_div(ms).unwrap_or(0) as u32, streak }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keeps_finds_and_deletes() {
        let path = std::env::temp_dir().join(format!("saylet-history-{}/h.jsonl", std::process::id()));
        let h = History::new(&path);
        assert!(h.list("", 0, 10).unwrap().is_empty());
        let a = h.add("Hello \"there\"\nnew line", "en", "Notes", 1000).unwrap();
        let b = h.add("नमस्ते", "hi", "", 1000).unwrap();
        assert!(b.id > a.id);
        // a write cut off by a crash loses only itself
        OpenOptions::new().append(true).open(&path).unwrap().write_all(b"{\"id\":5,\"ti").unwrap();
        let h = History::new(&path);
        let c = h.add("third", "en", "Mail", 0).unwrap();
        let h = History::new(&path);
        assert_eq!(h.list("", 0, 10).unwrap(), [c.clone(), b.clone(), a.clone()]);
        assert_eq!(h.list("", 1, 1).unwrap(), [b.clone()]);
        assert_eq!(h.list("HELLO", 0, 10).unwrap(), [a.clone()]);
        assert_eq!(h.list("mail", 0, 10).unwrap(), [c.clone()]);
        #[cfg(unix)]
        assert_eq!(std::os::unix::fs::PermissionsExt::mode(&fs::metadata(&path).unwrap().permissions()) & 0o777, 0o600);
        h.delete(b.id).unwrap();
        h.prune(7).unwrap();
        assert_eq!(History::new(&path).list("", 0, 10).unwrap(), [c, a]);
        // an old entry goes, a new one stays
        fs::write(&path, "{\"id\":1,\"time\":1000,\"text\":\"old\",\"lang\":\"en\"}\n").unwrap();
        let h = History::new(&path);
        h.add("new", "en", "", 0).unwrap();
        h.prune(30).unwrap();
        assert_eq!(h.list("", 0, 10).unwrap().len(), 1);
        h.prune(0).unwrap();
        assert!(History::new(&path).list("", 0, 10).unwrap().is_empty());
        fs::remove_dir_all(path.parent().unwrap()).unwrap();
    }

    #[test]
    fn counts() {
        const DAY: u64 = 86_400_000;
        let e = |day: u64, ms| Entry { id: 1, time: day * DAY + DAY / 2, text: "one two three".into(), lang: "en".into(), app: "".into(), ms };
        let s = stats(&[e(5, 0), e(7, 2000), e(8, 1000), e(8, 0)], 9 * DAY + 5, 0);
        assert_eq!(s, Stats { words: 12, wpm: 120, streak: 2 });
        assert_eq!(stats(&[e(5, 0)], 9 * DAY, 0).streak, 0);
        assert_eq!(stats(&[], 0, 330), Stats { words: 0, wpm: 0, streak: 0 });
    }

    #[test]
    fn two_writers_lose_nothing() {
        let path = std::env::temp_dir().join(format!("saylet-history2-{}/h.jsonl", std::process::id()));
        std::thread::scope(|s| {
            for _ in 0..4 {
                s.spawn(|| (0..25).for_each(|i| {
                    let e = History::new(&path).add("x", "en", "", 0).unwrap();
                    if i % 5 == 0 { History::new(&path).delete(e.id).unwrap() }
                }));
            }
        });
        let l = History::new(&path).list("", 0, 1000).unwrap();
        assert_eq!(l.len(), 80);
        assert!(l.windows(2).all(|w| w[0].id > w[1].id));
        fs::remove_dir_all(path.parent().unwrap()).unwrap();
    }
}
