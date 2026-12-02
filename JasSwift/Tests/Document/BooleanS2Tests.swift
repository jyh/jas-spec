import Foundation
import Testing
@testable import JasLib

// BOOLEAN S2: the panel menu's enable rules, Repeat, Reset, and what the
// Boolean Options values do to the operations. One test per S2 §9 event the
// Swift seams can drive (the dialog's own widgets are the dialog-action
// corpus's: test_fixtures/dialog_actions/boolean_options.json).

private func act(_ m: Model, _ action: String) {
    LayersPanel.dispatchYamlAction(action, model: m)
}

private func lastOp(_ m: Model) -> String? {
    m.stateStore.get("last_boolean_op") as? String
}

private func menu(_ m: Model?, _ cmd: String) -> Bool {
    panelIsEnabled(.boolean, cmd: cmd, layout: WorkspaceLayout.defaultLayout(), model: m)
}

private func f2() -> Model {
    bModel([bRect(0, 0, 100, 100, id: "a"), bRect(50, 0, 150, 100, id: "b")])
}

private func ft() -> Model {
    bModel([bRect(0, 0, 100, 100, id: "a"), bRect(25, 0, 125, 100, id: "b"), bRect(50, 0, 150, 100, id: "c")])
}

// MARK: - M1–M5: the menu's enable table (S2 §2)

@Test func s2M1NothingSelected() {
    let m = bModel([bRect(0, 0, 100, 100), bRect(50, 0, 150, 100)], select: [])
    #expect(!menu(m, "repeat_boolean_operation"))
    #expect(menu(m, "open_boolean_options"))
    #expect(!menu(m, "make_compound_shape"))
    #expect(!menu(m, "release_compound_shape") && !menu(m, "expand_compound_shape"))
    #expect(menu(m, "reset_boolean_panel") && menu(m, "close_panel"))
}

@Test func s2M2BothSelectedNothingRemembered() {
    let m = f2()
    #expect(!menu(m, "repeat_boolean_operation"))
    #expect(menu(m, "make_compound_shape"))
}

@Test func s2M3TrimRemembersAndLeavesTwoSelected() {
    let m = f2()
    act(m, "boolean_trim")
    #expect(lastOp(m) == "trim")
    #expect(m.document.selection.count == 2)
    #expect(menu(m, "repeat_boolean_operation"))
}

@Test func s2M4UnionLeavesOneSelected() {
    let m = f2()
    act(m, "boolean_union")
    #expect(lastOp(m) == "union")
    #expect(!menu(m, "repeat_boolean_operation"))
}

@Test func s2M5ResetDisablesRepeat() {
    let m = f2()
    act(m, "boolean_trim")
    act(m, "reset_boolean_panel")
    #expect(lastOp(m) == nil)
    #expect(!menu(m, "repeat_boolean_operation"))
}

@Test func s2ReleaseAndExpandNeedACompound() {
    let cs = Element.live(.compoundShape(CompoundShape(
        operation: .union, operands: [bRect(0, 0, 10, 10), bRect(5, 0, 15, 10)], name: nil)))
    let m = bModel([cs])
    #expect(menu(m, "release_compound_shape") && menu(m, "expand_compound_shape"))
    #expect(!menu(m, "make_compound_shape"), "one selected")
}

@Test func s2ADisabledMenuRowDoesNothingWhenChosen() {
    let m = f2()
    m.stateStore.set("last_boolean_op", "union")
    let one = bModel([bRect(0, 0, 100, 100)])
    one.stateStore.set("last_boolean_op", "union")
    var layout = WorkspaceLayout.defaultLayout()
    let addr = PanelAddr(group: GroupAddr(dockId: DockId(0), groupIdx: 0), panelIdx: 0)
    let before = one.document
    panelDispatch(.boolean, cmd: "repeat_boolean_operation", addr: addr, layout: &layout, model: one)
    #expect(one.document == before)
    panelDispatch(.boolean, cmd: "repeat_boolean_operation", addr: addr, layout: &layout, model: m)
    #expect(bKids(m).count == 1, "enabled: the remembered union ran")
}

// MARK: - R1–R6: Repeat (S2 §3)

@Test func s2R1R2RepeatReplaysTheNameOnTheCurrentSelection() {
    let m = ft()
    let imported = m.document
    act(m, "boolean_subtract_front")
    let afterClick = m.document
    #expect(bKids(m).map(\.id) == ["a", "b"])
    #expect(bBoxIs(bKids(m)[0], 0, 0, 50, 100) && bBoxIs(bKids(m)[1], 25, 0, 50, 100))
    #expect(bSelected(m) == [[0, 0], [0, 1]])
    act(m, "repeat_boolean_operation")
    let k = bKids(m)
    #expect(k.count == 1 && bIsPolygon(k[0]) && k[0].id == "a" && bBoxIs(k[0], 0, 0, 25, 100))
    #expect(bSelected(m) == [[0, 0]])
    // R2: one Repeat is exactly one undo step.
    m.undo()
    #expect(m.document == afterClick)
    m.undo()
    #expect(m.document == imported)
}

