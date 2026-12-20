//! Notes are kept in a local SQLite file in the app's data folder. Nothing leaves the PC.
use crate::models::{now, Session};
use rusqlite::{params, Connection};
use std::path::Path;
use std::sync::Mutex;

pub struct Store(Mutex<Connection>);

impl Store {
    pub fn open(dir: &Path) -> rusqlite::Result<Self> {
        std::fs::create_dir_all(dir).ok();
        let conn = Connection::open(dir.join("Hams.sqlite"))?;
        conn.execute_batch(
            "PRAGMA journal_mode=WAL;
             CREATE TABLE IF NOT EXISTS sessions (id TEXT PRIMARY KEY, data TEXT NOT NULL, date REAL NOT NULL);",
        )?;
        let store = Store(Mutex::new(conn));
        store.purge_old_trash();
        Ok(store)
    }

    pub fn all(&self) -> Vec<Session> {
        let conn = self.0.lock().unwrap();
        let mut stmt = conn.prepare("SELECT data FROM sessions ORDER BY date DESC").unwrap();
        stmt.query_map([], |r| r.get::<_, String>(0)).unwrap()
            .filter_map(|r| r.ok()).filter_map(|j| serde_json::from_str(&j).ok()).collect()
    }

    pub fn get(&self, id: &str) -> Option<Session> {
        let conn = self.0.lock().unwrap();
        conn.query_row("SELECT data FROM sessions WHERE id = ?1", [id], |r| r.get::<_, String>(0))
            .ok().and_then(|j| serde_json::from_str(&j).ok())
    }

    pub fn save(&self, s: &Session) {
        let conn = self.0.lock().unwrap();
        let _ = conn.execute(
            "INSERT INTO sessions (id, data, date) VALUES (?1, ?2, ?3)
             ON CONFLICT(id) DO UPDATE SET data = excluded.data, date = excluded.date",
            params![s.id, serde_json::to_string(s).unwrap_or_default(), s.date],
        );
    }

    pub fn delete(&self, id: &str) {
        let _ = self.0.lock().unwrap().execute("DELETE FROM sessions WHERE id = ?1", [id]);
    }

    /// Notes in the Trash for more than 30 days are deleted for good.
    pub fn purge_old_trash(&self) {
        let cutoff = now() - 30.0 * 24.0 * 3600.0;
        for s in self.all() {
            if s.deleted_at.is_some_and(|d| d < cutoff) { self.delete(&s.id); }
        }
    }
}
