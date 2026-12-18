use std::io::Write;
use std::sync::{Arc, Mutex, MutexGuard};

use baml_zstd_codec::{BamlBytes, Throws, impls, root::ZstdError};

baml_zstd_codec::link!(pub struct Package);

const DECODE_SCRATCH_SIZE: usize = 64 * 1024;

fn parse_level(level: i64) -> Result<i32, ZstdError> {
    i32::try_from(level).map_err(|_| {
        ZstdError::new(format!("compression level {level} is out of i32 range"))
    })
}

fn parse_non_negative_usize(
    value: i64,
    name: &str,
) -> Result<usize, ZstdError> {
    if value < 0 {
        return Err(ZstdError::new(format!(
            "{name} must be non-negative, got {value}"
        )));
    }
    usize::try_from(value).map_err(|_| {
        ZstdError::new(format!("{name} {value} exceeds platform usize"))
    })
}

fn lock_mutex<T>(mutex: &Mutex<T>) -> Result<MutexGuard<'_, T>, ZstdError> {
    mutex
        .lock()
        .map_err(|_| ZstdError::new("zstd codec internal lock poisoned"))
}

fn decode_chunk(
    decoder: &mut zstd::stream::raw::Decoder<'static>,
    src: &[u8],
    max_bytes: Option<usize>,
    total_written: &mut usize,
    in_frame: &mut bool,
) -> Result<Vec<u8>, ZstdError> {
    use zstd::stream::raw::Operation;

    if src.is_empty() {
        return Ok(Vec::new());
    }

    let mut out = Vec::new();
    let mut scratch = [0u8; DECODE_SCRATCH_SIZE];
    let mut in_buf = zstd::stream::raw::InBuffer::around(src);

    loop {
        let prev_in_pos = in_buf.pos();
        let mut out_buf =
            zstd::stream::raw::OutBuffer::around(&mut scratch[..]);
        let hint = decoder
            .run(&mut in_buf, &mut out_buf)
            .map_err(ZstdError::from_display)?;
        let produced = out_buf.as_slice();
        if !produced.is_empty() {
            if let Some(limit) = max_bytes {
                let next_total = total_written.saturating_add(produced.len());
                if next_total > limit {
                    return Err(ZstdError::new(format!(
                        "decompressed size exceeds limit of {limit} bytes"
                    )));
                }
                *total_written = next_total;
            }
            out.extend_from_slice(produced);
        }
        *in_frame = hint != 0;

        let output_full = produced.len() == DECODE_SCRATCH_SIZE;
        if in_buf.pos() == src.len() && (hint == 0 || !output_full) {
            break;
        }
        if in_buf.pos() == prev_in_pos && produced.is_empty() {
            if in_buf.pos() == src.len() {
                break;
            }
            return Err(ZstdError::new("zstd decoder made no progress"));
        }
    }

    Ok(out)
}

fn decode_all_bytes(
    src: &[u8],
    max_bytes: Option<usize>,
) -> Result<Vec<u8>, ZstdError> {
    if src.is_empty() {
        return Err(ZstdError::new("empty zstd input"));
    }
    let mut decoder =
        zstd::stream::raw::Decoder::new().map_err(ZstdError::from_display)?;
    let mut total_written = 0usize;
    let mut in_frame = false;
    let out = decode_chunk(
        &mut decoder,
        src,
        max_bytes,
        &mut total_written,
        &mut in_frame,
    )?;
    if in_frame {
        return Err(ZstdError::new("truncated zstd frame"));
    }
    Ok(out)
}

pub struct Compressor {
    inner: Mutex<zstd::bulk::Compressor<'static>>,
}

impl impls::root::Compressor for Compressor {
    fn new(level: i64) -> Result<Arc<Self>, Throws<ZstdError>> {
        let level = parse_level(level)?;
        let compressor = zstd::bulk::Compressor::new(level)
            .map_err(ZstdError::from_display)?;
        Ok(Arc::new(Self {
            inner: Mutex::new(compressor),
        }))
    }

    fn compress(
        self: Arc<Self>,
        data: BamlBytes,
    ) -> Result<BamlBytes, Throws<ZstdError>> {
        let mut compressor = lock_mutex(&self.inner)?;
        let compressed = compressor
            .compress(data.as_slice())
            .map_err(ZstdError::from_display)?;
        Ok(compressed.into())
    }
}

pub struct Encoder {
    inner: Mutex<Option<zstd::stream::write::Encoder<'static, Vec<u8>>>>,
}

impl impls::root::Encoder for Encoder {
    fn new(level: i64) -> Result<Arc<Self>, Throws<ZstdError>> {
        let level = parse_level(level)?;
        let encoder = zstd::stream::write::Encoder::new(Vec::new(), level)
            .map_err(ZstdError::from_display)?;
        Ok(Arc::new(Self {
            inner: Mutex::new(Some(encoder)),
        }))
    }

