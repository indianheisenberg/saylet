//! Cleanup of a transcript: filler words, spoken line breaks, the user's replacements.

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
        d
    }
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

/// Replaces whole-word, case-insensitive occurrences of `from`.
fn replace_words(text: &str, from: &str, to: &str) -> String {
    let t: Vec<char> = text.chars().collect();
    let f: Vec<char> = from.chars().collect();
    let same = |a: char, b: char| a == b || a.to_lowercase().eq(b.to_lowercase());
    let word = |c: Option<&char>| c.is_some_and(|c| c.is_alphanumeric());
    let mut out = String::with_capacity(text.len());
    let mut i = 0;
    while i < t.len() {
        let hit = i + f.len() <= t.len()
            && t[i..i + f.len()].iter().zip(&f).all(|(a, b)| same(*a, *b))
            && !(word(f.first()) && i > 0 && word(t.get(i - 1)))
            && !(word(f.last()) && word(t.get(i + f.len())));
        if hit {
            out.push_str(to);
            i += f.len();
        } else {
            out.push(t[i]);
            i += 1;
        }
    }
    out
}

pub fn clean(text: &str, lang: &str, dict: &Dictionary, fillers: bool, breaks: bool) -> String {
    let mut s = text.trim().to_string();
    if lang == "en" {
        if fillers {
            s = s.split('\n').map(remove_fillers).collect::<Vec<_>>().join("\n");
        }
        if breaks {
            s = s.split('\n').map(spoken_breaks).collect::<Vec<_>>().join("\n");
        }
    }
    for (a, b) in &dict.replacements {
        s = replace_words(&s, a, b);
    }
    s.trim_matches(' ').to_string()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn c(s: &str) -> String {
        clean(s, "en", &Dictionary::default(), true, true)
    }

    #[test]
    fn fillers() {
        assert_eq!(c("Um, so I think, uh, we should go."), "So I think, we should go.");
        assert_eq!(c("Let's go, um."), "Let's go.");
        assert_eq!(c("Uh."), "");
        assert_eq!(c("The umbrella is here."), "The umbrella is here.");
        assert_eq!(c("Fine. Um, okay."), "Fine. Okay.");
        // "um" is a word in other languages (Portuguese, German)
        assert_eq!(clean("Um dia", "pt", &Dictionary::default(), true, true), "Um dia");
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
        let r = |s: &str| clean(s, "en", &d, true, true);
        assert_eq!(r("I use Say let. Write to my email, please"), "I use Saylet. Write to me@example.com, please");
        assert_eq!(r("signal sig"), "signal Bye,\nA");
        // other scripts
        let h = Dictionary::parse("नमस्ते => Namaste");
        assert_eq!(clean("नमस्ते दोस्त", "hi", &h, true, true), "Namaste दोस्त");
    }
}
