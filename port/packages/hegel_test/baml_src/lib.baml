// Pure-BAML property-based testing library modeled on Antithesis Hegel.
//
// Uses deterministic SplitMix64-seeded Xoshiro256++ PRNG and choice-sequence
// replay shrinking across arbitrary composite generators.

const DEFAULT_SEED: int = 0x5EED_CAFE_BEEF_1234;
const DEFAULT_CASES: int = 100;
const DEFAULT_MAX_SHRINK_STEPS: int = 200;
const MAX_REJECTION_MULTIPLIER: int = 10;

// SplitMix64 constants (64-bit two's-complement signed values).
const SPLITMIX_INCREMENT: int = -7046029254386353131; // 0x9E3779B97F4A7C15
const SPLITMIX_MUL_1: int = -4658895280553007687; // 0xBF58476D1CE4E5B9
const SPLITMIX_MUL_2: int = -7723592293110705685; // 0x94D049BB133111EB

/// Thrown internally by `assume(false)` or `reject()` to discard the current test case.
class Rejected {
    implements baml.ToString {
        function to_string(self) -> string {
            "test case rejected"
        }
    }
}

/// Thrown when a property fails, carrying the minimal shrunk counterexample.
class PropertyFailed {
    seed: int,
    cases_run: int,
    shrink_steps: int,
    message: string,
    draws: string[],
    notes: string[],

    implements baml.ToString {
        function to_string(self) -> string {
            let parts: string[] = [
                `Property failed (seed=${self.seed}, cases_run=${self.cases_run}, shrink_steps=${self.shrink_steps}): ${self.message}`,
            ];
            if (self.draws.length() > 0) {
                let draw_lines = self.draws.map((d) -> { `  - ${d}` }).join("\n");
                parts.push(`Draws:\n${draw_lines}`);
            }
            if (self.notes.length() > 0) {
                let note_lines = self.notes.map((n) -> { `  - ${n}` }).join("\n");
                parts.push(`Notes:\n${note_lines}`);
            }
            parts.join("\n")
        }
    }
}

/// Thrown when too many test cases are rejected by `assume` / `reject`.
class Unsatisfiable {
    seed: int,
    accepted: int,
    rejected: int,

    implements baml.ToString {
        function to_string(self) -> string {
            `Unsatisfiable property (seed=${self.seed}): only ${self.accepted} accepted after ${self.rejected} rejections`
        }
    }
}

class IntChoice {
    min: int,
    max: int,
    value: int,
}

class FloatChoice {
    min: float,
    max: float,
    value: float,
}

type Choice = IntChoice | FloatChoice;

class SeqGroup {
    len_idx: int,
    min_len: int,
    item_starts: int[],
    item_ends: int[],
}

class RunPassed {}

class RunRejected {}

class RunFailed {
    message: string,
    tc: TestCase,
}

type RunOutcome = RunPassed | RunRejected | RunFailed;

/// A composable value generator for property-based tests.
class Generator<T> {
    generate: (TestCase) -> T throws Rejected | baml.errors.InvalidArgument,

    /// Transform generated values with `f`.
    function map<U>(self, f: (T) -> U throws Rejected | baml.errors.InvalidArgument) -> Generator<U>
        throws never
    {
        let inner = self.generate;
        Generator {
            generate: (tc: TestCase) -> U { f(inner(tc)) },
        }
    }

    /// Chain a dependent generator produced from each drawn value.
    function flat_map<U>(
        self,
        f: (T) -> Generator<U> throws Rejected | baml.errors.InvalidArgument,
    ) -> Generator<U> throws never {
        let inner = self.generate;
        Generator {
            generate: (tc: TestCase) -> U {
                let next_gen = f(inner(tc));
                (next_gen.generate)(tc)
            },
        }
    }

    /// Filter generated values by `predicate`, rejecting if none match within `max_attempts`.
    function filter(
        self,
        predicate: (T) -> bool throws never,
        max_attempts: int = 50,
    ) -> Generator<T> throws never {
        let inner = self.generate;
        Generator {
            generate: (tc: TestCase) -> T {
                let attempt = 0;
                while (attempt < max_attempts) {
                    let value = inner(tc);
                    if (predicate(value)) {
                        return value;
                    }
                    // Disable canonical-zero probing on retries so filters don't stall on attempt 0.
                    tc.probe_canonical = false;
                    attempt += 1;
                }
                throw Rejected {};
            },
        }
    }
}

/// Active test-case context passed into a property function.
class TestCase {
    rng: baml.random.Xoshiro256PlusPlus,
    probe_canonical: bool,
    replay: Choice[]?,
    cursor: int,
    recorded: Choice[],
    seq_groups: SeqGroup[],
    draw_log: string[],
    notes: string[],
    events: map<string, int>,

