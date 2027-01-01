use super::groups::GroupDirectory;
use super::*;

pub(crate) fn initialize(conn: &Connection) -> Result<(), String> {
    conn.execute_batch(
        "CREATE TABLE IF NOT EXISTS agent_tool_policy(
            owner TEXT NOT NULL, agent_id TEXT NOT NULL,
            enabled INTEGER NOT NULL DEFAULT 0,
            allow_shell INTEGER NOT NULL DEFAULT 0,
            allow_write INTEGER NOT NULL DEFAULT 0,
            root_dir TEXT NOT NULL DEFAULT '',
            target_device_id TEXT NOT NULL DEFAULT '',
            revision INTEGER NOT NULL DEFAULT 1,
            mode INTEGER NOT NULL DEFAULT 0,
            PRIMARY KEY(owner, agent_id));
         CREATE TABLE IF NOT EXISTS device_tool_permission(
            owner TEXT PRIMARY KEY,
            allow_remote INTEGER NOT NULL DEFAULT 0,
            allow_shell INTEGER NOT NULL DEFAULT 0,
            allow_write INTEGER NOT NULL DEFAULT 0,
            root_dir TEXT NOT NULL DEFAULT '');",
    )
    .map_err(db)?;
    let has_mode: bool = conn
        .query_row(
            "SELECT EXISTS(SELECT 1 FROM pragma_table_info('agent_tool_policy') WHERE name='mode')",
            [],
            |r| r.get(0),
        )
        .map_err(db)?;
    if !has_mode {
        conn.execute(
            "ALTER TABLE agent_tool_policy ADD COLUMN mode INTEGER NOT NULL DEFAULT 0",
            [],
        )
        .map_err(db)?;
    }
    Ok(())
}

fn root_ok(s: &str) -> Result<(), String> {
    if s.len() > 4096 || s.contains('\0') || s.chars().any(|c| c.is_control()) {
        return Err("工具目录路径无效或超过 4096 字节。".into());
    }
    Ok(())
}

fn target_ok(s: &str) -> Result<(), String> {
    if s.is_empty() {
        return Ok(());
    }
    if s.len() > 64
        || !s
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_'))
    {
        return Err("目标执行设备标识无效。".into());
    }
    Ok(())
}

pub(crate) fn policy_for_agent(
    conn: &Connection,
    owner: &str,
    agent_id: &str,
) -> Result<AgentToolPolicy, String> {
    let saved = conn.query_row(
        "SELECT enabled,allow_shell,allow_write,root_dir,target_device_id,mode FROM agent_tool_policy WHERE owner=? AND agent_id=?",
        params![owner, agent_id],
        |r| {
            Ok(AgentToolPolicy {
                enabled: r.get::<_, i64>(0)? != 0,
                allow_shell: r.get::<_, i64>(1)? != 0,
                allow_write: r.get::<_, i64>(2)? != 0,
                root_dir: r.get(3)?,
                target_device_id: r.get(4)?,
                mode: r.get(5)?,
            })
        },
    )
    .optional()
    .map_err(db)?;
    let Some(mut policy) = saved else {
        return Ok(AgentToolPolicy {
            enabled: true,
            mode: AgentToolMode::Auto as i32,
            ..Default::default()
        });
    };
    match AgentToolMode::try_from(policy.mode).map_err(|_| INVALID)? {
        AgentToolMode::Unspecified => {
            // Preserve explicit opt-outs and existing per-operation grants.
            policy.mode = if policy.enabled {
                AgentToolMode::Auto
            } else {
                AgentToolMode::Ask
            } as i32;
        }
        // ASK is persisted only for enabled policies. Explicitly disabled
        // agents use Unspecified + enabled=false, including after ASK.
        AgentToolMode::Ask => policy.enabled = true,
        AgentToolMode::Full if !policy.allow_shell || !policy.allow_write => {
            // An older writer can revoke a grant without updating the mode.
            policy.mode = AgentToolMode::Auto as i32;
        }
        _ => {}
    }
    if !policy.enabled || policy.mode() == AgentToolMode::Ask {
        policy.allow_shell = false;
        policy.allow_write = false;
    }
    Ok(policy)
}

