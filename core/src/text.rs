//! Cleanup of a transcript: filler words, spoken commands, the user's replacements.

/// The user's dictionary, one entry per line: `word or phrase` (recognize this) or `heard => written` (replace).
/// Blank lines and lines starting with `#` are ignored.
#[derive(Default, Debug, PartialEq)]
pub struct Dictionary {
    pub phrases: Vec<String>,
    pub replacements: Vec<(String, String)>,
}

impl Dictionary {
    pub fn parse(s: &str) -> Dictionary {
        let mut d = Dictionary::default();
        for line in s.lines().map(str::trim).filter(|l| !l.is_empty() && !l.starts_with('#')) {
            match line.split_once("=>") {
                Some((a, b)) if !a.trim().is_empty() => {
                    let b = b.trim();
                    d.replacements.push((a.trim().to_string(), b.replace("\\n", "\n")));
                }
                Some(_) => {}
                None => d.phrases.push(line.to_string()),
            }
        }
        // the longest match wins
        d.replacements.sort_by_key(|r| std::cmp::Reverse(r.0.chars().count()));
        d
    }

    /// Writes the user's words as the user does: "tinyasr" and "tiny ASR" become "TinyASR". Spaces only count as a
    /// difference in short words, which are easily made of others by chance.
    pub fn spell(&self, text: &str) -> String {
        let t: Vec<char> = text.chars().collect();
        let low = |c: char| c.to_lowercase().next().unwrap_or(c);
        let words: Vec<(Vec<char>, &str)> = self.phrases.iter().map(|p| {
            (p.chars().filter(|c| !c.is_whitespace()).map(low).collect::<Vec<_>>(), p.as_str())
        }).filter(|p| !p.0.is_empty()).collect();
        // where the match of `w` at `i` ends
        let hit = |i: usize, w: &[char], p: &str| {
            let loose = w.len() >= 6;
            let (mut i, mut spaces) = (i, 0);
            for (k, c) in w.iter().enumerate() {
                if k > 0 && t.get(i) == Some(&' ') {
                    spaces += 1;
                    i += 1;
                }
                if t.get(i).map(|x| low(*x)) != Some(*c) {
                    return None;
                }
                i += 1;
            }
            let exact = spaces == p.chars().filter(|c| c.is_whitespace()).count();
            ((loose || exact) && !t.get(i).is_some_and(|c| in_word(*c))).then_some(i)
        };
        let mut out = String::with_capacity(text.len());
        let mut i = 0;
        while i < t.len() {
            let start = in_word(t[i]) && (i == 0 || !in_word(t[i - 1]));
            let found = if start { words.iter().filter_map(|(w, p)| hit(i, w, p).map(|e| (e, *p))).max_by_key(|f| f.0) } else { None };
            match found {
                Some((end, p)) => {
                    // a word written small keeps the capital that begins a sentence
                    if t[i].is_uppercase() && !p.chars().any(char::is_uppercase) { out.push_str(&capitalize(p)) } else { out.push_str(p) }
                    i = end;
                }
                None => {
                    out.push(t[i]);
                    i += 1;
                }
            }
        }
        out
    }

    /// Makes the replacements where whole words match, in any case. What was put in isn't looked at again.
    pub fn replace(&self, text: &str) -> String {
        let t: Vec<char> = text.chars().collect();
        let from: Vec<(Vec<char>, &str)> = self.replacements.iter().map(|(a, b)| (a.chars().collect(), b.as_str())).collect();
        let same = |a: char, b: char| a == b || a.to_lowercase().eq(b.to_lowercase());
        let word = |c: Option<&char>| c.is_some_and(|c| in_word(*c));
        let hit = |i: usize, f: &[char]| {
            i + f.len() <= t.len()
                && t[i..i + f.len()].iter().zip(f).all(|(a, b)| same(*a, *b))
                && !(word(f.first()) && i > 0 && word(t.get(i - 1)))
                && !(word(f.last()) && word(t.get(i + f.len())))
        };
        let mut out = String::with_capacity(text.len());
        let mut i = 0;
        while i < t.len() {
            if let Some((f, to)) = from.iter().find(|(f, _)| hit(i, f)) {
                out.push_str(to);
                i += f.len();
            } else {
                out.push(t[i]);
                i += 1;
            }
        }
        out
    }
}

/// Letters, digits, and the marks of Indian scripts (vowel signs, virama), which Rust doesn't all count as letters.
fn in_word(c: char) -> bool {
    c.is_alphanumeric() || (matches!(c, '\u{900}'..='\u{DFF}') && !matches!(c, '।' | '॥'))
}

