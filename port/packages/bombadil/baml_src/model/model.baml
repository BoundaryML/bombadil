// Step models, action template registry, state keys, and learned weights.
// Port of `lib/bombadil/src/model.rs`.

const U64_MAX: bigint = 0xffff_ffff_ffff_ffffn;
const SPLITMIX_INCREMENT: int = -7046029254386353131; // 0x9e3779b97f4a7c15
const SPLITMIX_MUL_1: int = -4658895280553007687; // 0xbf58476d1ce4e5b9
const SPLITMIX_MUL_2: int = -7723592293110705685; // 0x94d049bb133111eb

const SNAPSHOT_PREFIX: string = "snapshot.";
const WEIGHTS_FORMAT: int = 4;
const WEIGHTS_FILE_BYTES_MAX: int = 268435456; // 256 << 20
const EPSILON_DEFAULT: float = 0.1;
const HEX_CHARS: string = "0123456789abcdef";

/// Error raised when parsing weights, recording templates, or decoding model data.
class ModelError {
    message: string,

    function new(message: string) -> ModelError throws never {
        ModelError { message: message }
    }

    function with_context(self, context: string) -> ModelError throws never {
        ModelError {
            message: `${context}: ${self.message}`,
        }
    }

    implements baml.ToString {
        function to_string(self) -> string {
            self.message
        }
    }
}

/// What a trace records about each step for training.
class StepModel {
    /// Key (`action_key`) of each available action template, with the
    /// probability the spec weights give it.
    actions_available: (bombadil_schema.ActionKey, float)[],
    /// Key of the template that generated the action leading to this state.
    action_taken: bombadil_schema.ActionKey?,

    function new<A, T extends root.driver.ActionTemplate<A>>(
        actions_available: root.tree.Leaves<T>,
        action_taken: bombadil_schema.ActionKey?,
    ) -> StepModel throws never {
        let entries = actions_available.as_slice().map((pair) -> {
            (action_key<A, T>(pair.0), pair.1)
        });
        StepModel {
            actions_available: entries,
            action_taken: action_taken,
        }
    }

    function default() -> StepModel throws never {
        StepModel {
            actions_available: [],
            action_taken: null,
        }
    }
}

/// An action and the key of the template it came from.
class Picked<A> {
    action: A,
    template: bombadil_schema.ActionKey,

    function generate<T extends root.driver.ActionTemplate<A>>(
        template: T,
        rng: baml.random.Rng,
    ) -> Picked<A> throws never {
        Picked<A> {
            action: template.generate(rng),
            template: action_key<A, T>(template),
        }
    }
}

/// An action read back from a trace, for replay.
class Recorded<A> {
    action: A,
    /// The trace's `action_taken`: the key of the template the action
    /// was credited to. `null` for traces that don't record it.
    template: bombadil_schema.ActionKey?,

    function map<B>(self, f: (A) -> B throws never) -> Recorded<B> throws never {
        Recorded {
            action: f(self.action),
            template: self.template,
        }
    }
}

/// How a run ended, if not with a state.
class StepErrorStalled {
    implements baml.ToString {
        function to_string(self) -> string {
            "the driver stalled"
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            { "kind": "stalled" }
        }
    }
}

class StepErrorTimeLimit {
    implements baml.ToString {
        function to_string(self) -> string {
            "the time limit was reached"
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            { "kind": "time_limit" }
        }
    }
}

class StepErrorInterrupted {
    implements baml.ToString {
        function to_string(self) -> string {
            "the run was interrupted"
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            { "kind": "interrupted" }
        }
    }
}

class StepErrorFailed {
    message: string,

    implements baml.ToString {
        function to_string(self) -> string {
            `the run errored: ${self.message}`
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            { "kind": "failed", "message": self.message }
        }
    }
}

class StepErrorUnknown {
    implements baml.ToString {
        function to_string(self) -> string {
            "unknown"
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            { "kind": "unknown" }
        }
    }
}

type StepError = StepErrorStalled
    | StepErrorTimeLimit
    | StepErrorInterrupted
    | StepErrorFailed
    | StepErrorUnknown;

function step_error_from_json(j: baml.json.json) -> StepError throws baml.json.DecodeError {
    let obj = match (j) {
        let m: map<string, baml.json.json> => m,
        _ => throw baml.json.DecodeError {
            message: "expected object for StepError",
            path: "",
        },
    };
    let kind_val = obj.get("kind")
        ?? throw baml.json.DecodeError {
            message: "missing field `kind`",
            path: "",
        };
    let kind = match (kind_val) {
        let s: string => s,
        _ => throw baml.json.DecodeError {
            message: "expected string for StepError.kind",
            path: ".kind",
        },
    };
    match (kind) {
        "stalled" => StepErrorStalled {},
        "time_limit" => StepErrorTimeLimit {},
        "interrupted" => StepErrorInterrupted {},
        "failed" => {
            let msg_val = obj.get("message")
                ?? throw baml.json.DecodeError {
                    message: "missing field `message`",
                    path: "",
                };
            let msg = baml.json.to<string>(msg_val);
            StepErrorFailed { message: msg }
        },
        _ => StepErrorUnknown {},
    }
}

/// The error record of a trace: how the run ended, and the last action if
/// no state followed it.
class TraceError<A> {
    action: A?,
    action_template_key: bombadil_schema.ActionKey?,
    error: StepError,

    function recorded(self) -> Recorded<A>? throws never {
        let act = self.action ?? return null;
        Recorded {
            action: act,
            template: self.action_template_key,
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            {
                "action": baml.json.from(self.action),
                "action_template_key": baml.json.from(self.action_template_key),
                "error": baml.json.from(self.error),
            }
        }
    }
}

/// Decodes a `TraceError<A>` from JSON, preserving the reified action type `A`.
function trace_error_from_json<A>(j: baml.json.json) -> TraceError<A> throws baml.json.DecodeError {
    let obj = match (j) {
        let m: map<string, baml.json.json> => m,
        _ => throw baml.json.DecodeError {
            message: "expected object for TraceError",
            path: "",
        },
    };
    let action: A? = if (obj.has("action") && obj["action"] != null) {
        baml.json.to<A>(obj["action"])
    } else {
        null
    };
    let key: bombadil_schema.ActionKey? = if (
        obj.has("action_template_key") && obj["action_template_key"] != null
    ) {
        baml.json.to<bombadil_schema.ActionKey>(obj["action_template_key"])
    } else {
        null
    };
    let err_val = obj.get("error")
        ?? throw baml.json.DecodeError {
            message: "missing field `error`",
            path: "",
        };
    let error = step_error_from_json(err_val);
    TraceError<A> {
        action: action,
        action_template_key: key,
        error: error,
    }
}

/// Key of the template to credit for a replayed action, or `null` if no
/// available template accepts it.
function accepting_key<A, T extends root.driver.ActionTemplate<A>>(
    actions_available: root.tree.Leaves<T>,
    recorded: Recorded<A>,
) -> bombadil_schema.ActionKey? throws never {
    let slice = actions_available.as_slice();
    if let key: bombadil_schema.ActionKey = recorded.template {
        let matched = slice.some((pair) -> {
            action_key<A, T>(pair.0) == key && pair.0.accepts(recorded.action)
        });
        if (matched) {
            return key;
        }
    }
    let found = slice.find((pair) -> { pair.0.accepts(recorded.action) }) ?? return null;
    action_key<A, T>(found.0)
}

/// Receiver end of the template rows channel produced by `TemplateRegistry.with_channel`.
type TemplateRowReceiver = baml.sync.Channel<uint8array>;

class _TemplateRow<T> {
    key: bombadil_schema.ActionKey,
    template: T,
}

/// The table that `--action-templates` writes. Maps each action key in a
/// trace's `actions_available` to a template, in the order the keys were first
/// seen.
class TemplateRegistry {
    _keys: map<string, bool>,
    _rows_new: baml.sync.Channel<uint8array>?,

    /// Returns a registry and a channel. Each new key is sent on the channel as
    /// a line of JSON, `{"key": ..., "template": ...}\n`, until `close()` is called.
    function with_channel() -> (TemplateRegistry, TemplateRowReceiver) throws never {
        let ch: baml.sync.Channel<uint8array> = baml.sync.Channel.unbounded();
        let registry = TemplateRegistry {
            _keys: {},
            _rows_new: ch,
        };
        (registry, ch)
    }

    /// Closes the channel of `TemplateRegistry.with_channel`.
    function close(self) -> void throws never {
        baml.sync.atomic(self, () -> void {
            if let ch: baml.sync.Channel<uint8array> = self._rows_new {
                ch.close();
                self._rows_new = null;
            }
        });
    }

    /// Records the templates in `leaves` whose keys have not been seen yet.
    function record<A, T extends root.driver.ActionTemplate<A>>(
        self,
        leaves: root.tree.Leaves<T>,
    ) -> void throws ModelError {
        let unseen: (bombadil_schema.ActionKey, T)[] = baml.sync
            .atomic(self, () -> (bombadil_schema.ActionKey, T)[] {
                let missing: (bombadil_schema.ActionKey, T)[] = [];
                for (let pair in leaves.as_slice()) {
                    let key = action_key<A, T>(pair.0);
                    if (!self._keys.has(key.to_string())) {
                        missing.push((key, pair.0));
                    }
                }
                missing
            });
        if (!unseen) {
            return;
        }

        // Serialize outside the lock. Other runs take it at every step.
        let encoded: (bombadil_schema.ActionKey, uint8array)[] = unseen.map((item) -> {
            let (let key, let template) = item;
            let row_json = baml.json.stringify(_TemplateRow {
                key: key,
                template: template,
            }) catch (e) {
                baml.json.SerializationError => {
                    throw ModelError.new(e.message).with_context("serializing an action template");
                },
            };
            (key, `${row_json}\n`.to_utf8())
        });

        baml.sync.atomic(self, () -> void {
            for (let item in encoded) {
                let (let key, let row_bytes) = item;
                let key_str = key.to_string();
                if (!self._keys.has(key_str)) {
                    self._keys.set(key_str, true);
                    if let ch: baml.sync.Channel<uint8array> = self._rows_new {
                        ch.send(row_bytes) catch (e) {
                            baml.sync.ChannelClosed => null,
                        };
                    }
                }
            }
        });
    }
}

/// Writes template rows until the channel closes. Flushes whenever the channel is empty.
function write_template_rows(rows_new: TemplateRowReceiver, writer: baml.io.Write) -> void
    throws baml.errors.Io
{
    let buffered = bombadil_trace.BufferedWriter.new(writer);
    while (true) {
        let first = rows_new.recv() catch (e) {
            baml.sync.ChannelClosed => break,
        };
        buffered.write(first);
        while (true) {
            let next: uint8array? = rows_new.try_recv() catch (e) {
                baml.sync.ChannelEmpty | baml.sync.ChannelClosed => null,
            };
            let row = next ?? break;
            buffered.write(row);
        }
        buffered.flush();
    }
}

