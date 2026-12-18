/// Identifier of a node within a `Tree`.
class NodeId {
    index: int,

    implements baml.ToString {
        function to_string(self) -> string {
            `NodeId { index: ${self.index} }`
        }
    }
}

/// A node stored inside a `Tree<T>`.
class Node<T> {
    data: T,
    parent_id: NodeId?,
    child_ids: NodeId[],

    /// Returns the value stored in this node.
    function value(self) -> T throws never {
        self.data
    }

    /// Replaces the value stored in this node.
    function set_value(self, value: T) -> void throws never {
        self.data = value;
    }

    /// Returns the parent's `NodeId`, or `null` for the root node.
    function parent(self) -> NodeId? throws never {
        self.parent_id
    }

    /// Returns the `NodeId`s of this node's direct children in insertion order.
    function children(self) -> NodeId[] throws never {
        self.child_ids
    }
}

/// Arena-backed rooted tree indexed by `NodeId`.
class Tree<T> {
    nodes: Node<T>[],

    /// Creates a tree containing a single root node with `value`.
    function new(value: T) -> Tree<T> throws never {
        Tree.with_capacity(64, value)
    }

    /// Creates a tree with a root node holding `value` (capacity hint kept for API parity).
    function with_capacity(capacity: int, value: T) -> Tree<T> throws never {
        let _cap = capacity;
        Tree {
            nodes: [
                Node {
                    data: value,
                    parent_id: null,
                    child_ids: [],
                },
            ],
        }
    }

    /// Returns the `NodeId` of the root node.
    function root_id(self) -> NodeId throws never {
        NodeId { index: 0 }
    }

    /// Returns the root `Node<T>` (classes are reference types, so mutations update the tree).
    function root(self) -> Node<T> throws never {
        self.nodes[0]
    }

    /// Returns the number of nodes in the tree.
    function len(self) -> int throws never {
        self.nodes.length()
    }

    /// Returns the node for `id`, or `null` if `id` is out of bounds.
    function get(self, id: NodeId) -> Node<T>? throws never {
        if (id.index < 0) {
            return null;
        }
        self.nodes.at(id.index)
    }

    /// Inserts a new child node with `value` under `parent` and returns its `NodeId`.
    /// Panics if `parent` is not in the tree.
    function insert(self, value: T, parent: NodeId) -> NodeId throws never {
        if (parent.index < 0 || parent.index >= self.nodes.length()) {
            baml.sys.panic(`parent node ${parent} is not in the tree`);
        }
        let id = NodeId {
            index: self.nodes.length(),
        };
        self.nodes.push(Node {
            data: value,
            parent_id: parent,
            child_ids: [],
        });
        self.nodes[parent.index].child_ids.push(id);
        id
    }

    implements baml.ops.Index<NodeId> {
        type Output = Node<T>;

        function index(self, id: NodeId) -> Node<T> {
            if (id.index < 0 || id.index >= self.nodes.length()) {
                baml.sys.panic(`node ${id} is not in the tree`);
            }
            self.nodes[id.index]
        }
    }
}

// ============================================================================
// Tests
// ============================================================================

function draw_insertions(rng: baml.random.Xoshiro256PlusPlus) -> (int, int)[] {
    let count = int.random(1, 64, rng = rng);
    let result: (int, int)[] = [];
    let id = 1;
    while (id < count) {
        let parent = int.random(0, id, rng = rng);
        result.push((parent, id));
        id += 1;
    }
    result
}

testset "tree" {
    test "inserts_into_parents" {
        let rng = baml.random.Xoshiro256PlusPlus.new(seed = uint8array.from_array([
            11,
            22,
            33,
            44,
            55,
            66,
            77,
            88,
            1,
            2,
            3,
            4,
            5,
            6,
            7,
            8,
            9,
            10,
            11,
            12,
            13,
            14,
            15,
            16,
            17,
            18,
            19,
            20,
            21,
            22,
            23,
            24,
        ]));

        let trial = 0;
        while (trial < 50) {
            let insertions = draw_insertions(rng);
            let tree = Tree.new<int>(0);
            let node_id_map: NodeId[] = [tree.root_id()];

            for (let pair in insertions) {
                let parent_id = node_id_map[pair.0];
                let child_id = tree.insert(pair.1, parent_id);
                node_id_map.push(child_id);
            }

            assert.equal(tree.len(), insertions.length() + 1);
            assert.equal(tree.root().value(), 0);
            assert.equal(tree.root().parent(), null);

            for (let pair in insertions) {
                let child_id = node_id_map[pair.1];
                let child_node = tree[child_id];
                assert.equal(child_node.value(), pair.1);

                let parent_id = child_node.parent();
                assert.not_null(parent_id);
                let parent_node = tree[parent_id ?? tree.root_id()];
                assert.equal(parent_node.value(), pair.0);
                assert.is_true(parent_node.children().includes(child_id));
            }
            trial += 1;
        }
        assert.equal(trial, 50)
    }

    test "mutation_and_out_of_bounds_index_panic" {
        let tree = Tree.new<string>("root");
        tree.root().set_value("new_root");
        assert.equal(tree.root().value(), "new_root");

        let child = tree.insert("child", tree.root_id());
        tree[child].set_value("updated");
        assert.equal(tree[child].value(), "updated");
        assert.equal(tree.get(NodeId { index: 99 }), null);

        let panicked = false;
        let _missing = tree[NodeId { index: 99 }] catch (e) {
            let p: baml.panics.UserPanic => {
                panicked = p.message.includes("is not in the tree");
                tree.root()
            },
        };
        assert.is_true(panicked);

        let bad_insert = false;
        let _bad = tree.insert("orphan", NodeId { index: 99 }) catch (e) {
            let p: baml.panics.UserPanic => {
                bad_insert = p.message.includes("is not in the tree");
                tree.root_id()
            },
        };
        assert.is_true(bad_insert)
    }
}