const FILLERS: &[&str] = &["um", "umm", "uh", "uhh", "uhm", "erm", "hmm", "mhm"];

fn bare(w: &str) -> String {
    w.trim_matches(|c: char| !c.is_alphanumeric()).to_lowercase()
}

fn ends_sentence(w: &str) -> bool {
    w.trim_end_matches(['"', '\'', ')', '”', '’']).ends_with(['.', '?', '!', '…'])
}

fn capitalize(w: &str) -> String {
    let mut out = String::with_capacity(w.len());
    let mut done = false;
    for c in w.chars() {
        if !done && c.is_alphabetic() {
            out.extend(c.to_uppercase());
            done = true;
        } else {
            out.push(c);
        }
    }
    out
}

/// Removes English filler words. A filler's sentence-ending mark moves to the word before it, and a word that
/// becomes the first of its sentence gets the capital the filler had.
fn remove_fillers(line: &str) -> String {
    let mut out: Vec<String> = Vec::new();
    let mut cap = false;
    for w in line.split(' ').filter(|w| !w.is_empty()) {
        if FILLERS.contains(&bare(w).as_str()) {
            let starts = out.last().is_none_or(|p| ends_sentence(p));
            if starts {
                cap |= w.chars().find(|c| c.is_alphabetic()).is_some_and(char::is_uppercase);
            } else if ends_sentence(w) {
                if let Some(p) = out.last_mut() {
                    let mark = w.chars().rev().find(|c| ".?!…".contains(*c)).unwrap_or('.');
                    while p.ends_with([',', ';', ':']) {
                        p.pop();
                    }
                    p.push(mark);
                }
            }
            continue;
        }
        out.push(if std::mem::take(&mut cap) { capitalize(w) } else { w.to_string() });
    }
    out.join(" ")
}

/// "new line" / "new paragraph" become breaks, but only where they were said as a command: standing alone between
/// punctuation or at the end, so "a new line of products" stays.
fn spoken_breaks(text: &str) -> String {
    let words: Vec<&str> = text.split(' ').filter(|w| !w.is_empty()).collect();
    let mut out = String::new();
    let mut i = 0;
    let mut cap = false;
    let marked = |w: &str| w.ends_with([',', '.', '?', '!', ';', ':']);
    while i < words.len() {
        let (first, second) = (bare(words[i]), words.get(i + 1).map(|w| bare(w)).unwrap_or_default());
        let (brk, used, last) = match (first.as_str(), second.as_str()) {
            ("newline", _) => ("\n", 1, words[i]),
            ("new", "line") => ("\n", 2, words[i + 1]),
            ("new", "paragraph") => ("\n\n", 2, words[i + 1]),
            _ => ("", 0, ""),
        };
        let before = i == 0 || marked(words[i - 1]);
        let after = i + used >= words.len() || marked(last);
        let inner = used < 2 || !marked(words[i]);
        if used > 0 && inner && (before && after) {
            let keep = out.trim_end_matches([' ', ',']).len();
            out.truncate(keep);
            out.push_str(brk);
            cap = true;
            i += used;
            continue;
        }
        if !out.is_empty() && !out.ends_with('\n') {
            out.push(' ');
        }
        out.push_str(&if std::mem::take(&mut cap) { capitalize(words[i]) } else { words[i].to_string() });
        i += 1;
    }
    out
}

/// "Scratch that" takes back the sentence before it (or what was said so far of its own). Returns whether it was all
/// that was said, or took back everything and more was meant: then the last dictation is to go.
fn scratch(text: &str) -> (String, bool) {
    let mut out: Vec<&str> = Vec::new();
    let mut undo = false;
    let words: Vec<&str> = text.split(' ').filter(|w| !w.is_empty()).collect();
    let mut i = 0;
    while i < words.len() {
        let said = bare(words[i]) == "scratch" && words.get(i + 1).is_some_and(|w| bare(w) == "that");
        // a command stands at an end: "scratch that surface" isn't one
        let after = i + 2 >= words.len() || words[i + 1].ends_with([',', '.', '!', '?', ';', '…']);
        if said && after && !words[i].ends_with([',', '.']) {
            if out.is_empty() {
                undo = true;
            }
            out.pop(); // its own mark isn't the end of the sentence before
            while out.last().is_some_and(|w| !ends_sentence(w) && !w.contains('\n')) {
                out.pop();
            }
            i += 2;
            continue;
        }
        out.push(words[i]);
        i += 1;
    }
    (out.join(" "), undo && out.is_empty())
}

