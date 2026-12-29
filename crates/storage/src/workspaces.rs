use crate::Sqlite;
use onagents_core::wire::Member;
use onagents_scheduler::Repository;
use std::fs;
use std::path::{Path, PathBuf};

pub const DEFAULT_AGENT: &str = "default";
const FALLBACK_DEFAULT_NAME: &str = "默认空间";

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AgentWorkspaceInfo {
    pub id: String,
    pub name: String,
    pub directory: PathBuf,
    pub is_default: bool,
}

pub struct AgentWorkspaces {
    root: PathBuf,
}

fn valid_id(id: &str) -> bool {
    !id.is_empty()
        && id.len() <= 64
        && id.as_bytes()[0].is_ascii_alphanumeric()
        && id
            .bytes()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'-')
        && id
            .bytes()
            .any(|b| b.is_ascii_lowercase() || b.is_ascii_digit())
}

fn check_child_id(id: &str) -> Result<(), String> {
    if id == DEFAULT_AGENT {
        return Err("默认空间不能作为独立智能体目录操作。".into());
    }
    if !valid_id(id) {
        return Err(
            "智能体标识无效，仅支持 1-64 位小写字母、数字和连字符，且须以字母或数字开头。".into(),
        );
    }
    Ok(())
}

fn read_member_name(db: &Sqlite) -> Result<Option<String>, String> {
    db.transaction(|journal| journal.member().map(|m| m.map(|m| m.name)))
}

impl AgentWorkspaces {
    pub fn new(root: PathBuf) -> Self {
        Self { root }
    }

    pub fn default_path(&self) -> PathBuf {
        self.root.join("workspace.sqlite3")
    }

    pub fn database_path(&self, id: &str) -> Result<PathBuf, String> {
        if id == DEFAULT_AGENT {
            return Ok(self.default_path());
        }
        check_child_id(id)?;
        Ok(self.root.join("agents").join(id).join("workspace.sqlite3"))
    }

    fn info(&self, id: &str, name: String) -> AgentWorkspaceInfo {
        AgentWorkspaceInfo {
            id: id.to_owned(),
            name,
            directory: self
                .database_path(id)
                .ok()
                .and_then(|p| p.parent().map(Path::to_path_buf))
                .unwrap_or_else(|| self.root.clone()),
            is_default: id == DEFAULT_AGENT,
        }
    }

    pub fn open(&self, id: &str) -> Result<Sqlite, String> {
        let path = self.database_path(id)?;
        let parent = path
            .parent()
            .ok_or_else(|| "无法确定工作空间目录。".to_owned())?;
        fs::create_dir_all(parent).map_err(|_| "无法创建智能体工作空间目录。".to_owned())?;
        #[cfg(unix)]
        if id != DEFAULT_AGENT {
            use std::os::unix::fs::PermissionsExt;
            fs::set_permissions(parent, fs::Permissions::from_mode(0o700))
                .map_err(|_| "无法设置智能体工作空间目录权限。".to_owned())?;
        }
        Sqlite::open(&path)
    }

    pub fn create(&self, id: &str, member: &Member) -> Result<AgentWorkspaceInfo, String> {
        check_child_id(id)?;
        let db = self.open(id)?;
        if read_member_name(&db)?.is_some() {
            return Err("该智能体工作空间已存在，不会覆盖现有成员。".into());
        }
        db.transaction(|journal| journal.save_member(member))?;
        drop(db);
        Ok(self.info(id, member.name.clone()))
    }

    pub fn remove(&self, id: &str) -> Result<(), String> {
        check_child_id(id)?;
        let directory = self.root.join("agents").join(id);
        let path = self.database_path(id)?;
        if !path.exists() {
            return Err("找不到要删除的智能体工作空间。".into());
        }
        let db =
            Sqlite::open(&path).map_err(|_| "智能体工作空间正在使用，无法删除。".to_owned())?;
        drop(db);
        fs::remove_dir_all(&directory).map_err(|_| "无法删除智能体工作空间目录。".into())
    }