/// The template's `category_hash` under `stdx.hash.StableHasher`.
function action_key<A, T extends root.driver.ActionTemplate<A>>(
    template: T,
) -> bombadil_schema.ActionKey throws never {
    let hasher = stdx.hash.StableHasher.default();
    template.category_hash(hasher);
    let raw = stdx.hash.as_u64(hasher.finish());
    bombadil_schema.ActionKey.new(raw) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    }
}

/// The hash of a sequence of string features: FNV-1a over the features,
/// each followed by a newline, then SplitMix64's finalizer. `null` for no features.
function feature_hash(features: string[]) -> bigint? throws never {
    let first = features.at(0) ?? return null;
    let hasher = FeatureHasher.new(first.to_utf8());
    let i = 1;
    while (i < features.length()) {
        hasher.feature(features[i].to_utf8());
        i += 1;
    }
    hasher.finish()
}

/// Incremental FNV-1a + SplitMix64 feature hasher.
class FeatureHasher {
    _state: int,

    function new(feature: uint8array) -> FeatureHasher throws never {
        let hasher = FeatureHasher {
            _state: stdx.hash.FNV_OFFSET,
        };
        hasher.feature(feature);
        hasher
    }

    function feature(self, feature: uint8array) -> void throws never {
        self._state = stdx.hash.fnv1a64_from(self._state, feature);
        self._state = stdx.hash.fnv1a64_from(self._state, b"\n");
    }

    function finish(self) -> bigint throws never {
        stdx.hash.as_u64(_mix64(self._state))
    }
}

function _urshift(x: int, bits: int) -> int throws never {
    (x >> bits) & ((1 << (64 - bits)) - 1)
}

function _mix64(x: int) -> int throws never {
    let h = x + SPLITMIX_INCREMENT;
    let h1 = (h ^ _urshift(h, 30)) * SPLITMIX_MUL_1;
    let h2 = (h1 ^ _urshift(h1, 27)) * SPLITMIX_MUL_2;
    h2 ^ _urshift(h2, 31)
}

class _LineHasher {
    hash: int,
    lines: bool,

    function new() -> _LineHasher throws never {
        _LineHasher {
            hash: stdx.hash.FNV_OFFSET,
            lines: false,
        }
    }

    function bytes(self, data: uint8array) -> void throws never {
        self.hash = stdx.hash.fnv1a64_from(self.hash, data);
    }

    function line_end(self) -> void throws never {
        self.bytes(b"\n");
        self.lines = true;
    }

    function finish(self) -> bigint? throws never {
        if (self.lines) {
            stdx.hash.as_u64(_mix64(self.hash))
        } else {
            null
        }
    }
}

class _PathEntry {
    path: string,
    value: baml.json.json,
}

/// The hash of a snapshot's scalar leaves, one `path=value` line each, with
/// object entries in key order. `null` if there are no scalars.
function snapshot_hash(value: baml.json.json) -> bigint? throws never {
    let hasher = _LineHasher.new();
    let stack: _PathEntry[] = [
        _PathEntry {
            path: "",
            value: value,
        },
    ];
    while let entry: _PathEntry = stack.pop() {
        let p = entry.path;
        match (entry.value) {
            let obj: map<string, baml.json.json> => {
                let keys: string[] = obj.keys().collect();
                keys.sort_by((a, b) -> { b.cmp(a) });
                for (let k in keys) {
                    let child_path = if (p) { `${p}.${k}` } else { k };
                    stack.push(_PathEntry {
                        path: child_path,
                        value: obj[k],
                    });
                }
            },
            let items: baml.json.json[] => {
                let i = items.length() - 1;
                while (i >= 0) {
                    let child_path = if (p) { `${p}.${i}` } else { `${i}` };
                    stack.push(_PathEntry {
                        path: child_path,
                        value: items[i],
                    });
                    i -= 1;
                }
            },
            let scalar => {
                let encoded = baml.json.stringify(scalar) catch (e) {
                    baml.json.SerializationError => baml.sys.panic(e.message),
                };
                hasher.bytes(p.to_utf8());
                hasher.bytes(b"=");
                hasher.bytes(encoded.to_utf8());
                hasher.line_end();
            },
        }
    }
    hasher.finish()
}

function component_hash<St extends root.driver.RunState>(
    name: string,
    state: St,
    snapshots: bombadil_schema.Snapshot[],
) -> bigint? throws never {
    if (name.starts_with(SNAPSHOT_PREFIX)) {
        let snap_name = name.slice(SNAPSHOT_PREFIX.length(), name.length());
        let i = snapshots.length() - 1;
        while (i >= 0) {
            let snap = snapshots[i];
            if (!snap.excluded && snap.name == snap_name) {
                if let h: bigint = snapshot_hash(snap.value) {
                    return h;
                }
            }
            i -= 1;
        }
        return null;
    }
    state.hashes().get(name)
}

class _GoalEntry {
    name: string,
    idle: bigint?,
}

/// Specifies how states are keyed from structural components and active goals.
class KeyLookup {
    components: string[],
    goals: _GoalEntry[],

    function new(components: string[], goals: map<string, bigint?>) -> KeyLookup throws ModelError {
        let goal_keys: string[] = goals.keys().collect();
        if (!components && !goal_keys) {
            throw ModelError.new("the key names no components and no goals");
        }
        let sorted_components = [...components];
        sorted_components.sort_by((a, b) -> { a.cmp(b) });
        let i = 1;
        while (i < sorted_components.length()) {
            if (sorted_components[i - 1] == sorted_components[i]) {
                throw ModelError.new(`the key names the component ${sorted_components[i]} twice`);
            }
            i += 1;
        }
        goal_keys.sort_by((a, b) -> { a.cmp(b) });
        let sorted_goals = goal_keys.map((k) -> {
            _GoalEntry {
                name: k,
                idle: goals.get(k) ?? null,
            }
        });
        KeyLookup {
            components: sorted_components,
            goals: sorted_goals,
        }
    }

    function goals_map(self) -> map<string, bigint?> throws never {
        let out: map<string, bigint?> = {};
        for (let g in self.goals) {
            out.set(g.name, g.idle);
        }
        out
    }

    function unservable(self, snapshots: bombadil_schema.Snapshot[]) -> string[] throws never {
        let all_names: string[] = [...self.components, ...self.goals.map((g) -> { g.name })];
        all_names.filter((component) -> {
            if (!component.starts_with(SNAPSHOT_PREFIX)) {
                return false;
            }
            let snap_name = component.slice(SNAPSHOT_PREFIX.length(), component.length());
            !snapshots.some((s) -> { !s.excluded && s.name == snap_name })
        })
    }
}

/// The key of a state. If any goal is active, the key is made from the active
/// goals only. Otherwise it is made from the structural components that are
/// present. Returns `null` if none are.
function state_key(lookup: KeyLookup, hash_of: (string) -> bigint? throws never) -> bigint?
    throws never
{
    let hasher = _LineHasher.new();
    let active = false;
    for (let goal in lookup.goals) {
        if let h: bigint = hash_of(goal.name) {
            if (goal.idle == null || h != goal.idle) {
                _hash_key_line(hasher, goal.name, h);
                active = true;
            }
        }
    }
    if (!active) {
        for (let name in lookup.components) {
            if let h: bigint = hash_of(name) {
                _hash_key_line(hasher, name, h);
            }
        }
    }
    hasher.finish()
}

function _hash_key_line(hasher: _LineHasher, name: string, value: bigint) -> void throws never {
    hasher.bytes(name.to_utf8());
    hasher.bytes(b"=");
    hasher.bytes(u64_to_hex16(value).to_utf8());
    hasher.line_end();
}

function u64_to_hex16(value: bigint) -> string throws never {
    let parts: string[] = [];
    let shift = 60n;
    while (shift >= 0n) {
        let nibble = ((value >> shift) & 15n).to_int() catch (e) {
            baml.errors.InvalidArgument => 0,
        };
        parts.push(HEX_CHARS.at(nibble) ?? "0");
        shift = shift - 4n;
    }
    parts.join("")
}

function parse_state_key(digits: string) -> bigint throws ModelError {
    if (digits.length() != 16 || digits.byte_length() != 16) {
        throw ModelError.new(`state key "${digits}" is not 16 lowercase hex digits`);
    }
    let acc = 0n;
    let i = 0;
    while (i < 16) {
        let cp = digits.code_point_at(i)
            ?? throw ModelError.new(`state key "${digits}" is not 16 lowercase hex digits`);
        let nibble = if (cp >= 48 && cp <= 57) {
            cp - 48
        } else if (cp >= 97 && cp <= 102) {
            cp - 97 + 10
        } else {
            throw ModelError.new(`state key "${digits}" is not 16 lowercase hex digits`);
        };
        acc = (acc << 4n) | (nibble + 0n);
        i += 1;
    }
    acc
}

enum Policy {
    Replace,
    Prior,
}

class _LearnedAction {
    key: bombadil_schema.ActionKey,
    weight: float,
    state_next: int?,
    template: int?,
}

/// Learned action weights loaded from a format-4 weights file.
class Weights<A, T extends root.driver.ActionTemplate<A>> {
    epsilon: float,
    policy: Policy,
    lookup: KeyLookup,
    _states_index: map<string, int>,
    _states: _LearnedAction[][],
    _templates: T[],
    _unservable_checked: root.driver.AtomicBool,

    function load(path: string) -> Weights<A, T> throws ModelError {
        let text = stdx.fs.read_to_string_bounded(path, WEIGHTS_FILE_BYTES_MAX) catch (e) {
            let err: stdx.fs.FileTooLarge =>
                throw ModelError.new(err.to_string()).with_context(`reading weights ${path}`),
            let err: baml.errors.Io =>
                throw ModelError.new(err.message).with_context(`reading weights ${path}`),
            let err: baml.errors.ParseError =>
                throw ModelError.new(err.message).with_context(`reading weights ${path}`),
            let err: baml.errors.InvalidArgument =>
                throw ModelError.new(err.message).with_context(`reading weights ${path}`),
        };
        Weights.parse<A, T>(text) catch (e) {
            let err: ModelError => throw err.with_context(`parsing weights ${path}`),
        }
    }

