//! Perekat antara antarmuka Slint, mesin unduh, dan penyimpanan.

use std::cell::RefCell;
use std::rc::Rc;
use std::sync::mpsc::{channel, Sender};
use std::time::Duration;

use slint::{ComponentHandle, Model, ModelRc, SharedPixelBuffer, VecModel};

use crate::bus::Msg;
use crate::downloader::{Queue, Task};
use crate::engine;
use crate::model::{self, format_bytes, format_duration, format_views, Kind, MediaInfo};
use crate::paths;
use crate::store;
use crate::{AppWindow, HistoryRow, HitRow, JobRow, QualityRow};

#[derive(Default)]
struct State {
    current: Option<MediaInfo>,
    hits: Vec<model::Hit>,
    kind: Option<Kind>,
}

impl State {
    fn kind(&self) -> Kind {
        self.kind.unwrap_or(Kind::VideoAudio)
    }
}

pub fn run() -> Result<(), slint::PlatformError> {
    let ui = AppWindow::new()?;

    let (tx, rx) = channel::<Msg>();
    let queue = Queue::new(tx.clone());
    queue.spawn_worker();

    let state = Rc::new(RefCell::new(State {
        kind: Some(Kind::VideoAudio),
        ..State::default()
    }));

    ui.set_storage_path(paths::download_dir().to_string_lossy().to_string().into());
    refresh_history(&ui);

    // ------------------------------------------------------------ pencarian
    {
        let weak = ui.as_weak();
        let tx = tx.clone();
        ui.on_do_search(move |text| {
            let query = text.trim().to_string();
            if query.is_empty() {
                if let Some(ui) = weak.upgrade() {
                    ui.set_status("Masukkan tautan YouTube atau kata kunci.".into());
                }
                return;
            }
            let tx = tx.clone();
            if let Some(ui) = weak.upgrade() {
                ui.set_busy(true);
            }

            if engine::looks_like_link(&query) {
                spawn_analyze(tx, query);
            } else {
                let _ = tx.send(Msg::SearchBusy);
                std::thread::spawn(move || {
                    let result = engine::search(&query, 15);
                    let _ = tx.send(Msg::SearchDone(result));
                });
            }
        });
    }

    {
        let weak = ui.as_weak();
        let tx = tx.clone();
        let state = Rc::clone(&state);
        ui.on_pick_hit(move |idx| {
            let url = {
                let guard = state.borrow();
                guard.hits.get(idx as usize).map(|hit| hit.url.clone())
            };
            if let Some(url) = url {
                if let Some(ui) = weak.upgrade() {
                    ui.set_busy(true);
                }
                spawn_analyze(tx.clone(), url);
            }
        });
    }

    {
        let weak = ui.as_weak();
        let state = Rc::clone(&state);
        ui.on_set_kind(move |kind| {
            if let Some(ui) = weak.upgrade() {
                let kind = Kind::from_index(kind);
                state.borrow_mut().kind = Some(kind);
                ui.set_kind(kind.index());
                rebuild_qualities(&ui, &state.borrow());
            }
        });
    }

    // ------------------------------------------------------------- unduhan
    {
        let weak = ui.as_weak();
        let state = Rc::clone(&state);
        let queue = queue.clone();
        ui.on_start_download(move |idx| {
            let Some(ui) = weak.upgrade() else { return };
            let (media, kind) = {
                let guard = state.borrow();
                (guard.current.clone(), guard.kind())
            };
            let Some(media) = media else { return };

            let formats = media.formats_of(kind);
            let Some(format) = formats.get(idx as usize).cloned() else {
                ui.set_status("Pilihan kualitas tidak tersedia lagi, muat ulang video.".into());
                return;
            };

            let file_name = model::safe_file_name(&media.title, &media.id, &format.container);
            let dest = paths::download_dir().join(&file_name);

            let id = queue.enqueue(Task {
                url: media.url.clone(),
                title: media.title.clone(),
                quality: format.label.clone(),
                kind,
                itag: format.itag,
                dest,
                total: format.bytes.unwrap_or(0),
            });

            let mut rows: Vec<JobRow> = ui.get_jobs().iter().collect();
            rows.push(JobRow {
                id: id as i32,
                title: media.title.clone().into(),
                detail: "menunggu antrean…".into(),
                progress: 0.0,
            });
            ui.set_jobs(model(rows));
            ui.set_status(format!("{} ditambahkan ke antrean.", format.label).into());
        });
    }

    {
        let weak = ui.as_weak();
        let queue = queue.clone();
        ui.on_cancel_job(move |id| {
            queue.cancel(id as u64);
            if let Some(ui) = weak.upgrade() {
                let rows: Vec<JobRow> = ui.get_jobs().iter().filter(|row| row.id != id).collect();
                ui.set_jobs(model(rows));
            }
        });
    }

    // ----------------------------------------------------------- riwayat
    {
        let weak = ui.as_weak();
        ui.on_remove_history(move |idx| {
            store::remove_history_entry(idx as usize);
            if let Some(ui) = weak.upgrade() {
                refresh_history(&ui);
            }
        });
    }

    {
        let weak = ui.as_weak();
        ui.on_clear_history(move || {
            store::clear_history();
            if let Some(ui) = weak.upgrade() {
                refresh_history(&ui);
            }
        });
    }

    // ------------------------------------------------- pump pesan ke UI
    let weak = ui.as_weak();
    let state_timer = Rc::clone(&state);
    let timer = slint::Timer::default();
    timer.start(
        slint::TimerMode::Repeated,
        Duration::from_millis(120),
        move || {
            let Some(ui) = weak.upgrade() else { return };
            while let Ok(msg) = rx.try_recv() {
                handle(&ui, msg, &state_timer);
            }
        },
    );

    ui.run()?;
    drop(timer);
    Ok(())
}

