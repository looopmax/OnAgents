//! Supabase account session persistence, REST helpers, and auto-pair planning.

pub mod iroh_directory;
use onagents_core::wire::HostRole;
pub use onagents_mail::{AgentRow, DeviceRow};
use serde::{Deserialize, Serialize};
#[cfg(unix)]
use std::os::unix::fs::{OpenOptionsExt, PermissionsExt};
use std::{
    collections::BTreeSet,
    fs::{self, OpenOptions},
    io::Write,
    path::{Path, PathBuf},
    time::{Duration, SystemTime, UNIX_EPOCH},
};

fn now_unix() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0)
}

fn is_zero(v: &i64) -> bool {
    *v == 0
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "lowercase")]
pub enum LoginProvider {
    Github,
    Apple,
    Email,
}

#[derive(Clone, Serialize, Deserialize, PartialEq)]
pub struct SessionFile {
    pub provider: LoginProvider,
    pub supabase_url: String,
    pub anon_key: String,
    pub refresh_token: String,
    pub access_token: String,
    pub expires_at: i64,
    pub user_id: String,
}

impl std::fmt::Debug for SessionFile {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("SessionFile").finish_non_exhaustive()
    }
}

impl SessionFile {
    fn parse(raw: &[u8]) -> Result<Self, String> {
        let session: Self = serde_json::from_slice(raw).map_err(|_| "会话文件格式无效。")?;
        if session.supabase_url.trim().is_empty()
            || session.anon_key.trim().is_empty()
            || session.refresh_token.trim().is_empty()
            || session.user_id.trim().is_empty()
        {
            return Err("会话文件缺少必要字段。".into());
        }
        Ok(session)
    }

    pub fn protected_read(
        path: &Path,
        vault: &dyn onagents_credentials::Vault,
    ) -> Result<Option<Self>, String> {
        use onagents_credentials::{Kind, Store};
        Store::new(Kind::Session, vault).read_or_create(path, || Ok(None), Self::parse)
    }

    pub fn protected_write(
        &self,
        path: &Path,
        vault: &dyn onagents_credentials::Vault,
    ) -> Result<(), String> {
        use onagents_credentials::{Kind, Secret, Store};
        let raw = Secret::new(serde_json::to_vec(self).map_err(|_| "会话格式无效。")?);
        Self::parse(&raw)?;
        Store::new(Kind::Session, vault).write(path, Some(&raw))
    }

    pub fn load(path: &Path) -> Result<Self, String> {
        if onagents_credentials::enabled() {
            return Self::protected_read(path, &onagents_credentials::System)?
                .ok_or_else(|| "尚未登录。".into());
        }
        let meta =
            fs::symlink_metadata(path).map_err(|_| "无法读取会话文件元数据。".to_string())?;
        if !meta.file_type().is_file() {
            return Err("会话路径不是普通文件。".into());
        }
        #[cfg(unix)]
        {
            if meta.permissions().mode() & 0o077 != 0 {
                return Err("会话文件权限不安全，必须为 0600。".into());
            }
        }
        let raw = fs::read(path).map_err(|_| "读取会话文件失败。".to_string())?;
        Self::parse(&raw)
    }

    pub fn save(&self, path: &Path) -> Result<(), String> {
        let parent = match path.parent() {
            Some(p) if !p.as_os_str().is_empty() => p,
            _ => return Err("会话文件目录无效。".into()),
        };
        #[cfg(unix)]
        {
            use std::os::unix::fs::DirBuilderExt;
            let existed = parent.exists();
            fs::DirBuilder::new()
                .recursive(true)
                .mode(0o700)
                .create(parent)
                .map_err(|_| "创建会话目录失败。".to_string())?;
            if !existed {
                fs::set_permissions(parent, fs::Permissions::from_mode(0o700))
                    .map_err(|_| "设置会话目录权限失败。".to_string())?;
            }
        }
        #[cfg(not(unix))]
        fs::create_dir_all(parent).map_err(|_| "创建会话目录失败。".to_string())?;

        if onagents_credentials::enabled() {
            return self.protected_write(path, &onagents_credentials::System);
        }
        let mut rand = [0u8; 8];
        getrandom::getrandom(&mut rand).map_err(|_| "生成临时文件名失败。".to_string())?;
        let mut suffix = String::with_capacity(16);
        for b in rand {
            suffix.push_str(&format!("{b:02x}"));
        }
        let tmp: PathBuf = parent.join(format!(".session-{}-{suffix}.tmp", std::process::id()));

        let result = (|| -> Result<(), String> {
            #[cfg(unix)]
            let mut file = OpenOptions::new()
                .write(true)
                .create_new(true)
                .mode(0o600)
                .open(&tmp)
                .map_err(|_| "创建会话临时文件失败。".to_string())?;
            #[cfg(not(unix))]
            let mut file = OpenOptions::new()
                .write(true)
                .create_new(true)
                .open(&tmp)
                .map_err(|_| "创建会话临时文件失败。".to_string())?;

            let bytes = serde_json::to_vec(self).map_err(|_| "序列化会话失败。".to_string())?;
            file.write_all(&bytes)
                .and_then(|_| file.sync_all())
                .map_err(|_| "写入会话临时文件失败。".to_string())?;
            #[cfg(unix)]
            fs::set_permissions(&tmp, fs::Permissions::from_mode(0o600))
                .map_err(|_| "设置会话文件权限失败。".to_string())?;
            fs::rename(&tmp, path).map_err(|_| "替换会话文件失败。".to_string())?;
            #[cfg(unix)]
            fs::set_permissions(path, fs::Permissions::from_mode(0o600))
                .map_err(|_| "设置会话文件权限失败。".to_string())?;
            if let Ok(dir) = fs::File::open(parent) {
                let _ = dir.sync_all();
            }
            Ok(())
        })();

        if result.is_err() {
            let _ = fs::remove_file(&tmp);
        }
        result
    }
}

#[derive(Clone)]
pub struct SupabaseClient {
    http: reqwest::Client,
    base_url: String,
    anon_key: String,
}

#[derive(Deserialize)]
struct TokenResponse {
    access_token: String,
    refresh_token: String,
    expires_in: i64,
    user: TokenUser,
}

#[derive(Deserialize)]
struct TokenUser {
    id: String,
    email: Option<String>,
    email_confirmed_at: Option<String>,
    #[serde(default)]
    app_metadata: serde_json::Value,
    #[serde(default)]
    identities: Vec<serde_json::Value>,
}

const IDENTITY_CHANGED: &str = "账号已变更，请重新登录。";

impl TokenUser {
    fn matches_provider(&self, provider: &LoginProvider) -> bool {
        let expected = match provider {
            LoginProvider::Github => "github",
            LoginProvider::Apple => "apple",
            LoginProvider::Email => {
                if self.email.as_ref().is_none_or(|s| s.trim().is_empty())
                    || self
                        .email_confirmed_at
                        .as_ref()
                        .is_none_or(|s| s.trim().is_empty())
                {
                    return false;
                }
                "email"
            }
        };
        self.app_metadata["provider"] == expected
            || self
                .identities
                .iter()
                .any(|identity| identity["provider"] == expected)
    }
}

fn url_encode(value: &str) -> String {
    let mut out = String::new();
    for b in value.bytes() {
        if b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.' | b'~') {
            out.push(b as char);
        } else {
            out.push_str(&format!("%{b:02X}"));
        }
    }
    out
}

