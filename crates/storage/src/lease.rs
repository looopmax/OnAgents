//! An app-level lease must outlive SQLite transactions and recovery.
//! Never unlink the lock file. Removing a live inode would permit two owners.
use super::DB;
use fs2::FileExt;
use rusqlite::{Connection, OpenFlags};
use std::{fs::File, path::Path};

pub(super) fn open(path: &Path) -> Result<(Connection, Option<File>), String> {
    if path == Path::new(":memory:") {
        return Ok((Connection::open_in_memory().map_err(super::db)?, None));
    }
    let name = path.file_name().ok_or(DB)?;
    let parent = path
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or(Path::new("."));
    // Android and macOS may expose legitimate aliases of the app directory.
    // Resolve those before refusing links at the database/lease file itself.
    let parent = parent.canonicalize().map_err(|_| DB)?;
    let mut lease_name = name.to_owned();
    lease_name.push(".writer");
    let mut options = File::options();
    options.read(true).write(true).create(true).truncate(false);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        options.mode(0o600).custom_flags(libc::O_NOFOLLOW);
    }
    let lease = options.open(parent.join(lease_name)).map_err(|_| DB)?;
    lease
        .try_lock_exclusive()
        .map_err(|_| "本机数据正在使用或无法独占，请检查是否已启动服务。")?;
    // Disable URI interpretation so the lease and SQLite always address the
    // same workspace. A competing opener must fail before inspecting Running.
    let flags = OpenFlags::SQLITE_OPEN_READ_WRITE
        | OpenFlags::SQLITE_OPEN_CREATE
        | OpenFlags::SQLITE_OPEN_NO_MUTEX
        | OpenFlags::SQLITE_OPEN_NOFOLLOW;
    let conn = Connection::open_with_flags(parent.join(name), flags).map_err(super::db)?;
    Ok((conn, Some(lease)))
}
