//! Lokasi penyimpanan aplikasi.
//!
//! Di Android, `android_main` mengisi kedua direktori ini dari `AndroidApp`.
//! Di desktop (untuk pengembangan) dipakai folder di samping executable.

use std::path::PathBuf;
use std::sync::OnceLock;

struct Dirs {
    data: PathBuf,
    downloads: PathBuf,
}

static DIRS: OnceLock<Dirs> = OnceLock::new();

pub fn init(data: PathBuf, downloads: PathBuf) {
    let _ = DIRS.set(Dirs { data, downloads });
}

pub fn data_dir() -> PathBuf {
    match DIRS.get() {
        Some(d) => d.data.clone(),
        None => fallback_dir(),
    }
}

pub fn download_dir() -> PathBuf {
    let dir = match DIRS.get() {
        Some(d) => d.downloads.clone(),
        None => fallback_dir().join("Download"),
    };
    let _ = std::fs::create_dir_all(&dir);
    dir
}

fn fallback_dir() -> PathBuf {
    let base = std::env::var("HOME")
        .or_else(|_| std::env::var("USERPROFILE"))
        .map(PathBuf::from)
        .unwrap_or_else(|_| std::env::temp_dir());
    let dir = base.join("YtubeDownloader");
    let _ = std::fs::create_dir_all(&dir);
    dir
}
