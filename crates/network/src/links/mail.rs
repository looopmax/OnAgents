//! The desktop account identity is the pre-existing QUIC certificate.
use super::Links;
pub use onagents_mail::Route;

impl Links {
    pub fn sign_account_mail(
        &self,
        route: Route<'_>,
        payload: &[u8],
        expires: u64,
    ) -> Result<Vec<u8>, String> {
        route.sign_with(&self.key.cert, payload, expires, |body| {
            self.key.sign_account_mail(body)
        })
    }

    pub(crate) fn allows_account_mail(&self, pin: &str) -> bool {
        !self.book.paused && self.retirement.is_none() && !self.book.retired(pin)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::links::tls;
    #[test]
    fn portable_verification_accepts_the_existing_desktop_identity() {
        let (key, book) = tls::Key::from_registration(tls::generate().unwrap()).unwrap();
        let route = Route {
            owner: "owner",
            from: "linux",
            to: "phone",
            kind: "agent-chat-v1",
            envelope: "id",
        };
        let signed = route
            .sign_with(&key.cert, b"hello", 1234, |body| {
                key.sign_account_mail(body)
            })
            .unwrap();
        assert_eq!(
            route.verify(&book.local_id, &signed, 1000),
            Some(b"hello".to_vec())
        );
    }
}
