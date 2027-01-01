//! QUIC uses TLS 1.3 with rustls' standard WebPKI certificate/signature
//! verification. A one-use claim additionally pins the manager's exact leaf.
//! Presence always requires both leaf pins, including on resumed connections.
use onagents_cluster::{fingerprint, Binding, Book, Registration, INVALID, MAX_CERT};
use quinn::{
    crypto::rustls::{QuicClientConfig, QuicServerConfig},
    Connection, TransportConfig,
};
use rustls::{
    pki_types::{CertificateDer, PrivateKeyDer, PrivatePkcs8KeyDer},
    server::WebPkiClientVerifier,
    RootCertStore,
};
use std::{sync::Arc, time::Duration};

pub const NAME: &str = "host.onagents.invalid";
const ALPN: &[u8] = b"onagents/hosts/1";
pub const TLS: &str = "无法验证 Host 身份或建立加密连接。";
fn fail(_: impl std::fmt::Display) -> String {
    TLS.into()
}

pub fn generate() -> Result<Registration, String> {
    let pair = rcgen::generate_simple_self_signed(vec![NAME.to_owned()]).map_err(fail)?;
    let certificate = pair.cert.der().to_vec();
    let key = pair.signing_key.serialize_der();
    let book = Book::standalone(fingerprint(&certificate));
    Ok(Registration {
        certificate,
        key,
        book,
    })
}

fn transport() -> Arc<TransportConfig> {
    let mut config = TransportConfig::default();
    config
        .max_concurrent_bidi_streams(1u32.into())
        .max_concurrent_uni_streams(0u32.into())
        .stream_receive_window(16384u32.into())
        .receive_window(32768u32.into())
        .send_window(32768)
        .datagram_receive_buffer_size(None)
        .max_idle_timeout(Some(Duration::from_secs(12).try_into().unwrap()));
    Arc::new(config)
}

fn add(roots: &mut RootCertStore, bytes: &[u8]) -> Result<(), String> {
    if !(1..=MAX_CERT).contains(&bytes.len()) {
        return Err(INVALID.into());
    }
    roots.add(CertificateDer::from(bytes)).map_err(fail)
}

pub fn valid_cert(bytes: &[u8]) -> bool {
    add(&mut RootCertStore::empty(), bytes).is_ok()
}

pub fn identity(conn: &Connection) -> Result<Option<Vec<u8>>, String> {
    let Some(data) = conn.peer_identity() else {
        return Ok(None);
    };
    let chain = data
        .downcast::<Vec<CertificateDer<'static>>>()
        .map_err(|_| TLS)?;
    match chain.as_slice() {
        [] => Ok(None),
        [cert] if cert.len() <= MAX_CERT => Ok(Some(cert.to_vec())),
        _ => Err(TLS.into()),
    }
}

pub struct Key {
    pub cert: Vec<u8>,
    private: PrivateKeyDer<'static>,
}

impl Key {
    pub fn from_registration(reg: Registration) -> Result<(Self, Book), String> {
        let key = Self {
            cert: reg.certificate,
            private: PrivatePkcs8KeyDer::from(reg.key).into(),
        };
        reg.book.validate(&fingerprint(&key.cert))?;
        // Validate the persisted key pair even if there is no active listener.
        key.client(&key.cert, true)?;
        Ok((key, reg.book))
    }

    pub(super) fn sign_account_mail(&self, body: &[u8]) -> Result<Vec<u8>, String> {
        let key = rustls::crypto::aws_lc_rs::sign::any_ecdsa_type(&self.private).map_err(fail)?;
        key.choose_scheme(&[rustls::SignatureScheme::ECDSA_NISTP256_SHA256])
            .ok_or(TLS)?
            .sign(body)
            .map_err(fail)
    }

