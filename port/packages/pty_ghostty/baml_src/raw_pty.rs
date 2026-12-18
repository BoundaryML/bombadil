use std::{
    io::{Read, Write},
    sync::{Arc, Mutex, mpsc},
    time::{Duration, Instant},
};

use baml_pty_ghostty::{
    AsyncBaml, BamlBytes, BamlStr, Ref, Throws, impls,
    root::{
        ProcessExitStatus, PtyChunk, PtyEmpty, PtyEnded, PtyError,
        PtyReadResult, PtySpawnConfig,
    },
};
use portable_pty::{
    Child, ChildKiller, CommandBuilder, ExitStatus, MasterPty, NativePtySystem,
    PtySize, PtySystem,
};

const INPUT_QUEUE_CAPACITY: usize = 128;
const OUTPUT_QUEUE_CAPACITY: usize = 64;
const READ_BUFFER_BYTES: usize = 4096;

struct PtyState {
    killer: Option<Box<dyn ChildKiller + Send + Sync>>,
    input_tx: Option<mpsc::SyncSender<Vec<u8>>>,
    master: Option<Box<dyn MasterPty + Send + 'static>>,
    reader_thread: Option<std::thread::JoinHandle<()>>,
    writer_thread: Option<std::thread::JoinHandle<()>>,
    exit_status: Option<ProcessExitStatus>,
    dropped_input_count: i64,
    last_input_dropped_ms: Option<i64>,
    closed: bool,
}

/// Low-level PTY child process backed by `portable-pty`.
///
/// Uses dedicated OS threads for reading and writing the PTY master so
/// neither side can block the BAML executor, and separates the output
/// receiver and child handle locks from control state so `kill()` can
/// always interrupt an in-flight `read_timeout()` or `wait()`.
pub struct RawPty {
    started_at: Instant,
    state: Mutex<PtyState>,
    child: Mutex<Option<Box<dyn Child + Send + Sync>>>,
    output_rx: Mutex<Option<mpsc::Receiver<Vec<u8>>>>,
}

fn validate_dimensions(rows: i64, cols: i64) -> Result<(u16, u16), PtyError> {
    let r = u16::try_from(rows).ok().filter(|&v| v > 0).ok_or_else(|| {
        PtyError::new(format!("invalid PTY rows: {rows} (expected 1..=65535)"))
    })?;
    let c = u16::try_from(cols).ok().filter(|&v| v > 0).ok_or_else(|| {
        PtyError::new(format!("invalid PTY cols: {cols} (expected 1..=65535)"))
    })?;
    Ok((r, c))
}

fn convert_exit_status(status: ExitStatus) -> ProcessExitStatus {
    ProcessExitStatus {
        code: i64::from(status.exit_code()),
        signal: status.signal().map(BamlStr::from),
    }
}

impl RawPty {
    fn lock_state(&self) -> std::sync::MutexGuard<'_, PtyState> {
        self.state.lock().unwrap_or_else(|e| e.into_inner())
    }

    fn lock_child(
        &self,
    ) -> std::sync::MutexGuard<'_, Option<Box<dyn Child + Send + Sync>>> {
        self.child.lock().unwrap_or_else(|e| e.into_inner())
    }

    fn lock_output(
        &self,
    ) -> std::sync::MutexGuard<'_, Option<mpsc::Receiver<Vec<u8>>>> {
        self.output_rx.lock().unwrap_or_else(|e| e.into_inner())
    }

    fn elapsed_millis(&self) -> i64 {
        self.started_at.elapsed().as_millis().min(i64::MAX as u128) as i64
    }

    fn enqueue_write(&self, bytes: Vec<u8>) -> Result<bool, PtyError> {
        let mut state = self.lock_state();
        if state.closed {
            return Err(PtyError::new("PTY is closed"));
        }
        let Some(tx) = state.input_tx.as_ref() else {
            return Err(PtyError::new("PTY input stream is closed"));
        };
        match tx.try_send(bytes) {
            Ok(()) => Ok(true),
            Err(mpsc::TrySendError::Full(_)) => {
                state.dropped_input_count += 1;
                state.last_input_dropped_ms = Some(self.elapsed_millis());
                Ok(false)
            }
            Err(mpsc::TrySendError::Disconnected(_)) => {
                Err(PtyError::new("PTY writer thread has exited"))
            }
        }
    }

    fn poll_exit_status(&self) -> Result<Option<ProcessExitStatus>, PtyError> {
        if let Some(cached) = self.lock_state().exit_status.clone() {
            return Ok(Some(cached));
        }
        // If `wait()` currently holds `self.child`, the process has not finished yet.
        let Ok(mut child_guard) = self.child.try_lock() else {
            return Ok(None);
        };
        let Some(child) = child_guard.as_mut() else {
            return Ok(self.lock_state().exit_status.clone());
        };
        match child.try_wait().map_err(PtyError::from_display)? {
            Some(status) => {
                let converted = convert_exit_status(status);
                child_guard.take();
                drop(child_guard);
                let mut state = self.lock_state();
                state.exit_status = Some(converted.clone());
                state.killer.take();
                Ok(Some(converted))
            }
            None => Ok(None),
        }
    }

    fn cleanup(&self) {
        let killer = {
            let mut state = self.lock_state();
            state.closed = true;
            state.input_tx.take();
            state.master.take();
            // Detach background threads rather than joining so Drop/kill never hangs.
            state.reader_thread.take();
            state.writer_thread.take();
            state.killer.take()
        };

        if let Some(mut killer) = killer {
            let _ = killer.kill();
        }

        // Reap the child if nobody else is concurrently waiting on it.
        if let Ok(mut child_guard) = self.child.try_lock()
            && let Some(mut child) = child_guard.take()
        {
            let _ = child.kill();
            if let Ok(status) = child.wait() {
                let mut state = self.lock_state();
                if state.exit_status.is_none() {
                    state.exit_status = Some(convert_exit_status(status));
                }
            }
        }
    }
}

