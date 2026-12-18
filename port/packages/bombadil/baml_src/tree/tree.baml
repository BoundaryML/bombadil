// Weighted action trees and probability-normalized leaf distributions.
// Port of `lib/bombadil/src/tree.rs`.

/// Branch weight in `[0, 65535]` (matches Rust `u16`).
type Weight = int;

const WEIGHT_MAX: int = 65535;

/// Error raised when no leaf can be picked from a `Leaves` distribution.
class TreeError {
    message: string,

    implements baml.ToString {
        function to_string(self) -> string {
            self.message
        }
    }
}

class TreeLeaf<T> {
    value: T,
}

class TreeBranch<T> {
    branches: (Weight, Tree<T>)[],
}

type TreeNode<T> = TreeLeaf<T> | TreeBranch<T>;

class _LeavesFrame<T> {
    branches: (Weight, Tree<T>)[],
    next: int,
    leaves_start: int,
    leaf_counts_start: int,
    total: bigint,
}

/// A weighted tree of values (`TreeLeaf` or `TreeBranch`), serialized untagged
/// as `{"value": ...}` or `{"branches": [[weight, subtree], ...]}`.
class Tree<T> {
    node: TreeNode<T>,

    function leaf(value: T) -> Tree<T> throws never {
        Tree<T> {
            node: TreeLeaf<T> { value: value },
        }
    }

    function branch(branches: (Weight, Tree<T>)[]) -> Tree<T> throws never {
        Tree<T> {
            node: TreeBranch<T> { branches: branches },
        }
    }

    function try_map<U, E>(self, f: (T) -> U throws E) -> Tree<U> throws E {
        match (self.node) {
            let l: TreeLeaf<T> => Tree.leaf(f(l.value)),
            let b: TreeBranch<T> =>
                Tree.branch(b.branches.map((pair) -> { (pair.0, pair.1.try_map(f)) })),
        }
    }

    function filter(self, predicate: (T) -> bool throws never) -> Tree<T> throws never {
        match (self.node) {
            let l: TreeLeaf<T> => {
                if (predicate(l.value)) {
                    Tree.leaf(l.value)
                } else {
                    Tree.branch([])
                }
            },
            let b: TreeBranch<T> => Tree.branch(
                b.branches.map((pair) -> { (pair.0, pair.1.filter(predicate)) }),
            ),
        }
    }

    function _prune_to_size(self) -> int throws never {
        match (self.node) {
            TreeLeaf<T> => 1,
            let b: TreeBranch<T> => {
                let kept: (Weight, Tree<T>)[] = [];
                for (let pair in b.branches) {
                    if (pair.1._prune_to_size() > 0) {
                        kept.push(pair);
                    }
                }
                b.branches = kept;
                kept.length()
            },
        }
    }

    function prune(self) -> Tree<T>? throws never {
        let copy = baml.deep_copy(self);
        if (copy._prune_to_size() == 0) {
            null
        } else {
            copy
        }
    }

    /// Walks the whole tree and computes each leaf's selection probability in
    /// depth-first order. Call once and share the result where possible.
    function leaves(self) -> Leaves<T> throws never {
        let root_branches = match (self.node) {
            let l: TreeLeaf<T> => return Leaves {
                leaves: [(l.value, 1.0)],
            },
            let b: TreeBranch<T> => b.branches,
        };

        let leaves: (T, float)[] = [];
        let leaf_counts: int[] = [];
        let stack: _LeavesFrame<T>[] = [
            _LeavesFrame {
                branches: root_branches,
                next: 0,
                leaves_start: 0,
                leaf_counts_start: 0,
                total: 0n,
            },
        ];

        while (stack.length() > 0) {
            let frame = stack[stack.length() - 1];
            if (frame.next < frame.branches.length()) {
                let (let weight, let subtree) = frame.branches[frame.next];
                frame.next += 1;
                match (subtree.node) {
                    let l: TreeLeaf<T> => {
                        leaves.push((l.value, 1.0));
                        leaf_counts.push(1);
                        frame.total = frame.total + (weight + 0n);
                    },
                    let b: TreeBranch<T> => {
                        stack.push(_LeavesFrame {
                            branches: b.branches,
                            next: 0,
                            leaves_start: leaves.length(),
                            leaf_counts_start: leaf_counts.length(),
                            total: 0n,
                        });
                    },
                }
                continue;
            }

            let finished = stack.pop() ?? baml.sys.panic("should have a frame");
            _scale_branch_leaves(finished, leaves, leaf_counts);
            if (stack.length() > 0) {
                let parent = stack[stack.length() - 1];
                leaf_counts.push(leaves.length() - finished.leaves_start);
                if (finished.total > 0n) {
                    let pw = parent.branches[parent.next - 1].0;
                    parent.total = parent.total + (pw + 0n);
                }
            }
        }
        Leaves { leaves: leaves }
    }