fn is_hex_64(value: &str) -> bool {
    value.len() == 64 && value.bytes().all(|b| b.is_ascii_hexdigit())
}

impl SupabaseClient {
    pub fn new(supabase_url: &str, anon_key: &str) -> Result<Self, String> {
        let base_url = supabase_url.trim().trim_end_matches('/').to_string();
        if base_url.is_empty() || anon_key.trim().is_empty() {
            return Err("Supabase 地址或匿名密钥为空。".into());
        }
        if base_url.starts_with("https://") {
            // Allowed.
        } else if let Some(rest) = base_url.strip_prefix("http://") {
            let authority = rest.split('/').next().unwrap_or("");
            let host = if authority.starts_with('[') {
                authority.split(']').next().unwrap_or("").to_string() + "]"
            } else {
                authority.split(':').next().unwrap_or("").to_string()
            };
            if !matches!(host.as_str(), "127.0.0.1" | "localhost" | "[::1]") {
                return Err("Supabase 地址必须使用 HTTPS（本机回环测试除外）。".into());
            }
        } else {
            return Err("Supabase 地址必须使用 HTTPS。".into());
        }
        let http = reqwest::Client::builder()
            .redirect(reqwest::redirect::Policy::none())
            .timeout(Duration::from_secs(8))
            .build()
            .map_err(|_| "无法初始化 HTTP 客户端。".to_string())?;
        Ok(Self {
            http,
            base_url,
            anon_key: anon_key.to_string(),
        })
    }

    async fn parse_token_response(&self, resp: reqwest::Response) -> Result<TokenResponse, String> {
        let status = resp.status();
        if !status.is_success() {
            return Err(Self::status_error(status.as_u16(), resp).await);
        }
        let parsed: TokenResponse = resp
            .json()
            .await
            .map_err(|_| "解析登录响应失败。".to_string())?;
        if parsed.access_token.is_empty()
            || parsed.refresh_token.is_empty()
            || parsed.user.id.is_empty()
            || !(1..=604800).contains(&parsed.expires_in)
        {
            return Err("登录响应缺少令牌或用户标识。".into());
        }
        Ok(parsed)
    }

    async fn status_error(status: u16, resp: reqwest::Response) -> String {
        drop(resp);
        format!("Supabase 请求失败：HTTP {status}")
    }

    pub async fn refresh(&self, session: &mut SessionFile, path: &Path) -> Result<(), String> {
        if session.refresh_token.is_empty() {
            return Err("缺少刷新令牌。".into());
        }
        let resp = self
            .http
            .post(format!(
                "{}/auth/v1/token?grant_type=refresh_token",
                self.base_url
            ))
            .header("apikey", &self.anon_key)
            .json(&serde_json::json!({"refresh_token": session.refresh_token}))
            .send()
            .await
            .map_err(|_| "刷新令牌网络请求失败。".to_string())?;
        let status = resp.status().as_u16();
        let token = self
            .parse_token_response(resp)
            .await
            .map_err(|e| format!("{e} (HTTP {status})"))?;
        if token.user.id != session.user_id || !token.user.matches_provider(&session.provider) {
            return Err(IDENTITY_CHANGED.into());
        }
        // Match Dart RandomAccessFile.lock. Never hold a lock during HTTP.
        // A late response cannot republish a deleted or replaced session.
        #[cfg(unix)]
        let _lock = {
            use rustix::fs::{fcntl_lock, FlockOperation};
            let lock = OpenOptions::new()
                .write(true)
                .create(true)
                .truncate(false)
                .mode(0o600)
                .open(path.with_extension("lock"))
                .map_err(|_| "无法打开会话锁。".to_string())?;
            fcntl_lock(&lock, FlockOperation::NonBlockingLockExclusive)
                .map_err(|_| "客户端正在更新会话。".to_string())?;
            lock
        };
        let current = SessionFile::load(path)?;
        if current.refresh_token != session.refresh_token
            || current.provider != session.provider
            || current.user_id != session.user_id
            || current.supabase_url != session.supabase_url
            || current.anon_key != session.anon_key
        {
            return Err("会话已切换。".into());
        }
        let refreshed = SessionFile {
            access_token: token.access_token,
            refresh_token: token.refresh_token,
            expires_at: now_unix() + token.expires_in,
            ..current
        };
        refreshed.save(path)?;
        *session = refreshed;
        Ok(())
    }

    async fn refresh_with_disk_reload(
        &self,
        session: &mut SessionFile,
        path: &Path,
    ) -> Result<(), String> {
        // Foreground adapters own token refresh. An access-only lease may
        // never read a desktop session or persist credentials on a 401.
        if path.as_os_str().is_empty() {
            return Err("前台会话需要更新。".into());
        }
        match self.refresh(session, path).await {
            Ok(()) => Ok(()),
            Err(err) => {
                if err == IDENTITY_CHANGED {
                    return Err(err);
                }
                // An external writer may have rotated the session file; adopt the
                // newer on-disk refresh token once for the same user if different.
                if let Ok(disk) = SessionFile::load(path) {
                    if disk.refresh_token != session.refresh_token
                        && disk.provider == session.provider
                        && disk.user_id == session.user_id
                        && disk.supabase_url == session.supabase_url
                        && disk.anon_key == session.anon_key
                    {
                        *session = disk;
                        return self.refresh(session, path).await;
                    }
                }
                Err(err)
            }
        }
    }

    pub async fn access_token(
        &self,
        session: &mut SessionFile,
        path: &Path,
    ) -> Result<String, String> {
        if !session.access_token.is_empty() && session.expires_at - now_unix() > 60 {
            return Ok(session.access_token.clone());
        }
        self.refresh_with_disk_reload(session, path).await?;
        Ok(session.access_token.clone())
    }

    async fn rest(
        &self,
        method: reqwest::Method,
        url: &str,
        prefer: Option<&str>,
        body: Option<&serde_json::Value>,
        session: &mut SessionFile,
        path: &Path,
    ) -> Result<reqwest::Response, String> {
        for attempt in 0..2u8 {
            if attempt == 1 {
                self.refresh_with_disk_reload(session, path).await?;
            }
            let token = self.access_token(session, path).await?;
            let mut req = self
                .http
                .request(method.clone(), url)
                .header("apikey", &self.anon_key)
                .header("Authorization", format!("Bearer {token}"));
            if let Some(p) = prefer {
                req = req.header("Prefer", p);
            }
            if let Some(b) = body {
                req = req.json(b);
            }
            let resp = req
                .send()
                .await
                .map_err(|_| "Supabase 数据请求网络失败。".to_string())?;
            let status = resp.status();
            if status.as_u16() == 401 && attempt == 0 {
                continue;
            }
            if !status.is_success() {
                return Err(Self::status_error(status.as_u16(), resp).await);
            }
            return Ok(resp);
        }
        Err("Supabase 请求鉴权重试失败。".into())
    }

    pub async fn public_ip_direct(
        &self,
        session: &mut SessionFile,
        path: &Path,
    ) -> Result<std::net::Ipv4Addr, String> {
        let token = self.access_token(session, path).await?;
        crate::direct::fetch_public_ip_direct(&self.base_url, &self.anon_key, &token).await
    }

