// Bombadil LTL domain: `Snapshot`, sorted deduplicated `UniqueSnapshots` state,
// and `BombadilDomain<F>` implementing `bombadil_ltl.formula.Domain`.
// Port of `lib/bombadil/src/specification/domain.rs`.

/// Observed extractor snapshot at a specific timestamp.
type Snapshot = bombadil_schema.Snapshot;

function _compare_snapshot_key(a: Snapshot, b: Snapshot) -> baml.ops.Ordering throws never {
    if (a.index != b.index) {
        a.index.cmp(b.index)
    } else {
        a.time.cmp(b.time)
    }
}

/// Ordered, deduplicated collection of snapshots keyed by `(index, time)`.
/// Mirrors Rust `UniqueSnapshots(BTreeMap<(usize, Time), Snapshot>)`.
class UniqueSnapshots {
    /// Kept sorted ascending by `(index, time)` with unique keys.
    _entries: Snapshot[],

    function new() -> UniqueSnapshots throws never {
        UniqueSnapshots { _entries: [] }
    }

    function default() -> UniqueSnapshots throws never {
        UniqueSnapshots { _entries: [] }
    }

    /// Builds a `UniqueSnapshots` from an arbitrary list of snapshots.
    /// If multiple snapshots share `(index, time)`, the later one wins.
    function from_snapshots(items: Snapshot[]) -> UniqueSnapshots throws never {
        if (!items) {
            return UniqueSnapshots { _entries: [] };
        }
        // Tag with original position so duplicates resolve deterministically (last wins).
        let tagged: (Snapshot, int)[] = [];
        let idx = 0;
        for (let s in items) {
            tagged.push((s, idx));
            idx += 1;
        }
        tagged.sort_by((a, b) -> {
            let key_ord = _compare_snapshot_key(a.0, b.0);
            if (key_ord != baml.ops.Ordering.Equal) {
                key_ord
            } else {
                a.1.cmp(b.1)
            }
        });
        let deduped: Snapshot[] = [];
        for (let pair in tagged) {
            let snap = pair.0;
            if (
                deduped.length() > 0
                    && _compare_snapshot_key(deduped[deduped.length() - 1], snap)
                        == baml.ops.Ordering.Equal
            ) {
                deduped[deduped.length() - 1] = snap;
            } else {
                deduped.push(snap);
            }
        }
        UniqueSnapshots { _entries: deduped }
    }

    function len(self) -> int throws never {
        self._entries.length()
    }

    function is_empty(self) -> bool throws never {
        self._entries.length() == 0
    }

    /// Returns all snapshots in ascending `(index, time)` order.
    function values(self) -> Snapshot[] throws never {
        [...self._entries]
    }

    function get(self, index: int, time: bombadil_schema.Time) -> Snapshot? throws never {
        for (let s in self._entries) {
            if (s.index == index && s.time == time) {
                return s;
            }
        }
        null
    }

    implements bombadil_ltl.formula.State {
        function merge(self, other: Self) -> Self throws never {
            if (self._entries.length() == 0) {
                return UniqueSnapshots {
                    _entries: [...other._entries],
                };
            }
            if (other._entries.length() == 0) {
                return UniqueSnapshots {
                    _entries: [...self._entries],
                };
            }
            let merged: Snapshot[] = [];
            let i = 0;
            let j = 0;
            let n = self._entries.length();
            let m = other._entries.length();
            while (i < n && j < m) {
                let a = self._entries[i];
                let b = other._entries[j];
                match (_compare_snapshot_key(a, b)) {
                    baml.ops.Ordering.Less => {
                        merged.push(a);
                        i += 1;
                    },
                    baml.ops.Ordering.Greater => {
                        merged.push(b);
                        j += 1;
                    },
                    baml.ops.Ordering.Equal => {
                        // Matches Rust BTreeMap::extend: `other` overwrites `self`.
                        merged.push(b);
                        i += 1;
                        j += 1;
                    },
                }
            }
            while (i < n) {
                merged.push(self._entries[i]);
                i += 1;
            }
            while (j < m) {
                merged.push(other._entries[j]);
                j += 1;
            }
            UniqueSnapshots { _entries: merged }
        }

        function is_empty(self) -> bool throws never {
            self._entries.length() == 0
        }

        function default() -> Self throws never {
            UniqueSnapshots { _entries: [] }
        }
    }
}

/// LTL domain marker parameterized by thunk function type `F`.
class BombadilDomain<F> {
    implements bombadil_ltl.formula.Domain {
        type Function = F;
        type Time = bombadil_schema.Time;
        type Duration = baml.time.Duration;
        type State = UniqueSnapshots;
    }
}

testset "domain" {
    test "unique_snapshots_dedup_sort_and_merge" {
        let t0 = bombadil_schema.Time.from_micros(0);
        let t1 = bombadil_schema.Time.from_micros(1000);
        let s_a = bombadil_schema.Snapshot {
            index: 1,
            name: "a",
            value: 1,
            time: t0,
            excluded: false,
        };
        let s_b = bombadil_schema.Snapshot {
            index: 0,
            name: "b",
            value: 2,
            time: t1,
            excluded: false,
        };
        let s_a_newer = bombadil_schema.Snapshot {
            index: 1,
            name: "a",
            value: 99,
            time: t0,
            excluded: false,
        };

        let u1 = UniqueSnapshots.from_snapshots([s_a, s_b]);
        assert.equal(u1.len(), 2);
        assert.equal(u1.is_empty(), false);
        assert.equal(u1.values()[0].index, 0);
        assert.equal(u1.values()[1].index, 1);
        assert.equal(u1.values()[1].value, 1);

        let u2 = UniqueSnapshots.from_snapshots([s_a_newer]);
        let merged = u1.merge(u2);
        assert.equal(merged.len(), 2);
        assert.equal(merged.get(1, t0)?.value, 99);
        assert.equal(merged.get(0, t1)?.value, 2);
        assert.equal(UniqueSnapshots.default().is_empty(), true)
    }
}
