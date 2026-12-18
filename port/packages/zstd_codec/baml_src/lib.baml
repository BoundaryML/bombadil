/// Default zstd compression level (matches zstd's standard default and bombadil-trace).
const DEFAULT_LEVEL = 3;

/// Error returned when a zstd compression or decompression operation fails.
class ZstdError {
    message: string,

    implements baml.ToString {
        function to_string(self) -> string {
            self.message
        }
    }
}

/// Compresses `data` into a single zstd frame at compression `level`.
rust function compress(data: uint8array, level: int) -> uint8array throws ZstdError

/// Decompresses one or more concatenated zstd frames from `data`.
rust function decompress(data: uint8array) -> uint8array throws ZstdError

/// Decompresses zstd frame(s) from `data`, failing if the decoded output exceeds `max_bytes`.
rust function decompress_with_limit(data: uint8array, max_bytes: int) -> uint8array throws ZstdError

/// Returns the maximum compressed size in bytes for an input of `input_size` bytes.
rust function compress_bound(input_size: int) -> int throws ZstdError

/// Reusable zstd frame compressor that keeps its compression context across calls.
rust class Compressor {
    /// Creates a reusable compressor configured with compression `level`.
    rust function new(level: int) -> Compressor throws ZstdError

    /// Compresses `data` into a single zstd frame.
    rust function compress(self, data: uint8array) -> uint8array throws ZstdError
}

/// Streaming incremental zstd frame encoder.
rust class Encoder {
    /// Creates a streaming encoder at compression `level`.
    rust function new(level: int) -> Encoder throws ZstdError

    /// Feeds uncompressed bytes into the current zstd frame.
    rust function write(self, data: uint8array) -> void throws ZstdError

    /// Flushes buffered input and returns compressed bytes produced so far.
    rust function flush(self) -> uint8array throws ZstdError

    /// Finalizes the zstd frame and returns the remaining compressed bytes.
    rust function finish(self) -> uint8array throws ZstdError
}

/// Streaming incremental zstd frame decoder supporting single- and multi-frame streams.
rust class Decoder {
    /// Creates a streaming decoder.
    rust function new() -> Decoder throws ZstdError

    /// Feeds compressed bytes and returns any newly decompressed output bytes.
    rust function write(self, data: uint8array) -> uint8array throws ZstdError

    /// Finalizes the stream, verifying frame completion, and returns any remaining bytes.
    rust function finish(self) -> uint8array throws ZstdError
}
