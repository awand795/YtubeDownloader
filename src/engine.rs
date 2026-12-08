//! Mesin unduh: pembungkus tipis di atas `rusty_ytdl` (ekstraksi YouTube
//! pure-Rust, tanpa Python, tanpa subprocess).

use std::cmp::Ordering;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering as AtomicOrdering};
use std::sync::{Arc, OnceLock};

use rusty_ytdl::search::{SearchOptions, SearchResult, YouTube};
use rusty_ytdl::{
    DownloadOptions, RequestOptions, Video, VideoFormat, VideoOptions, VideoQuality,
    VideoSearchOptions,
};

use crate::model::{self, Hit, MediaInfo};

fn runtime() -> &'static tokio::runtime::Runtime {
    static RT: OnceLock<tokio::runtime::Runtime> = OnceLock::new();
    RT.get_or_init(|| {
        tokio::runtime::Builder::new_multi_thread()
            .enable_all()
            .build()
            .expect("gagal membuat runtime tokio")
    })
}

fn describe(err: impl std::fmt::Display) -> String {
    let text = err.to_string();
    let lower = text.to_lowercase();
    if lower.contains("sign in") || lower.contains("bot") {
        "YouTube meminta verifikasi (\"Sign in to confirm you're not a bot\"). Coba lagi beberapa saat lagi."
            .to_string()
    } else if lower.contains("video unavailable") || lower.contains("not available") {
        "Video tidak tersedia (privat, dibatasi wilayah, atau sudah dihapus).".to_string()
    } else if lower.contains("error sending request") || lower.contains("timeout") {
        "Koneksi ke YouTube gagal. Periksa jaringan lalu coba lagi.".to_string()
    } else if text.is_empty() {
        "Mesin unduh gagal memproses permintaan.".to_string()
    } else {
        text
    }
}

/// Menerima tautan YouTube lengkap atau ID 11 karakter.
pub fn normalize_url(input: &str) -> String {
    let trimmed = input.trim();
    if trimmed.starts_with("http://") || trimmed.starts_with("https://") {
        return trimmed.to_string();
    }
    if trimmed.len() == 11
        && trimmed
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
    {
        return format!("https://www.youtube.com/watch?v={trimmed}");
    }
    trimmed.to_string()
}

/// True bila input tampak seperti tautan/ID, bukan kata kunci pencarian.
pub fn looks_like_link(input: &str) -> bool {
    let trimmed = input.trim();
    trimmed.contains("youtube.com/")
        || trimmed.starts_with("http://")
        || trimmed.starts_with("https://")
        || trimmed.starts_with("youtu.be/")
        || (trimmed.len() == 11
            && trimmed
                .chars()
                .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_'))
}

pub fn analyze(url: &str) -> Result<MediaInfo, String> {
    let url = normalize_url(url);
    runtime().block_on(async {
        let video = Video::new(&url).map_err(describe)?;
        let info = video.get_info().await.map_err(describe)?;
        let media = model::media_from_ytdl(&info, &url);
        if media.formats.is_empty() {
            return Err("Tidak ada format yang bisa diunduh untuk video ini.".to_string());
        }
        Ok(media)
    })
}

pub fn search(query: &str, limit: u64) -> Result<Vec<Hit>, String> {
    runtime().block_on(async {
        let youtube = YouTube::new().map_err(describe)?;
        let options = SearchOptions {
            limit,
            ..Default::default()
        };
        let results = youtube
            .search(query, Some(&options))
            .await
            .map_err(describe)?;

        Ok(results
            .into_iter()
            .filter_map(|result| match result {
                SearchResult::Video(video) => Some(Hit {
                    id: video.id.clone(),
                    url: format!("https://www.youtube.com/watch?v={}", video.id),
                    title: video.title,
                    channel: video.channel.name,
                    duration_secs: video.duration,
                    views: video.views,
                    thumb_url: video
                        .thumbnails
                        .iter()
                        .max_by_key(|t| t.width * t.height)
                        .map(|t| t.url.clone())
                        .unwrap_or_default(),
                }),
                _ => None,
            })
            .collect())
    })
}

/// Mengunduh satu format tertentu ke `dest`.
///
/// `on_progress` dipanggil dengan jumlah byte yang sudah ditulis; `cancel`
/// dicek di antara potongan data sehingga unduhan bisa dihentikan kapan saja.
pub fn download(
    url: &str,
    itag: u64,
    dest: &PathBuf,
    cancel: &AtomicBool,
    mut on_progress: impl FnMut(u64),
) -> Result<u64, String> {
    let url = normalize_url(url);
    let result = runtime().block_on(async {
        let filter = VideoSearchOptions::Custom(Arc::new(move |f: &VideoFormat| f.itag == itag));
        let options = VideoOptions {
            quality: VideoQuality::Custom(
                filter.clone(),
                Arc::new(|_: &VideoFormat, _: &VideoFormat| Ordering::Equal),
            ),
            filter,
            download_options: DownloadOptions::default(),
            request_options: RequestOptions::default(),
        };

        let video = Video::new_with_options(&url, options).map_err(describe)?;
        let stream = video.stream().await.map_err(describe)?;

        let mut file =
            std::fs::File::create(dest).map_err(|e| format!("Gagal membuat berkas: {e}"))?;
        let mut written: u64 = 0;

        loop {
            if cancel.load(AtomicOrdering::Relaxed) {
                let _ = std::fs::remove_file(dest);
                return Err("Unduhan dibatalkan.".to_string());
            }
            match stream.chunk().await {
                Ok(Some(chunk)) => {
                    use std::io::Write;
                    file.write_all(&chunk)
                        .map_err(|e| format!("Gagal menulis berkas: {e}"))?;
                    written += chunk.len() as u64;
                    on_progress(written);
                }
                Ok(None) => break,
                Err(err) => {
                    let _ = std::fs::remove_file(dest);
                    return Err(describe(err));
                }
            }
        }

        if written == 0 {
            let _ = std::fs::remove_file(dest);
            return Err("YouTube tidak mengirim data apa pun untuk format ini.".to_string());
        }
        Ok(written)
    });

    if result.is_err() {
        let _ = std::fs::remove_file(dest);
    }
    result
}

/// Mengambil gambar thumbnail dan mengubahnya menjadi RGBA untuk Slint.
pub fn fetch_thumbnail(url: &str) -> Option<(Vec<u8>, u32, u32)> {
    if url.trim().is_empty() {
        return None;
    }
    let bytes = runtime().block_on(async {
        let client = reqwest::Client::builder()
            .timeout(std::time::Duration::from_secs(15))
            .build()
            .ok()?;
        let response = client.get(url).send().await.ok()?;
        if !response.status().is_success() {
            return None;
        }
        response.bytes().await.ok()
    })?;

    let image = image::load_from_memory(&bytes).ok()?;
    let image = image.thumbnail(640, 360).to_rgba8();
    let (width, height) = image.dimensions();
    Some((image.into_raw(), width, height))
}