    pub async fn upsert_device(
        &self,
        session: &mut SessionFile,
        path: &Path,
        device: &DeviceRow,
    ) -> Result<(), String> {
        self.access_token(session, path).await?;
        if session.user_id.is_empty() {
            return Err("会话缺少用户标识。".into());
        }
        let mut row = device.clone();
        row.user_id = session.user_id.clone();
        let body = serde_json::to_value(&row).map_err(|_| "序列化设备信息失败。".to_string())?;
        self.rest(
            reqwest::Method::POST,
            &format!(
                "{}/rest/v1/devices?on_conflict=user_id,cert_sha256",
                self.base_url
            ),
            Some("resolution=merge-duplicates,return=minimal"),
            Some(&body),
            session,
            path,
        )
        .await?;
        Ok(())
    }

    /// Only the user-reviewed 0009 RPC remains on this bridge. Never accept
    /// an arbitrary REST path, durable mailbox or old coordinator command.
    pub async fn bridge_request(
        &self,
        method: &str,
        path: &str,
        body: Option<serde_json::Value>,
        session: &mut SessionFile,
        session_path: &Path,
    ) -> Result<serde_json::Value, String> {
        if method != "POST" || path != "/rest/v1/rpc/onagents_task_copies" {
            return Err("仅允许用户主动核对或清理历史副本。".into());
        }
        let token = self.access_token(session, session_path).await?;
        let m = reqwest::Method::POST;
        let mut req = self
            .http
            .request(m, format!("{}{}", self.base_url, path))
            .header("apikey", &self.anon_key)
            .header("Authorization", format!("Bearer {token}"));
        if let Some(b) = body {
            req = req.json(&b);
        }
        let resp = req
            .send()
            .await
            .map_err(|_| "Supabase Bridge 网络请求失败。".to_string())?;
        let status = resp.status().as_u16();
        let text = resp
            .text()
            .await
            .map_err(|_| "读取 Bridge 响应失败。".to_string())?;
        let data = if text.is_empty() {
            serde_json::Value::Null
        } else {
            serde_json::from_str(&text).unwrap_or_else(|_| serde_json::json!({"raw": text}))
        };
        Ok(serde_json::json!({"http_status": status, "data": data}))
    }

    /// Only wrapped backup keys and temporary proof of the separately held
    /// recovery code use this fixed account RPC. Never forward service errors.
    pub async fn backup_grant(
        &self,
        session: &mut SessionFile,
        path: &Path,
        body: serde_json::Value,
    ) -> Result<serde_json::Value, String> {
        let mut response = self
            .rest(
                reqwest::Method::POST,
                &format!("{}/rest/v1/rpc/onagents_backup_access", self.base_url),
                None,
                Some(&body),
                session,
                path,
            )
            .await
            .map_err(|_| "账号服务未授权此备份操作。请核对恢复码、设备状态和服务版本。")?;
        if response.content_length().is_some_and(|n| n > 1024) {
            return Err("无效的备份授权。".into());
        }
        let mut bytes = Vec::new();
        while let Some(chunk) = response.chunk().await.map_err(|_| "无效的备份授权。")? {
            if bytes.len() + chunk.len() > 1024 {
                return Err("无效的备份授权。".into());
            }
            bytes.extend_from_slice(&chunk);
        }
        serde_json::from_slice(&bytes).map_err(|_| "无效的备份授权。".into())
    }

    pub async fn list_devices(
        &self,
        session: &mut SessionFile,
        path: &Path,
    ) -> Result<Vec<DeviceRow>, String> {
        let resp = self
            .rest(
                reqwest::Method::GET,
                &format!(
                    "{}/rest/v1/devices?revoked_at=is.null&select=*",
                    self.base_url
                ),
                None,
                None,
                session,
                path,
            )
            .await?;
        resp.json()
            .await
            .map_err(|_| "解析设备列表失败。".to_string())
    }

    pub async fn publish_invite(
        &self,
        session: &mut SessionFile,
        path: &Path,
        invite: &InviteRow,
    ) -> Result<(), String> {
        self.access_token(session, path).await?;
        if session.user_id.is_empty() {
            return Err("会话缺少用户标识。".into());
        }
        let mut row = invite.clone();
        row.user_id = session.user_id.clone();
        let body = serde_json::to_value(&row).map_err(|_| "序列化邀请失败。".to_string())?;
        self.rest(
            reqwest::Method::POST,
            &format!("{}/rest/v1/pairing_invites", self.base_url),
            Some("return=minimal"),
            Some(&body),
            session,
            path,
        )
        .await?;
        Ok(())
    }

    pub async fn list_invites(
        &self,
        session: &mut SessionFile,
        path: &Path,
    ) -> Result<Vec<InviteRow>, String> {
        let resp = self
            .rest(
                reqwest::Method::GET,
                &format!(
                    "{}/rest/v1/pairing_invites?consumed_at=is.null&expires_at=gt.{}&select=*",
                    self.base_url,
                    now_unix()
                ),
                None,
                None,
                session,
                path,
            )
            .await?;
        let mut invites: Vec<InviteRow> = resp
            .json()
            .await
            .map_err(|_| "解析邀请列表失败。".to_string())?;
        let now = now_unix();
        invites.retain(|invite| invite.expires_at > now && invite.consumed_at.is_none());
        Ok(invites)
    }

    pub async fn consume_invite(
        &self,
        session: &mut SessionFile,
        path: &Path,
        invite_id: &str,
    ) -> Result<(), String> {
        if invite_id.is_empty() {
            return Err("邀请标识为空。".into());
        }
        self.rest(
            reqwest::Method::PATCH,
            &format!(
                "{}/rest/v1/pairing_invites?id=eq.{}",
                self.base_url,
                url_encode(invite_id)
            ),
            Some("return=minimal"),
            Some(&serde_json::json!({"consumed_at": now_unix()})),
            session,
            path,
        )
        .await?;
        Ok(())
    }

    pub async fn upsert_agent(
        &self,
        session: &mut SessionFile,
        path: &Path,
        agent: &AgentRow,
    ) -> Result<(), String> {
        self.access_token(session, path).await?;
        if session.user_id.is_empty() {
            return Err("会话缺少用户标识。".into());
        }
        let mut row = agent.clone();
        row.user_id = session.user_id.clone();
        let body = serde_json::to_value(&row).map_err(|_| "序列化 Agent 归属失败。".to_string())?;
        self.rest(
            reqwest::Method::POST,
            &format!(
                "{}/rest/v1/agents?on_conflict=device_id,agent_key",
                self.base_url
            ),
            Some("resolution=merge-duplicates,return=minimal"),
            Some(&body),
            session,
            path,
        )
        .await?;
        Ok(())
    }

    pub(crate) async fn register_profiles(
        &self,
        session: &mut SessionFile,
        path: &Path,
        rows: &[AgentRow],
    ) -> Result<Vec<AgentRow>, String> {
        let body = serde_json::to_value(rows).map_err(|_| "无法整理智能体目录。")?;
        let resp = self
            .rest(
                reqwest::Method::POST,
                &format!(
                    "{}/rest/v1/agents?on_conflict=device_id,agent_key",
                    self.base_url
                ),
                Some("resolution=merge-duplicates,return=representation"),
                Some(&body),
                session,
                path,
            )
            .await?;
        resp.json()
            .await
            .map_err(|_| "无法确认智能体登记结果。".into())
    }

