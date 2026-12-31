//! Only identifiers and measured counts. A reservation without a final provider
//! usage report remains unknown after cancellation, a crash or a partial stream.
use super::*;

pub(super) fn initialize(conn: &Connection) -> Result<(), String> {
    conn.execute_batch(
        "CREATE TABLE IF NOT EXISTS inference_usage(
        id INTEGER PRIMARY KEY,scope TEXT NOT NULL,task TEXT NOT NULL,member TEXT NOT NULL,
        model TEXT NOT NULL,external INTEGER NOT NULL,input INTEGER,output INTEGER);
        CREATE INDEX IF NOT EXISTS inference_usage_scope ON inference_usage(scope,id);",
    )
    .map_err(db)?;
    for field in ["member_id", "model_id"] {
        let exists: bool = conn
            .query_row(
                "SELECT EXISTS(SELECT 1 FROM pragma_table_info('inference_usage') WHERE name=?)",
                [field],
                |r| r.get(0),
            )
            .map_err(db)?;
        if !exists {
            conn.execute_batch(&format!(
                "ALTER TABLE inference_usage ADD COLUMN {field} TEXT NOT NULL DEFAULT ''"
            ))
            .map_err(db)?;
        }
    }
    Ok(())
}

impl Sqlite {
    pub fn reserve_usage(&self, scope: &str, row: &InferenceUsageEntry) -> Result<i64, String> {
        self.conn
            .execute(
                "INSERT INTO inference_usage(scope,task,member,model,external,member_id,model_id) VALUES(?,?,?,?,?,?,?)",
                params![scope, row.task, row.member, row.model, row.external,row.member_id,row.model_id],
            )
            .map_err(db)?;
        Ok(self.conn.last_insert_rowid())
    }

    pub fn complete_usage(&self, id: i64, input: u64, output: u64) -> Result<(), String> {
        if input > u64::from(i32::MAX as u32) || output > u64::from(i32::MAX as u32) {
            // The bounded request could not have consumed billions of tokens.
            return Ok(());
        }
        self.conn
            .execute(
                "UPDATE inference_usage SET input=?,output=? WHERE id=? AND input IS NULL",
                params![input, output, id],
            )
            .map_err(db)?;
        Ok(())
    }

    pub fn inference_usage(&self, scope: &str) -> Result<Vec<InferenceUsageEntry>, String> {
        let mut rows = self
            .conn
            .prepare(
                "SELECT task,member,model,external,count(*),
          coalesce(sum(input),0),coalesce(sum(output),0),count(*)-count(input),member_id,model_id
          FROM (SELECT * FROM inference_usage WHERE scope=? ORDER BY id DESC LIMIT 512)
          GROUP BY task,member,model,external,member_id,model_id ORDER BY max(id) DESC",
            )
            .map_err(db)?;
        let result = rows
            .query_map([scope], |r| {
                Ok(InferenceUsageEntry {
                    task: r.get(0)?,
                    member: r.get(1)?,
                    model: r.get(2)?,
                    external: r.get(3)?,
                    calls: r.get(4)?,
                    input_tokens: r.get(5)?,
                    output_tokens: r.get(6)?,
                    missing_usage: r.get(7)?,
                    member_id: r.get(8)?,
                    model_id: r.get(9)?,
                })
            })
            .map_err(db)?
            .collect::<rusqlite::Result<Vec<_>>>()
            .map_err(db)?;
        Ok(result)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn repeated_final_reports_and_missing_usage_remain_distinct_by_owner_and_model() {
        let db = Sqlite::open(Path::new(":memory:")).unwrap();
        let row = InferenceUsageEntry {
            task: "task".into(),
            member: "member".into(),
            model: "model".into(),
            member_id: "A".into(),
            model_id: "endpoint-a".into(),
            external: true,
            ..Default::default()
        };
        let id = db.reserve_usage("a", &row).unwrap();
        db.complete_usage(id, 51, 7).unwrap();
        db.complete_usage(id, 100, 100).unwrap();
        db.reserve_usage("a", &row).unwrap();
        db.reserve_usage("b", &row).unwrap();
        let rows = db.inference_usage("a").unwrap();
        assert_eq!(rows.len(), 1);
        assert_eq!(
            (
                rows[0].calls,
                rows[0].input_tokens,
                rows[0].output_tokens,
                rows[0].missing_usage
            ),
            (2, 51, 7, 1)
        );
        db.reserve_usage(
            "a",
            &InferenceUsageEntry {
                member_id: "B".into(),
                ..row.clone()
            },
        )
        .unwrap();
        db.reserve_usage(
            "a",
            &InferenceUsageEntry {
                model_id: "endpoint-b".into(),
                ..row
            },
        )
        .unwrap();
        assert_eq!(db.inference_usage("a").unwrap().len(), 3);
        assert!(db.inference_usage("").unwrap().is_empty());
    }
}
