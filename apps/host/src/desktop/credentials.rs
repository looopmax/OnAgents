//! Only the bundled Host opens the macOS Keychain. A one-shot request
//! travels on private inherited pipes, never the local agent socket, ACP,
//! environment, command line, or a file chosen by the caller.
use super::provider::ModelProviderConfig;
use onagents_credentials::{Kind, Secret, Store, System, LOCKED};
use onagents_network::account::SessionFile;
use serde::{Deserialize, Serialize};
use std::{
    env, fs,
    io::{self, Read, Write},
    os::unix::{ffi::OsStringExt, fs::FileTypeExt},
    path::Path,
};

#[derive(Deserialize)]
#[serde(rename_all = "snake_case", deny_unknown_fields)]
enum Request {
    #[serde(rename = "request_keychain_access")]
    KeychainAccess,
    #[serde(rename = "request_provider_access")]
    ProviderAccess,
    ReadProvider,
    SaveProvider(ModelProviderConfig),
    RemoveProvider,
    ReadSession,
    SaveSession(SessionFile),
    RemoveSession,
}

fn parent_is_client(host: &Path) -> bool {
    // SAFETY: getppid takes no arguments. A dying client must fail closed.
    let pid = unsafe { libc::getppid() };
    if !onagents_credentials::valid_mac_client(pid) {
        return false;
    }
    let mut path = vec![0u8; libc::PROC_PIDPATHINFO_MAXSIZE as usize];
    // SAFETY: proc_pidpath writes at most the supplied buffer length.
    let size = unsafe { libc::proc_pidpath(pid, path.as_mut_ptr().cast(), path.len() as u32) };
    if size <= 0 {
        return false;
    }
    path.truncate(size as usize);
    // SAFETY: getppid takes no arguments.
    (unsafe { libc::getppid() }) == pid
        && std::ffi::OsString::from_vec(path) == host.with_file_name("OnAgents")
}

pub(super) fn start() -> io::Result<bool> {
    let host = env::current_exe()?;
    let bundled = host.ends_with("Contents/MacOS/onagents-host");
    let command = env::args_os().nth(1).as_deref() == Some(std::ffi::OsStr::new("--private-store"));
    if bundled {
        onagents_credentials::enable_mac_app();
    }
    if !command {
        return Ok(false);
    }
    let denied = || io::Error::other(LOCKED);
    if !bundled
        || !parent_is_client(&host)
        || ![0, 1]
            .into_iter()
            .all(|fd| fs::metadata(format!("/dev/fd/{fd}")).is_ok_and(|m| m.file_type().is_fifo()))
    {
        return Err(denied());
    }
    let dir = super::data_dir(&super::home_dir()?)?;
    let mut input = Secret::new(Vec::new());
    io::stdin().lock().take(65537).read_to_end(&mut input)?;
    if input.len() > 65536 {
        return Err(denied());
    }
    let request = serde_json::from_slice(&input).map_err(|_| denied())?;
    let data = dispatch(request, &dir, &System).map_err(|_| denied())?;
    io::stdout().lock().write_all(&data)?;
    Ok(true)
}

fn encode(value: &impl Serialize) -> Result<Secret, String> {
    serde_json::to_vec(value)
        .map(Secret::new)
        .map_err(|_| LOCKED.into())
}