fn spawn_analyze(tx: Sender<Msg>, url: String) {
    std::thread::spawn(move || {
        let result = engine::analyze(&url);
        let thumb = match &result {
            Ok(info) => Some(engine::fetch_thumbnail(&info.thumb_url)),
            Err(_) => None,
        };
        let _ = tx.send(Msg::AnalyzeDone(result));
        if let Some(Some((bytes, width, height))) = thumb {
            let _ = tx.send(Msg::Thumbnail(bytes, width, height));
        }
    });
}

fn handle(ui: &AppWindow, msg: Msg, state: &Rc<RefCell<State>>) {
    match msg {
        Msg::SearchBusy => {
            ui.set_busy(true);
            ui.set_status("Mencari di YouTube…".into());
        }
        Msg::SearchDone(result) => {
            ui.set_busy(false);
            match result {
                Ok(hits) => {
                    let count = hits.len();
                    let mut rows = Vec::with_capacity(count);
                    for (idx, hit) in hits.iter().enumerate() {
                        rows.push(HitRow {
                            idx: idx as i32,
                            title: hit.title.clone().into(),
                            meta: format!(
                                "{} · {} · {}",
                                hit.channel,
                                format_duration(hit.duration_secs),
                                format_views(hit.views)
                            )
                            .into(),
                        });
                    }
                    ui.set_hits(model(rows));
                    ui.set_has_info(false);
                    ui.set_status(
                        if count == 0 {
                            "Tidak ada hasil. Coba kata kunci lain.".to_string()
                        } else {
                            format!("{count} hasil. Ketuk salah satu untuk melihat kualitas.")
                        }
                        .into(),
                    );
                    state.borrow_mut().hits = hits;
                }
                Err(err) => {
                    ui.set_status(err.into());
                }
            }
        }
        Msg::AnalyzeBusy => {
            ui.set_busy(true);
            ui.set_status("Mengambil daftar format…".into());
        }
        Msg::AnalyzeDone(result) => {
            ui.set_busy(false);
            match result {
                Ok(info) => {
                    ui.set_info_title(info.title.clone().into());
                    ui.set_info_uploader(info.uploader.clone().into());
                    ui.set_info_meta(
                        format!(
                            "{} · {} · {} format",
                            format_duration(info.duration_secs),
                            format_views(info.views),
                            info.formats.len()
                        )
                        .into(),
                    );
                    ui.set_thumb(Default::default());
                    ui.set_has_info(true);
                    ui.set_status(
                        format!("{} pilihan format tersedia.", info.formats.len()).into(),
                    );

                    let mut guard = state.borrow_mut();
                    if !info.has(guard.kind()) {
                        guard.kind = if info.has(Kind::VideoAudio) {
                            Some(Kind::VideoAudio)
                        } else if info.has(Kind::VideoOnly) {
                            Some(Kind::VideoOnly)
                        } else {
                            Some(Kind::AudioOnly)
                        };
                        ui.set_kind(guard.kind().index());
                    }
                    guard.current = Some(info);
                    rebuild_qualities(ui, &guard);
                }
                Err(err) => {
                    ui.set_status(err.into());
                }
            }
        }
        Msg::Thumbnail(bytes, width, height) => {
            let buffer =
                SharedPixelBuffer::<slint::Rgba8Pixel>::clone_from_slice(&bytes, width, height);
            ui.set_thumb(slint::Image::from_rgba8(buffer));
        }
        Msg::JobStarted { id, title } => {
            let mut rows: Vec<JobRow> = ui.get_jobs().iter().collect();
            if let Some(row) = rows.iter_mut().find(|row| row.id == id as i32) {
                row.detail = "menghubungkan…".into();
                row.title = title.into();
            }
            ui.set_jobs(model(rows));
        }
        Msg::Progress {
            id,
            written,
            total,
            speed,
        } => {
            let mut rows: Vec<JobRow> = ui.get_jobs().iter().collect();
            if let Some(row) = rows.iter_mut().find(|row| row.id == id as i32) {
                let fraction = if total > 0 {
                    (written as f32 / total as f32).clamp(0.0, 1.0)
                } else {
                    0.0
                };
                row.progress = fraction;
                row.detail = if total > 0 {
                    format!(
                        "{} / {} · {}/s · {:.0}%",
                        format_bytes(written),
                        format_bytes(total),
                        format_bytes(speed),
                        fraction * 100.0
                    )
                } else {
                    format!("{} · {}/s", format_bytes(written), format_bytes(speed))
                }
                .into();
            }
            ui.set_jobs(model(rows));
        }
        Msg::JobDone { id, error } => {
            let rows: Vec<JobRow> = ui.get_jobs().iter().filter(|row| row.id != id as i32).collect();
            ui.set_jobs(model(rows));
            if let Some(err) = error {
                ui.set_status(err.into());
            }
        }
        Msg::Status(text) => ui.set_status(text.into()),
        Msg::HistoryChanged => refresh_history(ui),
    }
}