    function new(seed: int, probe_canonical: bool = false, replay: Choice[]? = null) -> Self
        throws never
    {
        TestCase {
            rng: baml.random.Xoshiro256PlusPlus.new(seed = seed_to_bytes(seed)),
            probe_canonical: probe_canonical,
            replay: replay,
            cursor: 0,
            recorded: [],
            seq_groups: [],
            draw_log: [],
            notes: [],
            events: {},
        }
    }

    /// Draw a value from `gen` and record it in the failure log.
    function draw<T>(self, gen: Generator<T>) -> T throws Rejected | baml.errors.InvalidArgument {
        let value = (gen.generate)(self);
        self.draw_log.push(string.from(value));
        value
    }

    /// Draw a value from `gen` without recording it in the failure log.
    function draw_silent<T>(self, gen: Generator<T>) -> T
        throws Rejected | baml.errors.InvalidArgument
    {
        (gen.generate)(self)
    }

    /// Discard the current test case if `condition` is false.
    function assume(self, condition: bool) -> void throws Rejected {
        if (!condition) {
            throw Rejected {};
        }
    }

    /// Unconditionally discard the current test case.
    function reject(self) -> void throws Rejected {
        throw Rejected {};
    }

    /// Attach a diagnostic note shown if this test case fails.
    function note(self, message: string) -> void throws never {
        self.notes.push(message);
    }

    /// Record a named event occurrence for test-case diagnostics.
    function event(self, name: string) -> void throws never {
        self.events.set(name, (self.events.get(name) ?? 0) + 1);
    }

    /// Record a named event with a value label.
    function event_value(self, name: string, value: string) -> void throws never {
        self.event(`${name}=${value}`);
    }

    /// Draw a recorded integer choice in the inclusive range `[min, max]`.
    function draw_int_choice(self, min: int, max: int) -> int throws never {
        let value = self.replay_int(min, max)
            ?? sample_int_choice(self.rng, self.probe_canonical, min, max);
        self.recorded.push(IntChoice {
            min: min,
            max: max,
            value: value,
        });
        value
    }

    /// Draw a recorded float choice in the inclusive range `[min, max]`.
    function draw_float_choice(self, min: float, max: float) -> float throws never {
        let value = self.replay_float(min, max)
            ?? sample_float_choice(self.rng, self.probe_canonical, min, max);
        self.recorded.push(FloatChoice {
            min: min,
            max: max,
            value: value,
        });
        value
    }

    /// Draw a sequence of `len in [min_len, max_len]` items while recording structural spans
    /// so shrinking can delete individual elements cleanly.
    function draw_sequence<T>(
        self,
        min_len: int,
        max_len: int,
        draw_item: (TestCase) -> T throws Rejected | baml.errors.InvalidArgument,
    ) -> T[] throws Rejected | baml.errors.InvalidArgument {
        let len_idx = self.recorded.length();
        let len = self.draw_int_choice(min_len, max_len);
        let item_starts: int[] = [];
        let item_ends: int[] = [];
        let result: T[] = [];
        let i = 0;
        while (i < len) {
            item_starts.push(self.recorded.length());
            result.push(draw_item(self));
            item_ends.push(self.recorded.length());
            i += 1;
        }
        self.seq_groups.push(SeqGroup {
            len_idx: len_idx,
            min_len: min_len,
            item_starts: item_starts,
            item_ends: item_ends,
        });
        result
    }

    function replay_int(self, min: int, max: int) -> int? throws never {
        let tape = self.replay ?? return null;
        let choice = tape.at(self.cursor) ?? return null;
        self.cursor += 1;
        match (choice) {
            let ic: IntChoice => clamp_int(ic.value, min, max),
            FloatChoice => clamp_int(0, min, max),
        }
    }

    function replay_float(self, min: float, max: float) -> float? throws never {
        let tape = self.replay ?? return null;
        let choice = tape.at(self.cursor) ?? return null;
        self.cursor += 1;
        match (choice) {
            let fc: FloatChoice => clamp_float(fc.value, min, max),
            IntChoice => clamp_float(0.0, min, max),
        }
    }
}

/// Discard the current test case if `condition` is false.
function assume(condition: bool) -> void throws Rejected {
    if (!condition) {
        throw Rejected {};
    }
}

/// Unconditionally discard the current test case.
function reject() -> void throws Rejected {
    throw Rejected {};
}