    function parse(text: string) -> Weights<A, T> throws ModelError {
        let raw = baml.json.parse(text) catch (e) {
            baml.json.ParseError => throw ModelError.new(e.message),
        };
        let obj = _expect_json_object(raw, "weights file");

        let fmt_val = obj.get("format") ?? throw ModelError.new("missing field `format`");
        let fmt = _expect_u64(fmt_val);
        if (fmt != WEIGHTS_FORMAT + 0n) {
            throw ModelError.new(
                `unsupported weights format ${fmt} (expected ${WEIGHTS_FORMAT})`,
            );
        }

        let epsilon = _parse_epsilon(obj);
        let policy = _parse_policy(obj);
        let key_val = obj.get("key") ?? throw ModelError.new("missing field `key`");
        let lookup = _parse_key_lookup(key_val);
        let states_val = obj.get("states") ?? throw ModelError.new("missing field `states`");

        let (let templates, let templates_index) = _parse_templates<A, T>(obj.get("templates"));
        let (let states_index, let states) = _parse_states(states_val, templates_index);
        _apply_next_transitions(obj.get("next"), states_index, states);

        Weights<A, T> {
            epsilon: epsilon,
            policy: policy,
            lookup: lookup,
            _states_index: states_index,
            _states: states,
            _templates: templates,
            _unservable_checked: root.driver.AtomicBool.new(false),
        }
    }

    function _warn_unservable_once(self, snapshots: bombadil_schema.Snapshot[]) -> void
        throws never
    {
        if (self._unservable_checked.swap(true)) {
            return;
        }
        let unservable = self.lookup.unservable(snapshots);
        if (!unservable) {
            return;
        }
        let keyable = snapshots.filter_map((s) -> {
            if (!s.excluded) {
                s.name
            } else {
                null
            }
        });
        let excluded = snapshots.filter_map((s) -> {
            if (s.excluded) {
                s.name
            } else {
                null
            }
        });
        log.warn(
            `the weights key states on [${unservable.join(", ")}], which this spec never gives a hash, so they are left out of every state key (keyable snapshots: [${keyable.join(", ")}], excluded from the key: [${excluded.join(", ")}])`,
        );
    }

    implements baml.ToString {
        function to_string(self) -> string {
            `Weights { states: ${self._states.length()} }`
        }
    }
}

function _expect_json_object(j: baml.json.json, label: string) -> map<string, baml.json.json>
    throws ModelError
{
    match (j) {
        let m: map<string, baml.json.json> => m,
        _ => throw ModelError.new(`expected object for ${label}`),
    }
}

function _expect_u64(j: baml.json.json) -> bigint throws ModelError {
    match (j) {
        let i: int => {
            if (i < 0) {
                throw ModelError.new(`invalid value: integer \`${i}\`, expected u64`);
            }
            i + 0n
        },
        let bi: bigint => {
            if (bi < 0n || bi > U64_MAX) {
                throw ModelError.new(`invalid value: integer \`${bi}\`, expected u64`);
            }
            bi
        },
        let s: string => throw ModelError.new(`invalid type: string "${s}", expected u64`),
        _ => throw ModelError.new(`invalid type: ${string.from(j)}, expected u64`),
    }
}

function _parse_epsilon(obj: map<string, baml.json.json>) -> float throws ModelError {
    let raw = obj.get("epsilon") ?? return EPSILON_DEFAULT;
    let eps = match (raw) {
        let i: int => i * 1.0,
        let f: float => f,
        _ => throw ModelError.new(`invalid epsilon ${string.from(raw)}`),
    };
    if (!eps.is_finite() || eps < 0.0 || eps > 1.0) {
        throw ModelError.new(`epsilon must be within [0, 1], got ${eps}`);
    }
    eps
}

function _parse_policy(obj: map<string, baml.json.json>) -> Policy throws ModelError {
    let raw = obj.get("policy") ?? return Policy.Replace;
    let s = match (raw) {
        let text: string => text,
        _ => throw ModelError.new(`invalid policy ${string.from(raw)}`),
    };
    match (s) {
        "replace" => Policy.Replace,
        "prior" => Policy.Prior,
        _ => throw ModelError.new(
            `unknown variant \`${s}\`, expected \`replace\` or \`prior\``,
        ),
    }
}

function _parse_key_lookup(raw: baml.json.json) -> KeyLookup throws ModelError {
    let obj = _expect_json_object(raw, "key");
    let keys: string[] = obj.keys().collect();
    for (let k in keys) {
        if (!(k is "components" | "goals")) {
            throw ModelError.new(
                `unknown field \`${k}\`, expected \`components\` or \`goals\``,
            );
        }
    }
    let components: string[] = [];
    if (obj.has("components")) {
        let arr = match (obj["components"]) {
            let xs: baml.json.json[] => xs,
            _ => throw ModelError.new("expected array for key.components"),
        };
        for (let item in arr) {
            let s = match (item) {
                let text: string => text,
                _ => throw ModelError.new("expected string in key.components"),
            };
            components.push(s);
        }
    }
    let goals: map<string, bigint?> = {};
    if (obj.has("goals")) {
        let gobj = _expect_json_object(obj["goals"], "key.goals");
        for (let gk in gobj.keys()) {
            let gv = gobj[gk];
            if (gv == null) {
                goals.set(gk, null);
            } else {
                goals.set(gk, _expect_u64(gv));
            }
        }
    }
    KeyLookup.new(components, goals)
}

function _parse_templates<A, T extends root.driver.ActionTemplate<A>>(
    raw: baml.json.json?,
) -> (T[], map<string, int>) throws ModelError {
    let templates: T[] = [];
    let index: map<string, int> = {};
    let val = raw ?? return (templates, index);
    let obj = _expect_json_object(val, "templates");
    for (let key_str in obj.keys()) {
        let key = bombadil_schema.ActionKey.parse(key_str) catch (e) {
            bombadil_schema.InvalidActionKey => throw ModelError.new(e.to_string()),
        };
        let template = baml.json.to<T>(obj[key_str]) catch (e) {
            baml.json.DecodeError => throw ModelError.new(e.message),
        };
        let key_here = action_key<A, T>(template);
        if (key_here != key) {
            throw ModelError.new(
                `the template of action ${key} has the key ${key_here} in this version of bombadil`,
            );
        }
        index.set(key.to_string(), templates.length());
        templates.push(template);
    }
    (templates, index)
}

function _parse_states(
    raw: baml.json.json,
    templates_index: map<string, int>,
) -> (map<string, int>, _LearnedAction[][]) throws ModelError {
    let obj = _expect_json_object(raw, "states");
    let states_index: map<string, int> = {};
    let states: _LearnedAction[][] = [];
    for (let state_str in obj.keys()) {
        let state_key_val = parse_state_key(state_str);
        let weights_obj = _expect_json_object(obj[state_str], `state ${state_str}`);
        let actions: _LearnedAction[] = [];
        for (let action_str in weights_obj.keys()) {
            let key = bombadil_schema.ActionKey.parse(action_str) catch (e) {
                bombadil_schema.InvalidActionKey => throw ModelError.new(e.to_string()),
            };
            let w_raw = weights_obj[action_str];
            let weight = match (w_raw) {
                let i: int => i * 1.0,
                let f: float => f,
                _ => throw ModelError.new(
                    `state ${state_str}: invalid weight ${string.from(w_raw)}`,
                ),
            };
            if (!weight.is_finite() || weight < 0.0) {
                let display = match (w_raw) {
                    let i: int => `${i}`,
                    let f: float => `${f}`,
                    _ => `${weight}`,
                };
                throw ModelError.new(
                    `state ${state_str}: the weight of action ${key} is ${display}, which is not a non-negative number`,
                );
            }
            actions.push(_LearnedAction {
                key: key,
                weight: weight,
                state_next: null,
                template: templates_index.get(key.to_string()),
            });
        }
        actions.sort_by((a, b) -> { a.key.cmp(b.key) });
        states_index.set(u64_to_hex16(state_key_val), states.length());
        states.push(actions);
    }
    (states_index, states)
}

function _apply_next_transitions(
    raw: baml.json.json?,
    states_index: map<string, int>,
    states: _LearnedAction[][],
) -> void throws ModelError {
    let val = raw ?? return;
    let obj = _expect_json_object(val, "next");
    for (let state_str in obj.keys()) {
        let state_hex = u64_to_hex16(parse_state_key(state_str));
        let targets_obj = _expect_json_object(obj[state_str], `next[${state_str}]`);
        let state_idx = states_index.get(state_hex);
        for (let action_str in targets_obj.keys()) {
            let key = bombadil_schema.ActionKey.parse(action_str) catch (e) {
                bombadil_schema.InvalidActionKey => throw ModelError.new(e.to_string()),
            };
            let target_str = match (targets_obj[action_str]) {
                let s: string => s,
                _ => throw ModelError.new("expected state key string in next"),
            };
            let target_hex = u64_to_hex16(parse_state_key(target_str));
            let s_idx = state_idx ?? continue;
            let target_idx = states_index.get(target_hex);
            let actions = states[s_idx];
            if let pos: int = _binary_search_action(actions, key) {
                actions[pos].state_next = target_idx;
            }
        }
    }
}

function _binary_search_action(actions: _LearnedAction[], key: bombadil_schema.ActionKey) -> int?
    throws never
{
    let lo = 0;
    let hi = actions.length() - 1;
    while (lo <= hi) {
        let mid = lo + (hi - lo) / 2;
        match (actions[mid].key.cmp(key)) {
            baml.ops.Ordering.Equal => return mid,
            baml.ops.Ordering.Less => {
                lo = mid + 1;
            },
            baml.ops.Ordering.Greater => {
                hi = mid - 1;
            },
        }
    }
    null
}

/// The weights as one run applies them, tracking per-state visit counts.
class WeightsRun<A, T extends root.driver.ActionTemplate<A>> {
    weights: Weights<A, T>,
    _visits: int[],

    function new(weights: Weights<A, T>) -> WeightsRun<A, T> throws never {
        let visits: int[] = [];
        let i = 0;
        while (i < weights._states.length()) {
            visits.push(0);
            i += 1;
        }
        WeightsRun<A, T> {
            weights: weights,
            _visits: visits,
        }
    }

    /// The probabilities to pick the actions of `state` by, or `null` to keep
    /// the spec's in `leaves`, for a state that isn't learned.
    function reweight<St extends root.driver.RunState>(
        self,
        state: St,
        snapshots: bombadil_schema.Snapshot[],
        leaves: root.tree.Leaves<T>,
    ) -> root.tree.Leaves<T>? throws never {
        self.weights._warn_unservable_once(snapshots);

        let key = state_key(self.weights.lookup, (name) -> {
            component_hash(name, state, snapshots)
        }) ?? return null;
        let state_index = self.weights._states_index.get(u64_to_hex16(key)) ?? return null;
        self._visits[state_index] += 1;

        let offered = leaves.as_slice();
        if (!offered.some((pair) -> { pair.1 > 0.0 })) {
            return null;
        }
        let learned = self.weights._states[state_index];
        let (let own, let served) = _match_own_learned<A, T>(offered, learned);
        let (
            let reweighted,
            let raw_weights,
            let known_total,
            let known_count,
        ) = _build_reweighted_entries<A, T>(
            self.weights,
            self._visits,
            offered,
            learned,
            own,
            served,
        );
        _finalize_reweighted<A, T>(
            self.weights,
            reweighted,
            raw_weights,
            known_total,
            known_count,
        )
    }
}

