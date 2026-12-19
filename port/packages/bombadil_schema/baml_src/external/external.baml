// Port of lib/bombadil-schema/src/external.rs.

/// A trace entry of an external driver: its actions and states are JSON,
/// and it records what the driver said about the state besides the state
/// itself.
class ExternalTraceEntry {
    entry: root.schema.TraceEntry<baml.json.json, baml.json.json>,
    /// Present, and `false`, only if the driver reported the state before
    /// the app settled.
    settled: bool?,
    /// Why the driver didn't perform `action`, if it didn't.
    not_applied: string?,
    /// Keys of the action templates available in this state, with their
    /// spec probabilities (see `bombadil::model::StepModel`).
    actions_available: (root.schema.ActionKey, float)[]?,
    /// Key of the action template that led to this state.
    action_taken: root.schema.ActionKey?,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            let obj: map<string, baml.json.json> = {
                "timestamp": baml.json.from(self.entry.timestamp),
                "action": self.entry.action,
                "state": self.entry.state,
                "snapshots": baml.json.from(self.entry.snapshots),
                "violations": baml.json.from(self.entry.violations),
            };
            if let settled: bool = self.settled {
                obj.set("settled", settled);
            }
            if let not_applied: string = self.not_applied {
                obj.set("not_applied", not_applied);
            }
            if let actions: (root.schema.ActionKey, float)[] = self.actions_available {
                obj.set("actions_available", baml.json.from(actions));
            }
            if let taken: root.schema.ActionKey = self.action_taken {
                obj.set("action_taken", baml.json.from(taken));
            }
            obj
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = root._json_expect_object(j);
            let timestamp =
                baml.json.to<root.schema.Time>(root._json_require_field(obj, "timestamp"));
            let action = if (obj.has("action")) {
                obj["action"]
            } else {
                null
            };
            let state = root._json_require_field(obj, "state");
            let snapshots =
                baml.json.to<root.schema.Snapshot[]>(root._json_require_field(obj, "snapshots"));
            let violations = baml.json.to<root.schema.PropertyViolation[]>(
                root._json_require_field(obj, "violations"),
            );
            let settled = if (obj.has("settled")) {
                baml.json.to<bool?>(obj["settled"])
            } else {
                null
            };
            let not_applied = if (obj.has("not_applied")) {
                baml.json.to<string?>(obj["not_applied"])
            } else {
                null
            };
            let actions_available = if (obj.has("actions_available")) {
                baml.json.to<(root.schema.ActionKey, float)[]?>(obj["actions_available"])
            } else {
                null
            };
            let action_taken = if (obj.has("action_taken")) {
                baml.json.to<root.schema.ActionKey?>(obj["action_taken"])
            } else {
                null
            };
            ExternalTraceEntry {
                entry: root.schema.TraceEntry<baml.json.json, baml.json.json> {
                    timestamp: timestamp,
                    action: action,
                    state: state,
                    snapshots: snapshots,
                    violations: violations,
                },
                settled: settled,
                not_applied: not_applied,
                actions_available: actions_available,
                action_taken: action_taken,
            }
        }
    }
}
