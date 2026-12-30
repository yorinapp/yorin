//! HMAC-SHA256 signatures: proxy links (a key per run) and session cookies (a key kept in the data folder).

use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine as _};
use hmac::{Hmac, Mac};
use sha2::Sha256;

#[derive(Clone)]
pub struct Signer([u8; 32]);

impl Signer {
    pub fn new(key: [u8; 32]) -> Self {
        Self(key)
    }

    pub fn random() -> Self {
        Self(random_key())
    }

    fn mac(&self, data: &str) -> Hmac<Sha256> {
        // HMAC takes a key of any length, so this can't fail.
        let mut mac = <Hmac<Sha256> as Mac>::new_from_slice(&self.0).expect("hmac key");
        mac.update(data.as_bytes());
        mac
    }

    pub fn sign(&self, data: &str) -> String {
        URL_SAFE_NO_PAD.encode(self.mac(data).finalize().into_bytes())
    }

    /// Constant-time check.
    pub fn verify(&self, data: &str, signature: &str) -> bool {
        URL_SAFE_NO_PAD
            .decode(signature)
            .is_ok_and(|s| self.mac(data).verify_slice(&s).is_ok())
    }
}

pub fn random_key() -> [u8; 32] {
    let mut key = [0u8; 32];
    // No randomness means no safe links or sessions.
    getrandom::fill(&mut key).expect("system random generator");
    key
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn signatures_hold_for_the_same_data_and_key_only() {
        let signer = Signer::random();
        let sig = signer.sign("token/abc");
        assert!(signer.verify("token/abc", &sig));
        assert!(!signer.verify("token/abd", &sig));
        assert!(!signer.verify("token/abc", ""));
        assert!(!Signer::random().verify("token/abc", &sig));
    }
}