    pub async fn list_agents(
        &self,
        session: &mut SessionFile,
        path: &Path,
    ) -> Result<Vec<AgentRow>, String> {
        let mut agents = Vec::new();
        loop {
            let resp = self
                .rest(
                    reqwest::Method::GET,
                    &format!(
                        "{}/rest/v1/agents?select=*&order=id.asc&limit=500&offset={}",
                        self.base_url,
                        agents.len()
                    ),
                    None,
                    None,
                    session,
                    path,
                )
                .await?;
            let page: Vec<AgentRow> = resp
                .json()
                .await
                .map_err(|_| "解析 Agent 列表失败。".to_string())?;
            let complete = page.len() < 500;
            agents.extend(page);
            if complete {
                return Ok(agents);
            }
            if agents.len() >= 10000 {
                return Err("账号目录过大，请检查设备登记。".into());
            }
        }
    }

    #[allow(clippy::too_many_arguments)]
    pub async fn send_signal(
        &self,
        session: &mut SessionFile,
        path: &Path,
        from_cert: &str,
        to_cert: &str,
        kind: &str,
        body: serde_json::Value,
        ttl_secs: i64,
    ) -> Result<(), String> {
        let kind_len = kind.chars().count();
        if !(1..=32).contains(&kind_len) || !is_hex_64(from_cert) || !is_hex_64(to_cert) {
            return Err("信令参数无效。".into());
        }
        self.access_token(session, path).await?;
        if session.user_id.is_empty() {
            return Err("会话缺少用户标识。".into());
        }
        let row = SignalRow {
            id: 0,
            user_id: session.user_id.clone(),
            from_cert: from_cert.to_string(),
            to_cert: to_cert.to_string(),
            kind: kind.to_string(),
            body,
            created_at: 0,
            expires_at: now_unix() + ttl_secs,
        };
        self.rest(
            reqwest::Method::POST,
            &format!("{}/rest/v1/punch_signals", self.base_url),
            Some("return=minimal"),
            Some(&serde_json::to_value(&row).map_err(|_| "序列化信令失败。".to_string())?),
            session,
            path,
        )
        .await?;
        Ok(())
    }

    pub async fn poll_signals(
        &self,
        session: &mut SessionFile,
        path: &Path,
        to_cert: &str,
    ) -> Result<Vec<SignalRow>, String> {
        if !is_hex_64(to_cert) {
            return Err("信令接收方证书指纹无效。".into());
        }
        let resp = self
            .rest(
                reqwest::Method::GET,
                &format!(
                    "{}/rest/v1/punch_signals?to_cert=eq.{}&expires_at=gt.{}&order=id.asc&select=*",
                    self.base_url,
                    to_cert,
                    now_unix()
                ),
                None,
                None,
                session,
                path,
            )
            .await?;
        resp.json()
            .await
            .map_err(|_| "解析信令列表失败。".to_string())
    }