fn dispatch(
    request: Request,
    dir: &Path,
    vault: &dyn onagents_credentials::Vault,
) -> Result<Secret, String> {
    let provider = dir.join("model-provider.json");
    let account = dir.join("supabase-account.json");
    let models = Store::new(Kind::Provider, vault);
    match request {
        Request::KeychainAccess => {
            // Fixed paths and kinds only, never accept a credential identifier
            // or a filesystem path through the request.
            Store::new(Kind::Relay, vault).request_mac_file_access(&dir.join("relay-key.json"))?;
            Store::new(Kind::Session, vault).request_mac_file_access(&account)?;
            if account.try_exists().map_err(|_| LOCKED)? {
                if let Some(session) = SessionFile::protected_read(&account, vault)? {
                    let path =
                        onagents_network::sync::AccountSync::iroh_key_path(&account, &session);
                    Store::new(Kind::Iroh, vault).request_mac_file_access(&path)?;
                }
            }
            onagents_storage::HostStore::request_mac_identity_access(&dir.join("hosts.sqlite3"))?;
        }
        // The settings page asks separately. Login never requests API keys.
        Request::ProviderAccess => models.request_mac_file_access(&provider)?,
        Request::ReadProvider => return encode(&ModelProviderConfig::protected(&provider, vault)?),
        Request::SaveProvider(config) => {
            if config.mode != "local_gguf" && config.mode != "openai" {
                return Err(LOCKED.into());
            }
            models.write(&provider, Some(&encode(&config)?))?;
        }
        Request::RemoveProvider => models.write(&provider, None)?,
        Request::ReadSession => {
            if !account.try_exists().map_err(|_| LOCKED)? {
                return encode(&None::<SessionFile>);
            }
            return encode(&SessionFile::protected_read(&account, vault)?);
        }
        Request::SaveSession(session) => session.protected_write(&account, vault)?,
        Request::RemoveSession => Store::new(Kind::Session, vault).write(&account, None)?,
    }
    encode(&true)
}

#[cfg(test)]
mod tests {
    use super::*;
    use onagents_credentials::Vault;
    use std::{cell::RefCell, collections::HashMap, os::unix::fs::PermissionsExt};

    #[derive(Default)]
    struct Fixture(RefCell<HashMap<(String, String), Secret>>);
    impl Vault for Fixture {
        fn get(&self, service: &str, id: &str) -> Result<Secret, String> {
            self.0
                .borrow()
                .get(&(service.into(), id.into()))
                .cloned()
                .ok_or_else(|| LOCKED.into())
        }
        fn insert(&self, service: &str, id: &str, value: &[u8]) -> Result<(), String> {
            self.0
                .borrow_mut()
                .insert((service.into(), id.into()), Secret::new(value.to_vec()));
            Ok(())
        }
        fn remove(&self, service: &str, id: &str) -> Result<(), String> {
            self.0
                .borrow_mut()
                .remove(&(service.into(), id.into()))
                .map(|_| ())
                .ok_or_else(|| LOCKED.into())
        }
    }