    pub fn list(&self) -> Vec<AgentWorkspaceInfo> {
        let default_entry = if self.default_path().exists() {
            Sqlite::open(&self.default_path())
                .ok()
                .and_then(|db| read_member_name(&db).ok().flatten())
                .filter(|name| !name.is_empty())
                .unwrap_or_else(|| FALLBACK_DEFAULT_NAME.to_owned())
        } else {
            FALLBACK_DEFAULT_NAME.to_owned()
        };
        let mut items = vec![self.info(DEFAULT_AGENT, default_entry)];
        let mut children = Vec::new();
        if let Ok(entries) = fs::read_dir(self.root.join("agents")) {
            for entry in entries.flatten() {
                let Some(name) = entry.file_name().to_str().map(str::to_owned) else {
                    continue;
                };
                if check_child_id(&name).is_err() {
                    continue;
                }
                let directory = entry.path();
                if !directory.is_dir() || !directory.join("workspace.sqlite3").is_file() {
                    continue;
                }
                let Ok(db) = Sqlite::open(&directory.join("workspace.sqlite3")) else {
                    continue;
                };
                let member_name = read_member_name(&db)
                    .ok()
                    .flatten()
                    .filter(|n| !n.is_empty())
                    .unwrap_or_else(|| name.clone());
                children.push(AgentWorkspaceInfo {
                    id: name,
                    name: member_name,
                    directory,
                    is_default: false,
                });
            }
        }
        children.sort_by(|a, b| a.id.cmp(&b.id));
        items.extend(children);
        items
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::atomic::{AtomicUsize, Ordering};

    static COUNTER: AtomicUsize = AtomicUsize::new(0);

    fn temp_root() -> (tempfile::TempDir, PathBuf) {
        let dir = tempfile::tempdir().unwrap();
        let root = dir
            .path()
            .join(format!("ws-{}", COUNTER.fetch_add(1, Ordering::Relaxed)));
        fs::create_dir_all(&root).unwrap();
        (dir, root)
    }

    fn member(name: &str) -> Member {
        Member {
            name: name.into(),
            instructions: format!("instructions for {name}"),
            avatar: 1,
        }
    }

    #[test]
    fn default_database_stays_at_root_and_compatible() {
        let (_tmp, root) = temp_root();
        let root_db = root.join("workspace.sqlite3");
        let original = Sqlite::open(&root_db).unwrap();
        original
            .transaction(|j| j.save_member(&member("主空间")))
            .unwrap();
        drop(original);

        let manager = AgentWorkspaces::new(root.clone());
        assert_eq!(manager.default_path(), root_db);
        assert_eq!(manager.database_path(DEFAULT_AGENT).unwrap(), root_db);

        manager.create("alpha", &member("甲")).unwrap();
        let direct = Sqlite::open(&root_db).unwrap();
        assert_eq!(
            read_member_name(&direct).unwrap().as_deref(),
            Some("主空间")
        );
        drop(direct);

        let via_manager = manager.open(DEFAULT_AGENT).unwrap();
        assert_eq!(
            read_member_name(&via_manager).unwrap().as_deref(),
            Some("主空间")
        );
        drop(via_manager);
        assert!(root.join("agents/alpha/workspace.sqlite3").exists());
        assert!(!root.join("agents/default").exists());
    }

    #[test]
    fn created_agents_are_isolated_and_cannot_overwrite() {
        let (_tmp, root) = temp_root();
        let manager = AgentWorkspaces::new(root.clone());
        let a = manager.create("agent-a", &member("Alpha")).unwrap();
        let b = manager.create("agent-b", &member("Beta")).unwrap();
        assert_eq!(a.name, "Alpha");
        assert_eq!(b.name, "Beta");
        assert_ne!(a.directory, b.directory);
        assert!(manager.create("agent-a", &member("Other")).is_err());

        let db_a = manager.open("agent-a").unwrap();
        let db_b = manager.open("agent-b").unwrap();
        assert_eq!(read_member_name(&db_a).unwrap().as_deref(), Some("Alpha"));
        assert_eq!(read_member_name(&db_b).unwrap().as_deref(), Some("Beta"));
        drop((db_a, db_b));
    }

    #[cfg(unix)]
    #[test]
    fn agent_directories_have_private_permissions() {
        use std::os::unix::fs::PermissionsExt;
        let (_tmp, root) = temp_root();
        let manager = AgentWorkspaces::new(root.clone());
        manager.open("private-one").unwrap();
        let mode = fs::metadata(root.join("agents/private-one"))
            .unwrap()
            .permissions()
            .mode()
            & 0o777;
        assert_eq!(mode, 0o700);
    }

    #[test]
    fn invalid_and_reserved_ids_are_rejected() {
        let (_tmp, root) = temp_root();
        let manager = AgentWorkspaces::new(root.clone());
        let long = "a".repeat(65);
        for bad in [
            "",
            "..",
            "../x",
            "a/b",
            "A",
            "-lead",
            "a_b",
            "a b",
            long.as_str(),
        ] {
            assert!(manager.database_path(bad).is_err(), "{bad}");
            assert!(manager.open(bad).is_err(), "{bad}");
            assert!(manager.create(bad, &member("x")).is_err(), "{bad}");
            assert!(manager.remove(bad).is_err(), "{bad}");
        }
        assert!(manager.create(DEFAULT_AGENT, &member("x")).is_err());
        assert!(manager.remove(DEFAULT_AGENT).is_err());
        assert_eq!(
            manager.database_path(DEFAULT_AGENT).unwrap(),
            manager.default_path()
        );
    }

    #[test]
    fn lease_blocks_second_open_and_remove_until_dropped() {
        let (_tmp, root) = temp_root();
        let manager = AgentWorkspaces::new(root.clone());
        manager.create("leased", &member("Lock")).unwrap();
        let held = manager.open("leased").unwrap();
        assert!(manager.open("leased").is_err());
        assert!(manager.remove("leased").is_err());
        drop(held);

        manager.remove("leased").unwrap();
        assert!(!root.join("agents/leased").exists());
        assert!(manager.remove("leased").is_err());
        assert!(manager.remove("missing").is_err());
    }

    #[test]
    fn list_orders_default_first_and_skips_bogus_directories() {
        let (_tmp, root) = temp_root();
        let manager = AgentWorkspaces::new(root.clone());
        let initial = manager.list();
        assert_eq!(initial.len(), 1);
        assert!(initial[0].is_default);
        assert_eq!(initial[0].name, FALLBACK_DEFAULT_NAME);

        manager.create("zeta", &member("Zed")).unwrap();
        manager.create("alpha", &member("Ann")).unwrap();
        fs::create_dir_all(root.join("agents/Bad_Name")).unwrap();
        fs::write(root.join("agents/Bad_Name/workspace.sqlite3"), b"junk").unwrap();
        fs::create_dir_all(root.join("agents/empty-dir")).unwrap();
        fs::create_dir_all(root.join("agents/..hidden")).unwrap();

        let list = manager.list();
        assert_eq!(
            list.iter().map(|i| i.id.as_str()).collect::<Vec<_>>(),
            vec![DEFAULT_AGENT, "alpha", "zeta"]
        );
        assert_eq!(list[1].name, "Ann");
        assert_eq!(list[2].name, "Zed");

        let held = manager.open("alpha").unwrap();
        let while_locked = manager.list();
        assert!(while_locked.iter().any(|i| i.id == "zeta"));
        assert!(!while_locked.iter().any(|i| i.id == "alpha"));
        drop(held);
    }
}