/// The model ends with "..." what sounds unfinished. The user let the key go, so it is finished.
fn end(text: &str) -> String {
    let t = text.trim_end_matches(' ');
    match t.strip_suffix("...").or(t.strip_suffix('…')) {
        Some(s) if !s.is_empty() => format!("{}.", s.trim_end_matches(['.', ',', ' '])),
        _ => t.to_string(),
    }
}

/// The cleaned text, and whether the dictation before this one is to be taken back.
pub fn clean(text: &str, lang: &str, fillers: bool, commands: bool) -> (String, bool) {
    let mut s = text.trim().to_string();
    let mut undo = false;
    if lang == "en" {
        if commands {
            (s, undo) = scratch(&s);
        }
        if fillers {
            s = s.split('\n').map(remove_fillers).collect::<Vec<_>>().join("\n");
        }
        if commands {
            s = s.split('\n').map(spoken_breaks).collect::<Vec<_>>().join("\n");
        }
    }
    (end(&s), undo)
}

#[cfg(test)]
mod tests {
    #[test]
    fn spells_the_users_words() {
        let d = super::Dictionary::parse("TinyASR\nlanding page\nAna\ntooltip");
        assert_eq!(d.spell("tinyasr and Tiny ASR."), "TinyASR and TinyASR.");
        assert_eq!(d.spell("Landing Page, a tool tip"), "Landing page, a tooltip");
        assert_eq!(d.spell("an a, ana, banana, tinyasrs"), "an a, Ana, banana, tinyasrs");
    }

    use super::*;

    fn c(s: &str) -> String {
        clean(s, "en", true, true).0
    }

    #[test]
    fn fillers() {
        assert_eq!(c("Um, so I think, uh, we should go."), "So I think, we should go.");
        assert_eq!(c("Let's go, um."), "Let's go.");
        assert_eq!(c("Uh."), "");
        assert_eq!(c("The umbrella is here."), "The umbrella is here.");
        assert_eq!(c("Fine. Um, okay."), "Fine. Okay.");
        // "um" is a word in other languages (Portuguese, German)
        assert_eq!(clean("Um dia", "pt", true, true).0, "Um dia");
    }

    #[test]
    fn breaks() {
        assert_eq!(c("Hello there. New line. how are you?"), "Hello there.\nHow are you?");
        assert_eq!(c("First point, new paragraph, second point"), "First point\n\nSecond point");
        assert_eq!(c("We launched a new line of products."), "We launched a new line of products.");
        assert_eq!(c("Done. New line."), "Done.\n");
        assert_eq!(c("Start a new line."), "Start a new line.");
    }

    #[test]
    fn dictionary() {
        let d = Dictionary::parse("# names\nSaylet\n\nsay let => Saylet\nmy email => me@example.com\n => x\nsig => Bye,\\nA");
        assert_eq!(d.phrases, ["Saylet"]);
        assert_eq!(d.replacements.len(), 3);
        let r = |s: &str| d.replace(s);
        assert_eq!(r("I use Say let. Write to my email, please"), "I use Saylet. Write to me@example.com, please");
        assert_eq!(r("signal sig"), "signal Bye,\nA");
        // other scripts
        let h = Dictionary::parse("नमस्ते => Namaste");
        assert_eq!(h.replace("नमस्ते दोस्त"), "Namaste दोस्त");
    }

    #[test]
    fn replaces_once_and_longest_first() {
        let d = Dictionary::parse("email => mail\nmy email => me@email.com\nका => ka");
        assert_eq!(d.replace("My email or email."), "me@email.com or mail.");
        assert_eq!(d.replace("काम का"), "काम ka"); // not inside a word
        assert_eq!(d.replace("कार"), "कार");
    }

    #[test]
    fn scratches() {
        assert_eq!(c("Meet at five. No, at six. Scratch that."), "Meet at five.");
        assert_eq!(c("Meet at five, scratch that, meet at six."), "meet at six.");
        assert_eq!(c("One. Two. Scratch that. Three."), "One. Three.");
        assert_eq!(c("Don't scratch that surface."), "Don't scratch that surface.");
        assert_eq!(clean("Scratch that.", "en", true, true), (String::new(), true));
        assert_eq!(clean("Hello. Scratch that.", "en", true, true), (String::new(), false));
        assert_eq!(clean("Scratch that. Hello.", "en", true, true), ("Hello.".into(), false));
    }

    #[test]
    fn ends() {
        assert_eq!(c("The small dog..."), "The small dog.");
        assert_eq!(c("..."), "...");
    }
}
