// Driver, session, action template, verifier, and trace writer contracts.
// Port of `lib/bombadil/src/driver.rs`.

/// Generic union of events emitted by an `InterfaceSession`.
type DriverEvent<S> = DriverEventStateChanged<S> | DriverEventError | DriverEventTimeout;

class DriverEventStateChanged<S> {
    state: S,
}

class DriverEventError {
    error: DriverError,
}

class DriverEventTimeout {}

/// Error raised by drivers, sessions, verifiers, strategies, and trace writers.
class DriverError {
    message: string,

    function new(message: string) -> DriverError throws never {
        DriverError { message: message }
    }

    function with_context(self, context: string) -> DriverError throws never {
        DriverError {
            message: `${context}: ${self.message}`,
        }
    }

    implements baml.ToString {
        function to_string(self) -> string {
            self.message
        }
    }
}

/// The enclosing command ran out of time, not the driver's own handshake.
class SessionDeadline {
    implements baml.ToString {
        function to_string(self) -> string {
            "time limit reached during session initialization"
        }
    }
}

/// Thread-safe mutable boolean flag shared across spawned tasks.
class AtomicBool {
    _value: bool,

    function new(value: bool) -> AtomicBool throws never {
        AtomicBool { _value: value }
    }

    function load(self) -> bool throws never {
        baml.sync.atomic(self, () -> bool { self._value })
    }

    function store(self, value: bool) -> void throws never {
        baml.sync.atomic(self, () -> void {
            self._value = value;
        });
    }

    function swap(self, value: bool) -> bool throws never {
        baml.sync.atomic(self, () -> bool {
            let prev = self._value;
            self._value = value;
            prev
        })
    }
}

/// Thread-safe mutable integer counter shared across spawned tasks.
class AtomicInt {
    _value: int,

    function new(value: int) -> AtomicInt throws never {
        AtomicInt { _value: value }
    }

    function load(self) -> int throws never {
        baml.sync.atomic(self, () -> int { self._value })
    }

    function store(self, value: int) -> void throws never {
        baml.sync.atomic(self, () -> void {
            self._value = value;
        });
    }

    function fetch_add(self, delta: int) -> int throws never {
        baml.sync.atomic(self, () -> int {
            let prev = self._value;
            self._value = prev + delta;
            prev
        })
    }
}

/// Identifier for a single test run within a fuzzing or shrinking campaign.
class RunId {
    value: int,

    function new(value: int) -> RunId throws never {
        RunId { value: value }
    }

    function default() -> RunId throws never {
        RunId { value: 0 }
    }

    implements baml.ToString {
        function to_string(self) -> string {
            `${self.value}`
        }
    }

    implements baml.ops.Equals {
        function eq(self, other: Self) -> bool {
            self.value == other.value
        }

        function hash(self, state: baml.hash.Hasher) -> null {
            self.value.hash(state)
        }
    }

    implements baml.ops.Compare {
        function cmp(self, other: Self) -> baml.ops.Ordering {
            self.value.cmp(other.value)
        }
    }
}

/// Convert a JSON value produced by a specification's action generator
/// into a validated action template.
interface FromGeneratedAction {
    function from_generated(value: baml.json.json) -> Self throws DriverError;
}

/// Identity conversion for raw JSON action values.
function identity_generated_action(value: baml.json.json) -> baml.json.json throws never {
    value
}

/// Observed state exposed by a driver session.
interface RunState {
    function timestamp(self) -> bombadil_schema.Time throws never;

    function hashes(self) -> map<string, bigint> throws never {
        {}
    }
}

/// Action template capable of sampling concrete actions, matching recorded
/// actions, hashing its category, and testing template containment.
interface ActionTemplate<A> {
    function generate(self, rng: baml.random.Rng) -> A throws never;

    function accepts(self, original: A) -> bool throws never;

    function category_hash(self, hasher: stdx.hash.StableHasher) -> void throws never;

    /// Whether this template generates every action that `other` does. It may
    /// return false when it does, but never true when it doesn't. Learned
    /// weights for a finer template are served through a template that contains
    /// it.
    function contains(self, other: Self) -> bool throws never;
}