    /// Whether any leaf satisfies `predicate`, stopping at the first.
    function any(self, predicate: (T) -> bool throws never) -> bool throws never {
        let stack: Tree<T>[] = [self];
        while let next: Tree<T> = stack.pop() {
            match (next.node) {
                let l: TreeLeaf<T> => {
                    if (predicate(l.value)) {
                        return true;
                    }
                },
                let b: TreeBranch<T> => {
                    for (let pair in b.branches) {
                        stack.push(pair.1);
                    }
                },
            }
        }
        false
    }

    /// Returns all leaf values in breadth-first order.
    function values(self) -> T[] throws never {
        let result: T[] = [];
        let queue: Tree<T>[] = [self];
        let cursor = 0;
        while (cursor < queue.length()) {
            let next = queue[cursor];
            cursor += 1;
            match (next.node) {
                let l: TreeLeaf<T> => result.push(l.value),
                let b: TreeBranch<T> => {
                    for (let pair in b.branches) {
                        queue.push(pair.1);
                    }
                },
            }
        }
        result
    }

    implements baml.ops.Equals {
        function eq(self, other: Self) -> bool {
            match (self.node) {
                let a: TreeLeaf<T> => match (other.node) {
                    let b: TreeLeaf<T> => a.value == b.value,
                    TreeBranch<T> => false,
                },
                let a: TreeBranch<T> => match (other.node) {
                    TreeLeaf<T> => false,
                    let b: TreeBranch<T> => {
                        if (a.branches.length() != b.branches.length()) {
                            return false;
                        }
                        let i = 0;
                        while (i < a.branches.length()) {
                            if (
                                a.branches[i].0 != b.branches[i].0
                                    || a.branches[i].1 != b.branches[i].1
                            ) {
                                return false;
                            }
                            i += 1;
                        }
                        true
                    },
                },
            }
        }

        function hash(self, state: baml.hash.Hasher) -> null {
            match (self.node) {
                let l: TreeLeaf<T> => {
                    "L".hash(state);
                    string.from(l.value).hash(state);
                },
                let b: TreeBranch<T> => {
                    "B".hash(state);
                    b.branches.length().hash(state);
                    for (let pair in b.branches) {
                        pair.0.hash(state);
                        pair.1.hash(state);
                    }
                },
            }
            null
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            match (self.node) {
                let l: TreeLeaf<T> => ({ "value": baml.json.from(l.value) }),
                let b: TreeBranch<T> => {
                    let encoded: baml.json.json[] = b.branches.map((pair) -> {
                        let entry: baml.json.json[] = [pair.0, baml.json.from(pair.1)];
                        let as_json: baml.json.json = entry;
                        as_json
                    });
                    { "branches": encoded }
                },
            }
        }
    }
}

/// Decodes a `Tree<T>` from its untagged JSON representation (`{"value": ...}`
/// or `{"branches": [[weight, subtree], ...]}`), validating branch weights are
/// integers in `[0, 65535]`.
function from_json<T>(j: baml.json.json) -> Tree<T> throws baml.json.DecodeError {
    let obj = match (j) {
        let m: map<string, baml.json.json> => m,
        _ => throw _decode_error("expected a tree with either `value` or `branches`"),
    };
    // A present `value: null` is a leaf, not a missing field.
    let has_value = obj.has("value");
    let has_branches = obj.has("branches") && obj["branches"] != null;
    if (has_value && has_branches) {
        throw _decode_error(
            "expected a tree with either `value` or `branches`, not both",
        );
    }
    if (has_value) {
        return Tree.leaf<T>(baml.json.to<T>(obj["value"]));
    }
    if (has_branches) {
        let items = match (obj["branches"]) {
            let arr: baml.json.json[] => arr,
            _ => throw _decode_error("expected `branches` to be an array"),
        };
        let branches: (Weight, Tree<T>)[] =
            items.map((entry) -> { _decode_branch_entry<T>(entry) });
        return Tree.branch<T>(branches);
    }
    throw _decode_error("expected a tree with either `value` or `branches`");
}