function _weight_now(action: _LearnedAction, visits: int[]) -> float throws never {
    if let next_idx: int = action.state_next {
        action.weight / (1.0 + visits[next_idx] * 1.0).sqrt()
    } else {
        action.weight
    }
}

function _match_own_learned<A, T extends root.driver.ActionTemplate<A>>(
    offered: (T, float)[],
    learned: _LearnedAction[],
) -> (int?[], bool[]) throws never {
    let served: bool[] = learned.map((_) -> { false });
    let own: int?[] = [];
    for (let pair in offered) {
        let found = _binary_search_action(learned, action_key<A, T>(pair.0));
        if let idx: int = found {
            served[idx] = true;
        }
        own.push(found);
    }
    (own, served)
}

function _serve_finer_templates<A, T extends root.driver.ActionTemplate<A>>(
    weights: Weights<A, T>,
    visits: int[],
    template: T,
    learned: _LearnedAction[],
    served: bool[],
    reweighted: (T, float)[],
    raw_weights: float?[],
) -> (float, int) throws never {
    let added_total = 0.0;
    let added_count = 0;
    let j = 0;
    while (j < learned.length()) {
        let action = learned[j];
        let fine_idx = if (!served[j]) { action.template } else { null };
        if let idx: int = fine_idx {
            let fine = weights._templates[idx];
            if (template.contains(fine)) {
                served[j] = true;
                let w = _weight_now(action, visits);
                added_total = added_total + w;
                added_count += 1;
                reweighted.push((fine, 0.0));
                raw_weights.push(w);
            }
        }
        j += 1;
    }
    (added_total, added_count)
}

function _build_reweighted_entries<A, T extends root.driver.ActionTemplate<A>>(
    weights: Weights<A, T>,
    visits: int[],
    offered: (T, float)[],
    learned: _LearnedAction[],
    own: int?[],
    served: bool[],
) -> ((T, float)[], float?[], float, int) throws never {
    let reweighted: (T, float)[] = [];
    let raw_weights: float?[] = [];
    let known_total = 0.0;
    let known_count = 0;

    let i = 0;
    while (i < offered.length()) {
        let (let template, let probability) = offered[i];
        let own_idx = own[i];
        let start = reweighted.length();
        if (probability > 0.0 && weights._templates.length() > 0) {
            let (let added_w, let added_n) = _serve_finer_templates<A, T>(
                weights,
                visits,
                template,
                learned,
                served,
                reweighted,
                raw_weights,
            );
            known_total = known_total + added_w;
            known_count += added_n;
        }
        let served_finer = reweighted.length() > start;
        reweighted.push((template, 0.0));
        if let oi: int = own_idx {
            if (probability > 0.0) {
                let w = _weight_now(learned[oi], visits);
                known_total = known_total + w;
                known_count += 1;
                raw_weights.push(w);
            } else {
                raw_weights.push(0.0);
            }
        } else if (served_finer) {
            raw_weights.push(0.0);
        } else {
            raw_weights.push(null);
        }
        let share = probability / ((reweighted.length() - start) * 1.0);
        let k = start;
        while (k < reweighted.length()) {
            reweighted[k] = (reweighted[k].0, share);
            k += 1;
        }
        i += 1;
    }
    (reweighted, raw_weights, known_total, known_count)
}

function _finalize_reweighted<A, T extends root.driver.ActionTemplate<A>>(
    weights: Weights<A, T>,
    reweighted: (T, float)[],
    raw_weights: float?[],
    known_total: float,
    known_count: int,
) -> root.tree.Leaves<T>? throws never {
    let fallback = if (known_count == 0) {
        1.0
    } else {
        known_total / (known_count * 1.0)
    };
    let prior = weights.policy == Policy.Prior;
    let total = 0.0;
    let enabled_count = 0;
    let i = 0;
    while (i < reweighted.length()) {
        let prob = reweighted[i].1;
        if (prob > 0.0) {
            enabled_count += 1;
            let w = raw_weights[i] ?? fallback;
            let scaled = if (prior) { w * prob } else { w };
            raw_weights[i] = scaled;
            total = total + scaled;
        }
        i += 1;
    }

    let j = 0;
    while (j < reweighted.length()) {
        let (let tmpl, let prob) = reweighted[j];
        if (prob > 0.0) {
            if let w: float = raw_weights[j] {
                let floor = if (prior) {
                    prob
                } else {
                    1.0 / (enabled_count * 1.0)
                };
                let share = if (total > 0.0) { w / total } else { floor };
                let mixed = (1.0 - weights.epsilon) * share + weights.epsilon * floor;
                reweighted[j] = (tmpl, mixed);
            }
        }
        j += 1;
    }
    root.tree.Leaves.from_weights(reweighted)
}

// ============================================================================
// Tests (all unit & hegel property tests from lib/bombadil/src/model.rs)
// ============================================================================

const _MODEL_TEST_NAMES: string[] = ["a", "b", "c", "d", "e", "f", "g", "h", "i"];
const _MODEL_GROUP_MAX: int = 2;

class _TestKey {
    name: string,

    implements root.driver.ActionTemplate<_TestKey> {
        function generate(self, rng: baml.random.Rng) -> _TestKey {
            self
        }

        function accepts(self, original: _TestKey) -> bool {
            self.name == original.name
        }

        function category_hash(self, hasher: stdx.hash.StableHasher) -> void {
            hasher.write(self.name.to_utf8());
        }

        function contains(self, other: Self) -> bool {
            self.name == other.name
        }
    }
}

class _TestGroup {
    id: int,
}

class _TestOverlapping {
    name: string,
    group: int,

    implements root.driver.ActionTemplate<_TestGroup> {
        function generate(self, rng: baml.random.Rng) -> _TestGroup {
            _TestGroup { id: self.group }
        }

        function accepts(self, original: _TestGroup) -> bool {
            self.group == original.id
        }

        function category_hash(self, hasher: stdx.hash.StableHasher) -> void {
            hasher.write(self.name.to_utf8());
        }

        function contains(self, other: Self) -> bool {
            self.name == other.name && self.group == other.group
        }
    }
}

class _TestPrefix {
    value: string,

    implements root.driver.ActionTemplate<_TestPrefix> {
        function generate(self, rng: baml.random.Rng) -> _TestPrefix {
            self
        }

        function accepts(self, original: _TestPrefix) -> bool {
            original.value.starts_with(self.value)
        }

        function category_hash(self, hasher: stdx.hash.StableHasher) -> void {
            hasher.write(self.value.to_utf8());
        }

        function contains(self, other: Self) -> bool {
            other.value.starts_with(self.value)
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            self.value
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            match (j) {
                let s: string => _TestPrefix { value: s },
                _ => throw baml.json.DecodeError {
                    message: `invalid type: ${string.from(j)}, expected a string`,
                    path: "",
                },
            }
        }
    }
}

class _TestAt {
    map_hashes: map<string, bigint>,

    function place(place: bigint) -> _TestAt {
        _TestAt {
            map_hashes: { "place": place },
        }
    }

    implements root.driver.RunState {
        function timestamp(self) -> bombadil_schema.Time {
            bombadil_schema.Time.epoch()
        }

        function hashes(self) -> map<string, bigint> {
            self.map_hashes
        }
    }
}

class _TestRow {
    key: bombadil_schema.ActionKey,
    template: _TestOverlapping,
}

class _TestCounter {
    next_leaf: int,
}

function _draw_key_tree(
    tc: hegel_test.TestCase,
    depth: int,
    counter: _TestCounter,
) -> root.tree.Tree<_TestKey> throws hegel_test.Rejected | baml.errors.InvalidArgument {
    if (depth == 0 || tc.draw_silent(hegel_test.booleans())) {
        let name = _MODEL_TEST_NAMES[counter.next_leaf];
        counter.next_leaf += 1;
        return root.tree.Tree.leaf(_TestKey { name: name });
    }
    let size = tc.draw_silent(hegel_test.integers(0, 3));
    let branches: (root.tree.Weight, root.tree.Tree<_TestKey>)[] = [];
    let i = 0;
    while (i < size) {
        let weight = tc.draw_silent(hegel_test.integers(1, root.tree.WEIGHT_MAX));
        branches.push((weight, _draw_key_tree(tc, depth - 1, counter)));
        i += 1;
    }
    root.tree.Tree.branch(branches)
}

function _draw_overlapping_tree(
    tc: hegel_test.TestCase,
) -> (root.tree.Tree<_TestOverlapping>, _TestOverlapping[])
    throws hegel_test.Rejected | baml.errors.InvalidArgument
{
    let templates: _TestOverlapping[] = [];
    let key_tree = _draw_key_tree(tc, 2, _TestCounter { next_leaf: 0 });
    let tree = key_tree.try_map((k) -> {
        let grp = tc.draw_silent(hegel_test.integers(0, _MODEL_GROUP_MAX));
        let tmpl = _TestOverlapping {
            name: k.name,
            group: grp,
        };
        templates.push(tmpl);
        tmpl
    });
    (tree, templates)
}

function _test_snap(
    name: string?,
    value: baml.json.json,
    excluded: bool,
) -> bombadil_schema.Snapshot {
    bombadil_schema.Snapshot {
        index: 0,
        name: name,
        value: value,
        time: bombadil_schema.Time.epoch(),
        excluded: excluded,
    }
}

function _test_lookup(components: string[], goals: map<string, bigint?>) -> KeyLookup {
    KeyLookup.new(components, goals) catch (e) {
        ModelError => baml.sys.panic(e.message),
    }
}

function _place_key(place: bigint) -> string {
    let key = state_key(_test_lookup(["place"], {}), (_) -> { place })
        ?? baml.sys.panic("expected place key");
    u64_to_hex16(key)
}

