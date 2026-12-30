//! The local profile belongs to the installation's workspace. It is never a
//! destination supplied by the model or an authority to run a remote task.
use super::*;

// Use the sharing name from System Settings, not a DNS label or login.
#[cfg(target_os = "macos")]
pub(super) fn system_name() -> Option<String> {
    use core_foundation::{base::TCFType, string::CFString};
    use std::ptr::null_mut;
    use system_configuration_sys::dynamic_store_copy_specific::SCDynamicStoreCopyComputerName;

    // SAFETY: Both arguments are optional. Copy gives us one retained CFString
    // on success. The create-rule wrapper releases it, including on return.
    unsafe {
        let name = SCDynamicStoreCopyComputerName(null_mut(), null_mut());
        (!name.is_null()).then(|| CFString::wrap_under_create_rule(name).to_string())
    }
}

#[cfg(not(target_os = "macos"))]
pub(super) fn system_name() -> Option<String> {
    None
}

fn display_name(raw: &str) -> Option<String> {
    let name: String = raw.trim().chars().take(32).collect();
    let name = name.trim_end();
    onagents_core::device::valid_name(name).then(|| name.to_owned())
}

pub(super) fn ensure(conn: &Connection, system_name: Option<&str>) -> Result<(), String> {
    let prefix = if cfg!(any(
        target_os = "android",
        target_os = "ios",
        target_env = "ohos"
    )) {
        "移动设备 "
    } else {
        "工作站 "
    };
    let name = system_name.and_then(display_name);
    let tx = conn.unchecked_transaction().map_err(db)?;
    tx.execute_batch(
        "CREATE TABLE IF NOT EXISTS local_device(
             slot INTEGER PRIMARY KEY CHECK(slot=1),
             id TEXT NOT NULL, name TEXT NOT NULL, revision INTEGER NOT NULL,
             system_revision INTEGER NOT NULL DEFAULT 0
         );",
    )
    .map_err(db)?;
    let migrated: bool = tx.query_row(
        "SELECT EXISTS(SELECT 1 FROM pragma_table_info('local_device') WHERE name='system_revision')",
        [], |row| row.get(0),
    ).map_err(db)?;
    if !migrated {
        // The old generator always used four uppercase hex digits. Renaming,
        // even to a name that looks automatic, increments the revision.
        tx.execute_batch(
            "ALTER TABLE local_device ADD COLUMN system_revision INTEGER NOT NULL DEFAULT 0;
             UPDATE local_device SET system_revision=1 WHERE revision=1 AND (
                name GLOB '工作站 [A-F0-9][A-F0-9][A-F0-9][A-F0-9]' OR
                name GLOB '移动设备 [A-F0-9][A-F0-9][A-F0-9][A-F0-9]'
             );",
        )
        .map_err(db)?;
    }
    tx.execute(
        "INSERT OR IGNORE INTO local_device(slot,id,name,revision,system_revision)
         VALUES(1,lower(hex(randomblob(16))),coalesce(?1,?2 || hex(randomblob(2))),1,1);",
        params![name, prefix],
    )
    .map_err(db)?;
    // Older clients still increment revision on manual edits. Never replace
    // those names, even after a downgrade followed by an upgrade.
    if let Some(name) = name {
        tx.execute(
            "UPDATE local_device SET name=?1,revision=revision+1,system_revision=revision+1
             WHERE slot=1 AND revision=system_revision AND revision<4294967295 AND name<>?1",
            [name],
        )
        .map_err(db)?;
    }
    tx.commit().map_err(db)
}