    fn write(
        self: Arc<Self>,
        data: BamlBytes,
    ) -> Result<(), Throws<ZstdError>> {
        let mut guard = lock_mutex(&self.inner)?;
        let encoder = guard
            .as_mut()
            .ok_or_else(|| ZstdError::new("encoder already finished"))?;
        encoder
            .write_all(data.as_slice())
            .map_err(ZstdError::from_display)?;
        Ok(())
    }

    fn flush(self: Arc<Self>) -> Result<BamlBytes, Throws<ZstdError>> {
        let mut guard = lock_mutex(&self.inner)?;
        let encoder = guard
            .as_mut()
            .ok_or_else(|| ZstdError::new("encoder already finished"))?;
        encoder.flush().map_err(ZstdError::from_display)?;
        let bytes = std::mem::take(encoder.get_mut());
        Ok(bytes.into())
    }

    fn finish(self: Arc<Self>) -> Result<BamlBytes, Throws<ZstdError>> {
        let mut guard = lock_mutex(&self.inner)?;
        let encoder = guard
            .take()
            .ok_or_else(|| ZstdError::new("encoder already finished"))?;
        let bytes = encoder.finish().map_err(ZstdError::from_display)?;
        Ok(bytes.into())
    }
}

struct DecoderState {
    decoder: zstd::stream::raw::Decoder<'static>,
    saw_input: bool,
    in_frame: bool,
    finished: bool,
}

pub struct Decoder {
    inner: Mutex<DecoderState>,
}

impl impls::root::Decoder for Decoder {
    fn new() -> Result<Arc<Self>, Throws<ZstdError>> {
        let decoder = zstd::stream::raw::Decoder::new()
            .map_err(ZstdError::from_display)?;
        Ok(Arc::new(Self {
            inner: Mutex::new(DecoderState {
                decoder,
                saw_input: false,
                in_frame: false,
                finished: false,
            }),
        }))
    }

    fn write(
        self: Arc<Self>,
        data: BamlBytes,
    ) -> Result<BamlBytes, Throws<ZstdError>> {
        let mut state = lock_mutex(&self.inner)?;
        if state.finished {
            return Err(ZstdError::new("decoder already finished").into());
        }
        if data.is_empty() {
            return Ok(BamlBytes::empty());
        }
        state.saw_input = true;
        let mut total_written = 0usize;
        let mut in_frame = state.in_frame;
        let result = decode_chunk(
            &mut state.decoder,
            data.as_slice(),
            None,
            &mut total_written,
            &mut in_frame,
        );
        state.in_frame = in_frame;
        Ok(result?.into())
    }

    fn finish(self: Arc<Self>) -> Result<BamlBytes, Throws<ZstdError>> {
        let mut state = lock_mutex(&self.inner)?;
        if state.finished {
            return Err(ZstdError::new("decoder already finished").into());
        }
        state.finished = true;
        if !state.saw_input {
            return Err(ZstdError::new("empty zstd stream").into());
        }
        if state.in_frame {
            return Err(ZstdError::new("truncated zstd frame").into());
        }
        Ok(BamlBytes::empty())
    }
}

impl impls::root::Namespace for Package {
    type Compressor = Compressor;
    type Encoder = Encoder;
    type Decoder = Decoder;

    fn compress(
        data: BamlBytes,
        level: i64,
    ) -> Result<BamlBytes, Throws<ZstdError>> {
        let level = parse_level(level)?;
        let compressed = zstd::bulk::compress(data.as_slice(), level)
            .map_err(ZstdError::from_display)?;
        Ok(compressed.into())
    }

    fn decompress(data: BamlBytes) -> Result<BamlBytes, Throws<ZstdError>> {
        let decoded = decode_all_bytes(data.as_slice(), None)?;
        Ok(decoded.into())
    }

    fn decompress_with_limit(
        data: BamlBytes,
        max_bytes: i64,
    ) -> Result<BamlBytes, Throws<ZstdError>> {
        let limit = parse_non_negative_usize(max_bytes, "max_bytes")?;
        let decoded = decode_all_bytes(data.as_slice(), Some(limit))?;
        Ok(decoded.into())
    }

    fn compress_bound(input_size: i64) -> Result<i64, Throws<ZstdError>> {
        let size = parse_non_negative_usize(input_size, "input_size")?;
        let bound = zstd::zstd_safe::compress_bound(size);
        let bound_i64 = i64::try_from(bound).map_err(|_| {
            ZstdError::new(format!("compress_bound({size}) overflows i64"))
        })?;
        Ok(bound_i64)
    }
}
