//! Pesan dari thread pekerja ke UI.

use crate::model::{Hit, MediaInfo};

pub enum Msg {
    SearchBusy,
    SearchDone(Result<Vec<Hit>, String>),
    AnalyzeBusy,
    AnalyzeDone(Result<MediaInfo, String>),
    Thumbnail(Vec<u8>, u32, u32),
    JobStarted {
        id: u64,
        title: String,
    },
    Progress {
        id: u64,
        written: u64,
        total: u64,
        speed: u64,
    },
    JobDone {
        id: u64,
        error: Option<String>,
    },
    Status(String),
    HistoryChanged,
}