@Test func s2R3RepeatOfCrop() {
    let m = ft()
    act(m, "boolean_crop")
    #expect(bKids(m).count == 2)
    #expect(bBoxIs(bKids(m)[0], 50, 0, 100, 100) && bBoxIs(bKids(m)[1], 50, 0, 125, 100))
    act(m, "repeat_boolean_operation")
    let k = bKids(m)
    #expect(k.count == 1 && k[0].id == "a" && bBoxIs(k[0], 50, 0, 100, 100))
}

@Test func s2R6UndoLeavesTheRememberedOperation() {
    let m = f2()
    act(m, "boolean_union")
    m.undo()
    #expect(bKids(m).count == 2 && bSelected(m) == [[0, 0], [0, 1]])
    #expect(lastOp(m) == "union")
}

@Test func s2ARepeatThatCannotRunAddsNoStep() {
    let m = bModel([bRect(0, 0, 100, 100)])
    let before = m.document
    Controller(model: m).applyRepeatBooleanOperation("union")
    #expect(m.document == before)
    Controller(model: m).applyRepeatBooleanOperation(nil)
    #expect(m.document == before)
}

@Test func s2RepeatOfACompoundNameMakesACompound() {
    let m = f2()
    Controller(model: m).applyRepeatBooleanOperation("intersection_compound")
    guard case .live(.compoundShape(let cs)) = bKids(m).first else {
        Issue.record("no compound"); return
    }
    #expect(cs.operation == .intersection && cs.operands.count == 2)
}

// MARK: - T1–T3: Reset (S2 §4)

@Test func s2T1T2ResetIsNotAnUndoStep() {
    let m = f2()
    act(m, "boolean_union")
    let afterUnion = m.document
    act(m, "reset_boolean_panel")
    #expect(m.document == afterUnion)
    #expect(lastOp(m) == nil)
    m.undo()
    #expect(bKids(m).count == 2, "the undo reverses the union, not the reset")
    #expect(lastOp(m) == nil)
}

@Test func s2T3ResetWithNothingRememberedChangesNothing() {
    let m = f2()
    let before = m.document
    act(m, "reset_boolean_panel")
    #expect(m.document == before && lastOp(m) == nil)
}

// MARK: - P1–P5 and the options' values (S2 §5, §6)

@Test func s2OptionsDefaultsAndClamp() {
    let d = BooleanOptions()
    #expect(d.precision == 0.0283 && !d.removeRedundantPoints && !d.divideRemoveUnpainted
            && !d.applySimplifyAfterOp && d.simplifyPrecision == 0.5)
    #expect(BooleanOptions(precision: 0).effectivePrecision == 0.001)
    #expect(BooleanOptions(precision: 1000).effectivePrecision == 100)
    #expect(BooleanOptions(precision: 0.5).effectivePrecision == 0.5)
}

@Test func s2TheOptionsAreReadFromDocumentState() {
    let m = f2()
    m.stateStore.set("boolean_divide_remove_unpainted", true)
    m.stateStore.set("boolean_precision", 0.5)
    // P1 through the action route: F2 with no paint and the flag on.
    let unpainted = bModel([bRect(0, 0, 100, 100, nil), bRect(50, 0, 150, 100, nil)])
    unpainted.stateStore.set("boolean_divide_remove_unpainted", true)
    act(unpainted, "boolean_divide")
    #expect(bKids(unpainted).isEmpty && unpainted.document.selection.isEmpty)
}

@Test func s2P2P3DivideRemovesOnlyUnpaintedFragments() {
    let opts = BooleanOptions(divideRemoveUnpainted: true)
    let p2 = bModel([bRect(0, 0, 100, 100, nil), bRect(50, 0, 150, 100, boolRed)])
    Controller(model: p2).applyDestructiveBoolean("divide", options: opts)
    #expect(bKids(p2).count == 2)
    #expect(bKids(p2).allSatisfy { $0.fill == boolRed })
    let p3 = bModel([bRect(0, 0, 100, 100, nil, stroke: Stroke(color: .black, width: 2)),
                     bRect(50, 0, 150, 100, nil)])
    Controller(model: p3).applyDestructiveBoolean("divide", options: opts)
    #expect(bKids(p3).count == 1 && bBoxIs(bKids(p3)[0], 0, 0, 50, 100))
}

@Test func s2P4RemoveRedundantPointsLeavesTheFourCorners() {
    let m = bModel([bRect(0, 0, 100, 100), bRect(50, 0, 150, 100)])
    Controller(model: m).applyDestructiveBoolean("union", options: BooleanOptions(removeRedundantPoints: true))
    guard case .polygon(let p) = bKids(m).first else { Issue.record("no polygon"); return }
    #expect(p.points.count == 4)
    #expect(bBoxIs(bKids(m)[0], 0, 0, 150, 100))
}

@Test func s2CollapseCollinearPoints() {
    let ring: [(Double, Double)] = [(0, 0), (50, 0), (100, 0), (100, 50), (100, 100), (0, 100), (0, 50)]
    let out = collapseCollinearPoints(ring, tolerance: 0.01)
    #expect(out.count == 4)
    // A point farther than the tolerance from its neighbours' segment stays.
    let bump: [(Double, Double)] = [(0, 0), (50, 1), (100, 0), (100, 100), (0, 100)]
    #expect(collapseCollinearPoints(bump, tolerance: 0.5).count == 5)
    #expect(collapseCollinearPoints(bump, tolerance: 2).count == 4)
}
