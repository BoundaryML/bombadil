// Port of lib/bombadil-schema/src/lib.rs (`pub use schema::*;`).
// Re-exports core schema types at package root so downstream packages can use
// either `bombadil_schema.Time` or `bombadil_schema.schema.Time`.

type TimeOrderError = root.schema.TimeOrderError;

type Time = root.schema.Time;

type InvalidActionKey = root.schema.InvalidActionKey;

type ActionKey = root.schema.ActionKey;

type TraceEntry<A, S> = root.schema.TraceEntry<A, S>;

type Point = root.schema.Point;

type Rect = root.schema.Rect;

type Snapshot = root.schema.Snapshot;

type PropertyViolation = root.schema.PropertyViolation;

type ViolationFalse = root.schema.ViolationFalse;

type ViolationEventually = root.schema.ViolationEventually;

type ViolationAlways = root.schema.ViolationAlways;

type ViolationAnd = root.schema.ViolationAnd;

type ViolationOr = root.schema.ViolationOr;

type ViolationImplies = root.schema.ViolationImplies;

type Violation = root.schema.Violation;

type EventuallyTimedOut = root.schema.EventuallyTimedOut;

type EventuallyTestEnded = root.schema.EventuallyTestEnded;

type EventuallyViolation = root.schema.EventuallyViolation;

type FormulaPure = root.schema.FormulaPure;

type FormulaThunk = root.schema.FormulaThunk;

type FormulaAnd = root.schema.FormulaAnd;

type FormulaOr = root.schema.FormulaOr;

type FormulaImplies = root.schema.FormulaImplies;

type FormulaNext = root.schema.FormulaNext;

type FormulaAlways = root.schema.FormulaAlways;

type FormulaEventually = root.schema.FormulaEventually;

type Formula = root.schema.Formula;
