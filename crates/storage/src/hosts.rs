//! Private Host identity and trust ledger. Never exported with workspace
//! snapshots or copied into a remote roster. One writer per installation.
use onagents_cluster::{
    fingerprint, mailbox::Mailbox, Book, Registration, Repository, UNAVAILABLE,
};
use onagents_credentials::{enabled, Kind, Store, System, Vault};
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
            );
            CREATE TABLE IF NOT EXISTS host_mailbox(
                slot INTEGER PRIMARY KEY CHECK(slot=1), state BLOB NOT NULL
            );
            CREATE TABLE IF NOT EXISTS host_approval_order(
                slot INTEGER PRIMARY KEY CHECK(slot=1), ordering BLOB NOT NULL
            );
            -- A pre-index binary can still write the mailbox. Such a write
            -- must not retain stale ordering data from a newer binary.
            CREATE TRIGGER IF NOT EXISTS clear_approval_order
            AFTER UPDATE OF state ON host_mailbox BEGIN
                DELETE FROM host_approval_order WHERE slot=NEW.slot;
            END;",
        )
        .map_err(failure)?;
        Ok(Self {
            conn,
            _lease: lease,
        })
    }
}

impl HostStore {
    fn protected_key(&self, key: Vec<u8>, vault: &dyn Vault) -> Result<Vec<u8>, String> {
        let store = Store::new(Kind::Device, vault);
        if let Some(private) = store.resolve(&key)? {
            return Ok(private.to_vec());
        }
        // The app lease excludes other writers throughout conversion. Remove
        // discarded SQLite data and truncate any legacy WAL after commit.
        self.conn
            .execute_batch("PRAGMA secure_delete=ON;")
            .map_err(failure)?;
        store.publish(&key, |reference| {
            let changed = self
                .conn
                .execute(
                    "UPDATE host_registration SET private_key=? WHERE slot=1 AND private_key=?",
                    params![reference, key],
                )
                .map_err(failure)?;
            if changed != 1 {
                return Err(UNAVAILABLE.into());
            }
            Ok(())
        })?;
        let busy: i32 = self
            .conn
            .query_row("PRAGMA wal_checkpoint(TRUNCATE);", [], |r| r.get(0))
            .map_err(failure)?;
        if busy != 0 {
            return Err(UNAVAILABLE.into());
        }
        Ok(key)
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
        let key = if enabled() {
            self.protected_key(key, &System)?
        } else {
            key
        };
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
        let insert = |key: &[u8]| {
            self.conn.execute(
                "INSERT INTO host_registration(slot,certificate,private_key,book) VALUES(1,?,?,?)",
                params![registration.certificate,key,encoded],
            ).map(|_|()).map_err(failure)
        };
        if enabled() {
            Store::new(Kind::Device, &System).publish(&registration.key, insert)
        } else {
            insert(&registration.key)
        }
    }

    fn commit(&mut self, book: &Book) -> Result<(), String> {
        write_book(&self.conn, book)
    }

    fn read_mailbox(&self) -> Result<Option<Mailbox>, String> {
        let data = self
            .conn
            .query_row(
                "SELECT state, ordering FROM host_mailbox
                 LEFT JOIN host_approval_order USING(slot) WHERE slot=1",
                [],
                |r| Ok((r.get::<_, Vec<u8>>(0)?, r.get::<_, Option<Vec<u8>>>(1)?)),
            )
            .optional()
            .map_err(failure)?;
        data.map(|(bytes, ordering)| {
            if bytes.len() > MAX_STATE {
                return Err(UNAVAILABLE.into());
            }
            let mut state: Mailbox = serde_json::from_slice(&bytes).map_err(failure)?;
            if let Some(ordering) = ordering {
                // At most 64 local approvals with 64-byte IDs and u64 positions.
                if ordering.len() > 8192 {
                    return Err(UNAVAILABLE.into());
                }
                let order = serde_json::from_slice(&ordering).map_err(failure)?;
                state = state.with_approval_order(order)?;
            }
            let book = self.load()?.ok_or(UNAVAILABLE)?.book;
            state.validate(&book)?;
            Ok(state)
        })
        .transpose()
    }

