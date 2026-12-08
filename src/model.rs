//! Bentuk data yang dipakai UI, hasil normalisasi dari `rusty_ytdl`.

use serde::{Deserialize, Serialize};

use rusty_ytdl::{VideoFormat, VideoInfo};

/// Jenis unduhan yang bisa dihasilkan mesin.
#[derive(Clone, Copy, PartialEq, Eq, Debug, Serialize, Deserialize)]
pub enum Kind {
    /// Satu berkas dengan video dan audio sekaligus.
    VideoAudio,
    /// Berkas gambar tanpa trek suara.
    VideoOnly,
    /// Berkas audio saja.
    AudioOnly,
}

impl Kind {
    pub fn label(self) -> &'static str {
        match self {
            Kind::VideoAudio => "Video + Audio",
            Kind::VideoOnly => "Video saja",
            Kind::AudioOnly => "Audio saja",
        }
    }

    pub fn index(self) -> i32 {
        match self {
            Kind::VideoAudio => 0,
            Kind::VideoOnly => 1,
            Kind::AudioOnly => 2,
        }
    }

    pub fn from_index(index: i32) -> Kind {
        match index {
            1 => Kind::VideoOnly,
            2 => Kind::AudioOnly,
            _ => Kind::VideoAudio,
        }
    }
}

/// Satu baris pilihan kualitas.
#[derive(Clone, Debug)]
pub struct Format {
    pub itag: u64,
    pub kind: Kind,
    /// `1080p`, `128 kbps`, ...
    pub label: String,
    /// `MP4 · H.264 · 30 fps`
    pub detail: String,
    pub container: String,
    pub bytes: Option<u64>,
}

/// Detail satu video beserta semua pilihan unduhannya.
#[derive(Clone, Debug, Default)]
pub struct MediaInfo {
    pub id: String,
    pub url: String,
    pub title: String,
    pub uploader: String,
    pub duration_secs: u64,
    pub views: u64,
    pub thumb_url: String,
    pub formats: Vec<Format>,
}

impl MediaInfo {
    pub fn formats_of(&self, kind: Kind) -> Vec<Format> {
        self.formats.iter().filter(|f| f.kind == kind).cloned().collect()
    }

    pub fn has(&self, kind: Kind) -> bool {
        self.formats.iter().any(|f| f.kind == kind)
    }
}

/// Satu hasil pencarian judul.
#[derive(Clone, Debug)]
pub struct Hit {
    pub id: String,
    pub url: String,
    pub title: String,
    pub channel: String,
    pub duration_secs: u64,
    pub views: u64,
    pub thumb_url: String,
}

// ------------------------------------------------------------------ konversi

pub fn media_from_ytdl(info: &VideoInfo, url: &str) -> MediaInfo {
    let details = &info.video_details;

    let mut formats = Vec::new();
    formats.extend(collect_video_audio(&info.formats, details.length_seconds.as_str()));
    formats.extend(collect_video_only(&info.formats, details.length_seconds.as_str()));
    formats.extend(collect_audio_only(&info.formats, details.length_seconds.as_str()));

    MediaInfo {
        id: details.video_id.clone(),
        url: url.to_string(),
        title: if details.title.trim().is_empty() {
            "Video tanpa judul".to_string()
        } else {
            details.title.clone()
        },
        uploader: details
            .author
            .as_ref()
            .map(|a| a.name.clone())
            .filter(|n| !n.trim().is_empty())
            .unwrap_or_else(|| details.owner_channel_name.clone()),
        duration_secs: details.length_seconds.parse().unwrap_or(0),
        views: details.view_count.parse().unwrap_or(0),
        thumb_url: best_thumbnail(&details.thumbnails),
        formats,
    }
}

fn best_thumbnail(list: &[rusty_ytdl::Thumbnail]) -> String {
    list.iter()
        .max_by_key(|t| t.width * t.height)
        .map(|t| t.url.clone())
        .unwrap_or_default()
}