fn rebuild_qualities(ui: &AppWindow, state: &State) {
    let kind = state.kind();
    let rows: Vec<QualityRow> = match &state.current {
        Some(info) => info
            .formats_of(kind)
            .iter()
            .enumerate()
            .map(|(idx, format)| QualityRow {
                idx: idx as i32,
                label: format.label.clone().into(),
                detail: format.detail.clone().into(),
                size: match format.bytes {
                    Some(bytes) => format!("± {}", format_bytes(bytes)),
                    None => "ukuran tidak diketahui".to_string(),
                }
                .into(),
            })
            .collect(),
        None => Vec::new(),
    };
    ui.set_qualities(model(rows));
}

fn refresh_history(ui: &AppWindow) {
    let entries = store::load_history();
    let total: u64 = entries.iter().map(|entry| entry.bytes).sum();
    let rows: Vec<HistoryRow> = entries
        .iter()
        .enumerate()
        .map(|(idx, entry)| HistoryRow {
            idx: idx as i32,
            title: entry.title.clone().into(),
            detail: format!(
                "{} · {} · {} · {}",
                entry.kind.label(),
                entry.quality,
                format_bytes(entry.bytes),
                store::format_epoch(entry.finished_at)
            )
            .into(),
        })
        .collect();
    ui.set_history(model(rows));
    let summary = format!("{} berkas · {}", entries.len(), format_bytes(total));
    ui.set_history_summary(summary.clone().into());
    ui.set_storage_summary(summary.into());
}

fn model<T: Clone + 'static>(rows: Vec<T>) -> ModelRc<T> {
    Rc::new(VecModel::from(rows)).into()
}