/// Run a property test with the default deterministic seed.
function hegel<E>(
    prop: (TestCase) -> void throws Rejected | E,
    cases: int = DEFAULT_CASES,
    max_shrink_steps: int = DEFAULT_MAX_SHRINK_STEPS,
) -> void throws PropertyFailed | Unsatisfiable | baml.errors.InvalidArgument {
    hegel_with_seed(
        DEFAULT_SEED,
        prop,
        cases = cases,
        max_shrink_steps = max_shrink_steps,
    );
}

/// Run a property test with an explicit deterministic seed.
function hegel_with_seed<E>(
    seed: int,
    prop: (TestCase) -> void throws Rejected | E,
    cases: int = DEFAULT_CASES,
    max_shrink_steps: int = DEFAULT_MAX_SHRINK_STEPS,
) -> void throws PropertyFailed | Unsatisfiable | baml.errors.InvalidArgument {
    if (cases < 1) {
        throw baml.errors.InvalidArgument {
            message: `cases must be >= 1, got ${cases}`,
        };
    }
    if (max_shrink_steps < 0) {
        throw baml.errors.InvalidArgument {
            message: `max_shrink_steps must be >= 0, got ${max_shrink_steps}`,
        };
    }

    let accepted = 0;
    let rejected = 0;
    let attempt = 0;
    let max_rejections = cases * MAX_REJECTION_MULTIPLIER;

    while (accepted < cases) {
        let tc = TestCase.new(case_seed(seed, attempt), probe_canonical = attempt == 0);
        attempt += 1;
        match (execute_case(tc, prop)) {
            RunPassed => {
                accepted += 1;
            },
            RunRejected => {
                rejected += 1;
                if (rejected > max_rejections) {
                    throw Unsatisfiable {
                        seed: seed,
                        accepted: accepted,
                        rejected: rejected,
                    };
                }
            },
            let failed: RunFailed => {
                let shrinker = Shrinker {
                    prop: prop,
                    best: failed,
                    steps: 0,
                    trials: 0,
                    max_steps: max_shrink_steps,
                    max_trials: max_shrink_steps * 4,
                    fallback_seed: case_seed(seed, attempt),
                };
                shrinker.shrink_all();
                throw PropertyFailed {
                    seed: seed,
                    cases_run: accepted + 1,
                    shrink_steps: shrinker.steps,
                    message: shrinker.best.message,
                    draws: shrinker.best.tc.draw_log,
                    notes: shrinker.best.tc.notes,
                };
            },
        }
    }
}

function execute_case<E>(tc: TestCase, prop: (TestCase) -> void throws Rejected | E) -> RunOutcome
    throws never
{
    {
        prop(tc);
        RunPassed {}
    } catch_all (e) {
        Rejected => RunRejected {},
        let p: baml.panics.Panic => RunFailed {
            message: p.to_string(),
            tc: tc,
        },
        _ => RunFailed {
            message: e.to_string(),
            tc: tc,
        },
    }
}

class Shrinker<E> {
    prop: (TestCase) -> void throws Rejected | E,
    best: RunFailed,
    steps: int,
    trials: int,
    max_steps: int,
    max_trials: int,
    fallback_seed: int,

    function has_budget(self) -> bool throws never {
        self.steps < self.max_steps && self.trials < self.max_trials
    }

    function try_tape(self, tape: Choice[]) -> bool throws never {
        if (!self.has_budget()) {
            return false;
        }
        self.trials += 1;
        let tc = TestCase.new(self.fallback_seed, replay = tape);
        match (execute_case(tc, self.prop)) {
            let failed: RunFailed => {
                self.best = failed;
                self.steps += 1;
                true
            },
            RunPassed | RunRejected => false,
        }
    }

    function shrink_all(self) -> void throws never {
        let made_progress = true;
        while (made_progress && self.has_budget()) {
            made_progress = false;
            if (self.shrink_sequences()) {
                made_progress = true;
            }
            if (self.shrink_choices()) {
                made_progress = true;
            }
        }
    }

    function shrink_sequences(self) -> bool throws never {
        let progressed = false;
        let group_idx = 0;
        while (group_idx < self.best.tc.seq_groups.length() && self.has_budget()) {
            let group = self.best.tc.seq_groups[group_idx];
            if (self.shrink_one_sequence(group)) {
                progressed = true;
                // Re-scan from start because tape indices shifted.
                group_idx = 0;
            } else {
                group_idx += 1;
            }
        }
        progressed
    }

