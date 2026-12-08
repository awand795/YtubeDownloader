//! Riwayat unduhan, disimpan sebagai JSON di direktori data aplikasi.

use std::path::PathBuf;

use serde::{Deserialize, Serialize};

use crate::model::Kind;
use crate::paths;

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct HistoryEntry {
    pub title: String,
    pub url: String,
    pub quality: String,
    pub kind: Kind,
    pub path: String,
    pub bytes: u64,
    /// Detik sejak epoch.
    pub finished_at: u64,
}

fn history_file() -> PathBuf {
    paths::data_dir().join("history.json")
}

pub fn load_history() -> Vec<HistoryEntry> {
    let Ok(raw) = std::fs::read_to_string(history_file()) else {
        return Vec::new();
    };
    let mut list: Vec<HistoryEntry> = serde_json::from_str(&raw).unwrap_or_default();
    list.sort_by(|a, b| b.finished_at.cmp(&a.finished_at));
    list
}

fn save_history(list: &[HistoryEntry]) {
    let _ = std::fs::create_dir_all(paths::data_dir());
    if let Ok(raw) = serde_json::to_string_pretty(list) {
        let _ = std::fs::write(history_file(), raw);
    }
}

pub fn push_history(entry: HistoryEntry) {
    let mut list = load_history();
    list.insert(0, entry);
    list.truncate(300);
    save_history(&list);
}

pub fn clear_history() {
    save_history(&[]);
}

pub fn remove_history_entry(index: usize) {
    let mut list = load_history();
    if index < list.len() {
        list.remove(index);
        save_history(&list);
    }
}

// ------------------------------------------------------------------ waktu

pub fn now_epoch() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

/// `2026-12-08 14:05` tanpa ketergantungan crate tanggal.
pub fn format_epoch(epoch: u64) -> String {
    let days = (epoch / 86_400) as i64;
    let secs = epoch % 86_400;
    let (y, m, d) = civil_from_days(days);
    format!(
        "{y:04}-{m:02}-{d:02} {:02}:{:02}",
        secs / 3600,
        (secs % 3600) / 60
    )
}

/// Algoritma Howard Hinnant untuk mengubah hari epoch menjadi tanggal.
fn civil_from_days(days: i64) -> (i64, i64, i64) {
    let z = days + 719_468;
    let era = if z >= 0 { z } else { z - 146_096 } / 146_097;
    let doe = z - era * 146_097;
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let y = yoe + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    (if m <= 2 { y + 1 } else { y }, m, d)
}