    fn save_mailbox(&mut self, book: Option<&Book>, state: &Mailbox) -> Result<(), String> {
        let (body, order) = state.split_approval_order();
        let encoded = serde_json::to_vec(&body).map_err(failure)?;
        if encoded.len() > MAX_STATE {
            return Err(UNAVAILABLE.into());
        }
        let tx = self.conn.transaction().map_err(failure)?;
        if let Some(book) = book {
            state.validate(book)?;
            write_book(&tx, book)?;
        } else {
            let raw: Vec<u8> = tx
                .query_row("SELECT book FROM host_registration WHERE slot=1", [], |r| {
                    r.get(0)
                })
                .map_err(failure)?;
            state.validate(&serde_json::from_slice(&raw).map_err(failure)?)?;
        }
        tx.execute(
            "INSERT INTO host_mailbox(slot,state) VALUES(1,?)
            ON CONFLICT(slot) DO UPDATE SET state=excluded.state",
            [encoded],
        )
        .map_err(failure)?;
        if !order.is_empty() {
            let ordering = serde_json::to_vec(&order).map_err(failure)?;
            tx.execute(
                "INSERT INTO host_approval_order(slot,ordering) VALUES(1,?)",
                [ordering],
            )
            .map_err(failure)?;
        }
        tx.commit().map_err(failure)
    }
}