    function shrink_one_sequence(self, group: SeqGroup) -> bool throws never {
        let count = group.item_starts.length();
        if (count <= group.min_len) {
            return false;
        }

        // First try deleting larger chunks (all excess, or half) for fast convergence.
        let excess = count - group.min_len;
        if (excess > 1) {
            let clear_tape = delete_seq_range(self.best.tc.recorded, group, group.min_len, count);
            if (self.try_tape(clear_tape)) {
                return true;
            }
            let half = excess / 2;
            let drop_back = delete_seq_range(self.best.tc.recorded, group, count - half, count);
            if (self.try_tape(drop_back)) {
                return true;
            }
            let drop_front = delete_seq_range(self.best.tc.recorded, group, 0, half);
            if (self.try_tape(drop_front)) {
                return true;
            }
        }

        // Try deleting each individual element.
        let i = 0;
        while (i < count && self.has_budget()) {
            let candidate = delete_seq_range(self.best.tc.recorded, group, i, i + 1);
            if (self.try_tape(candidate)) {
                return true;
            }
            i += 1;
        }
        false
    }

    function shrink_choices(self) -> bool throws never {
        let progressed = false;
        let i = 0;
        while (i < self.best.tc.recorded.length() && self.has_budget()) {
            let choice = self.best.tc.recorded[i];
            let shrunk = match (choice) {
                let ic: IntChoice => self.shrink_int_choice(i, ic),
                let fc: FloatChoice => self.shrink_float_choice(i, fc),
            };
            if (shrunk) {
                progressed = true;
            }
            i += 1;
        }
        progressed
    }

    function shrink_int_choice(self, idx: int, choice: IntChoice) -> bool throws never {
        let target = clamp_int(0, choice.min, choice.max);
        if (choice.value == target) {
            return false;
        }

        let progressed = false;
        if (
            self.try_tape(
                replace_int_choice(self.best.tc.recorded, idx, choice, target),
            )
        ) {
            return true;
        }

        // Binary search between `lo` (known passing) and `hi` (known failing).
        let lo = target;
        let hi = choice.value;
        while (self.has_budget()) {
            let mid = midpoint_int(lo, hi);
            if (mid == lo || mid == hi) {
                break;
            }
            let candidate = replace_int_choice(self.best.tc.recorded, idx, choice, mid);
            if (self.try_tape(candidate)) {
                hi = mid;
                progressed = true;
            } else {
                lo = mid;
            }
        }
        progressed
    }

    function shrink_float_choice(self, idx: int, choice: FloatChoice) -> bool throws never {
        let target = clamp_float(0.0, choice.min, choice.max);
        if (choice.value == target) {
            return false;
        }

        if (
            self.try_tape(
                replace_float_choice(self.best.tc.recorded, idx, choice, target),
            )
        ) {
            return true;
        }

        let progressed = false;
        let current = choice.value;

        // Try truncating fractional part toward zero first.
        let truncated = current.trunc();
        if (truncated != current && truncated >= choice.min && truncated <= choice.max) {
            let candidate = replace_float_choice(self.best.tc.recorded, idx, choice, truncated);
            if (self.try_tape(candidate)) {
                current = truncated;
                progressed = true;
            }
        }

        // Binary search halving distance toward target.
        let lo = target;
        let hi = current;
        let iter = 0;
        while (iter < 16 && self.has_budget()) {
            let mid = lo * 0.5 + hi * 0.5;
            if (mid == lo || mid == hi || mid < choice.min || mid > choice.max) {
                break;
            }
            let candidate = replace_float_choice(self.best.tc.recorded, idx, choice, mid);
            if (self.try_tape(candidate)) {
                hi = mid;
                progressed = true;
            } else {
                lo = mid;
            }
            iter += 1;
        }
        progressed
    }
}

// --- Tape editing helpers ---

function replace_int_choice(tape: Choice[], idx: int, orig: IntChoice, value: int) -> Choice[]
    throws never
{
    let next = [...tape];
    next[idx] = IntChoice {
        min: orig.min,
        max: orig.max,
        value: value,
    };
    next
}

function replace_float_choice(tape: Choice[], idx: int, orig: FloatChoice, value: float) -> Choice[]
    throws never
{
    let next = [...tape];
    next[idx] = FloatChoice {
        min: orig.min,
        max: orig.max,
        value: value,
    };
    next
}

function delete_seq_range(tape: Choice[], group: SeqGroup, from_item: int, to_item: int) -> Choice[]
    throws never
{
    let remove_count = to_item - from_item;
    let skip_start = group.item_starts[from_item];
    let skip_end = group.item_ends[to_item - 1];
    let len_choice = tape[group.len_idx];
    let new_len_choice: Choice = match (len_choice) {
        let ic: IntChoice => IntChoice {
            min: ic.min,
            max: ic.max,
            value: ic.value - remove_count,
        },
        let fc: FloatChoice => fc,
    };

    let result: Choice[] = [];
    let i = 0;
    while (i < tape.length()) {
        if (i == group.len_idx) {
            result.push(new_len_choice);
        } else if (i < skip_start || i >= skip_end) {
            result.push(tape[i]);
        }
        i += 1;
    }
    result
}

