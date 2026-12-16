//! Pairing another device: the address and token as a `yorin://server?url=…&token=…` link, drawn as a QR code, and
//! the "access key" shown beside it (a short fingerprint of the token, so a key can be told apart without showing it).

use sha2::{Digest, Sha256};

/// The link a phone's camera or Yorin's scanner reads (the same the server prints at start-up):
/// `yorin://server?url=<address>&token=<token>&id=<server id>`.
pub fn link(address: &str, token: &str, server_id: &str) -> String {
    let enc = |s: &str| url::form_urlencoded::byte_serialize(s.as_bytes()).collect::<String>();
    format!(
        "yorin://server?url={}&token={}&id={}",
        enc(address),
        enc(token),
        enc(server_id)
    )
}

/// `XXXX-XXXX` from the token's SHA-256, in an alphabet without look-alike characters.
pub fn fingerprint(token: &str) -> String {
    const ALPHABET: &[u8] = b"23456789ABCDEFGHJKMNPQRSTUVWXYZ";
    let digest = Sha256::digest(token.as_bytes());
    let mut out = String::new();
    for (i, b) in digest.iter().take(8).enumerate() {
        if i == 4 {
            out.push('-');
        }
        out.push(ALPHABET[*b as usize % ALPHABET.len()] as char);
    }
    out
}

/// The QR code of `text` as SVG: dark modules on a white square with a quiet zone, so it scans in either theme.
pub fn qr_svg(text: &str) -> Option<String> {
    let code = qrcode::QrCode::with_error_correction_level(text.as_bytes(), qrcode::EcLevel::M).ok()?;
    let width = code.width();
    let quiet = 2;
    let size = width + quiet * 2;
    let mut path = String::new();
    for (i, color) in code.to_colors().iter().enumerate() {
        if *color == qrcode::Color::Dark {
            path.push_str(&format!("M{} {}h1v1h-1z", i % width + quiet, i / width + quiet));
        }
    }
    Some(format!(
        "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 {size} {size}\" shape-rendering=\"crispEdges\">\
         <rect width=\"{size}\" height=\"{size}\" fill=\"#fff\"/><path d=\"{path}\" fill=\"#000\"/></svg>"
    ))
}

/// This computer's address on the local network, without sending anything (a UDP socket "connected" to a public
/// address only picks the interface). `None` offline.
pub fn lan_address() -> Option<std::net::IpAddr> {
    let socket = std::net::UdpSocket::bind("0.0.0.0:0").ok()?;
    socket.connect("192.0.2.1:9").ok()?;
    let ip = socket.local_addr().ok()?.ip();
    (!ip.is_loopback() && !ip.is_unspecified()).then_some(ip)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_link_carries_the_address_and_the_token() {
        let l = link("http://192.168.1.20:4610", "tok-en_1", "af16-1");
        assert_eq!(
            l,
            "yorin://server?url=http%3A%2F%2F192.168.1.20%3A4610&token=tok-en_1&id=af16-1"
        );
    }

    #[test]
    fn the_fingerprint_is_stable_short_and_not_the_token() {
        let f = fingerprint("tok-en_1");
        assert_eq!(f, fingerprint("tok-en_1"));
        assert_ne!(f, fingerprint("tok-en_2"));
        assert_eq!(f.len(), 9);
        assert_eq!(f.as_bytes()[4], b'-');
    }

    #[test]
    fn the_qr_is_an_svg() {
        let svg = qr_svg(&link(
            "http://192.168.1.20:4610",
            "abcdefghijklmnopqrstuvwxyz0123456789_-ABCDE",
            "s-1",
        ))
        .unwrap();
        assert!(svg.starts_with("<svg") && svg.contains("<path"));
    }
}