    fn chain(&self) -> Vec<CertificateDer<'static>> {
        vec![CertificateDer::from(self.cert.clone())]
    }

    pub fn client(
        &self,
        manager: &[u8],
        authenticated: bool,
    ) -> Result<quinn::ClientConfig, String> {
        let mut roots = RootCertStore::empty();
        add(&mut roots, manager)?;
        let builder = rustls::ClientConfig::builder_with_provider(Arc::new(
            rustls::crypto::aws_lc_rs::default_provider(),
        ))
        .with_protocol_versions(&[&rustls::version::TLS13])
        .map_err(fail)?
        .with_root_certificates(roots);
        let mut config = if authenticated {
            builder
                .with_client_auth_cert(self.chain(), self.private.clone_key())
                .map_err(fail)?
        } else {
            builder.with_no_client_auth()
        };
        config.alpn_protocols = vec![ALPN.to_vec()];
        config.enable_early_data = false;
        config.resumption = rustls::client::Resumption::disabled();
        let mut client =
            quinn::ClientConfig::new(Arc::new(QuicClientConfig::try_from(config).map_err(fail)?));
        client.transport_config(transport());
        Ok(client)
    }

    pub fn server(
        &self,
        book: &Book,
        claiming: bool,
        candidate: Option<&Binding>,
    ) -> Result<quinn::ServerConfig, String> {
        self.listener(
            book.bindings()
                .chain(candidate)
                .map(|b| b.certificate.as_slice()),
            claiming,
        )
    }

    pub fn listener<'a>(
        &self,
        certificates: impl Iterator<Item = &'a [u8]>,
        claiming: bool,
    ) -> Result<quinn::ServerConfig, String> {
        let mut roots = RootCertStore::empty();
        for cert in certificates {
            add(&mut roots, cert)?;
        }
        let builder = rustls::ServerConfig::builder_with_provider(Arc::new(
            rustls::crypto::aws_lc_rs::default_provider(),
        ))
        .with_protocol_versions(&[&rustls::version::TLS13])
        .map_err(fail)?;
        let builder = if roots.is_empty() {
            if !claiming {
                return Err(TLS.into());
            }
            builder.with_no_client_auth()
        } else {
            let verifier = WebPkiClientVerifier::builder_with_provider(
                Arc::new(roots),
                Arc::new(rustls::crypto::aws_lc_rs::default_provider()),
            );
            let verifier = if claiming {
                verifier.allow_unauthenticated()
            } else {
                verifier
            };
            builder.with_client_cert_verifier(verifier.build().map_err(fail)?)
        };
        let mut config = builder
            .with_single_cert(self.chain(), self.private.clone_key())
            .map_err(fail)?;
        config.alpn_protocols = vec![ALPN.to_vec()];
        config.max_early_data_size = 0;
        config.send_tls13_tickets = 0;
        let crypto = QuicServerConfig::try_from(config).map_err(fail)?;
        let mut server = quinn::ServerConfig::with_crypto(Arc::new(crypto));
        server
            .transport_config(transport())
            .migration(false)
            .max_incoming(32);
        Ok(server)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn v1_peer_keeps_the_pinned_membership_connection_without_a_mail_stream() {
        let (owner, _) = Key::from_registration(generate().unwrap()).unwrap();
        let (peer, _) = Key::from_registration(generate().unwrap()).unwrap();
        let bind = "127.0.0.1:0".parse().unwrap();
        let listener = quinn::Endpoint::server(
            owner
                .listener(std::iter::once(peer.cert.as_slice()), false)
                .unwrap(),
            bind,
        )
        .unwrap();

        // A pre-v2 peer offers only the original hosts/1 protocol.
        let mut roots = RootCertStore::empty();
        add(&mut roots, &owner.cert).unwrap();
        let mut legacy = rustls::ClientConfig::builder_with_provider(Arc::new(
            rustls::crypto::aws_lc_rs::default_provider(),
        ))
        .with_protocol_versions(&[&rustls::version::TLS13])
        .unwrap()
        .with_root_certificates(roots)
        .with_client_auth_cert(peer.chain(), peer.private.clone_key())
        .unwrap();
        legacy.alpn_protocols = vec![ALPN.to_vec()];
        let dialer = quinn::Endpoint::client(bind).unwrap();
        let dial = dialer
            .connect_with(
                quinn::ClientConfig::new(Arc::new(QuicClientConfig::try_from(legacy).unwrap())),
                listener.local_addr().unwrap(),
                NAME,
            )
            .unwrap();
        let (client, server) = tokio::join!(dial, async { listener.accept().await.unwrap().await });
        let (client, server) = (client.unwrap(), server.unwrap());
        assert_eq!(identity(&client).unwrap().unwrap(), owner.cert);
        assert_eq!(identity(&server).unwrap().unwrap(), peer.cert);
    }
}