// --- PRNG & sampling helpers ---

function urshift(x: int, bits: int) -> int throws never {
    (x >> bits) & ((1 << (64 - bits)) - 1)
}

function splitmix64_step(state: int) -> (int, int) throws never {
    let next = state + SPLITMIX_INCREMENT;
    let z = (next ^ urshift(next, 30)) * SPLITMIX_MUL_1;
    let z2 = (z ^ urshift(z, 27)) * SPLITMIX_MUL_2;
    (next, z2 ^ urshift(z2, 31))
}

function seed_to_bytes(seed: int) -> uint8array throws never {
    let state = seed;
    let raw: int[] = [];
    let word = 0;
    while (word < 4) {
        let (let next_state, let mixed) = splitmix64_step(state);
        state = next_state;
        let b = 0;
        while (b < 8) {
            raw.push((mixed >> (b * 8)) & 0xFF);
            b += 1;
        }
        word += 1;
    }
    uint8array.from_array(raw) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    }
}

function case_seed(base_seed: int, attempt: int) -> int throws never {
    let (_, let mixed) = splitmix64_step(base_seed ^ (attempt * SPLITMIX_INCREMENT));
    mixed
}

function clamp_int(value: int, min: int, max: int) -> int throws never {
    if (value < min) {
        min
    } else if (value > max) {
        max
    } else {
        value
    }
}

function clamp_float(value: float, min: float, max: float) -> float throws never {
    if (value < min) {
        min
    } else if (value > max) {
        max
    } else {
        value
    }
}

function midpoint_int(lo: int, hi: int) -> int throws never {
    let mid_big = (0n + lo + hi) / 2n;
    mid_big.to_int() catch (e) {
        baml.errors.InvalidArgument => lo,
    }
}

function uniform_int_inclusive(rng: baml.random.Rng, min: int, max: int) -> int throws never {
    if (min == max) {
        return min;
    }
    if (max < int.max_value()) {
        return int.random(min, max + 1, rng = rng) catch (e) {
            baml.errors.InvalidArgument => min,
        };
    }
    if (min == int.min_value()) {
        return rng.random_int();
    }
    let shifted = int.random(min - 1, max, rng = rng) catch (e) {
        baml.errors.InvalidArgument => min - 1,
    };
    shifted + 1
}

function sample_int_choice(rng: baml.random.Rng, probe_canonical: bool, min: int, max: int) -> int
    throws never
{
    if (min == max) {
        return min;
    }
    // Attempt 0 probes the simplest canonical value (0 clamped into [min, max]).
    if (probe_canonical) {
        return clamp_int(0, min, max);
    }
    let span = 0n + max - (0n + min);
    match (uniform_int_inclusive(rng, 0, 19)) {
        0 => min,
        1 => max,
        2 => clamp_int(0, min, max),
        3 | 4 | 5 | 6 | 7 if span > 256n => sample_small_magnitude_int(rng, min, max),
        _ => uniform_int_inclusive(rng, min, max),
    }
}

function sample_small_magnitude_int(rng: baml.random.Rng, min: int, max: int) -> int throws never {
    let bit_width = uniform_int_inclusive(rng, 1, 16);
    let limit = (1 << bit_width) - 1;
    let center = clamp_int(0, min, max);
    let sub_min = if (0n + center - (0n + limit) < (0n + min)) {
        min
    } else {
        center - limit
    };
    let sub_max = if (0n + center + (0n + limit) > (0n + max)) {
        max
    } else {
        center + limit
    };
    uniform_int_inclusive(rng, sub_min, sub_max)
}

function sample_float_choice(
    rng: baml.random.Rng,
    probe_canonical: bool,
    min: float,
    max: float,
) -> float throws never {
    if (min == max) {
        return min;
    }
    if (probe_canonical) {
        return clamp_float(0.0, min, max);
    }
    match (uniform_int_inclusive(rng, 0, 19)) {
        0 => min,
        1 => max,
        2 => clamp_float(0.0, min, max),
        _ => {
            let t = float.random(rng = rng);
            let diff = max - min;
            let raw = if (diff.is_finite()) {
                min + t * diff
            } else {
                let half_min = min * 0.5;
                let half_max = max * 0.5;
                (half_min + t * (half_max - half_min)) * 2.0
            };
            clamp_float(raw, min, max)
        },
    }
}