impl Drop for RawPty {
    fn drop(&mut self) {
        self.cleanup();
    }
}

impl impls::root::RawPty for RawPty {
    fn start(
        config: Ref<'_, PtySpawnConfig>,
    ) -> Result<Arc<Self>, Throws<PtyError>> {
        let command = config.command().as_str().to_owned();
        if command.is_empty() {
            return Err(PtyError::new("command must not be empty").into());
        }
        let (rows, cols) = validate_dimensions(config.rows(), config.cols())?;
        let args: Vec<String> = config
            .args()
            .iter()
            .map(|arg| arg.as_str().to_owned())
            .collect();
        let env_entries: Vec<(String, String)> = config
            .env()
            .map(|env_map| {
                env_map
                    .iter()
                    .map(|(k, v)| {
                        (k.as_str().to_owned(), v.as_str().to_owned())
                    })
                    .collect()
            })
            .unwrap_or_default();
        let cwd = config.cwd().map(|s| s.as_str().to_owned());

        let pty_system = NativePtySystem::default();
        let pair = pty_system
            .openpty(PtySize {
                rows,
                cols,
                pixel_width: 0,
                pixel_height: 0,
            })
            .map_err(PtyError::from_display)?;

        let mut cmd = CommandBuilder::new(&command);
        cmd.args(&args);
        cmd.env("TERM", "xterm-256color");
        for (key, value) in &env_entries {
            cmd.env(key, value);
        }
        match cwd {
            Some(dir) => cmd.cwd(dir),
            None => {
                let current =
                    std::env::current_dir().map_err(PtyError::from_display)?;
                cmd.cwd(current);
            }
        }

        let child = pair
            .slave
            .spawn_command(cmd)
            .map_err(PtyError::from_display)?;
        // Drop slave end in parent so EOF propagates once the child exits.
        drop(pair.slave);

        let killer = child.clone_killer();
        let (output_tx, output_rx) =
            mpsc::sync_channel::<Vec<u8>>(OUTPUT_QUEUE_CAPACITY);
        let mut reader = pair
            .master
            .try_clone_reader()
            .map_err(PtyError::from_display)?;

        let reader_thread = std::thread::Builder::new()
            .name("bombadil-pty-reader".to_string())
            .spawn(move || {
                let mut buffer = [0u8; READ_BUFFER_BYTES];
                loop {
                    match reader.read(&mut buffer) {
                        Ok(0) => break,
                        Ok(n) => {
                            if output_tx.send(buffer[..n].to_vec()).is_err() {
                                break;
                            }
                        }
                        Err(_) => break,
                    }
                }
            })
            .map_err(PtyError::from_display)?;

        let mut writer =
            pair.master.take_writer().map_err(PtyError::from_display)?;
        let (input_tx, input_rx) =
            mpsc::sync_channel::<Vec<u8>>(INPUT_QUEUE_CAPACITY);

        let writer_thread = std::thread::Builder::new()
            .name("bombadil-pty-writer".to_string())
            .spawn(move || {
                while let Ok(bytes) = input_rx.recv() {
                    if writer.write_all(&bytes).is_err() {
                        break;
                    }
                    if writer.flush().is_err() {
                        break;
                    }
                }
            })
            .map_err(PtyError::from_display)?;

        Ok(Arc::new(Self {
            started_at: Instant::now(),
            state: Mutex::new(PtyState {
                killer: Some(killer),
                input_tx: Some(input_tx),
                master: Some(pair.master),
                reader_thread: Some(reader_thread),
                writer_thread: Some(writer_thread),
                exit_status: None,
                dropped_input_count: 0,
                last_input_dropped_ms: None,
                closed: false,
            }),
            child: Mutex::new(Some(child)),
            output_rx: Mutex::new(Some(output_rx)),
        }))
    }