    pub async fn delete_signals(
        &self,
        session: &mut SessionFile,
        path: &Path,
        ids: &[i64],
    ) -> Result<(), String> {
        if ids.is_empty() {
            return Ok(());
        }
        if ids.iter().any(|id| *id <= 0) {
            return Err("信令标识必须为正整数。".into());
        }
        let list = ids
            .iter()
            .map(|id| id.to_string())
            .collect::<Vec<_>>()
            .join(",");
        self.rest(
            reqwest::Method::DELETE,
            &format!("{}/rest/v1/punch_signals?id=in.({list})", self.base_url),
            Some("return=minimal"),
            None,
            session,
            path,
        )
        .await?;
        Ok(())
    }
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
pub struct InviteRow {
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub id: String,
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub user_id: String,
    #[serde(default)]
    pub manager_host_id: String,
    #[serde(default)]
    pub space_id: String,
    #[serde(default)]
    pub code: String,
    #[serde(default)]
    pub expires_at: i64,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub consumed_at: Option<i64>,
    #[serde(default, skip_serializing_if = "is_zero")]
    pub created_at: i64,
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
pub struct SignalRow {
    #[serde(default, skip_serializing_if = "is_zero")]
    pub id: i64,
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub user_id: String,
    #[serde(default)]
    pub from_cert: String,
    #[serde(default)]
    pub to_cert: String,
    #[serde(default)]
    pub kind: String,
    #[serde(default)]
    pub body: serde_json::Value,
    #[serde(default, skip_serializing_if = "is_zero")]
    pub created_at: i64,
    #[serde(default)]
    pub expires_at: i64,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum PairAction {
    CreateInvite,
    Join(String),
    Confirm(String),
}

/// Inputs for deterministic auto-pair planning. `needs_invite` should be computed by the
/// caller (e.g. `has_unlinked_peer`: another unrevoked device of this account has a
/// different or empty `space_id`). The caller is responsible for applying cooldown/backoff
/// after a failed `Links::control` Confirm attempt so polling does not spam Confirm.
#[derive(Clone, Copy)]
pub struct PairContext<'a> {
    pub role: HostRole,
    pub paused: bool,
    pub joining_in_progress: bool,
    pub offer_waiting_for_peer: bool,
    pub local_host_id: &'a str,
    pub auto_join: bool,
    pub auto_invite: bool,
    pub needs_invite: bool,
    pub pending_candidate_id: Option<&'a str>,
    pub owned_certs: &'a BTreeSet<String>,
    pub available_invites: &'a [InviteRow],
    pub now_epoch: i64,
}

pub fn plan_auto_pair(ctx: &PairContext<'_>) -> Option<PairAction> {
    if ctx.paused || ctx.role == HostRole::Participant {
        return None;
    }
    if ctx.role == HostRole::Manager && !ctx.joining_in_progress {
        if let Some(id) = ctx.pending_candidate_id {
            if !id.is_empty() && id != ctx.local_host_id && ctx.owned_certs.contains(id) {
                return Some(PairAction::Confirm(id.to_string()));
            }
        }
        if !ctx.offer_waiting_for_peer
            && ctx.auto_invite
            && ctx.needs_invite
            && ctx.pending_candidate_id.is_none()
        {
            return Some(PairAction::CreateInvite);
        }
    }
    if ctx.role == HostRole::Standalone && !ctx.joining_in_progress && ctx.auto_join {
        let best = ctx
            .available_invites
            .iter()
            .filter(|inv| {
                inv.expires_at > ctx.now_epoch
                    && inv.manager_host_id != ctx.local_host_id
                    && !inv.code.is_empty()
            })
            .max_by(|a, b| {
                a.created_at
                    .cmp(&b.created_at)
                    .then_with(|| b.id.cmp(&a.id))
            });
        if let Some(inv) = best {
            return Some(PairAction::Join(inv.code.clone()));
        }
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{
        io::{Read, Write},
        net::TcpListener,
        sync::{
            atomic::{AtomicBool, Ordering},
            Arc, Mutex,
        },
        thread,
    };

    #[derive(Clone, Debug)]
    struct Recorded {
        method: String,
        path: String,
        headers: Vec<(String, String)>,
        body: Vec<u8>,
    }

    impl Recorded {
        fn header(&self, name: &str) -> Option<&str> {
            self.headers
                .iter()
                .find(|(k, _)| k.eq_ignore_ascii_case(name))
                .map(|(_, v)| v.as_str())
        }
        fn json(&self) -> serde_json::Value {
            serde_json::from_slice(&self.body).unwrap()
        }
    }

    struct MockServer {
        url: String,
        requests: Arc<Mutex<Vec<Recorded>>>,
        stop: Arc<AtomicBool>,
        handle: Option<thread::JoinHandle<()>>,
    }

    impl Drop for MockServer {
        fn drop(&mut self) {
            self.stop.store(true, Ordering::Relaxed);
            if let Some(h) = self.handle.take() {
                let _ = h.join();
            }
        }
    }

    fn start_mock<F>(handler: F) -> MockServer
    where
        F: Fn(&Recorded) -> (u16, String) + Send + Sync + 'static,
    {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        listener.set_nonblocking(true).unwrap();
        let addr = listener.local_addr().unwrap();
        let url = format!("http://{addr}");
        let requests: Arc<Mutex<Vec<Recorded>>> = Arc::new(Mutex::new(Vec::new()));
        let stop = Arc::new(AtomicBool::new(false));
        let reqs_t = Arc::clone(&requests);
        let stop_t = Arc::clone(&stop);
        let handler = Arc::new(handler);
        let handle = thread::spawn(move || {
            while !stop_t.load(Ordering::Relaxed) {
                match listener.accept() {
                    Ok((mut stream, _)) => {
                        // On Darwin the accepted stream can inherit O_NONBLOCK.
                        // A client may connect before it sends the first HTTP byte.
                        stream.set_nonblocking(false).unwrap();
                        stream.set_read_timeout(Some(Duration::from_secs(3))).ok();
                        stream.set_write_timeout(Some(Duration::from_secs(3))).ok();
                        let mut buf = Vec::new();
                        let mut tmp = [0u8; 4096];
                        let header_end = loop {
                            if let Some(pos) = buf.windows(4).position(|w| w == b"\r\n\r\n") {
                                break pos + 4;
                            }
                            match stream.read(&mut tmp) {
                                Ok(0) | Err(_) => break 0,
                                Ok(n) => {
                                    buf.extend_from_slice(&tmp[..n]);
                                    if buf.len() > 262144 {
                                        break 0;
                                    }
                                }
                            }
                        };
                        if header_end == 0 {
                            continue;
                        }
                        let head = String::from_utf8_lossy(&buf[..header_end]).into_owned();
                        let mut lines = head.lines();
                        let req_line = lines.next().unwrap_or("");
                        let mut parts = req_line.split_whitespace();
                        let method = parts.next().unwrap_or("").to_string();
                        let path = parts.next().unwrap_or("").to_string();
                        let mut headers = Vec::new();
                        let mut content_len = 0usize;
                        for line in lines {
                            if let Some((k, v)) = line.split_once(':') {
                                let k = k.trim().to_string();
                                let v = v.trim().to_string();
                                if k.eq_ignore_ascii_case("content-length") {
                                    content_len = v.parse().unwrap_or(0);
                                }
                                headers.push((k, v));
                            }
                        }
                        while buf.len() < header_end + content_len {
                            match stream.read(&mut tmp) {
                                Ok(0) | Err(_) => break,
                                Ok(n) => buf.extend_from_slice(&tmp[..n]),
                            }
                        }
                        let rec = Recorded {
                            method,
                            path,
                            headers,
                            body: buf
                                [header_end..header_end + content_len.min(buf.len() - header_end)]
                                .to_vec(),
                        };
                        let (status, resp_body) = handler(&rec);
                        reqs_t.lock().unwrap().push(rec);
                        let reason = match status {
                            200 => "OK",
                            201 => "Created",
                            204 => "No Content",
                            401 => "Unauthorized",
                            403 => "Forbidden",
                            _ => "Status",
                        };
                        let resp = format!(
                            "HTTP/1.1 {status} {reason}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{resp_body}",
                            resp_body.len()
                        );
                        let _ = stream.write_all(resp.as_bytes());
                        let _ = stream.flush();
                    }
                    Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                        thread::sleep(Duration::from_millis(3));
                    }
                    Err(_) => thread::sleep(Duration::from_millis(5)),
                }
            }
        });
        MockServer {
            url,
            requests,
            stop,
            handle: Some(handle),
        }
    }

    fn sample_session(url: &str) -> SessionFile {
        SessionFile {
            provider: LoginProvider::Github,
            supabase_url: url.to_string(),
            anon_key: "anon-public".into(),
            refresh_token: "refresh-secret-1".into(),
            access_token: "access-secret-1".into(),
            expires_at: now_unix() + 3600,
            user_id: "user-1".into(),
        }
    }

    fn token_json(access: &str, refresh: &str, uid: &str) -> String {
        serde_json::json!({
            "access_token": access,
            "refresh_token": refresh,
            "expires_in": 3600,
            "user": {"id": uid, "app_metadata": {"provider": "github"}}
        })
        .to_string()
    }

    #[tokio::test]
    async fn agent_rows_post_and_list_with_ownership_fields() {
        let device_id = "11111111-2222-4333-8444-555555555555";
        let server = start_mock(|rec| {
            if rec.method == "GET" {
                (
                    200,
                    serde_json::json!([{
                        "id": "a-1",
                        "user_id": "user-1",
                        "device_id": "11111111-2222-4333-8444-555555555555",
                        "agent_key": "primary",
                        "name": "写作助手",
                        "workspace_id": "writer-dir"
                    }])
                    .to_string(),
                )
            } else {
                (201, String::new())
            }
        });
        let client = SupabaseClient::new(&server.url, "anon-public").unwrap();
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("session.json");
        let mut session = sample_session(&server.url);
        let row = AgentRow {
            device_id: device_id.into(),
            agent_key: "primary".into(),
            name: "写作助手".into(),
            workspace_id: "writer-dir".into(),
            ..Default::default()
        };
        client
            .upsert_agent(&mut session, &path, &row)
            .await
            .unwrap();
        let listed = client.list_agents(&mut session, &path).await.unwrap();
        assert_eq!(listed.len(), 1);
        assert_eq!(listed[0].workspace_id, "writer-dir");
        assert_eq!(listed[0].device_id, device_id);
        let recorded = server.requests.lock().unwrap();
        let post = recorded.iter().find(|r| r.method == "POST").unwrap();
        assert!(post.path.contains("on_conflict=device_id,agent_key"));
        assert_eq!(post.json()["user_id"], "user-1");
        assert_eq!(post.json()["device_id"], device_id);
    }

    #[test]
    fn session_save_load_permissions_and_temp_safety() {
        let dir = tempfile::tempdir().unwrap();
        let sub = dir.path().join("nested");
        let path = sub.join("session.json");
        let s = sample_session("https://sb.example.com");
        s.save(&path).unwrap();
        assert_eq!(SessionFile::load(&path).unwrap(), s);
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            let mode = fs::metadata(&path).unwrap().permissions().mode() & 0o777;
            assert_eq!(mode, 0o600);

            fs::set_permissions(&path, fs::Permissions::from_mode(0o644)).unwrap();
            assert!(SessionFile::load(&path).is_err());
            s.save(&path).unwrap();
            assert_eq!(
                fs::metadata(&path).unwrap().permissions().mode() & 0o777,
                0o600
            );
        }

        fs::write(sub.join(".session-stale.tmp"), b"garbage").unwrap();
        let mut s2 = s.clone();
        s2.access_token.clear();
        s2.save(&path).unwrap();
        let loaded = SessionFile::load(&path).unwrap();
        assert_eq!(loaded.access_token, "");
        assert_eq!(loaded.refresh_token, s.refresh_token);
        let leftovers: Vec<_> = fs::read_dir(&sub)
            .unwrap()
            .map(|e| e.unwrap().file_name().to_string_lossy().into_owned())
            .filter(|n| n.starts_with(".session-"))
            .collect();
        assert_eq!(leftovers, vec![".session-stale.tmp".to_string()]);

        assert!(SessionFile::load(&sub).is_err());
    }