function _weights_at(
    place: bigint,
    epsilon_percent: int,
    policy: Policy,
    learned: (_TestPrefix, float)[],
    templates: _TestPrefix[],
) -> WeightsRun<_TestPrefix, _TestPrefix> {
    let state_actions: map<string, baml.json.json> = {};
    for (let pair in learned) {
        state_actions.set(
            action_key<_TestPrefix, _TestPrefix>(pair.0).to_string(),
            pair.1,
        );
    }
    let tmpl_map: map<string, baml.json.json> = {};
    for (let tmpl in templates) {
        tmpl_map.set(
            action_key<_TestPrefix, _TestPrefix>(tmpl).to_string(),
            tmpl.value,
        );
    }
    let states_map: map<string, baml.json.json> = {};
    states_map.set(_place_key(place), state_actions);
    let doc: map<string, baml.json.json> = {
        "format": 4,
        "epsilon": epsilon_percent * 1.0 / 100.0,
        "policy": match (policy) {
            Policy.Replace => "replace",
            Policy.Prior => "prior",
        },
        "key": { "components": ["place"] },
        "states": states_map,
        "templates": tmpl_map,
    };
    let text = baml.json.stringify(doc) catch (e) {
        baml.json.SerializationError => baml.sys.panic(e.message),
    };
    let parsed = Weights.parse<_TestPrefix, _TestPrefix>(text) catch (e) {
        ModelError => baml.sys.panic(e.message),
    };
    WeightsRun.new<_TestPrefix, _TestPrefix>(parsed)
}

function _zero_some_weights<T>(tc: hegel_test.TestCase, tree: root.tree.Tree<T>) -> void
    throws hegel_test.Rejected | baml.errors.InvalidArgument
{
    if let b: root.tree.TreeBranch<T> = tree.node {
        let i = 0;
        while (i < b.branches.length()) {
            let (let w, let sub) = b.branches[i];
            if (tc.draw_silent(hegel_test.integers(0, 3)) == 0) {
                b.branches[i] = (0, sub);
            }
            _zero_some_weights(tc, sub);
            i += 1;
        }
    }
}

function _spec_and_learned(
    tc: hegel_test.TestCase,
) -> (root.tree.Tree<_TestPrefix>, (_TestPrefix, float)[])
    throws hegel_test.Rejected | baml.errors.InvalidArgument
{
    let learned: (_TestPrefix, float)[] = [];
    let key_tree = _draw_key_tree(tc, 2, _TestCounter { next_leaf: 0 });
    let tree = key_tree.try_map((k) -> {
        let tmpl = _TestPrefix { value: k.name };
        if (tc.draw_silent(hegel_test.booleans())) {
            let w = tc.draw_silent(hegel_test.integers(0, 65535)) * 1.0;
            learned.push((tmpl, w));
        }
        tmpl
    });
    _zero_some_weights(tc, tree);
    (tree, learned)
}

function _enabled_count<T>(leaves: root.tree.Leaves<T>) -> int {
    leaves
        .as_slice()
        .filter((pair) -> { pair.1 > 0.0 })
        .length()
}

function _draw_prefixes(tc: hegel_test.TestCase, max_len: int) -> _TestPrefix[]
    throws hegel_test.Rejected | baml.errors.InvalidArgument
{
    let raw = tc.draw(
        hegel_test.lists(hegel_test.strings(0, max_len, charset = "xy"), 0, 6),
    );
    let seen: map<string, bool> = {};
    let unique: string[] = [];
    for (let s in raw) {
        if (!seen.has(s)) {
            seen.set(s, true);
            unique.push(s);
        }
    }
    unique.sort_by((a, b) -> { a.cmp(b) });
    unique.map((s) -> { _TestPrefix { value: s } })
}

function _draw_json_value(tc: hegel_test.TestCase, depth: int) -> baml.json.json
    throws hegel_test.Rejected | baml.errors.InvalidArgument
{
    let max_kind = if (depth == 0) { 3 } else { 5 };
    match (tc.draw_silent(hegel_test.integers(0, max_kind))) {
        0 => null,
        1 => tc.draw_silent(hegel_test.booleans()),
        2 => tc.draw_silent(hegel_test.integers(-100000, 100000)),
        3 => tc.draw_silent(hegel_test.strings(0, 8)),
        4 => {
            let len = tc.draw_silent(hegel_test.integers(0, 3));
            let arr: baml.json.json[] = [];
            let i = 0;
            while (i < len) {
                arr.push(_draw_json_value(tc, depth - 1));
                i += 1;
            }
            arr
        },
        _ => {
            let len = tc.draw_silent(hegel_test.integers(0, 3));
            let obj: map<string, baml.json.json> = {};
            let i = 0;
            while (i < len) {
                let k = tc.draw_silent(hegel_test.strings(0, 5));
                obj.set(k, _draw_json_value(tc, depth - 1));
                i += 1;
            }
            obj
        },
    }
}

function _json_leaves(value: baml.json.json, path: string, leaves: string[]) -> void {
    match (value) {
        let obj: map<string, baml.json.json> => {
            let keys: string[] = obj.keys().collect();
            keys.sort_by((a, b) -> { a.cmp(b) });
            for (let k in keys) {
                let child = if (path) { `${path}.${k}` } else { k };
                _json_leaves(obj[k], child, leaves);
            }
        },
        let arr: baml.json.json[] => {
            let i = 0;
            while (i < arr.length()) {
                let child = if (path) { `${path}.${i}` } else { `${i}` };
                _json_leaves(arr[i], child, leaves);
                i += 1;
            }
        },
        let scalar => {
            let encoded = baml.json.stringify(scalar) catch (e) {
                baml.json.SerializationError => baml.sys.panic(e.message),
            };
            leaves.push(`${path}=${encoded}`);
        },
    }
}

