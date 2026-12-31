//! Hindi and Marathi (Devanagari) in the Latin letters people type: "main theek hoon".

pub fn applies(lang: &str) -> bool {
    matches!(lang, "hi" | "mr")
}

pub fn write(text: &str) -> String {
    text.to_string()
}