    #[test]
    fn client_url_validation() {
        assert!(SupabaseClient::new("http://example.com", "k").is_err());
        assert!(SupabaseClient::new("http://192.168.1.5:8000", "k").is_err());
        assert!(SupabaseClient::new("ftp://127.0.0.1", "k").is_err());
        assert!(SupabaseClient::new("https://example.com/", "k").is_ok());
        assert!(SupabaseClient::new("http://127.0.0.1:54321", "k").is_ok());
        assert!(SupabaseClient::new("http://localhost:54321", "k").is_ok());
        assert!(SupabaseClient::new("http://[::1]:54321", "k").is_ok());
        assert!(SupabaseClient::new("https://example.com", "").is_err());
    }

    #[tokio::test]
    async fn access_token_cached_and_refresh_rotation_persists() {
        let server = start_mock(|rec| {
            if rec.path.contains("grant_type=refresh_token") {
                (200, token_json("access-new", "refresh-rotated", "user-1"))
            } else {
                (404, "{}".into())
            }
        });
        let client = SupabaseClient::new(&server.url, "anon-public").unwrap();
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("s.json");
        let mut s = sample_session(&server.url);
        s.save(&path).unwrap();

        let cached = client.access_token(&mut s, &path).await.unwrap();
        assert_eq!(cached, "access-secret-1");
        assert_eq!(server.requests.lock().unwrap().len(), 0);

        s.expires_at = now_unix() + 30;
        let fresh = client.access_token(&mut s, &path).await.unwrap();
        assert_eq!(fresh, "access-new");
        assert_eq!(s.refresh_token, "refresh-rotated");
        assert_eq!(s.user_id, "user-1");
        assert!(s.expires_at > now_unix() + 3500);

        let on_disk = SessionFile::load(&path).unwrap();
        assert_eq!(on_disk.refresh_token, "refresh-rotated");
        assert_eq!(on_disk.access_token, "access-new");
        assert_eq!(on_disk.user_id, "user-1");

        let reqs = server.requests.lock().unwrap();
        assert_eq!(reqs.len(), 1);
        assert_eq!(reqs[0].method, "POST");
        assert_eq!(reqs[0].path, "/auth/v1/token?grant_type=refresh_token");
        assert_eq!(reqs[0].header("apikey"), Some("anon-public"));
        assert_eq!(reqs[0].json()["refresh_token"], "refresh-secret-1");
    }

    #[test]
    fn rejects_legacy_or_unknown_providers() {
        let mut value = serde_json::to_value(sample_session("https://sb.example.com")).unwrap();
        value.as_object_mut().unwrap().remove("provider");
        assert!(serde_json::from_value::<SessionFile>(value.clone()).is_err());
        value["provider"] = "unknown".into();
        assert!(serde_json::from_value::<SessionFile>(value).is_err());
    }

    #[tokio::test]
    async fn apple_refresh_preserves_provider_and_rejects_identity_switches() {
        for (id, provider, accepted) in [
            ("user-1", "apple", true),
            ("user-1", "github", false),
            ("other", "apple", false),
        ] {
            let body = token_json("at", "rt", id).replace("github", provider);
            let server = start_mock(move |_| (200, body.clone()));
            let client = SupabaseClient::new(&server.url, "anon-public").unwrap();
            let dir = tempfile::tempdir().unwrap();
            let path = dir.path().join("s.json");
            let mut session = sample_session(&server.url);
            session.provider = LoginProvider::Apple;
            session.save(&path).unwrap();
            let original = session.clone();
            let result = client.refresh(&mut session, &path).await;
            if accepted {
                result.unwrap();
                assert_eq!(session.refresh_token, "rt");
                assert_eq!(serde_json::to_value(&session).unwrap()["provider"], "apple");
            } else {
                assert_eq!(result.unwrap_err(), IDENTITY_CHANGED);
                assert_eq!(session, original);
            }
            assert_eq!(SessionFile::load(&path).unwrap(), session);
        }
    }

    #[tokio::test]
    async fn email_refresh_requires_same_verified_identity_and_persists_provider() {
        let user = serde_json::json!({
            "id": "user-1", "app_metadata": {"provider": "email"},
            "email": "user@example.com", "email_confirmed_at": "2026-01-01T00:00:00Z"
        });
        for (field, value, accepted) in [
            ("id", serde_json::json!("user-1"), true),
            ("id", serde_json::json!("other"), false),
            ("email", serde_json::Value::Null, false),
            ("email_confirmed_at", serde_json::Value::Null, false),
            (
                "app_metadata",
                serde_json::json!({"provider": "github"}),
                false,
            ),
        ] {
            let mut response: serde_json::Value =
                serde_json::from_str(&token_json("at", "rt", "user-1")).unwrap();
            response["user"] = user.clone();
            response["user"][field] = value;
            let server = start_mock(move |_| (200, response.to_string()));
            let client = SupabaseClient::new(&server.url, "anon-public").unwrap();
            let dir = tempfile::tempdir().unwrap();
            let path = dir.path().join("s.json");
            let mut session = sample_session(&server.url);
            session.provider = LoginProvider::Email;
            session.save(&path).unwrap();
            let original = session.clone();
            let result = client.refresh(&mut session, &path).await;
            if accepted {
                result.unwrap();
                assert_eq!(session.refresh_token, "rt");
                assert_eq!(serde_json::to_value(&session).unwrap()["provider"], "email");
            } else {
                assert_eq!(result.unwrap_err(), IDENTITY_CHANGED);
                assert_eq!(session, original);
            }
            assert_eq!(SessionFile::load(&path).unwrap(), session);
        }
    }

    #[tokio::test]
    async fn refresh_does_not_restore_logout_or_clobber_relogin() {
        let server = start_mock(|_| (200, token_json("at-new", "rt-new", "user-1")));
        let client = SupabaseClient::new(&server.url, "anon-public").unwrap();
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("s.json");
        let mut old = sample_session(&server.url);
        assert!(client.refresh(&mut old, &path).await.is_err());
        assert!(!path.exists());
        let mut other = old.clone();
        other.refresh_token = "different-login".into();
        other.save(&path).unwrap();
        assert!(client.refresh(&mut old, &path).await.is_err());
        assert_eq!(SessionFile::load(&path).unwrap(), other);
        assert_eq!(old.refresh_token, "refresh-secret-1");
    }