pub(crate) fn permission_for(
    conn: &Connection,
    owner: &str,
) -> Result<DeviceToolPermission, String> {
    conn.query_row(
        "SELECT allow_remote,allow_shell,allow_write,root_dir FROM device_tool_permission WHERE owner=?",
        params![owner],
        |r| {
            Ok(DeviceToolPermission {
                allow_remote: r.get::<_, i64>(0)? != 0,
                allow_shell: r.get::<_, i64>(1)? != 0,
                allow_write: r.get::<_, i64>(2)? != 0,
                root_dir: r.get(3)?,
            })
        },
    )
    .optional()
    .map_err(db)
    .map(|p| p.unwrap_or_default())
}

pub(crate) fn user_command(
    tx: &Connection,
    cmd: &ConversationCommand,
    directory: &GroupDirectory,
) -> Result<(), String> {
    match cmd.action() {
        ConversationAction::SaveAgentToolPolicy => {
            let policy = cmd.tool_policy.as_ref().ok_or(INVALID)?;
            let Some(agent_id) = cmd.thread.strip_prefix("agent/") else {
                return Err("基础工具策略只能配置在本机智能体上。".into());
            };
            if agent_id.is_empty() || !key(agent_id) {
                return Err(INVALID.into());
            }
            let _: ChatAgent = record(tx, &cmd.owner, &cmd.thread)?;
            root_ok(&policy.root_dir)?;
            target_ok(&policy.target_device_id)?;
            let target = if policy.target_device_id == directory.local {
                ""
            } else {
                &policy.target_device_id
            };
            if !target.is_empty()
                && !directory.devices.is_empty()
                && !directory.devices.contains(target)
            {
                return Err("所选工具执行设备不在当前账号设备目录中。".into());
            }
            let requested = AgentToolMode::try_from(policy.mode).map_err(|_| INVALID)?;
            let mode = match (policy.enabled, requested) {
                (false, _) => AgentToolMode::Unspecified,
                (true, AgentToolMode::Unspecified) => AgentToolMode::Auto,
                (true, mode) => mode,
            };
            // Older Hosts do not know how to wait for a decision. Make ASK
            // look disabled to them, never silently executable.
            let (enabled, shell, write) = match mode {
                AgentToolMode::Ask | AgentToolMode::Unspecified => (false, false, false),
                AgentToolMode::Auto => (true, policy.allow_shell, policy.allow_write),
                AgentToolMode::Full => (true, true, true),
            };
            tx.execute(
                "INSERT INTO agent_tool_policy(owner,agent_id,enabled,allow_shell,allow_write,root_dir,target_device_id,mode,revision)
                 VALUES(?,?,?,?,?,?,?,?,1)
                 ON CONFLICT(owner,agent_id) DO UPDATE SET enabled=excluded.enabled, allow_shell=excluded.allow_shell,
                    allow_write=excluded.allow_write, root_dir=excluded.root_dir, target_device_id=excluded.target_device_id,
                    mode=excluded.mode, revision=agent_tool_policy.revision+1",
                params![cmd.owner, agent_id, enabled, shell, write, policy.root_dir, target, mode as i32],
            )
            .map_err(db)?;
            Ok(())
        }
        ConversationAction::SetDeviceToolPermission => {
            let perm = cmd.tool_permission.as_ref().ok_or(INVALID)?;
            root_ok(&perm.root_dir)?;
            if !cmd.thread.is_empty() {
                return Err(INVALID.into());
            }
            tx.execute(
                "INSERT INTO device_tool_permission(owner,allow_remote,allow_shell,allow_write,root_dir)
                 VALUES(?,?,?,?,?)
                 ON CONFLICT(owner) DO UPDATE SET allow_remote=excluded.allow_remote,
                    allow_shell=excluded.allow_shell, allow_write=excluded.allow_write, root_dir=excluded.root_dir",
                params![cmd.owner, perm.allow_remote as i64, perm.allow_shell as i64, perm.allow_write as i64, perm.root_dir],
            )
            .map_err(db)?;
            Ok(())
        }
        _ => Err(INVALID.into()),
    }
}

