//! Private Host identity and trust ledger. Never exported with workspace
//! snapshots or copied into a remote roster. One writer per installation.
use onagents_cluster::{fingerprint, Book, Registration, Repository, UNAVAILABLE};
use rusqlite::{params, Connection, OptionalExtension};
use std::{fs::File, path::Path};

pub struct HostStore {
    conn: Connection,
    _lease: Option<File>,
}

fn failure(_: impl std::fmt::Display) -> String {
    UNAVAILABLE.into()
}

impl HostStore {
    pub fn open(path: &Path) -> Result<Self, String> {
        let (conn, lease) = super::lease::open(path)?;
        #[cfg(unix)]
        if lease.is_some() {
            use std::os::unix::fs::PermissionsExt;
            std::fs::set_permissions(path, std::fs::Permissions::from_mode(0o600))
                .map_err(failure)?;
        }
        conn.execute_batch(
            "PRAGMA synchronous=FULL;
            CREATE TABLE IF NOT EXISTS host_registration(
                slot INTEGER PRIMARY KEY CHECK(slot=1),
                certificate BLOB NOT NULL, private_key BLOB NOT NULL, book BLOB NOT NULL
            );",
        )
        .map_err(failure)?;
        Ok(Self {
            conn,
            _lease: lease,
        })
    }
}

impl Repository for HostStore {
    fn load(&self) -> Result<Option<Registration>, String> {
        let row = self
            .conn
            .query_row(
                "SELECT certificate,private_key,book FROM host_registration
            WHERE slot=1",
                [],
                |r| {
                    Ok((
                        r.get::<_, Vec<u8>>(0)?,
                        r.get::<_, Vec<u8>>(1)?,
                        r.get::<_, Vec<u8>>(2)?,
                    ))
                },
            )
            .optional()
            .map_err(failure)?;
        let Some((certificate, key, raw)) = row else {
            return Ok(None);
        };
        if raw.len() > 128 * 1024 || key.is_empty() || certificate.is_empty() {
            return Err(UNAVAILABLE.into());
        }
        let book: Book = serde_json::from_slice(&raw).map_err(failure)?;
        book.validate(&fingerprint(&certificate))?;
        Ok(Some(Registration {
            certificate,
            key,
            book,
        }))
    }

    fn initialize(&mut self, registration: &Registration) -> Result<(), String> {
        registration
            .book
            .validate(&fingerprint(&registration.certificate))?;
        let encoded = serde_json::to_vec(&registration.book).map_err(failure)?;
        self.conn
            .execute(
                "INSERT INTO host_registration(slot,certificate,private_key,book) VALUES(1,?,?,?)",
                params![registration.certificate, registration.key, encoded],
            )
            .map(|_| ())
            .map_err(failure)
    }

    fn commit(&mut self, book: &Book) -> Result<(), String> {
        let cert: Vec<u8> = self
            .conn
            .query_row(
                "SELECT certificate FROM host_registration WHERE slot=1",
                [],
                |r| r.get(0),
            )
            .map_err(failure)?;
        book.validate(&fingerprint(&cert))?;
        let encoded = serde_json::to_vec(book).map_err(failure)?;
        if encoded.len() > 128 * 1024 {
            return Err(UNAVAILABLE.into());
        }
        self.conn
            .execute(
                "UPDATE host_registration SET book=? WHERE slot=1",
                [encoded],
            )
            .map(|_| ())
            .map_err(failure)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn permanent_identity_single_writer_and_corruption_never_resets_trust() {
        let tmp = tempfile::tempdir().unwrap();
        let path = tmp.path().join("hosts.sqlite3");
        let mut db = HostStore::open(&path).unwrap();
        assert!(db.load().unwrap().is_none());
        let mut data = Registration {
            certificate: vec![1],
            key: vec![2],
            book: Book::standalone(fingerprint(&[1])),
        };
        db.initialize(&data).unwrap();
        assert!(HostStore::open(&path).is_err());
        assert!(db.initialize(&data).is_err());
        data.book.create("a".repeat(32)).unwrap();
        db.commit(&data.book).unwrap();
        drop(db);
        let db = HostStore::open(&path).unwrap();
        let saved = db.load().unwrap().unwrap();
        assert_eq!(saved.key, data.key);
        assert!(saved.book == data.book);
        db.conn
            .execute("UPDATE host_registration SET book=x'01'", [])
            .unwrap();
        assert!(db.load().is_err());
        assert_eq!(
            db.conn
                .query_row("SELECT COUNT(*) FROM host_registration", [], |r| r
                    .get::<_, u32>(0))
                .unwrap(),
            1
        );
    }
}
