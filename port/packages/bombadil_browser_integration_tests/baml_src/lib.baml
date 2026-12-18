// Test coordination semaphore for browser integration tests.
// Port of `lib/bombadil-browser-integration-tests/src/lib.rs`.

/// Guard holding one permit acquired from a `Semaphore`.
/// Call `release()` (for example via `defer`) to return the permit promptly;
/// `cleanup()` also releases it if the guard is finalized.
class SemaphoreGuard {
    _permit: baml.sync.Permit,
    _released: bool,

    function release(self) -> void throws never {
        let should_release = baml.sync.atomic(self, () -> bool {
            if (self._released) {
                false
            } else {
                self._released = true;
                true
            }
        });
        if (should_release) {
            self._permit.release();
        }
    }

    implements baml.Cleanup {
        function cleanup(self) -> void throws never {
            self.release();
        }
    }
}

/// Counting semaphore for limiting concurrent browser test executions.
class Semaphore {
    _inner: baml.sync.Semaphore,

    function new(permits: int) -> Semaphore throws baml.errors.InvalidArgument {
        Semaphore {
            _inner: baml.sync.Semaphore.new(permits),
        }
    }

    function acquire(self) -> SemaphoreGuard throws never {
        SemaphoreGuard {
            _permit: self._inner.acquire(),
            _released: false,
        }
    }

    function with<R, E>(self, fn: () -> R throws E) -> R throws E {
        self._inner.with(fn)
    }
}
