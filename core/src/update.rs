//! New versions: what GitHub's "latest release" answer means for this app, and whether a download is genuine.
//! Every app fetches https://api.github.com/repos/indianheisenberg/saylet/releases/latest itself.

use base64::Engine as _;
use ed25519_dalek::{Signature, VerifyingKey};
use serde_json::Value;

/// The public half of the project's update key (base64). Empty until the key exists: then every update is refused.
pub const PUBLIC_KEY: &str = "";

#[derive(Debug, PartialEq)]
pub struct Update {
    pub version: String,
    pub notes: String,
    pub url: String,
    pub signature_url: String,
    pub bytes: u64,
}

fn parts(v: &str) -> Option<[u32; 3]> {
    let mut it = v.trim().trim_start_matches('v').split('.').map(|p| p.parse().ok());
    let r = [it.next()??, it.next()??, it.next()??];
    it.next().is_none().then_some(r)
}

/// The newer version in `release` (GitHub's JSON) that carries the file `asset` and its `.sig`; None: up to date.
pub fn find(release: &str, asset: &str, current: &str) -> Result<Option<Update>, String> {
    let v: Value = serde_json::from_str(release).map_err(|_| "GitHub's answer wasn't understood")?;
    let tag = v["tag_name"].as_str().ok_or("GitHub's answer names no version")?;
    let (Some(new), Some(now)) = (parts(tag), parts(current)) else { return Ok(None) };
    if new <= now {
        return Ok(None);
    }
    let assets = v["assets"].as_array().map(Vec::as_slice).unwrap_or_default();
    let get = |name: &str| assets.iter().find(|a| a["name"] == name);
    let url = |a: &Value| a["browser_download_url"].as_str().filter(|u| u.starts_with("https://")).map(str::to_string);
    let (Some(file), Some(sig)) = (get(asset), get(&format!("{asset}.sig"))) else { return Ok(None) };
    let (Some(url), Some(signature_url)) = (url(file), url(sig)) else { return Ok(None) };
    Ok(Some(Update {
        version: tag.trim_start_matches('v').into(),
        notes: v["body"].as_str().unwrap_or("").into(),
        url,
        signature_url,
        bytes: file["size"].as_u64().unwrap_or(0),
    }))
}

/// Whether `data` was signed (`signature`: base64 Ed25519, the content of the `.sig` file) with the key.
pub fn verify(data: &[u8], signature: &str, key: &str) -> bool {
    let b64 = |s: &str| base64::engine::general_purpose::STANDARD.decode(s.trim()).ok();
    let key = b64(key).and_then(|k| VerifyingKey::from_bytes(&k.try_into().ok()?).ok());
    let sig = b64(signature).and_then(|s| Signature::from_slice(&s).ok());
    matches!((key, sig), (Some(k), Some(s)) if k.verify_strict(data, &s).is_ok())
}

#[cfg(test)]
mod tests {
    use super::*;
    use ed25519_dalek::{Signer, SigningKey};

    #[test]
    fn finds_only_newer_and_signed() {
        let r = |tag: &str, sig: bool| {
            let s = if sig { r#",{"name":"a.zip.sig","browser_download_url":"https://x/a.zip.sig"}"# } else { "" };
            format!(r#"{{"tag_name":"{tag}","body":"New","assets":[{{"name":"a.zip","size":5,"browser_download_url":"https://x/a.zip"}}{s}]}}"#)
        };
        assert_eq!(find(&r("v0.10.0", true), "a.zip", "0.9.1").unwrap().unwrap().version, "0.10.0");
        assert_eq!(find(&r("v0.9.1", true), "a.zip", "0.9.1"), Ok(None));
        assert_eq!(find(&r("v0.9.0", true), "a.zip", "0.9.1"), Ok(None));
        assert_eq!(find(&r("v1.0.0", false), "a.zip", "0.9.1"), Ok(None));
        assert_eq!(find(&r("v1.0.0", true), "b.zip", "0.9.1"), Ok(None));
        assert!(find("oops", "a.zip", "0.9.1").is_err());
    }

    #[test]
    fn accepts_only_the_key() {
        let b64 = |b: &[u8]| base64::engine::general_purpose::STANDARD.encode(b);
        let k = SigningKey::from_bytes(&[7; 32]);
        let (public, sig) = (b64(k.verifying_key().as_bytes()), b64(&k.sign(b"app").to_bytes()));
        assert!(verify(b"app", &format!("{sig}\n"), &public));
        assert!(!verify(b"apq", &sig, &public));
        assert!(!verify(b"app", &sig, &b64(SigningKey::from_bytes(&[8; 32]).verifying_key().as_bytes())));
        assert!(!verify(b"app", &sig, ""));
    }
}
