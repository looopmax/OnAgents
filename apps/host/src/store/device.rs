//! The local profile belongs to the installation's workspace. It is never a
//! destination supplied by the model or an authority to run a remote task.
use super::*;

pub(super) fn ensure(conn: &Connection) -> Result<(), String> {
    conn.execute_batch(
        "CREATE TABLE IF NOT EXISTS local_device(
             slot INTEGER PRIMARY KEY CHECK(slot=1),
             id TEXT NOT NULL, name TEXT NOT NULL, revision INTEGER NOT NULL
         );
         INSERT OR IGNORE INTO local_device(slot,id,name,revision)
         VALUES(1,lower(hex(randomblob(16))),'工作站 ' || hex(randomblob(2)),1);",
    )
    .map_err(db)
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
    // Avoid leaking a user's login or hostname. Only an explicitly visible
    // display name can appear on a nearby-device card.
    let platform = match std::env::consts::OS {
        "linux" => "Linux",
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

pub(super) fn rename(conn: &Connection, cmd: &Command) -> Result<(), String> {
    let name = checked(&cmd.text, 32, "设备名称")?;
    if name.chars().any(|c| {
        c.is_control()
            || matches!(c,
        '\u{200b}'..='\u{200f}' | '\u{202a}'..='\u{202e}' | '\u{2066}'..='\u{2069}' | '\u{feff}')
    }) {
        return Err("设备名称包含无法显示的字符。".into());
    }
    let changed = conn.execute(
        "UPDATE local_device SET name=?,revision=revision+1 WHERE slot=1 AND id=? AND revision=?",
        params![name,cmd.device_id,cmd.revision]).map_err(db)?;
    if changed != 1 {
        return Err("设备信息已变化，请刷新后重试。".into());
    }
    Ok(())
}
