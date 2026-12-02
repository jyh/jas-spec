import Testing
@testable import JasLib

// BOOLEAN S4: a group as an operand. One test per S4 §9 event. G is a group
// of a [0,100]² red and b [50,150]×[0,100] blue; c is [100,200]×[0,100] green.

private let yellow = Fill(color: Color(r: 1, g: 1, b: 0))

private func g(opacity: Double = 1, aOpacity: Double = 1, bOpacity: Double = 1,
               name: String? = nil, aName: String? = nil, ids: Bool = false) -> Element {
    .group(Group(children: [bRect(0, 0, 100, 100, boolRed, id: ids ? "a" : nil, name: aName, opacity: aOpacity),
                            bRect(50, 0, 150, 100, boolBlue, id: ids ? "b" : nil, opacity: bOpacity)],
                 opacity: opacity, name: name, id: ids ? "g" : nil))
}

private func c(_ fill: Fill? = boolGreen, ids: Bool = false) -> Element {
    bRect(100, 0, 200, 100, fill, id: ids ? "c" : nil)
}

private func run(_ m: Model, _ op: String) { Controller(model: m).applyDestructiveBoolean(op) }

@Test func s4C1AFrontmostLeafPaintsTheResult() {
    let m = bModel([g(), c()])
    run(m, "union")
    let k = bKids(m)
    #expect(k.count == 1 && bIsPolygon(k[0]) && bBoxIs(k[0], 0, 0, 200, 100) && k[0].fill == boolGreen)
}

@Test func s4C2AFrontmostGroupPaintsWithItsFirstPaintableLeaf() {
    let m = bModel([c(), g()])
    run(m, "union")
    let k = bKids(m)
    #expect(k.count == 1 && bIsPolygon(k[0]) && bBoxIs(k[0], 0, 0, 200, 100) && k[0].fill == boolRed)
    #expect(k[0].id == nil)
}

@Test func s4C3OpacityComposesThroughTheGroup() {
    let m = bModel([c(), g(opacity: 0.5, aOpacity: 0.8, bOpacity: 0.6)])
    run(m, "union")
    #expect(abs((bKids(m).first?.opacity ?? 0) - 0.4) < 1e-9)
}

@Test func s4C4OpacityComposesThroughNestedGroups() {
    let h = Element.group(Group(children: [bRect(0, 0, 100, 100, boolRed, opacity: 0.8),
                                           bRect(50, 0, 150, 100, boolBlue)], opacity: 0.5))
    let gp = Element.group(Group(children: [h, bRect(150, 0, 250, 100, yellow)], opacity: 0.5))
    let m = bModel([c(), gp])
    run(m, "union")
    let k = bKids(m)
    #expect(k.count == 1 && bBoxIs(k[0], 0, 0, 250, 100) && k[0].fill == boolRed)
    #expect(abs(k[0].opacity - 0.2) < 1e-9)
}

@Test func s4C5C6TheGroupsNameNeverRidesItsMembersVote() {
    let m = bModel([c(), g(name: "hull")])
    run(m, "union")
    #expect(bKids(m).first?.name == nil)
    let n = bModel([c(), g(name: "hull", aName: "keel")])
    run(n, "union")
    #expect(bKids(n).first?.name == "keel")
}

@Test func s4C7DivideWithAGroupDesignated() {
    let m = bModel([c(ids: true), g(ids: true)])
    run(m, "divide")
    let k = bKids(m)
    #expect(k.count == 3)
    guard k.count == 3 else { return }
    #expect(bBoxIs(k[0], 100, 0, 150, 100) && k[0].fill == boolRed && bIsMinted(k[0].id))
    #expect(bBoxIs(k[1], 150, 0, 200, 100) && k[1].fill == boolGreen && k[1].id == "c")
    #expect(bBoxIs(k[2], 0, 0, 100, 100) && k[2].fill == boolRed && bIsMinted(k[2].id))
    #expect(!k.contains { ["g", "a", "b"].contains($0.id ?? "") })
}

@Test func s4C8IntersectionWithAGroup() {
    let m = bModel([c(), g()])
    run(m, "intersection")
    let k = bKids(m)
    #expect(k.count == 1 && bBoxIs(k[0], 100, 0, 150, 100) && k[0].fill == boolRed)
}

@Test func s4C9AConsumedGroupsIdsNeverRide() {
    let m = bModel([c(ids: true), g(ids: true)])
    run(m, "union")
    let id = bKids(m).first?.id
    #expect(bIsMinted(id) && !["g", "a", "b", "c"].contains(id ?? ""))
}

@Test func s4C10AnUnfilledFrontmostLeafGivesNoFill() {
    let m = bModel([g(), c(nil)])
    run(m, "union")
    #expect(bKids(m).count == 1 && bKids(m)[0].fill == nil && bKids(m)[0].stroke == nil)
}

@Test func s4TheGroupHelpers() {
    let h = Element.group(Group(children: [bRect(0, 0, 1, 1, boolRed, opacity: 0.8)], opacity: 0.5))
    let gp = Element.group(Group(children: [.group(Group(children: [])), h, bRect(0, 0, 1, 1, yellow)],
                                 opacity: 0.5))
    #expect(booleanPaintSource(gp).fill == boolRed)
    #expect(abs(booleanComposedOpacity(gp) - 0.2) < 1e-9)
    #expect(booleanOperandLeaves(gp).count == 2)
    let empty = Element.group(Group(children: [], opacity: 0.7))
    #expect(booleanPaintSource(empty) == empty && booleanComposedOpacity(empty) == 0.7)
    #expect(booleanOperandRegion(empty, precision: DEFAULT_PRECISION).isEmpty)
}

@Test func s4AGroupedSurvivorMatchesTheBareLeaf() {
    // The container-seeded relation, for a survivor: op(group[leaf]) == op(leaf).
    let plain = bModel([bRect(0, 0, 100, 100, boolRed), bRect(50, 0, 150, 100, boolBlue)])
    let wrapped = bModel([.group(Group(children: [bRect(0, 0, 100, 100, boolRed)])),
                          .group(Group(children: [bRect(50, 0, 150, 100, boolBlue)]))])
    // (DIVIDE mints ids, which differ run to run; the corpus twin covers it
    // under its deterministic id source.)
    for op in ["subtract_front", "trim", "crop", "subtract_back", "merge"] {
        let p = bModel(bKids(plain)), w = bModel(bKids(wrapped))
        run(p, op); run(w, op)
        #expect(p.document.layers == w.document.layers, "\(op)")
    }
}