    async fn read_timeout<'s>(
        self: Arc<Self>,
        baml: &mut AsyncBaml<'s>,
        timeout_ms: i64,
    ) -> Result<PtyReadResult, Throws<PtyError>> {
        if timeout_ms < 0 {
            return Err(PtyError::new(format!(
                "timeout_ms must be non-negative, got {timeout_ms}"
            ))
            .into());
        }
        let me = Arc::clone(&self);
        let result = baml
            .spawn_blocking(move || {
                let guard = me.lock_output();
                let Some(rx) = guard.as_ref() else {
                    return PtyReadResult::PtyEnded(PtyEnded {});
                };
                if timeout_ms == 0 {
                    match rx.try_recv() {
                        Ok(bytes) => PtyReadResult::PtyChunk(PtyChunk {
                            data: BamlBytes::from_slice(&bytes),
                        }),
                        Err(mpsc::TryRecvError::Empty) => {
                            PtyReadResult::PtyEmpty(PtyEmpty {})
                        }
                        Err(mpsc::TryRecvError::Disconnected) => {
                            PtyReadResult::PtyEnded(PtyEnded {})
                        }
                    }
                } else {
                    match rx
                        .recv_timeout(Duration::from_millis(timeout_ms as u64))
                    {
                        Ok(bytes) => PtyReadResult::PtyChunk(PtyChunk {
                            data: BamlBytes::from_slice(&bytes),
                        }),
                        Err(mpsc::RecvTimeoutError::Timeout) => {
                            PtyReadResult::PtyEmpty(PtyEmpty {})
                        }
                        Err(mpsc::RecvTimeoutError::Disconnected) => {
                            PtyReadResult::PtyEnded(PtyEnded {})
                        }
                    }
                }
            })
            .await;
        Ok(result)
    }

    fn try_read(self: Arc<Self>) -> Result<PtyReadResult, Throws<PtyError>> {
        let guard = self.lock_output();
        let Some(rx) = guard.as_ref() else {
            return Ok(PtyReadResult::PtyEnded(PtyEnded {}));
        };
        Ok(match rx.try_recv() {
            Ok(bytes) => PtyReadResult::PtyChunk(PtyChunk {
                data: BamlBytes::from_slice(&bytes),
            }),
            Err(mpsc::TryRecvError::Empty) => {
                PtyReadResult::PtyEmpty(PtyEmpty {})
            }
            Err(mpsc::TryRecvError::Disconnected) => {
                PtyReadResult::PtyEnded(PtyEnded {})
            }
        })
    }

    fn write(
        self: Arc<Self>,
        data: BamlBytes,
    ) -> Result<bool, Throws<PtyError>> {
        Ok(self.enqueue_write(data.as_slice().to_vec())?)
    }

    fn write_text(
        self: Arc<Self>,
        text: BamlStr,
    ) -> Result<bool, Throws<PtyError>> {
        Ok(self.enqueue_write(text.as_bytes().to_vec())?)
    }

    fn resize(
        self: Arc<Self>,
        rows: i64,
        cols: i64,
    ) -> Result<(), Throws<PtyError>> {
        let (rows, cols) = validate_dimensions(rows, cols)?;
        let state = self.lock_state();
        let master = state
            .master
            .as_ref()
            .ok_or_else(|| PtyError::new("PTY is not running"))?;
        master
            .resize(PtySize {
                rows,
                cols,
                pixel_width: 0,
                pixel_height: 0,
            })
            .map_err(PtyError::from_display)?;
        Ok(())
    }

    fn try_wait(
        self: Arc<Self>,
    ) -> Result<Option<ProcessExitStatus>, Throws<PtyError>> {
        Ok(self.poll_exit_status()?)
    }

    async fn wait<'s>(
        self: Arc<Self>,
        baml: &mut AsyncBaml<'s>,
    ) -> Result<ProcessExitStatus, Throws<PtyError>> {
        if let Some(cached) = self.lock_state().exit_status.clone() {
            return Ok(cached);
        }
        let me = Arc::clone(&self);
        let status = baml
            .spawn_blocking(move || -> Result<ProcessExitStatus, PtyError> {
                let mut child_guard = me.lock_child();
                if let Some(cached) = me.lock_state().exit_status.clone() {
                    return Ok(cached);
                }
                let mut child = child_guard
                    .take()
                    .ok_or_else(|| PtyError::new("PTY is not running"))?;
                let raw_status =
                    child.wait().map_err(PtyError::from_display)?;
                let converted = convert_exit_status(raw_status);
                let mut state = me.lock_state();
                state.exit_status = Some(converted.clone());
                state.killer.take();
                state.input_tx.take();
                state.master.take();
                Ok(converted)
            })
            .await?;
        Ok(status)
    }

    fn kill(self: Arc<Self>) {
        self.cleanup();
    }

    fn is_alive(self: Arc<Self>) -> bool {
        match self.poll_exit_status() {
            Ok(None) => !self.lock_state().closed,
            Ok(Some(_)) | Err(_) => false,
        }
    }

    fn dropped_input_count(self: Arc<Self>) -> i64 {
        self.lock_state().dropped_input_count
    }

    fn last_input_dropped_ms(self: Arc<Self>) -> Option<i64> {
        self.lock_state().last_input_dropped_ms
    }

    fn elapsed_ms(self: Arc<Self>) -> i64 {
        self.elapsed_millis()
    }
}