// Bounded local deliveries. Includes JSON escaping overhead for 128 rows.
const MAX_STATE: usize = 4 * 1024 * 1024;
fn write_book(conn: &Connection, book: &Book) -> Result<(), String> {
    let cert: Vec<u8> = conn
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
    conn.execute(
        "UPDATE host_registration SET book=? WHERE slot=1",
        [encoded],
    )
    .map(|_| ())
    .map_err(failure)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn membership_and_mailbox_changes_are_atomic_and_private_configuration_is_not_copied() {
        use onagents_cluster::agents::{Catalog, Routes};
        use onagents_core::wire::{CollaborationAction, CollaborationControl, Member};

        let tmp = tempfile::tempdir().unwrap();
        let path = tmp.path().join("legacy.sqlite3");
        let mut db = HostStore::open(&path).unwrap();
        let mut book = Book::standalone(fingerprint(&[1]));
        book.create("e".repeat(32)).unwrap();
        db.initialize(&Registration {
            certificate: vec![1],
            key: vec![9],
            book: book.clone(),
        })
        .unwrap();
        // Recreate the schema of a v0.5 installation.
        db.conn.execute_batch("DROP TABLE host_mailbox").unwrap();
        drop(db);
        let mut db = HostStore::open(&path).unwrap();
        assert!(db.read_mailbox().unwrap().is_none());
        let mut mailbox = Mailbox::default();
        let agent = Member {
            name: "树".into(),
            instructions: "LOCAL_PRIVATE_PROMPT".into(),
            avatar: 1,
        };
        let catalog =
            Catalog::from_local(onagents_core::agents::workspace_agents(Some(&agent), &[]))
                .unwrap();
        mailbox
            .control(
                &book,
                &catalog,
                &Routes::default(),
                &CollaborationControl {
                    action: CollaborationAction::PublishAgent.into(),
                    slot: "primary".into(),
                    ..Default::default()
                },
                &"a".repeat(32),
                10,
            )
            .unwrap();
        db.save_mailbox(None, &mailbox).unwrap();
        let bytes: Vec<u8> = db
            .conn
            .query_row("SELECT state FROM host_mailbox", [], |r| r.get(0))
            .unwrap();
        assert!(!String::from_utf8(bytes)
            .unwrap()
            .contains("LOCAL_PRIVATE_PROMPT"));
        // A mid-transaction I/O failure must not sever only one side of
        // the durable link between membership and published addresses.
        db.conn.execute_batch("CREATE TRIGGER no_write BEFORE UPDATE ON host_mailbox BEGIN SELECT RAISE(ABORT, 'storage unavailable'); END;").unwrap();
        let left = Book::standalone(book.local_id.clone());
        assert!(db.save_mailbox(Some(&left), &Mailbox::default()).is_err());
        assert!(db.load().unwrap().unwrap().book == book);
        assert!(db.read_mailbox().unwrap().unwrap() == mailbox);
        db.conn.execute_batch("DROP TRIGGER no_write").unwrap();
        drop(db);
        let mut db = HostStore::open(&path).unwrap();
        assert!(db.read_mailbox().unwrap().unwrap() == mailbox);
        assert!(db.save_mailbox(Some(&left), &mailbox).is_err());
        db.save_mailbox(Some(&left), &Mailbox::default()).unwrap();
        assert!(db.load().unwrap().unwrap().book == left);
        assert!(db.read_mailbox().unwrap().unwrap() == Mailbox::default());
        db.conn
            .execute_batch("UPDATE host_mailbox SET state=x'ff'")
            .unwrap();
        assert!(db.read_mailbox().is_err());
        assert_eq!(db.load().unwrap().unwrap().certificate, vec![1]);
    }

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

#[cfg(test)]
mod private_key_tests {
    use super::*;
    use onagents_credentials::{Secret, LOCKED};
    use std::cell::RefCell;

    #[derive(Default)]
    struct Fixture(RefCell<Option<Secret>>);
    impl Vault for Fixture {
        fn get(&self, _: &str, _: &str) -> Result<Secret, String> {
            self.0.borrow().clone().ok_or_else(|| LOCKED.into())
        }
        fn insert(&self, _: &str, _: &str, b: &[u8]) -> Result<(), String> {
            self.0.replace(Some(Secret::new(b.to_vec())));
            Ok(())
        }
        fn remove(&self, _: &str, _: &str) -> Result<(), String> {
            self.0.replace(None);
            Ok(())
        }
    }

    #[test]
    fn migration_failure_keeps_tls_identity_then_replaces_sqlite_blob_and_truncates_wal() {
        let folder = tempfile::tempdir().unwrap();
        let path = folder.path().join("test.sqlite3");
        let db = HostStore::open(&path).unwrap();
        let synthetic = b"synthetic-immutable-device-key";
        db.conn.execute_batch("PRAGMA journal_mode=WAL;").unwrap();
        db.conn.execute("INSERT INTO host_registration(slot,certificate,private_key,book) VALUES(1,x'33',?,x'44')",params![synthetic.as_slice()]).unwrap();
        let key = || {
            db.conn
                .query_row(
                    "SELECT private_key FROM host_registration WHERE slot=1",
                    [],
                    |row| row.get::<_, Vec<u8>>(0),
                )
                .unwrap()
        };
        let vault = Fixture::default();
        db.conn.execute_batch("CREATE TRIGGER refuse_migration BEFORE UPDATE ON host_registration BEGIN SELECT RAISE(ABORT,'synthetic failure');END;").unwrap();
        assert!(db.protected_key(key(), &vault).is_err());
        assert!(vault.0.borrow().is_none() && key() == synthetic);
        db.conn
            .execute_batch("DROP TRIGGER refuse_migration;")
            .unwrap();
        assert!(db.protected_key(key(), &vault).unwrap() == synthetic);
        let marker = key();
        assert!(marker.starts_with(br#"{"onagents_keychain_v1":"#));
        assert!(db.protected_key(marker.clone(), &vault).unwrap() == synthetic);
        for bytes in [
            std::fs::read(&path).unwrap(),
            std::fs::read(path.with_extension("sqlite3-wal")).unwrap_or_default(),
        ] {
            assert!(!bytes
                .windows(synthetic.len())
                .any(|record| record == synthetic))
        }
        vault.0.replace(None);
        assert!(db.protected_key(marker.clone(), &vault).is_err());
        assert_eq!(marker, key());
    }
}
