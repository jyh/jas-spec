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

// MARK: - DRAFT 2: a group SURVIVOR's fields, and a group designating one fragment

/// A group (named "hull", opacity 0.5) of a [0,100]² red (opacity 0.8) and
/// b [50,150]×[0,100] blue, with the members' names and locks given.
private func voters(aName: String?, bName: String?, aLocked: Bool, bLocked: Bool) -> Element {
    .group(Group(children: [
        .rect(Rect(x: 0, y: 0, width: 100, height: 100, fill: boolRed, opacity: 0.8,
                   locked: aLocked, name: aName)),
        .rect(Rect(x: 50, y: 0, width: 100, height: 100, fill: boolBlue,
                   locked: bLocked, name: bName))],
                 opacity: 0.5, name: "hull"))
}

@Test func s4AGroupSurvivorTakesItsFieldsFromItsMembersVote() {
    // G survives SUBTRACT_FRONT with a cutter in front: its product's name and
    // lock are what the members vote for, never one leaf's.
    let cutter = bRect(120, 0, 200, 100, boolGreen)
    let m = bModel([voters(aName: "keel", bName: nil, aLocked: true, bLocked: false), cutter])
    run(m, "subtract_front")
    var k = bKids(m)
    #expect(k.count == 1)
    guard k.count == 1 else { return }
    #expect(k[0].name == "keel", "b has no name, so only a votes")
    #expect(k[0].isLocked == false, "a and b disagree on the lock: the new element's default")
    // Paint still from the paint-source leaf, opacity composed (S4 §1).
    #expect(k[0].fill == boolRed && abs(k[0].opacity - 0.4) < 1e-9)
    #expect(bBoxIs(k[0], 0, 0, 120, 100))

    let n = bModel([voters(aName: "keel", bName: "mast", aLocked: true, bLocked: true), cutter])
    run(n, "subtract_front")
    k = bKids(n)
    #expect(k.count == 1 && k[0].name == nil, "the members disagree; the group's own name never rides")
    #expect(k.first?.isLocked == true, "every member is locked")
}

@Test func s4AGroupDesignatingOneFragmentFollowsMintWhereCarried() {
    // G (a group of one rect x 0–150) behind c (x 100–200): G designates
    // exactly one fragment, x 0–100; c designates two.
    func fixture(ids: Bool) -> Model {
        bModel([.group(Group(children: [bRect(0, 0, 150, 100, boolRed, id: ids ? "a" : nil)],
                             id: ids ? "g" : nil)),
                c(ids: ids)])
    }
    let plain = fixture(ids: false)
    run(plain, "divide")
    var k = bKids(plain)
    #expect(k.count == 3)
    guard k.count == 3 else { return }
    #expect(bBoxIs(k[1], 0, 0, 100, 100) && k[1].fill == boolRed && k[1].id == nil)
    #expect(bIsMinted(k[0].id) && bIsMinted(k[2].id), "c designates two: ALWAYS-MINT")

    let withIds = fixture(ids: true)
    run(withIds, "divide")
    k = bKids(withIds)
    #expect(k.count == 3)
    guard k.count == 3 else { return }
    #expect(bIsMinted(k[1].id) && !["g", "a"].contains(k[1].id ?? ""))
}

// MARK: - DRAFT 3 (§4): placement with a group counted as one operand

@Test func s4NonContiguousOperandsWithAGroupStandWhereTheBackmostStood() {
    // c, then a bystander D, then G (frontmost): the UNION result stands where
    // c stood, with D in front of it.
    let d = bRect(300, 0, 350, 50, yellow, id: "d")
    let m = bModel([c(), d, g()], select: [0, 2])
    run(m, "union")
    var k = bKids(m)
    #expect(k.count == 2)
    guard k.count == 2 else { return }
    #expect(bIsPolygon(k[0]) && bBoxIs(k[0], 0, 0, 200, 100) && k[0].fill == boolRed)
    #expect(k[1] == d)
    #expect(bSelected(m) == [[0, 0]])

    // G (backmost), D, then a cutter: G's survivor stands where G stood, D in front.
    let n = bModel([g(), d, bRect(120, 0, 200, 100, boolGreen)], select: [0, 2])
    run(n, "subtract_front")
    k = bKids(n)
    #expect(k.count == 2)
    guard k.count == 2 else { return }
    #expect(bBoxIs(k[0], 0, 0, 120, 100) && k[0].fill == boolRed && k[1] == d)
    #expect(bSelected(n) == [[0, 0]])

    // Contiguous with a group: the TRIM survivors stand where their operands stood.
    let t = bModel([d, c(), g()], select: [1, 2])
    run(t, "trim")
    k = bKids(t)
    #expect(k.count == 3 && k[0] == d)
    #expect(bSelected(t) == [[0, 1], [0, 2]])
}

// MARK: - DRAFT 4 (§4): C11–C13, Gb: A blue; X green, not selected; G′ = group(b red)

/// Gb, no ids. Runs `op`; checks `count` products, then X unchanged in front of
/// them, and exactly the products selected. Returns the products.
private func runGb(_ op: String, products count: Int) -> [Element] {
    let x = bRect(300, 0, 350, 50, boolGreen)
    let m = bModel([bRect(0, 0, 100, 100, boolBlue), x,
                    .group(Group(children: [bRect(50, 0, 150, 100, boolRed)]))], select: [0, 2])
    run(m, op)
    let k = bKids(m)
    #expect(k.count == count + 1, "\(op)")
    guard k.count == count + 1 else { return [] }
    #expect(k[count] == x, "\(op): X stands in front of the products, unchanged")
    #expect(bSelected(m) == (0..<count).map { [0, $0] }, "\(op)")
    return Array(k[0..<count])
}

@Test func s4C11UnionWithAGroupFrontmostAndABystanderBetween() {
    let p = runGb("union", products: 1)
    guard p.count == 1 else { return }
    #expect(bIsPolygon(p[0]) && bBoxIs(p[0], 0, 0, 150, 100) && p[0].fill == boolRed)
    #expect(p[0].id == nil, "MINT-WHERE-CARRIED: nothing carried an id")
}

@Test func s4C12SubtractBackLeavesTheGroupsSurvivorWhereABackmostStood() {
    let p = runGb("subtract_back", products: 1)
    guard p.count == 1 else { return }
    #expect(bIsPolygon(p[0]) && bBoxIs(p[0], 100, 0, 150, 100) && p[0].fill == boolRed)
}

@Test func s4C13DivideWithAGroupKeepsTheSequenceWhereTheBackmostStood() {
    let p = runGb("divide", products: 3)
    guard p.count == 3 else { return }
    #expect(p.allSatisfy(bIsPolygon))
    #expect(bBoxIs(p[0], 50, 0, 100, 100) && p[0].fill == boolRed && bIsMinted(p[0].id))
    #expect(bBoxIs(p[1], 0, 0, 50, 100) && p[1].fill == boolBlue && p[1].id == nil)
    #expect(bBoxIs(p[2], 100, 0, 150, 100) && p[2].fill == boolRed && bIsMinted(p[2].id))
    #expect(p[0].id != p[2].id)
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
