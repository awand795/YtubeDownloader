//! Antrean unduhan: satu unduhan berjalan pada satu waktu, sisanya menunggu.

use std::collections::VecDeque;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::Sender;
use std::sync::{Arc, Condvar, Mutex};
use std::time::{Duration, Instant};

use crate::bus::Msg;
use crate::engine;
use crate::model::Kind;
use crate::store;

pub struct Task {
    pub url: String,
    pub title: String,
    pub quality: String,
    pub kind: Kind,
    pub itag: u64,
    pub dest: PathBuf,
    pub total: u64,
}

struct State {
    pending: VecDeque<(u64, Task)>,
    active: Option<(u64, Arc<AtomicBool>)>,
    next_id: u64,
}

pub struct Queue {
    state: Mutex<State>,
    wake: Condvar,
    tx: Sender<Msg>,
}

impl Queue {
    pub fn new(tx: Sender<Msg>) -> Arc<Self> {
        Arc::new(Self {
            state: Mutex::new(State {
                pending: VecDeque::new(),
                active: None,
                next_id: 1,
            }),
            wake: Condvar::new(),
            tx,
        })
    }

    /// Menambahkan unduhan ke antrean dan mengembalikan id-nya.
    pub fn enqueue(&self, task: Task) -> u64 {
        let id = {
            let mut state = self.state.lock().unwrap();
            let id = state.next_id;
            state.next_id += 1;
            state.pending.push_back((id, task));
            id
        };
        self.wake.notify_all();
        id
    }

    /// Membatalkan unduhan yang sedang berjalan atau masih menunggu.
    pub fn cancel(&self, id: u64) {
        let mut state = self.state.lock().unwrap();
        if let Some(pos) = state.pending.iter().position(|(task_id, _)| *task_id == id) {
            state.pending.remove(pos);
            drop(state);
            let _ = self.tx.send(Msg::JobDone { id, error: None });
            return;
        }
        if let Some((active_id, flag)) = &state.active {
            if *active_id == id {
                flag.store(true, Ordering::Relaxed);
            }
        }
    }

    /// Thread yang mengambil tugas dari antrean satu per satu.
    pub fn spawn_worker(self: &Arc<Self>) {
        let queue = Arc::clone(self);
        std::thread::spawn(move || queue.run());
    }

    fn run(&self) {
        loop {
            let (id, task, cancel) = {
                let mut state = self.state.lock().unwrap();
                loop {
                    if let Some((id, task)) = state.pending.pop_front() {
                        let cancel = Arc::new(AtomicBool::new(false));
                        state.active = Some((id, Arc::clone(&cancel)));
                        break (id, task, cancel);
                    }
                    state = self
                        .wake
                        .wait_timeout(state, Duration::from_millis(400))
                        .map(|(guard, _)| guard)
                        .unwrap_or_else(|poisoned| poisoned.into_inner().0);
                }
            };

            let _ = self.tx.send(Msg::JobStarted {
                id,
                title: task.title.clone(),
            });

            let started = Instant::now();
            let mut last_emit = Instant::now();
            let mut last_bytes: u64 = 0;

            let result = engine::download(&task.url, task.itag, &task.dest, &cancel, |written| {
                if last_emit.elapsed() >= Duration::from_millis(150) {
                    let elapsed = last_emit.elapsed().as_secs_f64().max(0.001);
                    let speed = ((written.saturating_sub(last_bytes)) as f64 / elapsed) as u64;
                    last_emit = Instant::now();
                    last_bytes = written;
                    let _ = self.tx.send(Msg::Progress {
                        id,
                        written,
                        total: task.total,
                        speed,
                    });
                }
            });

            {
                let mut state = self.state.lock().unwrap();
                state.active = None;
            }

            match result {
                Ok(bytes) => {
                    store::push_history(store::HistoryEntry {
                        title: task.title.clone(),
                        url: task.url.clone(),
                        quality: task.quality.clone(),
                        kind: task.kind,
                        path: task.dest.to_string_lossy().to_string(),
                        bytes,
                        finished_at: store::now_epoch(),
                    });
                    let _ = self.tx.send(Msg::Progress {
                        id,
                        written: bytes,
                        total: bytes.max(1),
                        speed: 0,
                    });
                    let _ = self.tx.send(Msg::JobDone { id, error: None });
                    let _ = self.tx.send(Msg::HistoryChanged);
                    let elapsed = started.elapsed().as_secs_f64().max(0.001);
                    let _ = self.tx.send(Msg::Status(format!(
                        "Selesai: {} ({}/s)",
                        task.quality,
                        crate::model::format_bytes((bytes as f64 / elapsed) as u64)
                    )));
                }
                Err(err) => {
                    let _ = self.tx.send(Msg::JobDone {
                        id,
                        error: Some(err.clone()),
                    });
                    let _ = self.tx.send(Msg::Status(err));
                }
            }
        }
    }
}