    #[test]
    fn keychain_check_accepts_no_external_paths_or_item_ids() {
        let req = serde_json::from_str::<Request>(r#"{"request_keychain_access":null}"#).unwrap();
        assert!(matches!(req, Request::KeychainAccess));
        assert!(serde_json::from_str::<Request>(
            r#"{"request_keychain_access":{"path":"unexpected"}}"#
        )
        .is_err());
        let dir = tempfile::tempdir().unwrap();
        let result = dispatch(req, dir.path(), &Fixture::default()).unwrap();
        assert_eq!(result.as_slice(), b"true");
    }

    #[test]
    fn provider_access_is_independent_parameterless_and_never_provisions_a_key() {
        for invalid in [
            r#"{"request_provider_access":{"path":"elsewhere"}}"#,
            r#"{"request_provider_access":{"id":"external"}}"#,
            r#"{"request_provider_access":"unexpected"}"#,
        ] {
            assert!(serde_json::from_str::<Request>(invalid).is_err());
        }
        let req = serde_json::from_str::<Request>(r#"{"request_provider_access":null}"#).unwrap();
        assert!(matches!(req, Request::ProviderAccess));
        let dir = tempfile::tempdir().unwrap();
        let vault = Fixture::default();
        // A broken session record must not interfere with provider access.
        fs::create_dir(dir.path().join("supabase-account.json")).unwrap();
        let reply = dispatch(req, dir.path(), &vault).unwrap();
        assert_eq!(reply.as_slice(), b"true");
        assert!(!dir.path().join("model-provider.json").exists());
        assert!(vault.0.borrow().is_empty());
        fs::create_dir(dir.path().join("model-provider.json")).unwrap();
        assert!(dispatch(Request::ProviderAccess, dir.path(), &vault).is_err());
    }

    #[test]
    fn private_store_round_trips_inactive_providers_without_plaintext_files() {
        let dir = tempfile::tempdir().unwrap();
        let vault = Fixture::default();
        let config = serde_json::json!({
            "provider_name":"first", "api_key":"synthetic-first",
            "providers":[{"provider_name":"second","api_key":"synthetic-second","model":"second-model",
                "base_url":"https://second.invalid/v1","temperature":0.25,"max_tokens":8192,"timeout_secs":60}]
        });
        let request = serde_json::from_value(serde_json::json!({"save_provider":config})).unwrap();
        dispatch(request, dir.path(), &vault).unwrap();
        let raw = fs::read_to_string(dir.path().join("model-provider.json")).unwrap();
        assert!(!raw.contains("synthetic") && !raw.contains("second"));
        let reply = dispatch(Request::ReadProvider, dir.path(), &vault).unwrap();
        let saved: serde_json::Value = serde_json::from_slice(&reply).unwrap();
        assert!(saved["provider_name"] == config["provider_name"]);
        assert!(saved["api_key"] == config["api_key"]);
        assert!(saved["providers"] == config["providers"]);
        dispatch(Request::RemoveProvider, dir.path(), &vault).unwrap();
        assert!(vault.0.borrow().is_empty());
    }

    #[test]
    fn mac_ui_reads_legacy_records_rotates_and_forgets_provider_and_login() {
        let tmp = tempfile::tempdir().unwrap();
        let dir = tmp.path();
        let fixture = Fixture::default();
        let call = |input: &str| dispatch(serde_json::from_str(input).unwrap(), dir, &fixture);
        let model = dir.join("model-provider.json");
        let auth = dir.join("supabase-account.json");
        let legacy = r#"{"mode":"openai","base_url":"https://model.invalid","api_key":"synthetic-api-legacy","model":"fixture"}"#;
        let session = r#"{"provider":"github","supabase_url":"https://fixture.invalid","anon_key":"synthetic-anon","refresh_token":"synthetic-refresh","access_token":"synthetic-access","expires_at":1900000000,"user_id":"fixture"}"#;
        for (path, raw) in [(&model, legacy), (&auth, session)] {
            fs::write(path, raw).unwrap();
            fs::set_permissions(path, fs::Permissions::from_mode(0o600)).unwrap();
        }
        let read = br#"{"read_provider":null}"#;
        let provider: ModelProviderConfig =
            serde_json::from_slice(&call(std::str::from_utf8(read).unwrap()).unwrap()).unwrap();
        assert!(provider.api_key == "synthetic-api-legacy");
        let stored = ModelProviderConfig::protected(&model, &fixture)
            .unwrap()
            .unwrap();
        assert_eq!(provider, stored);
        let login: SessionFile =
            serde_json::from_slice(&call(r#"{"read_session":null}"#).unwrap()).unwrap();
        assert!(login.refresh_token == "synthetic-refresh");
        assert!(!format!("{provider:?} {login:?}").contains("synthetic"));
        for file in [&model, &auth] {
            let data = fs::read_to_string(file).unwrap();
            assert!(data.starts_with(r#"{"onagents_keychain_v1":"#));
            assert!(!data.contains("synthetic"));
        }
        let model_marker = fs::read(&model).unwrap();
        let session_marker = fs::read(&auth).unwrap();
        call(&format!(
            r#"{{"save_provider":{}}}"#,
            legacy.replace("synthetic-api-legacy", "synthetic-rotated")
        ))
        .unwrap();
        call(&format!(
            r#"{{"save_session":{}}}"#,
            session.replace("synthetic-refresh", "synthetic-rotated")
        ))
        .unwrap();
        assert!(Store::new(Kind::Provider, &fixture)
            .resolve(&model_marker)
            .is_err());
        assert!(Store::new(Kind::Session, &fixture)
            .resolve(&session_marker)
            .is_err());
        assert!(
            ModelProviderConfig::protected(&model, &fixture)
                .unwrap()
                .unwrap()
                .api_key
                == "synthetic-rotated"
        );
        assert!(
            SessionFile::protected_read(&auth, &fixture)
                .unwrap()
                .unwrap()
                .refresh_token
                == "synthetic-rotated"
        );
        call(r#"{"remove_provider":null}"#).unwrap();
        call(r#"{"remove_session":null}"#).unwrap();
        assert!(!model.exists() && !auth.exists() && fixture.0.borrow().is_empty());
        assert!(serde_json::from_str::<Request>(r#"{"read_provider":{"path":"other"}}"#).is_err());
        assert!(serde_json::from_str::<Request>(r#"{"read_device":null}"#).is_err());
    }
}