pub(crate) fn enqueue_envelope(
    conn: &Connection,
    owner: &str,
    peer: &str,
    body: &[u8],
) -> Result<(), String> {
    if body.len() > 96 * 1024 || !key(owner) || !key(peer) {
        return Err(INVALID.into());
    }
    let request: String = conn
        .query_row("SELECT lower(hex(randomblob(16)))", [], |r| r.get(0))
        .map_err(db)?;
    super::remote::enqueue(conn, owner, peer, &request, crate::AGENT_TOOL_KIND, body)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn apply(
        db: &mut ConversationStore,
        n: u32,
        cmd: &ConversationCommand,
        dir: &GroupDirectory,
    ) -> Result<Option<ChatJob>, String> {
        db.apply_with_directory(cmd, &format!("cmd-{n}"), &[n as u8; 32], true, dir)
    }

    fn seed_agent(db: &mut ConversationStore, id: &str) {
        let cmd = ConversationCommand {
            owner: "user-a".into(),
            action: ConversationAction::SaveAgent as i32,
            thread: format!("agent/{id}"),
            agent: Some(ChatAgent {
                id: id.into(),
                role: "编辑".into(),
                style: "auto".into(),
                member: Some(Member {
                    name: "阿墨".into(),
                    instructions: "校对".into(),
                    avatar: 1,
                }),
                ..Default::default()
            }),
            ..Default::default()
        };
        apply(db, 1, &cmd, &GroupDirectory::default()).unwrap();
    }

    #[test]
    fn policy_defaults_to_auto_and_remote_access_stays_off_until_granted() {
        let mut db = ConversationStore::open(Path::new(":memory:")).unwrap();
        seed_agent(&mut db, "a1");
        let view = db.view("user-a", "agent/a1", 0).unwrap();
        let tp = view.tool_policy.unwrap();
        assert_eq!(tp.mode(), AgentToolMode::Auto);
        assert!(tp.enabled && !tp.allow_shell && !tp.allow_write && tp.root_dir.is_empty());
        let perm = view.tool_permission.unwrap();
        assert!(!perm.allow_remote && !perm.allow_shell && !perm.allow_write);

        let dir = GroupDirectory {
            local: "dev-local".into(),
            devices: ["dev-local".to_string(), "dev-win".to_string()]
                .into_iter()
                .collect(),
            ..Default::default()
        };
        let save = ConversationCommand {
            owner: "user-a".into(),
            action: ConversationAction::SaveAgentToolPolicy as i32,
            thread: "agent/a1".into(),
            tool_policy: Some(AgentToolPolicy {
                enabled: true,
                allow_shell: true,
                allow_write: true,
                root_dir: "/tmp/work".into(),
                target_device_id: "dev-win".into(),
                ..Default::default()
            }),
            ..Default::default()
        };
        apply(&mut db, 2, &save, &dir).unwrap();
        assert!(apply(&mut db, 2, &save, &dir).unwrap().is_none());
        let got = db.tool_policy_for("user-a", "a1").unwrap();
        assert_eq!(got.mode(), AgentToolMode::Auto);
        assert!(
            got.enabled && got.allow_shell && got.allow_write && got.target_device_id == "dev-win"
        );
        assert!(
            db.view("user-a", "agent/a1", 0)
                .unwrap()
                .tool_policy
                .unwrap()
                .enabled
        );

        let mut local_target = save.clone();
        local_target.tool_policy.as_mut().unwrap().target_device_id = "dev-local".into();
        apply(&mut db, 3, &local_target, &dir).unwrap();
        assert!(db
            .tool_policy_for("user-a", "a1")
            .unwrap()
            .target_device_id
            .is_empty());

        let perm_cmd = ConversationCommand {
            owner: "user-a".into(),
            action: ConversationAction::SetDeviceToolPermission as i32,
            thread: "".into(),
            tool_permission: Some(DeviceToolPermission {
                allow_remote: true,
                allow_shell: true,
                allow_write: false,
                root_dir: "/tmp/device-root".into(),
            }),
            ..Default::default()
        };
        apply(&mut db, 4, &perm_cmd, &dir).unwrap();
        let p = db.device_tool_permission("user-a").unwrap();
        assert!(
            p.allow_remote && p.allow_shell && !p.allow_write && p.root_dir == "/tmp/device-root"
        );
        assert!(
            db.view("user-a", "", 0)
                .unwrap()
                .tool_permission
                .unwrap()
                .allow_remote
        );
    }

    #[test]
    fn legacy_policy_migration_keeps_opt_out_and_individual_grants() {
        let conn = Connection::open_in_memory().unwrap();
        conn.execute_batch(
            "CREATE TABLE agent_tool_policy(
                owner TEXT, agent_id TEXT, enabled INTEGER, allow_shell INTEGER,
                allow_write INTEGER, root_dir TEXT, target_device_id TEXT, revision INTEGER,
                PRIMARY KEY(owner, agent_id));
             INSERT INTO agent_tool_policy VALUES('a','one',0,1,1,'/old','',1);
             INSERT INTO agent_tool_policy VALUES('b','one',1,1,0,'/work','dev',3);",
        )
        .unwrap();
        initialize(&conn).unwrap();
        initialize(&conn).unwrap();
        let off = policy_for_agent(&conn, "a", "one").unwrap();
        assert!(!off.enabled && !off.allow_shell && !off.allow_write);
        assert_eq!(off.mode(), AgentToolMode::Ask);
        assert_eq!(off.root_dir, "/old");
        let kept = policy_for_agent(&conn, "b", "one").unwrap();
        assert!(kept.enabled && kept.allow_shell && !kept.allow_write);
        assert_eq!(kept.mode(), AgentToolMode::Auto);
        assert_eq!(kept.target_device_id, "dev");
        assert_eq!(kept.root_dir, "/work");
    }

    #[test]
    fn explicitly_disabling_ask_keeps_the_agent_off_after_reopen() {
        let tmp = tempfile::tempdir().unwrap();
        let path = tmp.path().join("conversations.sqlite3");
        let mut db = ConversationStore::open(&path).unwrap();
        seed_agent(&mut db, "a1");
        for (n, enabled) in [(2, true), (3, false)] {
            let cmd = ConversationCommand {
                owner: "user-a".into(),
                action: ConversationAction::SaveAgentToolPolicy as i32,
                thread: "agent/a1".into(),
                tool_policy: Some(AgentToolPolicy {
                    enabled,
                    mode: AgentToolMode::Ask as i32,
                    ..Default::default()
                }),
                ..Default::default()
            };
            apply(&mut db, n, &cmd, &GroupDirectory::default()).unwrap();
            drop(db);
            db = ConversationStore::open(&path).unwrap();
            let saved = db.tool_policy_for("user-a", "a1").unwrap();
            assert_eq!(saved.mode(), AgentToolMode::Ask);
            assert_eq!(saved.enabled, enabled);
            assert!(!saved.allow_shell && !saved.allow_write);
        }
    }

    #[test]
    fn saves_all_three_modes_without_leaking_grants_and_rejects_unknown_modes() {
        let mut db = ConversationStore::open(Path::new(":memory:")).unwrap();
        seed_agent(&mut db, "a1");
        let dir = GroupDirectory::default();
        let mut cmd = ConversationCommand {
            owner: "user-a".into(),
            action: ConversationAction::SaveAgentToolPolicy as i32,
            thread: "agent/a1".into(),
            ..Default::default()
        };
        for (mode, grants, expected) in [
            (AgentToolMode::Full, (false, false), (true, true)),
            (AgentToolMode::Ask, (true, true), (false, false)),
            (AgentToolMode::Auto, (false, true), (false, true)),
        ] {
            cmd.tool_policy = Some(AgentToolPolicy {
                enabled: true,
                mode: mode as i32,
                allow_shell: grants.0,
                allow_write: grants.1,
                ..Default::default()
            });
            apply(&mut db, 20 + mode as u32, &cmd, &dir).unwrap();
            let saved = db
                .view("user-a", "agent/a1", 0)
                .unwrap()
                .tool_policy
                .unwrap();
            assert!(saved.enabled);
            assert_eq!(saved.mode(), mode);
            assert_eq!((saved.allow_shell, saved.allow_write), expected);
            let legacy_enabled: bool = db
                .conn
                .query_row(
                    "SELECT enabled FROM agent_tool_policy WHERE owner='user-a' AND agent_id='a1'",
                    [],
                    |row| row.get(0),
                )
                .unwrap();
            assert_eq!(legacy_enabled, mode != AgentToolMode::Ask);
        }
        cmd.tool_policy.as_mut().unwrap().mode = 91;
        assert!(apply(&mut db, 30, &cmd, &dir).is_err());
        assert_eq!(
            db.tool_policy_for("user-a", "a1").unwrap().mode(),
            AgentToolMode::Auto
        );
        cmd.tool_policy = None;
        cmd.action = ConversationAction::DecideAgentTool as i32;
        assert!(apply(&mut db, 31, &cmd, &dir).is_err());
        cmd.action = ConversationAction::ReadChat as i32;
        cmd.approve_tool = true;
        assert!(apply(&mut db, 32, &cmd, &dir).is_err());
        cmd.approve_tool = false;
        cmd.tool_approval_id = "pending".into();
        assert!(apply(&mut db, 33, &cmd, &dir).is_err());
    }

    #[test]
    fn rejects_bad_threads_mixed_fields_unknown_devices_and_control_paths() {
        let mut db = ConversationStore::open(Path::new(":memory:")).unwrap();
        seed_agent(&mut db, "a1");
        let dir = GroupDirectory {
            local: "dev-local".into(),
            devices: ["dev-local".to_string()].into_iter().collect(),
            ..Default::default()
        };
        let mut cmd = ConversationCommand {
            owner: "user-a".into(),
            action: ConversationAction::SaveAgentToolPolicy as i32,
            thread: "group/g1".into(),
            tool_policy: Some(AgentToolPolicy {
                enabled: true,
                ..Default::default()
            }),
            ..Default::default()
        };
        assert!(apply(&mut db, 10, &cmd, &dir).is_err());

        cmd.thread = "agent/a1".into();
        cmd.tool_permission = Some(DeviceToolPermission::default());
        assert!(apply(&mut db, 11, &cmd, &dir).is_err());
        cmd.tool_permission = None;

        cmd.tool_policy.as_mut().unwrap().root_dir = "/tmp/bad\0root".into();
        assert!(apply(&mut db, 12, &cmd, &dir).is_err());

        cmd.tool_policy.as_mut().unwrap().root_dir = "/tmp/ok".into();
        cmd.tool_policy.as_mut().unwrap().target_device_id = "unknown-dev".into();
        assert!(apply(&mut db, 13, &cmd, &dir).is_err());

        let bad_perm = ConversationCommand {
            owner: "user-a".into(),
            action: ConversationAction::SetDeviceToolPermission as i32,
            thread: "agent/a1".into(),
            tool_permission: Some(DeviceToolPermission {
                allow_remote: true,
                ..Default::default()
            }),
            ..Default::default()
        };
        assert!(apply(&mut db, 14, &bad_perm, &dir).is_err());
        assert!(!db.device_tool_permission("user-a").unwrap().allow_remote);
    }
}
