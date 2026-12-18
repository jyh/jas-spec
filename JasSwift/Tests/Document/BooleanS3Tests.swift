import Testing
@testable import JasLib

// BOOLEAN S3: the compound shape — Alt/Option-click, Make, Release, Expand,
// and a compound as an operand. One test per S3 §9 event.

private func compound(_ op: CompoundOperation, _ operands: [Element], fill: Fill? = boolGreen,
                      id: String? = nil, opacity: Double = 1) -> Element {
    .live(.compoundShape(CompoundShape(operation: op, operands: operands, name: nil, id: id,
                                       fill: fill, opacity: opacity)))
}

private let pRect = bRect(50, 20, 98, 68, boolBlue)
private let qRect = bRect(74, 20, 122, 68, boolBlue)

/// K: R [0,40]² red, then a compound (wrapper green) over P and Q.
private func k(_ op: CompoundOperation = .union, fill: Fill? = boolGreen, ids: Bool = false,
               operands: [Element]? = nil, select: [Int] = [0, 1]) -> Model {
    let ops = operands ?? (ids ? [bRect(50, 20, 98, 68, boolBlue, id: "p"), bRect(74, 20, 122, 68, boolBlue, id: "q")]
                               : [pRect, qRect])
    return bModel([bRect(0, 0, 40, 40, boolRed), compound(op, ops, fill: fill, id: ids ? "cs" : nil)],
                  select: select)
}

private func expand(_ m: Model) { Controller(model: m).expandCompoundShape() }

private func asCompound(_ e: Element?) -> CompoundShape? {
    if case .live(.compoundShape(let cs))? = e { return cs }
    return nil
}

// MARK: - X1–X14: Expand, and a compound as an operand

@Test func s3X1ExpandIsOnePolygonInTheWrapperPaint() {
    let m = k()
    let r = bKids(m)[0]
    expand(m)
    let kids = bKids(m)
    #expect(kids.count == 2 && kids[0] == r)
    #expect(bIsPolygon(kids[1]) && bBoxIs(kids[1], 50, 20, 122, 68))
    #expect(kids[1].fill == boolGreen && kids[1].stroke == nil && kids[1].id == nil)
    #expect(bSelected(m) == [[0, 1]])
}

@Test func s3X2X3X5TheOperationAndTheWrapperPaint() {
    let sf = k(.subtractFront); expand(sf)
    #expect(bKids(sf).count == 2 && bBoxIs(bKids(sf)[1], 50, 20, 74, 68))
    let int = k(.intersection); expand(int)
    #expect(bKids(int).count == 2 && bBoxIs(bKids(int)[1], 74, 20, 98, 68))
    let bare = k(fill: nil); expand(bare)
    #expect(bKids(bare)[1].fill == nil && bKids(bare)[1].stroke == nil)
}

@Test func s3X4X14ExcludeExpandsToOneProductPerPiece() {
    let m = k(.exclude, ids: true)
    expand(m)
    let kids = bKids(m)
    #expect(kids.count == 3)
    guard kids.count == 3 else { return }
    #expect(bIsPolygon(kids[1]) && bIsPolygon(kids[2]))
    #expect(Set([bBox(kids[1]).0, bBox(kids[2]).0]) == Set([50.0, 98.0]))
    for p in kids[1...] {
        #expect(bIsMinted(p.id) && !["cs", "p", "q"].contains(p.id ?? ""))
        #expect(p.fill == boolGreen)
    }
    #expect(kids[1].id != kids[2].id)
    #expect(bSelected(m) == [[0, 1], [0, 2]])
}

@Test func s3X6ANestedCompoundIsPartOfTheRegion() {
    let inner = compound(.intersection, [pRect, qRect])
    let s = bRect(90, 40, 130, 80, boolBlue)
    let m = bModel([bRect(0, 0, 40, 40, boolRed), compound(.union, [inner, s], fill: boolBlue)], select: [1])
    expand(m)
    let kids = bKids(m)
    #expect(kids.count == 2 && kids[1].fill == boolBlue)
    #expect(bCovers(kids[1], 80, 30) && bCovers(kids[1], 120, 75) && !bCovers(kids[1], 60, 30))
}

