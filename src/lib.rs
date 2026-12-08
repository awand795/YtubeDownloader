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

/// Sediakan simbol `std::__ndk1::__hash_memory` yang direferensikan oleh
/// `libskia.a` (skia-bindings) tetapi tidak diekspor oleh libc++_shared NDK 28.
/// Fungsi hash ini hanya perlu konsisten di dalam proses; nilai eksak tidak
/// mempengaruhi kebenaran, hanya performa hash map internal skia.
#[cfg(target_os = "android")]
#[export_name = "_ZNSt6__ndk113__hash_memoryEPKvm"]
pub extern "C" fn __hash_memory_compat(ptr: *const u8, size: usize) -> usize {
    // FNV-1a 64-bit.
    let mut hash: u64 = 0xcbf29ce484222325;
    if !ptr.is_null() {
        for i in 0..size {
            // SAFETY: caller menjamin ptr valid sepanjang `size` byte.
            let byte = unsafe { *ptr.add(i) };
            hash ^= byte as u64;
            hash = hash.wrapping_mul(0x100000001b3);
        }
    }
    hash as usize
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
