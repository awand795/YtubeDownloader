//! YtubeDownloader — pengunduh YouTube untuk Android, ditulis penuh dengan Rust.

slint::include_modules!();

pub mod app;
pub mod bus;
pub mod downloader;
pub mod engine;
pub mod model;
pub mod paths;
pub mod store;

pub fn run() -> Result<(), slint::PlatformError> {
    app::run()
}

/// Titik masuk Android (`android-activity`). Dipanggil oleh `NativeActivity`.
#[cfg(target_os = "android")]
#[unsafe(no_mangle)]
fn android_main(app: slint::android::AndroidApp) {
    use std::path::PathBuf;

    let data = app
        .internal_data_path()
        .unwrap_or_else(|| PathBuf::from("/data/local/tmp"));
    let downloads = app
        .external_data_path()
        .unwrap_or_else(|| data.clone())
        .join("Download");
    paths::init(data, downloads);

    if let Err(err) = slint::android::init(app) {
        eprintln!("YtubeDownloader: gagal memulai backend Android: {err}");
        return;
    }
    if let Err(err) = app::run() {
        eprintln!("YtubeDownloader: antarmuka berhenti: {err}");
    }
}
