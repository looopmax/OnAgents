//! Signed binding of a Supabase device to an iroh EndpointId.
//! Only public material leaves the device. The TLS/account key signs the
//! binding, so replacing an endpoint in the directory cannot redirect a pin.
use super::{DeviceRow, SessionFile, SupabaseClient};
use base64::{engine::general_purpose::STANDARD, Engine};
use onagents_mail::Route;
use std::path::Path;

const INVALID: &str = "设备的 iroh 公钥绑定无效。";
const MAX_PROOF: usize = 8192;

fn binding(row: &DeviceRow) -> Route<'_> {
    Route {
        owner: &row.user_id,
        from: &row.id,
        to: &row.cert_sha256,
        kind: "onagents-iroh-binding-v1",
        envelope: "device-directory",
    }
}

fn statement(endpoint: &str, version: i64) -> Option<[u8; 40]> {
    if version < 1 || endpoint.len() != 64 {
        return None;
    }
    let id: iroh::EndpointId = endpoint.parse().ok()?;
    if id.to_string() != endpoint {
        return None;
    }
    let mut statement = [0; 40];
    statement[..32].copy_from_slice(id.as_bytes());
    statement[32..].copy_from_slice(&version.to_be_bytes());
    Some(statement)
}

/// The registration is valid until revoked or superseded, not a short-lived
/// message. Both sides use epoch zero for the directory-only proof domain.
pub fn bind(
    row: &mut DeviceRow,
    endpoint: &str,
    version: i64,
    sign: impl FnOnce(Route<'_>, &[u8], u64) -> Result<Vec<u8>, String>,
) -> Result<(), String> {
    if row.user_id.is_empty() || row.id.is_empty() || row.revoked_at.is_some() {
        return Err(INVALID.into());
    }
    let payload = statement(endpoint, version).ok_or(INVALID)?;
    let route = binding(row);
    let proof = sign(route, &payload, 0)?;
    if route.verify(&row.cert_sha256, &proof, 0).as_deref() != Some(&payload[..]) {
        return Err(INVALID.into());
    }
    let signature = STANDARD.encode(proof);
    if signature.len() > MAX_PROOF {
        return Err(INVALID.into());
    }
    row.iroh_endpoint_id = Some(endpoint.to_owned());
    row.iroh_key_version = Some(version);
    row.iroh_binding_sig = Some(signature);
    Ok(())
}

/// Publish once per key. Do not let unsigned directory data choose the
/// version of a replacement key or induce a write on every heartbeat.
pub fn ensure_binding(
    row: &mut DeviceRow,
    endpoint: &str,
    sign: impl FnOnce(Route<'_>, &[u8], u64) -> Result<Vec<u8>, String>,
) -> Result<bool, String> {
    let version = match row.iroh_key_version {
        None if row.iroh_endpoint_id.is_none() && row.iroh_binding_sig.is_none() => 1,
        Some(previous) => {
            if verified(row, &row.user_id, 1).ok_or(INVALID)? == endpoint {
                return Ok(false);
            }
            previous.checked_add(1).ok_or(INVALID)?
        }
        _ => return Err(INVALID.into()),
    };
    bind(row, endpoint, version, sign)?;
    Ok(true)
}

/// Only call for an authorized certificate. The caller supplies the highest
/// previously verified version of this device, never an unsigned version hint.
pub fn verified<'a>(row: &'a DeviceRow, owner: &str, min_version: i64) -> Option<&'a str> {
    if owner.is_empty() || row.user_id != owner || row.id.is_empty() || row.revoked_at.is_some() {
        return None;
    }
    let version = row.iroh_key_version?;
    let signature = row.iroh_binding_sig.as_deref()?;
    if version < min_version || signature.len() > MAX_PROOF {
        return None;
    }
    let endpoint = row.iroh_endpoint_id.as_deref()?;
    let payload = statement(endpoint, version)?;
    let proof = STANDARD.decode(signature).ok()?;
    let actual = binding(row).verify(&row.cert_sha256, &proof, 0)?;
    (actual == payload).then_some(endpoint)
}