fn duration_secs(length_seconds: &str) -> u64 {
    length_seconds.parse().unwrap_or(0)
}

/// Format progresif: video dan audio sudah menyatu, bisa disimpan apa adanya.
fn collect_video_audio(formats: &[VideoFormat], length: &str) -> Vec<Format> {
    let mut best: Vec<&VideoFormat> = Vec::new();
    for f in formats.iter().filter(|f| f.has_video && f.has_audio) {
        if f.height.unwrap_or(0) == 0 {
            continue;
        }
        match best
            .iter_mut()
            .find(|b| b.height == f.height && b.mime_type.container == f.mime_type.container)
        {
            Some(slot) => {
                if f.bitrate > slot.bitrate {
                    *slot = f;
                }
            }
            None => best.push(f),
        }
    }
    best.sort_by(|a, b| b.height.cmp(&a.height));
    best.iter()
        .map(|f| video_format(f, Kind::VideoAudio, length))
        .collect()
}

/// Format video tanpa suara (perlu alat tambahan untuk menyatukan audio).
fn collect_video_only(formats: &[VideoFormat], length: &str) -> Vec<Format> {
    let mut best: Vec<&VideoFormat> = Vec::new();
    for f in formats.iter().filter(|f| f.has_video && !f.has_audio) {
        if f.height.unwrap_or(0) == 0 {
            continue;
        }
        match best
            .iter_mut()
            .find(|b| b.height == f.height && b.mime_type.container == f.mime_type.container)
        {
            Some(slot) => {
                if f.bitrate > slot.bitrate {
                    *slot = f;
                }
            }
            None => best.push(f),
        }
    }
    best.sort_by(|a, b| b.height.cmp(&a.height));
    best.iter()
        .map(|f| video_format(f, Kind::VideoOnly, length))
        .collect()
}

fn video_format(f: &VideoFormat, kind: Kind, length: &str) -> Format {
    let height = f.height.unwrap_or(0);
    let container = f.mime_type.container.to_uppercase();

    let mut parts: Vec<String> = vec![container.clone()];
    if let Some(codec) = f.mime_type.codecs.first() {
        parts.push(codec_label(codec));
    }
    if let Some(fps) = f.fps.filter(|fps| *fps > 30) {
        parts.push(format!("{fps} fps"));
    }
    if kind == Kind::VideoOnly {
        parts.push("tanpa audio".to_string());
    }

    let bytes = f
        .content_length
        .as_deref()
        .and_then(|v| v.parse::<u64>().ok())
        .filter(|v| *v > 0)
        .or_else(|| estimate(f.bitrate, length));

    Format {
        itag: f.itag,
        kind,
        label: f
            .quality_label
            .clone()
            .filter(|q| !q.is_empty())
            .unwrap_or_else(|| format!("{height}p")),
        detail: parts.join(" · "),
        container: f.mime_type.container.to_lowercase(),
        bytes,
    }
}

/// Format audio murni, satu baris per tingkat bitrate.
fn collect_audio_only(formats: &[VideoFormat], length: &str) -> Vec<Format> {
    let mut best: Vec<&VideoFormat> = Vec::new();
    for f in formats.iter().filter(|f| f.has_audio && !f.has_video) {
        let kbps = audio_kbps(f);
        match best.iter_mut().find(|b| audio_kbps(b) / 16 == kbps / 16) {
            Some(slot) => {
                if f.bitrate > slot.bitrate {
                    *slot = f;
                }
            }
            None => best.push(f),
        }
    }
    best.sort_by(|a, b| audio_kbps(b).cmp(&audio_kbps(a)));

    best.iter()
        .map(|f| {
            let kbps = audio_kbps(f);
            let container = f.mime_type.container.to_uppercase();
            let mut parts = vec![container];
            if let Some(codec) = f.mime_type.codecs.first() {
                parts.push(codec_label(codec));
            }
            Format {
                itag: f.itag,
                kind: Kind::AudioOnly,
                label: format!("{kbps} kbps"),
                detail: parts.join(" · "),
                container: f.mime_type.container.to_lowercase(),
                bytes: f
                    .content_length
                    .as_deref()
                    .and_then(|v| v.parse::<u64>().ok())
                    .filter(|v| *v > 0)
                    .or_else(|| estimate(kbps * 1000, length)),
            }
        })
        .collect()
}