@Test func s3X7TwoCompoundsExpandInTheirOwnSlots() {
    let second = compound(.union, [bRect(140, 20, 160, 40), bRect(150, 20, 170, 40)], fill: boolBlue)
    let m = bModel([bRect(0, 0, 40, 40, boolRed), compound(.union, [pRect, qRect]), second])
    expand(m)
    let kids = bKids(m)
    #expect(kids.count == 3 && kids[0].fill == boolRed)
    #expect(kids[1].fill == boolGreen && kids[2].fill == boolBlue)
    #expect(bSelected(m) == [[0, 1], [0, 2]])
}

@Test func s3X8AnEmptyCompoundIsDeleted() {
    let m = k(.intersection, operands: [bRect(50, 20, 70, 68), bRect(100, 20, 122, 68)])
    expand(m)
    #expect(bKids(m).count == 1 && m.document.selection.isEmpty)
}

@Test func s3X9UnionOfARectAndACompound() {
    let m = bModel([bRect(40, 30, 60, 50, boolRed), compound(.union, [pRect, qRect])])
    Controller(model: m).applyDestructiveBoolean("union")
    let kids = bKids(m)
    #expect(kids.count == 1 && bIsPolygon(kids[0]) && kids[0].fill == boolGreen)
    #expect(bCovers(kids[0], 45, 35) && bCovers(kids[0], 110, 60))
}

@Test func s3X10DivideOfARectAndACompound() {
    let m = bModel([bRect(40, 30, 60, 50, boolRed), compound(.union, [pRect, qRect])])
    Controller(model: m).applyDestructiveBoolean("divide")
    let kids = bKids(m)
    #expect(kids.count == 3)
    guard kids.count == 3 else { return }
    #expect(kids[0].fill == boolGreen && bBoxIs(kids[0], 50, 30, 60, 50) && bIsMinted(kids[0].id))
    #expect(kids[1].fill == boolRed && kids[1].id == nil)
    #expect(kids[2].fill == boolGreen && bIsMinted(kids[2].id))
}

@Test func s3X11OnePieceKeepsTheCompoundsId() {
    let m = k(ids: true)
    expand(m)
    #expect(bKids(m)[1].id == "cs")
}

@Test func s3X12SubtractFrontOfThreeIsTheUnionOfAllButTheFront() {
    let m = k(.subtractFront, operands: [pRect, bRect(60, 70, 80, 100), qRect])
    expand(m)
    let kids = bKids(m)
    #expect(kids.count == 3)
    #expect(kids[1...].allSatisfy { bIsPolygon($0) && bIsMinted($0.id) })
}

@Test func s3X13ExpandSplitsByConnectedPiece() {
    let m = k(.subtractFront, operands: [bRect(50, 20, 122, 68), bRect(80, 10, 90, 78)])
    expand(m)
    let kids = bKids(m)
    #expect(kids.count == 3)
    guard kids.count == 3 else { return }
    #expect(Set([bBox(kids[1]).0, bBox(kids[2]).0]) == Set([50.0, 90.0]))
}

@Test func s3ExpandOfAPieceWithAHoleIsOneEvenOddPath() {
    let m = bModel([compound(.subtractFront, [bRect(0, 0, 100, 100), bRect(30, 30, 70, 70)], id: "d")])
    expand(m)
    let kids = bKids(m)
    #expect(kids.count == 1 && bIsEvenOddPath(kids[0], rings: 2) && kids[0].id == "d")
    #expect(!bCovers(kids[0], 50, 50) && bCovers(kids[0], 10, 10))
}

// MARK: - Y1–Y10: Alt/Option-click, Make, Release

@Test func s3Y1Y2AltClickMakesACompound() {
    for op in ["union", "subtract_front", "intersection", "exclude"] {
        let m = bModel([bRect(0, 0, 100, 100, boolRed, id: "a"), bRect(50, 0, 150, 100, boolBlue, id: "b")])
        Controller(model: m).applyCompoundCreation(op)
        let kids = bKids(m)
        guard let cs = asCompound(kids.first) else { Issue.record("\(op): no compound"); continue }
        #expect(kids.count == 1)
        #expect(cs.operation.rawValue == op)
        #expect(cs.operands.map(\.id) == ["a", "b"])
        #expect(bIsMinted(cs.id) && cs.fill == boolBlue)
        #expect(bSelected(m) == [[0, 0]])
    }
}