impl SupabaseClient {
    /// Patch an existing active row without writing heartbeat, profile or
    /// revocation state. An empty update (e.g. concurrent removal) must fail.
    pub async fn publish_iroh(
        &self,
        session: &mut SessionFile,
        path: &Path,
        row: &DeviceRow,
    ) -> Result<(), String> {
        verified(row, &session.user_id, 1).ok_or(INVALID)?;
        let mut url = reqwest::Url::parse(&format!("{}/rest/v1/devices", self.base_url))
            .map_err(|_| INVALID)?;
        url.query_pairs_mut()
            .append_pair("id", &format!("eq.{}", row.id))
            .append_pair("cert_sha256", &format!("eq.{}", row.cert_sha256))
            .append_pair("revoked_at", "is.null")
            .append_pair("select", "id");
        let body = serde_json::json!({
            "iroh_endpoint_id": row.iroh_endpoint_id,
            "iroh_key_version": row.iroh_key_version,
            "iroh_binding_sig": row.iroh_binding_sig,
        });
        let response = self
            .rest(
                reqwest::Method::PATCH,
                url.as_str(),
                Some("return=representation"),
                Some(&body),
                session,
                path,
            )
            .await?;
        let rows: serde_json::Value = response.json().await.map_err(|_| INVALID)?;
        if rows != serde_json::json!([{"id": row.id}]) {
            return Err(INVALID.into());
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use onagents_mail::Identity;

    fn device() -> (Identity, DeviceRow, String) {
        let dir = tempfile::tempdir().unwrap();
        let key = Identity::load_or_create(&dir.path().join("key")).unwrap();
        let row = DeviceRow {
            id: "device-A".into(),
            user_id: "user-1".into(),
            cert_sha256: key.fingerprint(),
            ..Default::default()
        };
        (
            key,
            row,
            iroh::SecretKey::from_bytes(&[1; 32]).public().to_string(),
        )
    }

    #[test]
    fn registration_is_idempotent_and_rotates_only_verified_bindings() {
        let (key, mut row, endpoint) = device();
        let sign = |route: Route<'_>, data: &[u8], exp| key.sign(route, data, exp);
        assert!(ensure_binding(&mut row, &endpoint, sign).unwrap());
        assert_eq!(row.iroh_key_version, Some(1));
        assert!(!ensure_binding(&mut row, &endpoint, |_, _, _| panic!()).unwrap());
        let new = iroh::SecretKey::from_bytes(&[2; 32]).public().to_string();
        assert!(ensure_binding(&mut row, &new, sign).unwrap());
        assert_eq!(row.iroh_key_version, Some(2));
        assert_eq!(verified(&row, "user-1", 2), Some(new.as_str()));
        row.iroh_key_version = Some(99);
        assert!(ensure_binding(&mut row, &endpoint, sign).is_err());
    }

    #[test]
    fn binds_account_device_certificate_endpoint_and_version() {
        let (key, mut row, endpoint) = device();
        let sign = |route: Route<'_>, data: &[u8], exp| key.sign(route, data, exp);
        assert!(verified(&row, "user-1", 1).is_none());
        assert!(bind(&mut row, "not-a-key", 1, sign).is_err());
        assert!(bind(&mut row, &endpoint, 0, sign).is_err());
        bind(&mut row, &endpoint, 2, sign).unwrap();
        let raw = serde_json::to_vec(&row).unwrap();
        let row: DeviceRow = serde_json::from_slice(&raw).unwrap();
        assert_eq!(verified(&row, "user-1", 2), Some(endpoint.as_str()));
        assert!(verified(&row, "user-1", 3).is_none());
        assert!(verified(&row, "user-2", 1).is_none());
        let other = iroh::SecretKey::from_bytes(&[2; 32]).public().to_string();
        for changed in [
            DeviceRow {
                id: "device-B".into(),
                ..row.clone()
            },
            DeviceRow {
                user_id: "user-2".into(),
                ..row.clone()
            },
            DeviceRow {
                cert_sha256: "c".repeat(64),
                ..row.clone()
            },
            DeviceRow {
                revoked_at: Some(1),
                ..row.clone()
            },
            DeviceRow {
                iroh_endpoint_id: Some(other),
                ..row.clone()
            },
            DeviceRow {
                iroh_key_version: Some(3),
                ..row.clone()
            },
            DeviceRow {
                iroh_binding_sig: Some("!".into()),
                ..row.clone()
            },
        ] {
            assert!(verified(&changed, &changed.user_id, 1).is_none());
        }
    }
}