/// Encodes a `Tree<T>` to its untagged JSON representation.
function to_json<T>(tree: Tree<T>) -> baml.json.json throws baml.json.SerializationError {
    baml.json.from(tree)
}

function _scale_branch_leaves<T>(
    finished: _LeavesFrame<T>,
    leaves: (T, float)[],
    leaf_counts: int[],
) -> void throws never {
    let total_f = _bigint_to_float(finished.total);
    let start = finished.leaves_start;
    let counts = leaf_counts.slice(finished.leaf_counts_start, leaf_counts.length());
    // Truncate drained leaf_counts.
    while (leaf_counts.length() > finished.leaf_counts_start) {
        leaf_counts.pop();
    }
    let idx = 0;
    while (idx < finished.branches.length()) {
        let weight = finished.branches[idx].0;
        let leaf_count = counts[idx];
        let share = if (finished.total == 0n) {
            0.0
        } else {
            weight * 1.0 / total_f
        };
        let end = start + leaf_count;
        let li = start;
        while (li < end) {
            let (let val, let prob) = leaves[li];
            leaves[li] = (val, prob * share);
            li += 1;
        }
        start = end;
        idx += 1;
    }
}

function _bigint_to_float(n: bigint) -> float throws never {
    let as_int = n.to_int() catch (e) {
        baml.errors.InvalidArgument => {
            return float.parse(n.to_string()) catch (pe) {
                baml.errors.ParseError => 0.0,
            };
        },
    };
    as_int * 1.0
}

function _decode_error(message: string) -> baml.json.DecodeError throws never {
    baml.json.DecodeError {
        message: message,
        path: "",
    }
}

function _decode_weight(raw: baml.json.json) -> Weight throws baml.json.DecodeError {
    let num: float = match (raw) {
        let i: int => i * 1.0,
        let bi: bigint => _bigint_to_float(bi),
        let f: float => f,
        _ => throw _decode_error(`expected a numeric weight, got ${string.from(raw)}`),
    };
    if (num.is_finite() && num.fract() == 0.0 && num >= 0.0 && num <= WEIGHT_MAX * 1.0) {
        return num.itrunc() catch (e) {
            baml.errors.InvalidArgument => throw _decode_error(
                `invalid weight ${num}, expected an integer between 0 and ${WEIGHT_MAX} inclusive`,
            ),
        };
    }
    let display = match (raw) {
        let i: int => `${i}`,
        let bi: bigint => `${bi}`,
        let f: float => `${f}`,
        _ => `${num}`,
    };
    throw _decode_error(
        `invalid weight ${display}, expected an integer between 0 and ${WEIGHT_MAX} inclusive`,
    );
}

function _decode_branch_entry<T>(entry: baml.json.json) -> (Weight, Tree<T>)
    throws baml.json.DecodeError
{
    let pair = match (entry) {
        let arr: baml.json.json[] => arr,
        _ => throw _decode_error("expected branch entry to be a 2-element array"),
    };
    if (pair.length() != 2) {
        throw _decode_error("expected branch entry to have 2 elements");
    }
    let weight = _decode_weight(pair[0]);
    let subtree = from_json<T>(pair[1]);
    (weight, subtree)
}

/// Every leaf of a tree in depth-first order, with the probability that
/// picking selects it. A subtree with nothing to pick under it counts as
/// weight zero in its parent, as if it had been pruned, so the probabilities
/// sum to one unless nothing can be picked, and then they are all zero.
class Leaves<T> {
    leaves: (T, float)[],

    function from_weights(weights: (T, float)[]) -> Leaves<T>? throws never {
        let total = weights.reduce((acc, pair) -> { acc + pair.1 }, 0.0);
        if (total <= 0.0) {
            return null;
        }
        let normalized = weights.map((pair) -> { (pair.0, pair.1 / total) });
        Leaves { leaves: normalized }
    }

    function as_slice(self) -> (T, float)[] throws never {
        self.leaves
    }