@Test func s3Y3AltClickOnDivideIsNotACompound() {
    let m = bModel([bRect(0, 0, 100, 100), bRect(50, 0, 150, 100)])
    let before = m.document
    Controller(model: m).applyCompoundCreation("divide")
    #expect(m.document == before)
}

@Test func s3Y4MakeIsAltClickUnionInTheOnePlace() {
    // Contiguous operands with a bystander behind: the compound stands in the
    // operands' place (backmost and frontmost agree), after the bystander.
    let m = bModel([bRect(300, 0, 310, 10, id: "x"), bRect(0, 0, 100, 100), bRect(50, 0, 150, 100)],
                   select: [1, 2])
    Controller(model: m).makeCompoundShape()
    let kids = bKids(m)
    #expect(kids.count == 2 && kids[0].id == "x")
    #expect(asCompound(kids[1])?.operation == .union)
    #expect(asCompound(kids[1])?.id == nil, "no operand carried an id")
    #expect(bSelected(m) == [[0, 1]])
}

// MARK: - Y11–Y13 (DRAFT 5): a new compound stands where the BACKMOST operand stood

private let yellowFill = Fill(color: Color(r: 1, g: 1, b: 0))

/// S1's F2pb (no ids): A x 0–100 blue; D [300,350]×[0,50] green, not selected; B x 50–150 red.
private func f2pb() -> Model {
    bModel([bRect(0, 0, 100, 100, boolBlue), bRect(300, 0, 350, 50, boolGreen),
            bRect(50, 0, 150, 100, boolRed)], select: [0, 2])
}

/// Checks: one compound (union) at [0,0] over `operands`, wearing the frontmost's
/// paint, no id; D unchanged at [0,1]; exactly the compound selected.
private func expectCompoundWhereTheBackmostStood(_ m: Model, _ operands: [Element], _ d: Element,
                                                 _ label: String) {
    let kids = bKids(m)
    #expect(kids.count == 2, "\(label)")
    guard kids.count == 2, let cs = asCompound(kids[0]) else {
        Issue.record("\(label): no compound where A stood"); return
    }
    #expect(cs.operation == .union, "\(label)")
    #expect(cs.operands == operands, "\(label): the operands, back to front, each keeping every field")
    #expect(cs.id == nil, "\(label): MINT-WHERE-CARRIED, and no operand carried an id")
    #expect(cs.fill == operands.last?.fill, "\(label)")
    #expect(kids[1] == d, "\(label): D stands in front of the compound, unchanged")
    #expect(bSelected(m) == [[0, 0]], "\(label)")
}

@Test func s3Y11MakeOfNonContiguousOperandsStandsWhereTheBackmostStood() {
    let m = f2pb()
    let k = bKids(m)
    Controller(model: m).makeCompoundShape()
    expectCompoundWhereTheBackmostStood(m, [k[0], k[2]], k[1], "Y11")
}

@Test func s3Y12AltClickUnionOfNonContiguousOperands() {
    let m = f2pb()
    let k = bKids(m)
    Controller(model: m).applyCompoundCreation("union")
    expectCompoundWhereTheBackmostStood(m, [k[0], k[2]], k[1], "Y12")
}

@Test func s3Y13MakeOfThreeNonContiguousOperands() {
    let m = bModel([bRect(0, 0, 100, 100, boolBlue), bRect(300, 0, 350, 50, boolGreen),
                    bRect(50, 0, 150, 100, boolRed), bRect(75, 25, 125, 75, yellowFill)],
                   select: [0, 2, 3])
    let k = bKids(m)
    Controller(model: m).makeCompoundShape()
    expectCompoundWhereTheBackmostStood(m, [k[0], k[2], k[3]], k[1], "Y13")
}