fn audio_kbps(f: &VideoFormat) -> u64 {
    f.audio_bitrate
        .unwrap_or(f.bitrate)
        .saturating_div(1000)
        .max(1)
}

/// Perkiraan kasar ukuran berkas dari bitrate (bit per detik).
fn estimate(bitrate: u64, length_seconds: &str) -> Option<u64> {
    let secs = duration_secs(length_seconds);
    if bitrate == 0 || secs == 0 {
        return None;
    }
    Some(bitrate.saturating_mul(secs) / 8)
}

pub fn codec_label(raw: &str) -> String {
    let codec = raw.to_lowercase();
    if codec.starts_with("avc") || codec.contains("h264") {
        "H.264".into()
    } else if codec.starts_with("hev") || codec.starts_with("hvc") || codec.contains("hevc") {
        "HEVC".into()
    } else if codec.starts_with("av01") || codec.contains("av1") {
        "AV1".into()
    } else if codec.starts_with("vp09") || codec.starts_with("vp9") {
        "VP9".into()
    } else if codec.starts_with("vp8") {
        "VP8".into()
    } else if codec.starts_with("mp4a") || codec.contains("aac") {
        "AAC".into()
    } else if codec.contains("opus") {
        "Opus".into()
    } else if codec.contains("vorbis") {
        "Vorbis".into()
    } else if codec.contains("mp3") {
        "MP3".into()
    } else {
        raw.to_uppercase()
    }
}

// ------------------------------------------------------------------ formatter

pub fn format_bytes(bytes: u64) -> String {
    const UNITS: [&str; 5] = ["B", "KB", "MB", "GB", "TB"];
    let mut value = bytes as f64;
    let mut unit = 0;
    while value >= 1024.0 && unit < UNITS.len() - 1 {
        value /= 1024.0;
        unit += 1;
    }
    if unit == 0 {
        format!("{bytes} B")
    } else {
        format!("{value:.1} {}", UNITS[unit])
    }
}

pub fn format_duration(secs: u64) -> String {
    let h = secs / 3600;
    let m = (secs % 3600) / 60;
    let s = secs % 60;
    if h > 0 {
        format!("{h}:{m:02}:{s:02}")
    } else {
        format!("{m}:{s:02}")
    }
}

pub fn format_views(views: u64) -> String {
    if views >= 1_000_000_000 {
        format!("{:.1} M tayangan", views as f64 / 1_000_000_000.0)
    } else if views >= 1_000_000 {
        format!("{:.1} jt tayangan", views as f64 / 1_000_000.0)
    } else if views >= 1_000 {
        format!("{:.1} rb tayangan", views as f64 / 1_000.0)
    } else {
        format!("{views} tayangan")
    }
}

/// Nama berkas yang aman untuk semua sistem berkas Android.
pub fn safe_file_name(title: &str, id: &str, ext: &str) -> String {
    let mut cleaned: String = title
        .chars()
        .map(|c| match c {
            '/' | '\\' | ':' | '*' | '?' | '"' | '<' | '>' | '|' | '\n' | '\r' | '\t' => '_',
            c => c,
        })
        .collect();
    cleaned = cleaned.trim().trim_matches('.').to_string();
    if cleaned.chars().count() > 80 {
        cleaned = cleaned.chars().take(80).collect::<String>().trim().to_string();
    }
    if cleaned.is_empty() {
        cleaned = "video".to_string();
    }
    let id = if id.is_empty() { "youtube" } else { id };
    format!("{cleaned} [{id}].{ext}")
}