    #[tokio::test]
    async fn refresh_requires_same_github_identity() {
        for body in [
            token_json("at", "rt", "another-user"),
            token_json("at", "rt", "user-1").replace("github", "email"),
        ] {
            let server = start_mock(move |_| (200, body.clone()));
            let client = SupabaseClient::new(&server.url, "anon-public").unwrap();
            let dir = tempfile::tempdir().unwrap();
            let path = dir.path().join("s.json");
            let mut old = sample_session(&server.url);
            old.save(&path).unwrap();
            assert!(client.refresh(&mut old, &path).await.is_err());
            assert_eq!(SessionFile::load(&path).unwrap(), old);
        }
    }

    #[tokio::test]
    async fn upsert_device_headers_and_body_shape() {
        let server = start_mock(|r| {
            if r.method == "GET" {
                (200, "[]".into())
            } else {
                (201, String::new())
            }
        });
        let client = SupabaseClient::new(&server.url, "anon-public").unwrap();
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("s.json");
        let mut s = sample_session(&server.url);
        s.save(&path).unwrap();
        let dev = DeviceRow {
            id: String::new(),
            user_id: String::new(),
            cert_sha256: "ab".repeat(32),
            relay_pubkey: None,
            iroh_endpoint_id: None,
            iroh_binding_sig: None,
            iroh_key_version: None,
            name: "Desk".into(),
            platform: "macos".into(),
            endpoints: vec!["192.168.1.2:1".into()],
            space_id: "space-1".into(),
            last_seen_at: 12345,
            activity: None,
            activity_at: None,
            revoked_at: None,
            created_at: 0,
        };
        client.upsert_device(&mut s, &path, &dev).await.unwrap();
        {
            let reqs = server.requests.lock().unwrap();
            assert_eq!(reqs.len(), 1);
            let r = &reqs[0];
            assert_eq!(r.method, "POST");
            assert!(r.path.contains("/rest/v1/devices"));
            assert!(r.path.contains("on_conflict=user_id,cert_sha256"));
            assert_eq!(r.header("apikey"), Some("anon-public"));
            assert_eq!(r.header("Authorization"), Some("Bearer access-secret-1"));
            assert_eq!(
                r.header("Prefer"),
                Some("resolution=merge-duplicates,return=minimal")
            );
            let body = r.json();
            assert_eq!(body["user_id"], "user-1");
            assert_eq!(body["last_seen_at"], 12345);
            assert!(body.get("id").is_none());
            assert!(body.get("created_at").is_none());
            assert!(body.get("iroh_endpoint_id").is_none());
            assert!(body.get("iroh_key_version").is_none());
            assert!(body.get("iroh_binding_sig").is_none());
        }
        let listed = client.list_devices(&mut s, &path).await.unwrap();
        assert!(listed.is_empty() || listed[0].cert_sha256 == dev.cert_sha256);
    }