@Test func s3Y5ReleaseRestoresTheOperandsInPlace() {
    let m = k(ids: true, select: [1])
    Controller(model: m).releaseCompoundShape()
    let kids = bKids(m)
    #expect(kids.count == 3 && kids[0].fill == boolRed)
    #expect(kids[1].id == "p" && kids[2].id == "q" && kids[1].fill == boolBlue)
    #expect(bSelected(m) == [[0, 1], [0, 2]])
}

@Test func s3Y6ReleaseKeepsEachOperandsOwnOpacity() {
    let m = bModel([compound(.union, [bRect(0, 0, 10, 10, opacity: 0.8), bRect(5, 0, 15, 10)], opacity: 0.5)])
    Controller(model: m).releaseCompoundShape()
    #expect(bKids(m).map(\.opacity) == [0.8, 1.0])
}

@Test func s3Y9NonSiblingsMakeNothing() {
    let doc = Document(layers: [Layer(name: "L", children: [
        bRect(0, 0, 100, 100), .group(Group(children: [bRect(50, 0, 150, 100)]))])])
    let m = Model(document: doc.replacing(selection: [.all([0, 0]), .all([0, 1, 0])]))
    let before = m.document
    Controller(model: m).applyCompoundCreation("union")
    #expect(m.document == before)
}

@Test func s3MakeThenReleaseIsOneUndoStepEach() {
    let m = bModel([bRect(0, 0, 100, 100), bRect(50, 0, 150, 100)])
    let before = m.document
    Controller(model: m).makeCompoundShape()
    Controller(model: m).releaseCompoundShape()
    #expect(m.document.layers == before.layers)
    m.undo()
    #expect(asCompound(bKids(m).first) != nil)
    m.undo()
    #expect(m.document == before)
}

// MARK: - DRAFT 4: Make's operand kinds, Expand of transformed operands

@Test func s3MakeWrapsALineAndAnOpenPathLikeAnyOtherElement() {
    let line = Element.line(Line(x1: 0, y1: 0, x2: 100, y2: 100, id: "l"))
    let open = Element.path(Path(d: [.moveTo(0, 0), .lineTo(50, 0), .lineTo(50, 50)], fill: boolBlue, id: "o",
                                 fillRule: .nonzero))
    let rect = bRect(0, 0, 100, 100, id: "r")
    let m = bModel([line, open, rect])
    Controller(model: m).makeCompoundShape()
    let kids = bKids(m)
    #expect(kids.count == 1)
    guard let cs = asCompound(kids.first) else { Issue.record("no compound"); return }
    #expect(cs.operands == [line, open, rect], "every selected element becomes an operand, unchanged")
    #expect(bIsMinted(cs.id) && bSelected(m) == [[0, 0]])
}

@Test func s3ExpandMapsEachOperandThroughItsOwnTransform() {
    // P shifted right by 100 no longer overlaps Q: the union has two pieces.
    let shifted = bRect(50, 20, 98, 68, boolBlue, transform: .translate(100, 0))
    let m = bModel([compound(.union, [shifted, qRect], id: "cs")])
    expand(m)
    let kids = bKids(m)
    #expect(kids.count == 2)
    guard kids.count == 2 else { return }
    let lefts = Set(kids.map { bBox($0).0 })
    #expect(lefts == Set([74.0, 150.0]), "P is read at x 150–198, not at its untransformed x 50–98")
    #expect(kids.allSatisfy { bIsPolygon($0) && bIsMinted($0.id) && $0.id != "cs" })
}

@Test func s3TheRegionIsDerivedFromTheOperands() {
    let cs = CompoundShape(operation: .subtractFront,
                           operands: [bRect(0, 0, 100, 100), bRect(100, 0, 200, 100), bRect(50, 0, 150, 100)],
                           name: nil)
    let rings = cs.evaluate(precision: DEFAULT_PRECISION)
    let e = Element.path(Path(d: booleanRingsToPathCommands(rings), fillRule: .evenodd))
    #expect(bCovers(e, 25, 50) && bCovers(e, 175, 50) && !bCovers(e, 100, 50))
    #expect(cs.release() == cs.operands)
}