/// Result of evaluating a single property on a state step.
class PropertyEval {
    name: string,
    violation: bombadil_schema.Violation?,
}

/// Result of advancing a verifier by one state step.
class StepResult<T> {
    properties: PropertyEval[],
    actions: root.tree.Tree<T>,
    all_definite: bool,
}

/// Evaluates specification properties and produces the available action tree
/// on each observed state transition.
interface StepVerifier<T> {
    function step(
        self,
        snapshots: bombadil_schema.Snapshot[],
        time: bombadil_schema.Time,
    ) -> StepResult<T> throws DriverError;
}

/// Active driver session interacting with the system under test.
interface InterfaceSession {
    type Action;
    type ActionTemplate;
    type State;

    /// Amount of time the runner waits for `next_event` before considering
    /// the driver stalled.
    function stall_timeout(self) -> baml.time.Duration throws never;

    function terminate(self) -> void throws DriverError;

    function next_event(self, timeout: baml.time.Duration) -> DriverEvent<Self.State>? throws never;

    function apply(self, action: Self.Action, state: Self.State) -> void throws DriverError;

    function extract_snapshots(
        self,
        state: Self.State,
        last_action: Self.Action?,
    ) -> bombadil_schema.Snapshot[] throws DriverError;

    function state_timestamp(self, state: Self.State) -> baml.time.Instant throws never;
}

/// A driver spawns sessions for a system under test.
interface InterfaceDriver {
    type Session extends InterfaceSession;
    type ActionTemplate;

    function new_session(self, run_id: RunId) -> Self.Session throws DriverError;

    /// Drivers with a blocking handshake can bound it by the run budget.
    function new_session_until(self, run_id: RunId, deadline: baml.time.Instant) -> Self.Session
        throws DriverError | SessionDeadline
    {
        self.new_session(run_id)
    }
}

/// Writes states, errors, and completion markers for a single test run.
interface TraceWriter<A, T, S> {
    /// `action_previous` led to `state`; `null` for the first state only.
    function write(
        self,
        state: S,
        snapshots: bombadil_schema.Snapshot[],
        violations: root.runner.PropertyViolation[],
        actions_available: root.tree.Leaves<T>,
        action_previous: root.model.Picked<A>?,
    ) -> void throws DriverError;

    /// Records that the run ended in `error` instead of with a state.
    /// `action` is the last action, if no state followed it.
    function write_error(self, error: root.model.StepError, action: root.model.Picked<A>?) -> void
        throws DriverError;

    /// Completes the trace after the last state, reporting any failure to
    /// write it. Called once by the runner when a run ends.
    function finish(self) -> void throws DriverError;
}

/// Creates a `TraceWriter` for each fuzz run.
interface OutputWriter<A, T, S> {
    type Writer extends TraceWriter<A, T, S>;

    function trace_writer(self, run_id: RunId) -> Self.Writer throws DriverError;
}

/// Trace writer that discards all events.
class NoopTraceWriter<A, T, S> {
    function new() -> NoopTraceWriter<A, T, S> throws never {
        NoopTraceWriter {}
    }

    implements TraceWriter<A, T, S> {
        function write(
            self,
            state: S,
            snapshots: bombadil_schema.Snapshot[],
            violations: root.runner.PropertyViolation[],
            actions_available: root.tree.Leaves<T>,
            action_previous: root.model.Picked<A>?,
        ) -> void {
            return;
        }

        function write_error(
            self,
            error: root.model.StepError,
            action: root.model.Picked<A>?,
        ) -> void {
            return;
        }

        function finish(self) -> void {
            return;
        }
    }
}

/// Output writer that produces `NoopTraceWriter` instances.
class NoopOutputWriter<A, T, S> {
    function new() -> NoopOutputWriter<A, T, S> throws never {
        NoopOutputWriter {}
    }

    implements OutputWriter<A, T, S> {
        type Writer = NoopTraceWriter<A, T, S>;

        function trace_writer(self, run_id: RunId) -> NoopTraceWriter<A, T, S> {
            NoopTraceWriter {}
        }
    }
}