    #[tokio::test]
    async fn publishes_only_iroh_binding_to_active_row() {
        let server = start_mock(|req| {
            if req.path.contains("id=eq.device-a&") {
                (200, r#"[{"id":"device-a"}]"#.into())
            } else {
                (200, "[]".into())
            }
        });
        let client = SupabaseClient::new(&server.url, "anon-public").unwrap();
        let mut session = sample_session(&server.url);
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("s.json");
        let key = onagents_mail::Identity::load_or_create(&dir.path().join("key")).unwrap();
        let endpoint = iroh::SecretKey::from_bytes(&[1; 32]).public().to_string();
        for name in ["device-a", "removed"] {
            let mut row = DeviceRow {
                id: name.into(),
                user_id: session.user_id.clone(),
                cert_sha256: key.fingerprint(),
                ..Default::default()
            };
            iroh_directory::bind(&mut row, &endpoint, 1, |route, data, exp| {
                key.sign(route, data, exp)
            })
            .unwrap();
            let result = client.publish_iroh(&mut session, &path, &row).await;
            assert_eq!(result.is_ok(), name == "device-a");
        }
        let requests = server.requests.lock().unwrap();
        let req = &requests[0];
        assert_eq!(req.method, "PATCH");
        assert!(req
            .path
            .contains(&format!("cert_sha256=eq.{}", key.fingerprint())));
        assert!(req.path.contains("revoked_at=is.null"));
        assert_eq!(req.json().as_object().unwrap().len(), 3);
        assert_eq!(req.json()["iroh_endpoint_id"], endpoint);
    }

    #[tokio::test]
    async fn invites_and_signals_endpoints() {
        let server = start_mock(|rec| match (rec.method.as_str(), rec.path.as_str()) {
            ("POST", p) if p.starts_with("/rest/v1/pairing_invites") => (201, String::new()),
            ("GET", p) if p.starts_with("/rest/v1/pairing_invites") => {
                let now = now_unix();
                let rows = serde_json::json!([
                    {"id":"inv-1","code":"c1","expires_at":now + 600},
                    {"id":"expired","expires_at":now},
                    {"id":"used","expires_at":now + 600,"consumed_at":now}
                ]);
                (200, rows.to_string())
            }
            ("PATCH", p) if p.starts_with("/rest/v1/pairing_invites") => (200, String::new()),
            ("POST", p) if p.starts_with("/rest/v1/punch_signals") => (201, String::new()),
            ("GET", p) if p.starts_with("/rest/v1/punch_signals") => (
                200,
                format!(
                    "[{{\"id\":3,\"kind\":\"punch\",\"body\":{{}},\"expires_at\":{}}}]",
                    now_unix() + 60
                ),
            ),
            ("DELETE", p) if p.starts_with("/rest/v1/punch_signals") => (204, String::new()),
            _ => (404, "{}".into()),
        });
        let client = SupabaseClient::new(&server.url, "anon-public").unwrap();
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("s.json");
        let mut s = sample_session(&server.url);

        let inv = InviteRow {
            id: String::new(),
            user_id: String::new(),
            manager_host_id: "m".repeat(64),
            space_id: "space-9".into(),
            code: "123456".into(),
            expires_at: now_unix() + 600,
            consumed_at: None,
            created_at: 0,
        };
        client.publish_invite(&mut s, &path, &inv).await.unwrap();
        let before_list = now_unix();
        let invites = client.list_invites(&mut s, &path).await.unwrap();
        let after_list = now_unix();
        assert_eq!(invites.len(), 1);
        assert_eq!(invites[0].id, "inv-1");
        client.consume_invite(&mut s, &path, "inv-1").await.unwrap();

        assert!(client
            .send_signal(
                &mut s,
                &path,
                "bad",
                &"b".repeat(64),
                "punch",
                serde_json::json!({}),
                30
            )
            .await
            .is_err());
        assert!(client
            .send_signal(
                &mut s,
                &path,
                &"a".repeat(64),
                &"b".repeat(64),
                "",
                serde_json::json!({}),
                30
            )
            .await
            .is_err());

        let from = "a".repeat(64);
        let to = "b".repeat(64);
        client
            .send_signal(
                &mut s,
                &path,
                &from,
                &to,
                "punch",
                serde_json::json!({"x":1}),
                30,
            )
            .await
            .unwrap();
        let sigs = client.poll_signals(&mut s, &path, &to).await.unwrap();
        assert_eq!(sigs.len(), 1);
        assert_eq!(sigs[0].id, 3);

        let before = server.requests.lock().unwrap().len();
        client.delete_signals(&mut s, &path, &[]).await.unwrap();
        assert!(client.delete_signals(&mut s, &path, &[0]).await.is_err());
        assert!(client.delete_signals(&mut s, &path, &[-2]).await.is_err());
        assert_eq!(server.requests.lock().unwrap().len(), before);
        client.delete_signals(&mut s, &path, &[3, 7]).await.unwrap();

        let reqs = server.requests.lock().unwrap();
        let pub_inv = reqs
            .iter()
            .find(|r| r.method == "POST" && r.path.starts_with("/rest/v1/pairing_invites"))
            .unwrap();
        assert_eq!(pub_inv.header("Prefer"), Some("return=minimal"));
        assert_eq!(pub_inv.json()["user_id"], "user-1");
        assert!(pub_inv.json().get("consumed_at").is_none());
        let get_inv = reqs
            .iter()
            .find(|r| r.method == "GET" && r.path.starts_with("/rest/v1/pairing_invites"))
            .unwrap();
        assert!(get_inv.path.contains("consumed_at=is.null"));
        let cutoff = get_inv
            .path
            .split('&')
            .find_map(|param| param.strip_prefix("expires_at=gt."))
            .unwrap()
            .parse::<i64>()
            .unwrap();
        assert!((before_list..=after_list).contains(&cutoff));

        let patch = reqs.iter().find(|r| r.method == "PATCH").unwrap();
        assert!(patch.path.contains("id=eq.inv-1"));
        assert!(patch.json()["consumed_at"].as_i64().unwrap() > 0);

        let post_sig = reqs
            .iter()
            .find(|r| r.method == "POST" && r.path.starts_with("/rest/v1/punch_signals"))
            .unwrap();
        assert_eq!(post_sig.json()["from_cert"], from);
        assert_eq!(post_sig.json()["user_id"], "user-1");
        assert!(post_sig.json().get("id").is_none());

        let get_sig = reqs
            .iter()
            .find(|r| r.method == "GET" && r.path.starts_with("/rest/v1/punch_signals"))
            .unwrap();
        assert!(get_sig.path.contains(&format!("to_cert=eq.{to}")));
        assert!(get_sig.path.contains("expires_at=gt."));
        assert!(get_sig.path.contains("order=id.asc"));

        let del = reqs.iter().find(|r| r.method == "DELETE").unwrap();
        assert!(del.path.contains("id=in.(3,7)"));
        assert_eq!(del.header("Prefer"), Some("return=minimal"));
    }

    #[tokio::test]
    async fn errors_redact_tokens_and_refresh_failure_preserves_file() {
        let server = start_mock(|rec| {
            if rec.path.contains("grant_type=refresh_token") {
                (401, "{\"message\":\"bad refresh\"}".into())
            } else {
                (403, "{\"message\":\"rls denied\"}".into())
            }
        });
        let client = SupabaseClient::new(&server.url, "anon-public").unwrap();
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("s.json");
        let mut s = sample_session(&server.url);
        s.save(&path).unwrap();

        s.expires_at = now_unix() - 5;
        let err = client.access_token(&mut s, &path).await.unwrap_err();
        assert!(err.contains("401"), "{err}");
        assert!(!err.contains("refresh-secret-1"));
        assert!(!err.contains("access-secret-1"));
        assert_eq!(
            SessionFile::load(&path).unwrap().refresh_token,
            "refresh-secret-1"
        );

        s.expires_at = now_unix() + 3600;
        let dev = DeviceRow {
            cert_sha256: "ab".repeat(32),
            name: "Desk".into(),
            platform: "macos".into(),
            ..Default::default()
        };
        let err = client.upsert_device(&mut s, &path, &dev).await.unwrap_err();
        assert!(err.contains("403"), "{err}");
        assert!(!err.contains("access-secret-1"));
        assert!(!err.contains("anon-public"));
    }

    fn invite(id: &str, mgr: &str, code: &str, created: i64, expires: i64) -> InviteRow {
        InviteRow {
            id: id.into(),
            user_id: String::new(),
            manager_host_id: mgr.into(),
            space_id: "sp".into(),
            code: code.into(),
            expires_at: expires,
            consumed_at: None,
            created_at: created,
        }
    }

    #[test]
    fn planner_rules_and_priorities() {
        let local = "self-host";
        let now = 10_000;
        let owned: BTreeSet<String> = ["owned-cert".to_string(), "peer2".to_string()]
            .into_iter()
            .collect();
        let empty_owned = BTreeSet::new();
        let invites = vec![
            invite("i1", "mgrA", "code-old", 100, now + 100),
            invite("i2", "mgrB", "code-new", 200, now + 100),
            invite("i3", local, "code-self", 300, now + 100),
            invite("i4", "mgrC", "code-expired", 400, now - 1),
            invite("i5", "mgrD", "", 500, now + 100),
        ];

        let base = PairContext {
            role: HostRole::Standalone,
            paused: false,
            joining_in_progress: false,
            offer_waiting_for_peer: false,
            local_host_id: local,
            auto_join: true,
            auto_invite: false,
            needs_invite: false,
            pending_candidate_id: None,
            owned_certs: &owned,
            available_invites: &invites,
            now_epoch: now,
        };
        assert_eq!(
            plan_auto_pair(&base),
            Some(PairAction::Join("code-new".into()))
        );

        let mut c = base;
        c.paused = true;
        assert_eq!(plan_auto_pair(&c), None);
        c.paused = false;
        c.role = HostRole::Participant;
        c.pending_candidate_id = Some("owned-cert");
        c.auto_invite = true;
        c.needs_invite = true;
        assert_eq!(plan_auto_pair(&c), None);

        c = base;
        c.joining_in_progress = true;
        assert_eq!(plan_auto_pair(&c), None);

        c = base;
        c.role = HostRole::Manager;
        c.auto_join = false;
        c.auto_invite = true;
        c.needs_invite = true;
        assert_eq!(plan_auto_pair(&c), Some(PairAction::CreateInvite));

        let mgr = c;
        c.needs_invite = false;
        assert_eq!(plan_auto_pair(&c), None);
        c = mgr;
        c.auto_invite = false;
        assert_eq!(plan_auto_pair(&c), None);
        c = mgr;
        c.offer_waiting_for_peer = true;
        assert_eq!(plan_auto_pair(&c), None);
        c = mgr;
        c.joining_in_progress = true;
        assert_eq!(plan_auto_pair(&c), None);

        c = mgr;
        c.pending_candidate_id = Some("owned-cert");
        assert_eq!(
            plan_auto_pair(&c),
            Some(PairAction::Confirm("owned-cert".into()))
        );
        c.pending_candidate_id = Some("stranger-cert");
        assert_eq!(plan_auto_pair(&c), None);
        c.pending_candidate_id = Some("owned-cert");
        c.owned_certs = &empty_owned;
        assert_eq!(plan_auto_pair(&c), None);
        c = mgr;
        c.pending_candidate_id = Some(local);
        assert_eq!(plan_auto_pair(&c), None);

        let tie = vec![
            invite("b", "mgrA", "code-b", 200, now + 50),
            invite("a", "mgrA", "code-a", 200, now + 50),
        ];
        let mut tie_ctx = base;
        tie_ctx.available_invites = &tie;
        assert_eq!(
            plan_auto_pair(&tie_ctx),
            Some(PairAction::Join("code-a".into()))
        );
    }
}
