/// Currently built Chromium / CDP revision number.
const CHROMIUM_REVISION: int = 1727723;

/// Currently built CDP `Revision`.
const REVISION: Revision = Revision {
    value: CHROMIUM_REVISION,
};

/// Alias matching Rust `cdp_protocol::CURRENT_REVISION`.
const CURRENT_REVISION: Revision = REVISION;

/// A `Revision` represents a version of the Chrome DevTools Protocol.
class Revision {
    value: int,

    /// Construct a `Revision` from a Chromium commit position number.
    function new(value: int) -> Self {
        Revision { value: value }
    }

    implements baml.ToString {
        function to_string(self) -> string {
            `v0.0.${self.value}`
        }
    }

    implements baml.ops.Compare {
        function cmp(self, other: Self) -> baml.ops.Ordering {
            self.value.cmp(other.value)
        }
    }
}
