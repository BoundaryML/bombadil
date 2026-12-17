// Generated from Chrome DevTools Protocol domain `IO`. Do not edit.

/// This is either obtained from another method or specified as `blob:<uuid>` where
/// `<uuid>` is an UUID of a Blob.
type StreamHandle = string;

/// Close the stream, discard any temporary backing storage.
class CloseParams {
    /// Handle of the stream to close.
    handle: StreamHandle,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "IO.close"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "IO.close"
        }
    }

    implements cdp_types.Command {
        type Response = CloseReturns;
    }
}

/// Close the stream, discard any temporary backing storage.
class CloseReturns {}

/// Read a chunk of the stream
class ReadParams {
    /// Handle of the stream to read.
    handle: StreamHandle,
    /// Seek to the specified offset before reading (if not specified, proceed with offset
    /// following the last read). Some types of streams may only support sequential reads.
    offset: int?,
    /// Maximum number of bytes to read (left upon the agent discretion if not specified).
    size: int?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "IO.read"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "IO.read"
        }
    }

    implements cdp_types.Command {
        type Response = ReadReturns;
    }
}

/// Read a chunk of the stream
class ReadReturns {
    /// Set if the data is base64-encoded
    base64_encoded: bool? @json.rename("base64Encoded"),
    /// Data that were read.
    data: string,
    /// Set if the end-of-file condition occurred while reading.
    eof: bool,

    @@json.omit_nulls
}