    function pick(self, rng: baml.random.Rng) -> T throws TreeError {
        let remaining = float.random(rng = rng);
        let last: T? = null;
        for (let pair in self.leaves) {
            let (let value, let probability) = pair;
            if (probability > 0.0) {
                if (remaining < probability) {
                    return value;
                }
                remaining = remaining - probability;
                last = value;
            }
        }
        last
            ?? throw TreeError {
                message: "no leaf can be picked",
            }
    }
}

// ============================================================================
// Tests (all unit & hegel property tests from lib/bombadil/src/tree.rs)
// ============================================================================

function _test_draw_weight(tc: hegel_test.TestCase, minimum: Weight) -> Weight
    throws hegel_test.Rejected | baml.errors.InvalidArgument
{
    if (minimum == 0 && tc.draw_silent(hegel_test.booleans())) {
        0
    } else {
        tc.draw_silent(hegel_test.integers(minimum, WEIGHT_MAX))
    }
}

function _test_subtree(
    tc: hegel_test.TestCase,
    depth: int,
    pickable: bool,
    probability: float,
    expected: float[],
) -> Tree<int> throws hegel_test.Rejected | baml.errors.InvalidArgument {
    if (pickable && (depth == 0 || tc.draw_silent(hegel_test.booleans()))) {
        expected.push(probability);
        return Tree.leaf(expected.length() - 1);
    }
    if (depth == 0) {
        return Tree.branch<int>([]);
    }
    let children: (Weight, bool)[] = [];
    if (pickable) {
        let size = tc.draw_silent(hegel_test.integers(1, 4));
        let i = 0;
        while (i < size) {
            children.push(
                (
                    _test_draw_weight(tc, 0),
                    tc.draw_silent(hegel_test.booleans()),
                ),
            );
            i += 1;
        }
        let idx = tc.draw_silent(hegel_test.integers(0, children.length() - 1));
        children[idx] = (_test_draw_weight(tc, 1), true);
    } else {
        let size = tc.draw_silent(hegel_test.integers(0, 3));
        let i = 0;
        while (i < size) {
            if (tc.draw_silent(hegel_test.booleans())) {
                children.push((0, tc.draw_silent(hegel_test.booleans())));
            } else {
                children.push((_test_draw_weight(tc, 0), false));
            }
            i += 1;
        }
    }
    let total = 0n;
    for (let child in children) {
        if (child.1) {
            total = total + (child.0 + 0n);
        }
    }
    let total_f = _bigint_to_float(total);
    let branches = children.map((child) -> {
        let share = if (child.1 && total > 0n) {
            child.0 * 1.0 / total_f
        } else {
            0.0
        };
        let sub = _test_subtree(tc, depth - 1, child.1, probability * share, expected);
        (child.0, sub)
    });
    Tree.branch(branches)
}

function _test_draw_tree(tc: hegel_test.TestCase, pickable: bool) -> (Tree<int>, float[])
    throws hegel_test.Rejected | baml.errors.InvalidArgument
{
    let expected: float[] = [];
    let tree = _test_subtree(tc, 3, pickable, 1.0, expected);
    (tree, expected)
}

function _test_seed_bytes(seed: int) -> uint8array {
    let raw: int[] = [];
    let i = 0;
    while (i < 32) {
        raw.push(((seed >> (i % 8 * 8)) + i * 31) & 0xff);
        i += 1;
    }
    uint8array.from_array(raw) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    }
}

class _TestBadVal {}