testset "model" {
    test "actions_available_are_the_leaves_in_order" {
        hegel_test.hegel(
            (tc) -> {
                let counter = _TestCounter { next_leaf: 0 };
                let tree = _draw_key_tree(tc, 2, counter);
                let m = StepModel.new<_TestKey, _TestKey>(tree.leaves(), null);
                let keys = m.actions_available.map((pair) -> { pair.0 });
                let expected: bombadil_schema.ActionKey[] = [];
                let i = 0;
                while (i < counter.next_leaf) {
                    expected.push(
                        action_key<_TestKey, _TestKey>(_TestKey {
                            name: _MODEL_TEST_NAMES[i],
                        }),
                    );
                    i += 1;
                }
                assert.equal(keys, expected);
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "actions_available_probabilities_sum_to_one" {
        hegel_test.hegel(
            (tc) -> {
                let tree = _draw_key_tree(tc, 2, _TestCounter { next_leaf: 0 });
                let m = StepModel.new<_TestKey, _TestKey>(tree.leaves(), null);
                tc.assume(m.actions_available.length() > 0);
                let total = m.actions_available.reduce((acc, pair) -> { acc + pair.1 }, 0.0);
                assert.approx_equal(total, 1.0, 1e-9);
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "picked_and_replayed_actions_have_the_key_of_their_template" {
        hegel_test.hegel(
            (tc) -> {
                let tree = _draw_key_tree(tc, 2, _TestCounter { next_leaf: 0 });
                let leaves = tree.leaves();
                tc.assume(leaves.as_slice().length() > 0);
                let idx = tc.draw(hegel_test.integers(0, leaves.as_slice().length() - 1));
                let template = leaves.as_slice()[idx].0;
                let rng = baml.random.SystemRandom.get();
                let picked = Picked.generate<_TestKey, _TestKey>(template, rng);
                assert.equal(picked.template, action_key<_TestKey, _TestKey>(template));
                let keys_to_try: bombadil_schema.ActionKey?[] = [picked.template, null];
                for (let rk in keys_to_try) {
                    let rec = Recorded {
                        action: picked.action,
                        template: rk,
                    };
                    assert.equal(
                        accepting_key<_TestKey, _TestKey>(leaves, rec),
                        picked.template,
                    );
                    let unavail = Recorded {
                        action: _TestKey { name: "other" },
                        template: rk,
                    };
                    assert.equal(accepting_key<_TestKey, _TestKey>(leaves, unavail), null);
                }
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "replayed_action_is_credited_to_the_accepting_template_with_its_key" {
        hegel_test.hegel(
            (tc) -> {
                let (let tree, let templates) = _draw_overlapping_tree(tc);
                tc.assume(templates.length() > 0);
                let idx = tc.draw(hegel_test.integers(0, templates.length() - 1));
                let tmpl = templates[idx];
                let rng = baml.random.SystemRandom.get();
                let rec = Recorded {
                    action: tmpl.generate(rng),
                    template: action_key<_TestGroup, _TestOverlapping>(tmpl),
                };
                assert.equal(
                    accepting_key<_TestGroup, _TestOverlapping>(tree.leaves(), rec),
                    action_key<_TestGroup, _TestOverlapping>(tmpl),
                );
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "replayed_action_is_credited_to_the_first_accepting_template_otherwise" {
        hegel_test.hegel(
            (tc) -> {
                let (let tree, let templates) = _draw_overlapping_tree(tc);
                let action = _TestGroup {
                    id: tc.draw(hegel_test.integers(0, _MODEL_GROUP_MAX)),
                };
                let rejecting = templates.filter((t) -> { !t.accepts(action) });
                let choice = tc.draw(hegel_test.integers(0, rejecting.length() + 1));
                let recorded_key: bombadil_schema.ActionKey? = if (choice >= 2) {
                    action_key<_TestGroup, _TestOverlapping>(rejecting[choice - 2])
                } else if (choice == 1) {
                    action_key<_TestKey, _TestKey>(_TestKey { name: "other" })
                } else {
                    null
                };
                let rec = Recorded {
                    action: action,
                    template: recorded_key,
                };
                let expected: bombadil_schema.ActionKey? =
                    if let first: _TestOverlapping = templates.find((t) -> { t.accepts(action) }) {
                        action_key<_TestGroup, _TestOverlapping>(first)
                    } else {
                        null
                    };
                assert.equal(
                    accepting_key<_TestGroup, _TestOverlapping>(tree.leaves(), rec),
                    expected,
                );
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "template_table_holds_the_first_template_of_each_key_in_order" {
        hegel_test.hegel(
            (tc) -> {
                let (let registry, let rows_new) = TemplateRegistry.with_channel();
                let expected: _TestRow[] = [];
                let steps = tc.draw(hegel_test.integers(0, 4));
                let s = 0;
                while (s < steps) {
                    let size = tc.draw(hegel_test.integers(0, 6));
                    let branches: (root.tree.Weight, root.tree.Tree<_TestOverlapping>)[] = [];
                    let i = 0;
                    while (i < size) {
                        let name = tc.draw(hegel_test.sampled_from(_MODEL_TEST_NAMES));
                        let group = tc.draw(hegel_test.integers(0, _MODEL_GROUP_MAX));
                        let val = _TestOverlapping {
                            name: name,
                            group: group,
                        };
                        let key = action_key<_TestGroup, _TestOverlapping>(val);
                        if (expected.every((r) -> { r.key != key })) {
                            expected.push(_TestRow {
                                key: key,
                                template: val,
                            });
                        }
                        branches.push((1, root.tree.Tree.leaf(val)));
                        i += 1;
                    }
                    let tree = root.tree.Tree.branch(branches);
                    registry.record<_TestGroup, _TestOverlapping>(tree.leaves()) catch (e) {
                        ModelError => baml.sys.panic(e.message),
                    };
                    s += 1;
                }
                registry.close();

                let buf = bombadil_trace.ByteBuffer.new();
                write_template_rows(rows_new, buf) catch (e) {
                    baml.errors.Io => baml.sys.panic(e.message),
                };
                let text = string.from_utf8(buf.to_bytes()) catch (e) {
                    baml.errors.InvalidArgument => baml.sys.panic(e.message),
                };
                let rows: _TestRow[] = text
                    .split("\n")
                    .filter((line) -> { line.length() > 0 })
                    .map((line) -> {
                        baml.json.decode<_TestRow>(line) catch (e) {
                            baml.json.ParseError => baml.sys.panic(e.message),
                            baml.json.DecodeError => baml.sys.panic(e.message),
                        }
                    });
                assert.equal(rows, expected);
            },
            cases = 25,
        );
        assert.is_true(true)
    }

    test "action_key_is_fnv1a64" {
        assert.equal(
            action_key<_TestKey, _TestKey>(_TestKey { name: "a" }),
            bombadil_schema.ActionKey.new(0xaf63_dc4c_8601_ec8cn),
        );
        assert.equal(
            action_key<_TestKey, _TestKey>(_TestKey { name: "foobar" }),
            bombadil_schema.ActionKey.new(0x8594_4171_f739_67e8n),
        )
    }

    test "reweight_applies_in_the_learned_state_only" {
        hegel_test.hegel(
            (tc) -> {
                let (let tree, let learned) = _spec_and_learned(tc);
                let stored = tc.draw(hegel_test.integers(0, 100000)) + 0n;
                let live = if (tc.draw(hegel_test.booleans())) {
                    stored
                } else {
                    tc.draw(hegel_test.integers(0, 100000)) + 0n
                };
                let policy = if (tc.draw(hegel_test.booleans())) {
                    Policy.Replace
                } else {
                    Policy.Prior
                };
                let weights = _weights_at(
                    stored,
                    tc.draw(hegel_test.integers(0, 100)),
                    policy,
                    learned,
                    [],
                );
                let leaves = tree.leaves();
                let pickable = _enabled_count(leaves) > 0;
                let reweighted = weights.reweight(_TestAt.place(live), [], leaves);
                assert.equal(reweighted != null, stored == live && pickable);
            },
            cases = 35,
        );
        assert.is_true(true)
    }

    test "reweighted_leaves_are_the_spec_leaves_with_the_disabled_at_zero" {
        hegel_test.hegel(
            (tc) -> {
                let (let tree, let learned) = _spec_and_learned(tc);
                let policy = if (tc.draw(hegel_test.booleans())) {
                    Policy.Replace
                } else {
                    Policy.Prior
                };
                let weights = _weights_at(
                    42n,
                    tc.draw(hegel_test.integers(0, 100)),
                    policy,
                    learned,
                    [],
                );
                let leaves = tree.leaves();
                tc.assume(_enabled_count(leaves) > 0);
                let reweighted = weights.reweight(_TestAt.place(42n), [], leaves)
                    ?? baml.sys.panic("expected reweighted");
                assert.equal(reweighted.as_slice().length(), leaves.as_slice().length());
                let i = 0;
                let total = 0.0;
                while (i < leaves.as_slice().length()) {
                    let (let tmpl, let prob) = reweighted.as_slice()[i];
                    let (let offered, let spec) = leaves.as_slice()[i];
                    assert.equal(tmpl, offered);
                    if (spec == 0.0) {
                        assert.equal(prob, 0.0);
                    }
                    total = total + prob;
                    i += 1;
                }
                assert.approx_equal(total, 1.0, 1e-9);
            },
            cases = 35,
        );
        assert.is_true(true)
    }

    test "reweighted_leaves_keep_their_share_of_epsilon" {
        hegel_test.hegel(
            (tc) -> {
                let (let tree, let learned) = _spec_and_learned(tc);
                let policy = if (tc.draw(hegel_test.booleans())) {
                    Policy.Replace
                } else {
                    Policy.Prior
                };
                let weights = _weights_at(
                    42n,
                    tc.draw(hegel_test.integers(0, 100)),
                    policy,
                    learned,
                    [],
                );
                let epsilon = weights.weights.epsilon;
                let leaves = tree.leaves();
                let enabled = _enabled_count(leaves);
                tc.assume(enabled > 0);
                let reweighted = weights.reweight(_TestAt.place(42n), [], leaves)
                    ?? baml.sys.panic("expected reweighted");
                let i = 0;
                while (i < leaves.as_slice().length()) {
                    let prob = reweighted.as_slice()[i].1;
                    let spec = leaves.as_slice()[i].1;
                    let fallback = match (policy) {
                        Policy.Replace => if (spec > 0.0) {
                            1.0 / (enabled * 1.0)
                        } else {
                            0.0
                        },
                        Policy.Prior => spec,
                    };
                    assert.is_true(prob >= epsilon * fallback - 1e-12);
                    i += 1;
                }
            },
            cases = 35,
        );
        assert.is_true(true)
    }

    test "prior_with_equal_learned_weights_keeps_the_spec_distribution" {
        hegel_test.hegel(
            (tc) -> {
                let (let tree, _) = _spec_and_learned(tc);
                let weight = tc.draw(hegel_test.integers(1, 65535)) * 1.0;
                let learned = tree.values().map((t) -> { (t, weight) });
                let weights = _weights_at(
                    42n,
                    tc.draw(hegel_test.integers(0, 100)),
                    Policy.Prior,
                    learned,
                    [],
                );
                let leaves = tree.leaves();
                tc.assume(_enabled_count(leaves) > 0);
                let reweighted = weights.reweight(_TestAt.place(42n), [], leaves)
                    ?? baml.sys.panic("expected reweighted");
                let i = 0;
                while (i < leaves.as_slice().length()) {
                    assert.approx_equal(reweighted.as_slice()[i].1, leaves.as_slice()[i].1, 1e-9);
                    i += 1;
                }
            },
            cases = 35,
        );
        assert.is_true(true)
    }

    test "replace_picks_in_proportion_to_the_learned_weights" {
        hegel_test.hegel(
            (tc) -> {
                let (let tree, let learned) = _spec_and_learned(tc);
                let weights = _weights_at(42n, 0, Policy.Replace, learned, []);
                let leaves = tree.leaves();
                tc.assume(_enabled_count(leaves) > 0);

                let learned_weights: float?[] = leaves.as_slice().map((pair) -> {
                    if (pair.1 <= 0.0) {
                        return null;
                    }
                    let found = learned.find((l) -> { l.0 == pair.0 }) ?? return null;
                    found.1
                });
                let known: float[] = learned_weights.filter_map((w) -> { w });
                let mean = if (!known) {
                    1.0
                } else {
                    known.reduce((a, b) -> { a + b }, 0.0) / (known.length() * 1.0)
                };
                let expected: float[] = [];
                let expected_total = 0.0;
                let i = 0;
                while (i < leaves.as_slice().length()) {
                    let spec = leaves.as_slice()[i].1;
                    let w = if (spec == 0.0) {
                        0.0
                    } else {
                        learned_weights[i] ?? mean
                    };
                    expected.push(w);
                    expected_total = expected_total + w;
                    i += 1;
                }
                tc.assume(expected_total > 0.0);

                let reweighted = weights.reweight(_TestAt.place(42n), [], leaves)
                    ?? baml.sys.panic("expected reweighted");
                let j = 0;
                while (j < expected.length()) {
                    assert.approx_equal(
                        reweighted.as_slice()[j].1,
                        expected[j] / expected_total,
                        1e-9,
                    );
                    j += 1;
                }
            },
            cases = 35,
        );
        assert.is_true(true)
    }

    test "learned_weights_of_zero_fall_back_to_uniform" {
        let a = _TestPrefix { value: "a" };
        let b = _TestPrefix { value: "b" };
        let tree =
            root.tree.Tree.branch([(3, root.tree.Tree.leaf(a)), (1, root.tree.Tree.leaf(b))]);
        let weights = _weights_at(42n, 0, Policy.Replace, [(a, 0.0), (b, 0.0)], []);
        let reweighted = weights.reweight(_TestAt.place(42n), [], tree.leaves())
            ?? baml.sys.panic("expected reweighted");
        assert.equal(reweighted.as_slice(), [(a, 0.5), (b, 0.5)])
    }

    test "a_learned_weight_is_divided_by_the_root_of_the_visits_of_its_next_state" {
        let a = _TestPrefix { value: "a" };
        let b = _TestPrefix { value: "b" };
        let tree =
            root.tree.Tree.branch([(1, root.tree.Tree.leaf(a)), (1, root.tree.Tree.leaf(b))]);
        let leaves = tree.leaves();
        hegel_test.hegel(
            (tc) -> {
                let learned: (float, int)[][] = [];
                let p = 0;
                while (p < 2) {
                    let wa = tc.draw(hegel_test.integers(1, 65535)) * 1.0;
                    let na = tc.draw(hegel_test.integers(0, 3));
                    let wb = tc.draw(hegel_test.integers(1, 65535)) * 1.0;
                    let nb = tc.draw(hegel_test.integers(0, 3));
                    learned.push([(wa, na), (wb, nb)]);
                    p += 1;
                }
                let states_obj: map<string, baml.json.json> = {};
                let next_obj: map<string, baml.json.json> = {};
                let ka = action_key<_TestPrefix, _TestPrefix>(a).to_string();
                let kb = action_key<_TestPrefix, _TestPrefix>(b).to_string();
                let pl = 0;
                while (pl < 2) {
                    let pk = _place_key(pl + 0n);
                    let act_w: map<string, baml.json.json> = {};
                    act_w.set(ka, learned[pl][0].0);
                    act_w.set(kb, learned[pl][1].0);
                    states_obj.set(pk, act_w);
                    let act_n: map<string, baml.json.json> = {};
                    if (learned[pl][0].1 < 3) {
                        act_n.set(ka, _place_key(learned[pl][0].1 + 0n));
                    }
                    if (learned[pl][1].1 < 3) {
                        act_n.set(kb, _place_key(learned[pl][1].1 + 0n));
                    }
                    next_obj.set(pk, act_n);
                    pl += 1;
                }
                let doc: map<string, baml.json.json> = {
                    "format": 4,
                    "epsilon": 0.0,
                    "key": { "components": ["place"] },
                    "states": states_obj,
                    "next": next_obj,
                };
                let parsed = Weights.parse<_TestPrefix, _TestPrefix>(
                    baml.json.stringify(doc) catch (e) {
                        baml.json.SerializationError => baml.sys.panic(e.message),
                    },
                ) catch (e) {
                    ModelError => baml.sys.panic(e.message),
                };
                let weights = WeightsRun.new<_TestPrefix, _TestPrefix>(parsed);

                let visits = [0, 0, 0];
                let walk = tc.draw(hegel_test.lists(hegel_test.integers(0, 2), 0, 20));
                for (let place in walk) {
                    visits[place] += 1;
                    let reweighted = weights.reweight(_TestAt.place(place + 0n), [], leaves);
                    if (place >= 2) {
                        assert.equal(reweighted, null);
                        continue;
                    }
                    let rew = reweighted ?? baml.sys.panic("expected reweighted");
                    let seen_a = if (learned[place][0].1 < 2) {
                        visits[learned[place][0].1]
                    } else {
                        0
                    };
                    let seen_b = if (learned[place][1].1 < 2) {
                        visits[learned[place][1].1]
                    } else {
                        0
                    };
                    let exp_a = learned[place][0].0 / (1.0 + seen_a * 1.0).sqrt();
                    let exp_b = learned[place][1].0 / (1.0 + seen_b * 1.0).sqrt();
                    let pa = rew.as_slice()[0].1;
                    let pb = rew.as_slice()[1].1;
                    assert.approx_equal(pa, exp_a / (exp_a + exp_b), 1e-9);
                    assert.approx_equal(pa + pb, 1.0, 1e-9);
                }
            },
            cases = 25,
        );
        assert.is_true(true)
    }

    test "a_learned_template_is_served_once_under_a_template_that_contains_it" {
        hegel_test.hegel(
            (tc) -> {
                let offered = _draw_prefixes(tc, 2);
                let branches: (root.tree.Weight, root.tree.Tree<_TestPrefix>)[] = [];
                for (let tmpl in offered) {
                    let w = tc.draw(hegel_test.integers(0, 3));
                    branches.push((w, root.tree.Tree.leaf(tmpl)));
                }
                let tree = root.tree.Tree.branch(branches);
                let learned_prefixes = _draw_prefixes(tc, 3);
                let learned: (_TestPrefix, float)[] = [];
                let with_template: _TestPrefix[] = [];
                for (let tmpl in learned_prefixes) {
                    let w = tc.draw(hegel_test.integers(0, 65535)) * 1.0;
                    learned.push((tmpl, w));
                    if (tc.draw(hegel_test.booleans())) {
                        with_template.push(tmpl);
                    }
                }
                let policy = if (tc.draw(hegel_test.booleans())) {
                    Policy.Replace
                } else {
                    Policy.Prior
                };
                let weights = _weights_at(
                    42n,
                    tc.draw(hegel_test.integers(0, 100)),
                    policy,
                    learned,
                    with_template,
                );
                let leaves = tree.leaves();
                tc.assume(_enabled_count(leaves) > 0);
                let reweighted = weights.reweight(_TestAt.place(42n), [], leaves)
                    ?? baml.sys.panic("expected reweighted");
                let rslice = reweighted.as_slice();
                let lslice = leaves.as_slice();

                let served: _TestPrefix[] = [];
                let offered_cursor = 0;
                let idx = 0;
                while (idx < rslice.length()) {
                    let tmpl = rslice[idx].0;
                    if (offered.includes(tmpl)) {
                        let (let expected, let spec) = lslice[offered_cursor];
                        offered_cursor += 1;
                        assert.equal(tmpl, expected);
                        for (let fine in served) {
                            assert.is_true(spec > 0.0 && tmpl.contains(fine));
                        }
                        served = [];
                    } else {
                        assert.is_true(with_template.includes(tmpl));
                        let earlier = rslice.slice(0, idx);
                        assert.is_true(earlier.every((other) -> { other.0 != tmpl }));
                        served.push(tmpl);
                    }
                    idx += 1;
                }
                assert.equal(offered_cursor, lslice.length());
                assert.equal(served.length(), 0);

                for (let fine in with_template) {
                    let servable = lslice.some((pair) -> { pair.1 > 0.0 && pair.0.contains(fine) });
                    let listed = rslice.some((pair) -> { pair.0 == fine });
                    assert.equal(listed, servable || offered.includes(fine));
                }
            },
            cases = 25,
        );
        assert.is_true(true)
    }

    test "a_template_that_serves_finer_ones_keeps_only_its_share_of_epsilon" {
        hegel_test.hegel(
            (tc) -> {
                let offered = _draw_prefixes(tc, 2);
                let branches: (root.tree.Weight, root.tree.Tree<_TestPrefix>)[] = [];
                for (let tmpl in offered) {
                    let w = tc.draw(hegel_test.integers(0, 3));
                    branches.push((w, root.tree.Tree.leaf(tmpl)));
                }
                let tree = root.tree.Tree.branch(branches);
                let learned_prefixes = _draw_prefixes(tc, 3);
                let learned: (_TestPrefix, float)[] = [];
                for (let tmpl in learned_prefixes) {
                    let w = tc.draw(hegel_test.integers(1, 65535)) * 1.0;
                    learned.push((tmpl, w));
                }
                let policy = if (tc.draw(hegel_test.booleans())) {
                    Policy.Replace
                } else {
                    Policy.Prior
                };
                let weights = _weights_at(
                    42n,
                    tc.draw(hegel_test.integers(0, 100)),
                    policy,
                    learned,
                    learned_prefixes,
                );
                let epsilon = weights.weights.epsilon;
                let leaves = tree.leaves();
                tc.assume(_enabled_count(leaves) > 0);
                let reweighted = weights.reweight(_TestAt.place(42n), [], leaves)
                    ?? baml.sys.panic("expected reweighted");
                let rslice = reweighted.as_slice();
                let total = rslice.reduce((acc, p) -> { acc + p.1 }, 0.0);
                assert.approx_equal(total, 1.0, 1e-9);

                let groups: (int, int, float)[] = [];
                let start = 0;
                let spec_idx = 0;
                let i = 0;
                while (i < rslice.length()) {
                    if (offered.includes(rslice[i].0)) {
                        groups.push((start, i, leaves.as_slice()[spec_idx].1));
                        spec_idx += 1;
                        start = i + 1;
                    }
                    i += 1;
                }
                let enabled = groups
                    .filter((g) -> { g.2 > 0.0 })
                    .reduce((acc, g) -> { acc + (g.1 - g.0 + 1) }, 0);
                for (let g in groups) {
                    let (let tmpl, let prob) = rslice[g.1];
                    let size = g.1 - g.0 + 1;
                    let learned_itself = learned.some((l) -> { l.0 == tmpl });
                    if (g.2 == 0.0 || size == 1 || learned_itself) {
                        continue;
                    }
                    let fallback = match (policy) {
                        Policy.Replace => 1.0 / (enabled * 1.0),
                        Policy.Prior => g.2 / (size * 1.0),
                    };
                    assert.approx_equal(prob, epsilon * fallback, 1e-9);
                }
            },
            cases = 25,
        );
        assert.is_true(true)
    }

    test "a_coarse_template_serves_the_finer_learned_one" {
        let coarse = _TestPrefix { value: "x" };
        let fine = _TestPrefix { value: "xy" };
        let tree = root.tree.Tree.leaf(coarse);
        let weights = _weights_at(42n, 10, Policy.Replace, [(fine, 5.0)], [fine]);
        let reweighted = weights.reweight(_TestAt.place(42n), [], tree.leaves())
            ?? baml.sys.panic("expected reweighted");
        let rounded = reweighted.as_slice().map((pair) -> {
            (pair.0, (pair.1 * 1e6).round() / 1e6)
        });
        assert.equal(rounded, [(fine, 0.95), (coarse, 0.05)])
    }

    test "unservable_components_are_the_snapshots_the_spec_does_not_key" {
        let names = [
            "snapshot.a",
            "snapshot.b",
            "snapshot.c",
            "snapshot.a.inner",
            "coverage.f",
            "place",
        ];
        hegel_test.hegel(
            (tc) -> {
                let keyable: map<string, bool> = {};
                let snapshots: bombadil_schema.Snapshot[] = [];
                for (let n in ["a", "b", "c"]) {
                    if (tc.draw(hegel_test.booleans())) {
                        let excluded = tc.draw(hegel_test.booleans());
                        if (!excluded) {
                            keyable.set(`snapshot.${n}`, true);
                        }
                        snapshots.push(_test_snap(n, 1, excluded));
                    }
                }
                if (tc.draw(hegel_test.booleans())) {
                    snapshots.push(_test_snap(null, 1, false));
                }
                let raw_comps = tc.draw(hegel_test.lists(hegel_test.sampled_from(names), 0, 5));
                let comp_set: map<string, bool> = {};
                let components: string[] = [];
                for (let c in raw_comps) {
                    if (!comp_set.has(c)) {
                        comp_set.set(c, true);
                        components.push(c);
                    }
                }
                let raw_goals = tc.draw(hegel_test.lists(hegel_test.sampled_from(names), 0, 5));
                let goals: map<string, bigint?> = {};
                for (let g in raw_goals) {
                    goals.set(g, null);
                }
                tc.assume(components.length() > 0 || raw_goals.length() > 0);
                let lk = _test_lookup(components, goals);
                let unservable = lk.unservable(snapshots);
                let unservable_set: map<string, bool> = {};
                for (let u in unservable) {
                    unservable_set.set(u, true);
                }
                let expected_set: map<string, bool> = {};
                for (let n in [...components, ...raw_goals]) {
                    if (n.starts_with("snapshot.") && !keyable.has(n)) {
                        expected_set.set(n, true);
                    }
                }
                let u_keys: string[] = unservable_set.keys().collect();
                u_keys.sort_by((a, b) -> { a.cmp(b) });
                let e_keys: string[] = expected_set.keys().collect();
                e_keys.sort_by((a, b) -> { a.cmp(b) });
                assert.equal(u_keys, e_keys);
            },
            cases = 35,
        );
        assert.is_true(true)
    }

    test "state_keys_are_pinned" {
        let goals_map: map<string, bigint?> =
            { "coverage./app.js#badge": null, "snapshot.combo": 42n };
        let lk = _test_lookup(["snapshot.route", "snapshot.cart"], goals_map);
        let structural: map<string, bigint> = {
            "snapshot.route": 0x0123_4567_89ab_cdefn,
            "snapshot.cart": U64_MAX,
            "snapshot.combo": 42n,
        };
        assert.equal(
            state_key(lk, (name) -> { structural.get(name) }),
            0xe8a1_160d_ce81_b58fn,
        );
        let goals: map<string, bigint> = {
            "snapshot.route": 1n,
            "coverage./app.js#badge": 7n,
            "snapshot.combo": 43n,
        };
        assert.equal(
            state_key(lk, (name) -> { goals.get(name) }),
            0xa464_585f_c79d_2d7en,
        )
    }

    test "snapshot_hashes_are_pinned" {
        let empty_obj: map<string, baml.json.json> = {};
        let value: baml.json.json = {
            "b": [1, { "c": null }, "q\"uo\nte"],
            "a": "x",
            "e": empty_obj,
            "f": 1.5,
            "g": true,
            "h": -3,
        };
        assert.equal(snapshot_hash(value), 0x74d5_2ac6_0bea_8350n);
        assert.equal(snapshot_hash("root"), 0xe041_d8d4_d0a4_f2e0n)
    }

    test "snapshot_hash_is_the_feature_hash_of_the_leaves" {
        hegel_test.hegel(
            (tc) -> {
                let value = _draw_json_value(tc, 3);
                let leaves: string[] = [];
                _json_leaves(value, "", leaves);
                assert.equal(snapshot_hash(value), feature_hash(leaves));
            },
            cases = 35,
        );
        assert.is_true(true)
    }

    test "state_key_is_of_the_active_goals_or_else_the_structural_components" {
        let all_comps = ["a", "b", "c", "d", "e"];
        hegel_test.hegel(
            (tc) -> {
                let components = all_comps.filter((_) -> { tc.draw(hegel_test.booleans()) });
                let goal_names = all_comps.filter((_) -> { tc.draw(hegel_test.booleans()) });
                let goals: map<string, bigint?> = {};
                for (let gn in goal_names) {
                    let idle: bigint? = if (tc.draw(hegel_test.booleans())) {
                        tc.draw(hegel_test.integers(0, 2)) + 0n
                    } else {
                        null
                    };
                    goals.set(gn, idle);
                }
                tc.assume(components.length() > 0 || goal_names.length() > 0);
                let hashes: map<string, bigint> = {};
                for (let name in all_comps) {
                    if (tc.draw(hegel_test.booleans())) {
                        hashes.set(name, tc.draw(hegel_test.integers(0, 2)) + 0n);
                    }
                }
                let active = goal_names.filter((gn) -> {
                    if let h: bigint = hashes.get(gn) {
                        let idle = goals.get(gn) ?? null;
                        idle == null || h != idle
                    } else {
                        false
                    }
                });
                let keyed = if (active.length() > 0) {
                    active
                } else {
                    components
                };
                let expected: bigint? = if (!keyed) {
                    null
                } else {
                    state_key(_test_lookup(keyed, {}), (name) -> { hashes.get(name) })
                };
                assert.equal(
                    state_key(_test_lookup(components, goals), (name) -> {
                        hashes.get(name)
                    }),
                    expected,
                );
            },
            cases = 35,
        );
        assert.is_true(true)
    }

    test "structural_state_key_is_of_the_present_components_and_their_hashes" {
        let all_comps = ["a", "b", "c", "d", "e"];
        hegel_test.hegel(
            (tc) -> {
                let components = all_comps.filter((_) -> { tc.draw(hegel_test.booleans()) });
                tc.assume(components.length() > 0);
                let lk = _test_lookup(components, {});
                let first: map<string, bigint> = {};
                let second: map<string, bigint> = {};
                for (let name in all_comps) {
                    if (tc.draw(hegel_test.booleans())) {
                        first.set(name, tc.draw(hegel_test.integers(0, 2)) + 0n);
                    }
                    if (tc.draw(hegel_test.booleans())) {
                        second.set(name, tc.draw(hegel_test.integers(0, 2)) + 0n);
                    }
                }
                let keyed_first: (string, bigint)[] = components.filter_map((c) -> {
                    let h = first.get(c) ?? return null;
                    (c, h)
                });
                let keyed_second: (string, bigint)[] = components.filter_map((c) -> {
                    let h = second.get(c) ?? return null;
                    (c, h)
                });
                let k1 = state_key(lk, (n) -> { first.get(n) });
                let k2 = state_key(lk, (n) -> { second.get(n) });
                assert.equal(k1 != null, keyed_first.length() > 0);
                assert.equal(k1 == k2, keyed_first == keyed_second);
            },
            cases = 35,
        );
        assert.is_true(true)
    }

    test "component_hashes_skip_excluded_and_unnamed_snapshots" {
        hegel_test.hegel(
            (tc) -> {
                let count = tc.draw(hegel_test.integers(0, 5));
                let snapshots: bombadil_schema.Snapshot[] = [];
                let i = 0;
                while (i < count) {
                    let name: string? = if (tc.draw(hegel_test.booleans())) {
                        tc.draw(hegel_test.sampled_from(["a", "b"]))
                    } else {
                        null
                    };
                    let val = _draw_json_value(tc, 1);
                    let excluded = tc.draw(hegel_test.booleans());
                    snapshots.push(_test_snap(name, val, excluded));
                    i += 1;
                }
                let target = tc.draw(hegel_test.sampled_from(["a", "b"]));
                let keyable = snapshots.filter((s) -> { !s.excluded && s.name != null });
                let full_name = `snapshot.${target}`;
                assert.equal(
                    component_hash(full_name, _TestAt.place(0n), snapshots),
                    component_hash(full_name, _TestAt.place(0n), keyable),
                );
            },
            cases = 35,
        );
        assert.is_true(true)
    }

    test "component_hash_of_another_name_is_the_drivers" {
        let snapshots = [_test_snap("place", 1, false)];
        assert.equal(component_hash("place", _TestAt.place(7n), snapshots), 7n);
        assert.equal(component_hash("other", _TestAt.place(7n), snapshots), null)
    }

    test "weights_file_goals_hold_any_idle_hash" {
        hegel_test.hegel(
            (tc) -> {
                let count = tc.draw(hegel_test.integers(1, 4));
                let goals: map<string, bigint?> = {};
                let goals_json: map<string, baml.json.json> = {};
                let i = 0;
                while (i < count) {
                    let name = tc.draw(hegel_test.strings(0, 8));
                    if (tc.draw(hegel_test.booleans())) {
                        // Draw across full u64 range including values > i64::MAX.
                        let hi = tc.draw(hegel_test.integers(0, 65535)) + 0n;
                        let lo = tc.draw(hegel_test.integers(0, 65535)) + 0n;
                        let idle = (hi << 48n) | lo;
                        goals.set(name, idle);
                        goals_json.set(name, idle);
                    } else {
                        goals.set(name, null);
                        goals_json.set(name, null);
                    }
                    i += 1;
                }
                let empty_states: map<string, baml.json.json> = {};
                let doc: map<string, baml.json.json> = {
                    "format": 4,
                    "key": { "goals": goals_json },
                    "states": empty_states,
                };
                let parsed = Weights.parse<_TestPrefix, _TestPrefix>(
                    baml.json.stringify(doc) catch (e) {
                        baml.json.SerializationError => baml.sys.panic(e.message),
                    },
                ) catch (e) {
                    ModelError => baml.sys.panic(e.message),
                };
                assert.equal(parsed.lookup.goals_map(), goals);
            },
            cases = 30,
        );
        assert.is_true(true)
    }

    test "weights_file_defaults" {
        let w = Weights.parse<_TestPrefix, _TestPrefix>(
            `{"format": 4, "key": {"components": ["b", "a"]}, "states": {}}`,
        );
        assert.equal(w.epsilon, 0.1);
        assert.equal(w.policy, Policy.Replace);
        assert.equal(w.lookup.components, ["a", "b"])
    }

    test "weights_file_rejections" {
        let key = `"key": {"components": ["snapshot.route"]}`;
        let action = "00000000000000aa";
        let state = "00000000000000bb";
        let cases: (string, string)[] = [
            (
                `{"format": 3, "simhash": {"weights": {}}, "states": {}}`,
                "unsupported weights format 3 (expected 4)",
            ),
            (`{"states": {}}`, "missing field `format`"),
            (`{"format": 4, ${key}}`, "missing field `states`"),
            (
                `{"format": 4, "epsilon": 1.5, ${key}, "states": {}}`,
                "epsilon must be within [0, 1], got 1.5",
            ),
            (
                `{"format": 4, "policy": "other", ${key}, "states": {}}`,
                "unknown variant `other`, expected `replace` or `prior`",
            ),
            (
                `{"format": 4, "key": {}, "states": {}}`,
                "the key names no components and no goals",
            ),
            (
                `{"format": 4, "key": {"weights": {"a": 1}}, "states": {}}`,
                "unknown field `weights`, expected `components` or `goals`",
            ),
            (
                `{"format": 4, "key": {"components": ["a", "a"]}, "states": {}}`,
                "the key names the component a twice",
            ),
            (
                `{"format": 4, "key": {"goals": {"a": -1}}, "states": {}}`,
                "invalid value: integer `-1`, expected u64",
            ),
            (
                `{"format": 4, "key": {"goals": {"a": "00000000000000aa"}}, "states": {}}`,
                "invalid type: string \"00000000000000aa\", expected u64",
            ),
            (
                `{"format": 4, ${key}, "states": {"2a": {}}}`,
                "state key \"2a\" is not 16 lowercase hex digits",
            ),
            (
                `{"format": 4, ${key}, "states": {"00000000000000BB": {}}}`,
                "state key \"00000000000000BB\" is not 16 lowercase hex digits",
            ),
            (
                `{"format": 4, ${key}, "states": {"${state}": {"aa": 1}}}`,
                "an action key is 16 hex digits",
            ),
            (
                `{"format": 4, ${key}, "states": {"${state}": {"${action}": -1}}}`,
                "state 00000000000000bb: the weight of action 00000000000000aa is -1, which is not a non-negative number",
            ),
            (
                `{"format": 4, ${key}, "states": {}, "next": {"${state}": {"${action}": "2a"}}}`,
                "state key \"2a\" is not 16 lowercase hex digits",
            ),
            (
                `{"format": 4, ${key}, "states": {}, "templates": {"${action}": 1}}`,
                "expected a string",
            ),
            (
                `{"format": 4, ${key}, "states": {}, "templates": {"${action}": "x"}}`,
                "the template of action 00000000000000aa has the key af63f54c86021707 in this version of bombadil",
            ),
        ];
        for (let pair in cases) {
            let (let doc, let expected_substr) = pair;
            let err_msg = {
                Weights.parse<_TestPrefix, _TestPrefix>(doc);
                ""
            } catch (e) {
                let err: ModelError => err.to_string(),
            };
            assert.contains(err_msg, expected_substr);
        }
        assert.equal(cases.length(), 17)
    }
}