pub(super) fn profile(conn: &Connection) -> Result<DeviceProfile, String> {
    let (id, name, revision): (String, String, u32) = conn
        .query_row(
            "SELECT id,name,revision FROM local_device WHERE slot=1",
            [],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
        )
        .map_err(db)?;
    if id.len() != 32 || !id.bytes().all(|b| b.is_ascii_hexdigit()) {
        return Err(DB.into());
    }
    let platform = match std::env::consts::OS {
        _ if cfg!(target_env = "ohos") => "HarmonyOS",
        "linux" => "Linux",
        "android" => "Android",
        "ios" => "iOS",
        "macos" => "macOS",
        "windows" => "Windows",
        other => other,
    };
    let name = if name.is_empty() {
        format!("{platform} 工作站")
    } else {
        name
    };
    Ok(DeviceProfile {
        id,
        name,
        platform: platform.into(),
        architecture: std::env::consts::ARCH.into(),
        revision,
    })
}

pub(super) fn rename(conn: &Connection, id: &str, revision: u32, name: &str) -> Result<(), String> {
    if !onagents_core::device::valid_name(name) || revision == u32::MAX {
        return Err("设备名称或版本无效。".into());
    }
    let changed = conn.execute(
        "UPDATE local_device SET name=?,revision=revision+1,system_revision=0 WHERE slot=1 AND id=? AND revision=?",
        params![name,id,revision]).map_err(db)?;
    if changed != 1 {
        return Err("设备信息已变化，请刷新后重试。".into());
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn db() -> Connection {
        Connection::open_in_memory().unwrap()
    }

    fn legacy(name: &str, revision: i64) -> Connection {
        let c = db();
        c.execute_batch("CREATE TABLE local_device (slot INTEGER PRIMARY KEY CHECK(slot=1), id TEXT NOT NULL, name TEXT NOT NULL, revision INTEGER NOT NULL);").unwrap();
        c.execute(
            "INSERT INTO local_device VALUES (1,'0123456789abcdef0123456789abcdef',?1,?2)",
            params![name, revision],
        )
        .unwrap();
        c
    }

    #[test]
    fn display_name_trim_len_invalid() {
        assert_eq!(display_name("  MacBook  ").as_deref(), Some("MacBook"));
        let raw = "界".repeat(40);
        let out = display_name(&raw).unwrap();
        assert_eq!(out.chars().count(), 32);
        assert!(raw.starts_with(&out));
        assert_eq!(display_name("a\u{202e}b"), None);
        assert_eq!(display_name("a\nb"), None);
        assert_eq!(display_name(" \t "), None);
        let c = db();
        ensure(&c, Some("x\u{202e}y")).unwrap();
        let generated = profile(&c).unwrap();
        assert!(onagents_core::device::valid_name(&generated.name));
        ensure(&c, None).unwrap();
        assert_eq!(profile(&c).unwrap(), generated);
        ensure(&c, Some("可用名称")).unwrap();
        let recovered = profile(&c).unwrap();
        assert_eq!(recovered.id, generated.id);
        assert_eq!(
            (recovered.name.as_str(), recovered.revision),
            ("可用名称", 2)
        );
    }

    #[test]
    fn ensure_idempotent_keeps_id() {
        let c = db();
        ensure(&c, Some(" Alpha ")).unwrap();
        let a = profile(&c).unwrap();
        assert_eq!((a.name.as_str(), a.revision), ("Alpha", 1));
        assert!(!a.id.is_empty());
        ensure(&c, Some("Alpha")).unwrap();
        let b = profile(&c).unwrap();
        assert_eq!(
            (b.id.as_str(), b.name.as_str(), b.revision),
            (a.id.as_str(), "Alpha", 1)
        );
        ensure(&c, Some("Beta")).unwrap();
        let d = profile(&c).unwrap();
        assert_eq!(
            (d.id.as_str(), d.name.as_str(), d.revision),
            (a.id.as_str(), "Beta", 2)
        );
    }

    #[test]
    fn legacy_migration_and_manual_names() {
        for name in ["工作站 18EA", "移动设备 AB12"] {
            let c = legacy(name, 1);
            ensure(&c, Some("系统A")).unwrap();
            let p = profile(&c).unwrap();
            assert_eq!(
                (p.id.as_str(), p.name.as_str(), p.revision),
                ("0123456789abcdef0123456789abcdef", "系统A", 2)
            );
            ensure(&c, Some("系统B")).unwrap();
            let p = profile(&c).unwrap();
            assert_eq!((p.name.as_str(), p.revision), ("系统B", 3));
        }
        for name in [
            "工作站",
            "移动设备 ab12",
            "移动设备 AB123",
            "移动设备 AB12 ",
            "工作站 ",
            "移动设备 ＡＢ１２",
        ] {
            let c = legacy(name, 1);
            ensure(&c, Some("系统A")).unwrap();
            ensure(&c, Some("系统B")).unwrap();
            assert_eq!(profile(&c).unwrap().name, name);
        }
        let c = legacy("工作站 3FED", 2);
        ensure(&c, Some("系统A")).unwrap();
        assert_eq!(profile(&c).unwrap().name, "工作站 3FED");
    }
    #[test]
    fn explicit_edits_survive_downgrade_and_upgrade() {
        let c = db();
        ensure(&c, Some("原系统")).unwrap();
        let id = profile(&c).unwrap().id;
        rename(&c, &id, 1, "手动改名").unwrap();
        ensure(&c, Some("新系统")).unwrap();
        let p = profile(&c).unwrap();
        assert_eq!((p.name.as_str(), p.revision), ("手动改名", 2));

        let c = db();
        ensure(&c, Some("原系统")).unwrap();
        c.execute(
            "UPDATE local_device SET name='旧客户端改名', revision=revision+1",
            [],
        )
        .unwrap();
        ensure(&c, Some("新系统")).unwrap();
        assert_eq!(profile(&c).unwrap().name, "旧客户端改名");

        let c = db();
        ensure(&c, Some("原系统")).unwrap();
        c.execute("UPDATE local_device SET revision=revision+1", [])
            .unwrap();
        ensure(&c, Some("新系统")).unwrap();
        let p = profile(&c).unwrap();
        assert_eq!((p.name.as_str(), p.revision), ("原系统", 2));
    }

    #[test]
    fn file_reopen_preserves_manual_name_and_refreshes_automatic_name() {
        let dir = tempfile::tempdir().unwrap();
        let manual_path = dir.path().join("manual.sqlite3");
        let manual = {
            let conn = Connection::open(&manual_path).unwrap();
            ensure(&conn, Some("系统名称 A")).unwrap();
            let original = profile(&conn).unwrap();
            rename(&conn, &original.id, original.revision, "手动设备名").unwrap();
            profile(&conn).unwrap()
        };
        let reopened = Connection::open(&manual_path).unwrap();
        ensure(&reopened, Some("系统名称 B")).unwrap();
        let recovered = profile(&reopened).unwrap();
        assert_eq!(recovered.id, manual.id);
        assert_eq!(recovered.name, "手动设备名");
        assert_eq!(recovered.revision, manual.revision);

        let automatic_path = dir.path().join("automatic.sqlite3");
        {
            let conn = Connection::open(&automatic_path).unwrap();
            ensure(&conn, None).unwrap();
        }
        let automatic = Connection::open(&automatic_path).unwrap();
        ensure(&automatic, Some("系统名称 C")).unwrap();
        let recovered = profile(&automatic).unwrap();
        assert_eq!(recovered.name, "系统名称 C");
        assert_eq!(recovered.revision, 2);
    }

    #[test]
    fn rename_rejects_stale_cas() {
        let c = db();
        ensure(&c, Some("原系统")).unwrap();
        let id = profile(&c).unwrap().id;
        rename(&c, &id, 1, "第一版").unwrap();
        assert!(rename(&c, &id, 1, "陈旧写入").is_err());
        assert!(rename(&c, "wrong-id", 2, "错误设备").is_err());
        let p = profile(&c).unwrap();
        assert_eq!((p.name.as_str(), p.revision), ("第一版", 2));
        rename(&c, &id, 2, "第二版").unwrap();
        assert_eq!(profile(&c).unwrap().revision, 3);
    }
}