testset "tree" {
    test "json_round_trips" {
        hegel_test.hegel(
            (tc) -> {
                let pickable = tc.draw(hegel_test.booleans());
                let (let tree, _) = _test_draw_tree(tc, pickable);
                let value = baml.json.from(tree);
                let decoded = from_json<int>(value);
                assert.equal(decoded, tree);
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "null_leaf_is_a_value_and_missing_leaf_is_rejected" {
        let raw = baml.json.parse(`{"branches":[[1,{"value":null}]]}`);
        let tree = from_json<baml.json.json>(raw);
        let null_val: baml.json.json = null;
        assert.equal(
            tree,
            Tree.branch([(1, Tree.leaf<baml.json.json>(null_val))]),
        );

        let empty_rejected = {
            from_json<baml.json.json>(baml.json.parse(`{}`));
            false
        } catch (e) {
            baml.json.DecodeError => true,
        };
        assert.is_true(empty_rejected)
    }

    test "json_with_invalid_weight_is_rejected" {
        hegel_test.hegel(
            (tc) -> {
                let (let sub, _) = _test_draw_tree(tc, true);
                let tree = Tree.branch([(_test_draw_weight(tc, 0), sub)]);
                let bad_kind = tc.draw(hegel_test.integers(0, 2));
                let weight_invalid: baml.json.json = match (bad_kind) {
                    0 => tc.draw(hegel_test.integers(-100000, -1)),
                    1 => tc.draw(hegel_test.integers(WEIGHT_MAX + 1, WEIGHT_MAX + 100000)),
                    _ => tc.draw(hegel_test.integers(0, WEIGHT_MAX)) * 1.0 + 0.5,
                };

                let value = baml.json.from(tree);
                let node = value;
                while (true) {
                    let obj = match (node) {
                        let m: map<string, baml.json.json> => m,
                        _ => baml.sys.panic("expected object"),
                    };
                    let entries = match (obj["branches"]) {
                        let arr: baml.json.json[] => arr,
                        _ => baml.sys.panic("expected branches array"),
                    };
                    let idx = tc.draw(hegel_test.integers(0, entries.length() - 1));
                    let entry = match (entries[idx]) {
                        let arr: baml.json.json[] => arr,
                        _ => baml.sys.panic("expected pair"),
                    };
                    let child_has_branches = match (entry[1]) {
                        let cm: map<string, baml.json.json> => {
                            if (cm.has("branches")) {
                                match (cm["branches"]) {
                                    let ca: baml.json.json[] => ca.length() > 0,
                                    _ => false,
                                }
                            } else {
                                false
                            }
                        },
                        _ => false,
                    };
                    if (!child_has_branches || !tc.draw(hegel_test.booleans())) {
                        entry[0] = weight_invalid;
                        break;
                    }
                    node = entry[1];
                }

                let err_msg = {
                    from_json<int>(value);
                    ""
                } catch (e) {
                    let de: baml.json.DecodeError => de.message,
                };
                assert.equal(
                    err_msg,
                    `invalid weight ${weight_invalid}, expected an integer between 0 and 65535 inclusive`,
                );
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "leaves_are_listed_depth_first_with_their_probabilities" {
        hegel_test.hegel(
            (tc) -> {
                let pickable = tc.draw(hegel_test.booleans());
                let (let tree, let expected) = _test_draw_tree(tc, pickable);
                let leaves = tree.leaves();
                let slice = leaves.as_slice();
                assert.equal(slice.length(), expected.length());
                let i = 0;
                while (i < expected.length()) {
                    let (let val, let prob) = slice[i];
                    assert.equal(val, i);
                    let exp = expected[i];
                    if (exp == 0.0) {
                        assert.equal(prob, 0.0);
                    } else {
                        assert.approx_equal(prob, exp, 1e-9);
                    }
                    i += 1;
                }
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "any_finds_exactly_the_leaves_there_are" {
        hegel_test.hegel(
            (tc) -> {
                let pickable = tc.draw(hegel_test.booleans());
                let (let tree, let expected) = _test_draw_tree(tc, pickable);
                let value = tc.draw(hegel_test.integers(0, expected.length()));
                assert.equal(
                    tree.any((leaf) -> { leaf == value }),
                    value < expected.length(),
                );
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "probabilities_sum_to_one_or_are_all_zero_when_pick_fails" {
        hegel_test.hegel(
            (tc) -> {
                let pickable = tc.draw(hegel_test.booleans());
                let (let tree, _) = _test_draw_tree(tc, pickable);
                let seed = tc.draw(hegel_test.integers(0, 1000000));
                let leaves = tree.leaves();
                let total = leaves
                    .as_slice()
                    .reduce((acc, pair) -> { acc + pair.1 }, 0.0);
                let rng = baml.random.Xoshiro256PlusPlus.new(seed = _test_seed_bytes(seed));
                let picked: int? = leaves.pick(rng) catch (e) {
                    TreeError => null,
                };
                if (pickable) {
                    assert.approx_equal(total, 1.0, 1e-9);
                    let idx = picked ?? baml.sys.panic("expected pickable leaf");
                    assert.is_true(leaves.as_slice()[idx].1 > 0.0);
                } else {
                    assert.is_true(leaves.as_slice().every((pair) -> { pair.1 == 0.0 }));
                    assert.equal(picked, null);
                }
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "pick_frequencies_match_the_probabilities" {
        let samples = 1000;
        let tolerance = 0.1;
        hegel_test.hegel(
            (tc) -> {
                let (let tree, _) = _test_draw_tree(tc, true);
                let seed = tc.draw(hegel_test.integers(0, 1000000));
                let rng = baml.random.Xoshiro256PlusPlus.new(seed = _test_seed_bytes(seed));
                let leaves = tree.leaves();
                let n = leaves.as_slice().length();
                let picked: int[] = [];
                let i = 0;
                while (i < n) {
                    picked.push(0);
                    i += 1;
                }
                let s = 0;
                while (s < samples) {
                    let v = leaves.pick(rng);
                    picked[v] += 1;
                    s += 1;
                }
                for (let pair in leaves.as_slice()) {
                    let count = picked[pair.0];
                    if (pair.1 == 0.0) {
                        assert.equal(count, 0);
                    }
                    let freq = count * 1.0 / (samples * 1.0);
                    assert.approx_equal(freq, pair.1, tolerance);
                }
            },
            cases = 15,
        );
        assert.is_true(true)
    }

    test "leaves_from_weights_are_proportional_to_the_weights" {
        hegel_test.hegel(
            (tc) -> {
                let weights = tc.draw(hegel_test.lists(hegel_test.integers(0, 100000), 0, 12));
                let pairs: (int, float)[] = [];
                let total = 0.0;
                let i = 0;
                while (i < weights.length()) {
                    let w = weights[i] * 1.0;
                    pairs.push((i, w));
                    total = total + w;
                    i += 1;
                }
                let maybe_leaves = Leaves.from_weights(pairs);
                if let leaves: Leaves<int> = maybe_leaves {
                    let slice = leaves.as_slice();
                    assert.equal(slice.length(), weights.length());
                    let j = 0;
                    while (j < weights.length()) {
                        assert.equal(slice[j].0, j);
                        let expected = weights[j] * 1.0 / total;
                        assert.approx_equal(slice[j].1, expected, 1e-12);
                        j += 1;
                    }
                } else {
                    assert.equal(total, 0.0);
                }
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "test_prune_non_empty" {
        let actual = Tree.branch([
            (1, Tree.leaf(1)),
            (
                1,
                Tree.branch([(1, Tree.leaf(2)), (1, Tree.leaf(3)), (1, Tree.branch([]))]),
            ),
            (1, Tree.branch([])),
        ])
        .prune();
        let expected = Tree.branch([
            (1, Tree.leaf(1)),
            (1, Tree.branch([(1, Tree.leaf(2)), (1, Tree.leaf(3))])),
        ]);
        assert.equal(actual, expected)
    }

    test "test_prune_empty" {
        let empty: Tree<int> = Tree.branch([]);
        assert.equal(empty.prune(), null)
    }

    test "test_prune_empty_subtrees" {
        let empty: Tree<int> = Tree.branch([(1, Tree.branch([])), (1, Tree.branch([]))]);
        assert.equal(empty.prune(), null)
    }

    test "test_filter" {
        let tree = Tree.branch([(1, Tree.leaf(1)), (1, Tree.leaf(2)), (1, Tree.leaf(3))]);
        let filtered = tree.filter((x) -> { x > 1 }).prune();
        let expected = Tree.branch([(1, Tree.leaf(2)), (1, Tree.leaf(3))]);
        assert.equal(filtered, expected)
    }

    test "test_try_map_ok" {
        let tree = Tree.branch([(1, Tree.leaf(1)), (2, Tree.leaf(2))]);
        let mapped = tree.try_map((x) -> { `${x}` });
        let expected = Tree.branch([(1, Tree.leaf("1")), (2, Tree.leaf("2"))]);
        assert.equal(mapped, expected)
    }

    test "test_try_map_err" {
        let tree = Tree.branch([(1, Tree.leaf(1)), (2, Tree.leaf(2))]);
        let failed = {
            tree.try_map((x) -> {
                if (x == 2) {
                    throw _TestBadVal {};
                }
                `${x}`
            });
            false
        } catch (e) {
            _TestBadVal => true,
        };
        assert.is_true(failed)
    }

    test "test_values" {
        let tree = Tree.branch([
            (1, Tree.leaf(1)),
            (2, Tree.leaf(2)),
            (3, Tree.branch([(1, Tree.leaf(3))])),
        ]);
        assert.equal(tree.values(), [1, 2, 3])
    }
}
