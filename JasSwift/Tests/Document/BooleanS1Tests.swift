import Testing
@testable import JasLib

// BOOLEAN S1: the nine destructive operations on leaf operands. One test per
// S1 §9 event (or a small family of them). Geometry is compared as a REGION
// (S1 §T): points that must be inside, points that must be outside, and the
// bounding box; never the vertex list. Coordinates are document pt.

// MARK: - Shared helpers (also used by the S2-S5 test files)

let boolRed = Fill(color: Color(r: 1, g: 0, b: 0))
let boolBlue = Fill(color: Color(r: 0, g: 0, b: 1))
let boolGreen = Fill(color: Color(r: 0, g: 1, b: 0))
let boolWhite = Fill(color: .white)

/// An axis-aligned rect [x0,x1]×[y0,y1].
func bRect(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double,
           _ fill: Fill? = boolWhite, id: String? = nil, name: String? = nil,
           opacity: Double = 1, stroke: Stroke? = nil,
           transform: Transform? = nil) -> Element {
    .rect(Rect(x: x0, y: y0, width: x1 - x0, height: y1 - y0, fill: fill, stroke: stroke,
               opacity: opacity, transform: transform, name: name, id: id))
}

/// A closed square path.
func bSquarePath(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double,
                 _ fill: Fill? = boolWhite, id: String? = nil,
                 rule: FillRule = .nonzero) -> Element {
    .path(Path(d: [.moveTo(x0, y0), .lineTo(x1, y0), .lineTo(x1, y1), .lineTo(x0, y1), .closePath],
               fill: fill, id: id, fillRule: rule))
}

/// A model whose one layer holds `kids`, with `select` (default: all) selected.
func bModel(_ kids: [Element], select: [Int]? = nil) -> Model {
    let idx = select ?? Array(0..<kids.count)
    let doc = Document(layers: [Layer(name: "Layer 1", children: kids)])
    return Model(document: doc.replacing(selection: idx.map { ElementSelection.all([0, $0]) }))
}

func bKids(_ m: Model) -> [Element] { m.document.layers[0].children }

func bSelected(_ m: Model) -> [ElementPath] {
    m.document.selection.map(\.path).sorted { $0.lexicographicallyPrecedes($1) }
}

/// The rings of a product, in its OWN coordinates.
func bRings(_ e: Element) -> BoolPolygonSet {
    switch e {
    case .polygon(let p): return [p.points]
    case .path(let p): return flattenPathToRings(p.d)
    default: return elementToPolygonSet(e, precision: 0.01)
    }
}

/// Even-odd point membership, after the element's own transform.
func bCovers(_ e: Element, _ x: Double, _ y: Double) -> Bool {
    var (px, py) = (x, y)
    if let t = e.transform, let inv = t.inverse() { (px, py) = inv.applyPoint(x, y) }
    var inside = false
    for ring in bRings(e) {
        let n = ring.count
        guard n >= 3 else { continue }
        var j = n - 1
        for i in 0..<n {
            let (xi, yi) = ring[i], (xj, yj) = ring[j]
            if (yi > py) != (yj > py) && px < (xj - xi) * (py - yi) / (yj - yi) + xi {
                inside.toggle()
            }
            j = i
        }
    }
    return inside
}

/// The bounding box of a product's region, in document coordinates.
func bBox(_ e: Element) -> (Double, Double, Double, Double) {
    var pts = bRings(e).flatMap { $0 }
    if let t = e.transform { pts = pts.map { t.applyPoint($0.0, $0.1) } }
    let xs = pts.map(\.0), ys = pts.map(\.1)
    return (xs.min() ?? 0, ys.min() ?? 0, xs.max() ?? 0, ys.max() ?? 0)
}

func bBoxIs(_ e: Element, _ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) -> Bool {
    let b = bBox(e)
    let eps = 1e-6
    return abs(b.0 - x0) < eps && abs(b.1 - y0) < eps && abs(b.2 - x1) < eps && abs(b.3 - y1) < eps
}

func bIsPolygon(_ e: Element) -> Bool { if case .polygon = e { return true }; return false }

func bIsEvenOddPath(_ e: Element, rings: Int? = nil) -> Bool {
    guard case .path(let p) = e, p.fillRule == .evenodd else { return false }
    if let rings { return flattenPathToRings(p.d).count == rings }
    return true
}

/// An id minted at run time: 8 characters, base 36.
func bIsMinted(_ id: String?) -> Bool {
    guard let id, id.count == 8 else { return false }
    return id.allSatisfy { ("0"..."9").contains($0) || ("a"..."z").contains($0) }
}

private func run(_ m: Model, _ op: String, _ opts: BooleanOptions = BooleanOptions()) {
    Controller(model: m).applyDestructiveBoolean(op, options: opts)
}

/// S-1: A [0,100]² red, B [50,150]² blue.
private func s1() -> Model { bModel([bRect(0, 0, 100, 100, boolRed), bRect(50, 50, 150, 150, boolBlue)]) }
/// F2: A x 0–100, B x 50–150, both y 0–100 (white).
private func f2(ids: Bool = false) -> Model {
    bModel([bRect(0, 0, 100, 100, id: ids ? "a" : nil), bRect(50, 0, 150, 100, id: ids ? "b" : nil)])
}
/// F3: A x 0–100, B x 50–150, C x 100–200.
private func f3(ids: Bool = false, painted: Bool = false) -> Model {
    bModel([bRect(0, 0, 100, 100, painted ? boolBlue : boolWhite, id: ids ? "a" : nil),
            bRect(50, 0, 150, 100, painted ? boolGreen : boolWhite, id: ids ? "b" : nil),
            bRect(100, 0, 200, 100, painted ? boolRed : boolWhite, id: ids ? "c" : nil)])
}
/// FT: A x 0–100, B x 25–125, C x 50–150.
private func ft(ids: Bool = false) -> Model {
    bModel([bRect(0, 0, 100, 100, id: ids ? "a" : nil), bRect(25, 0, 125, 100, id: ids ? "b" : nil),
            bRect(50, 0, 150, 100, id: ids ? "c" : nil)])
}

// MARK: - E1–E9: the shipped scripts' events

@Test func s1E1UnionIsOneFreshPolygonWithTheFrontmostPaint() {
    let m = s1()
    run(m, "union")
    let k = bKids(m)
    #expect(k.count == 1)
    #expect(bIsPolygon(k[0]))
    #expect(bBoxIs(k[0], 0, 0, 150, 150))
    #expect(bCovers(k[0], 25, 25) && bCovers(k[0], 125, 125) && bCovers(k[0], 75, 75))
    #expect(!bCovers(k[0], 125, 25) && !bCovers(k[0], 25, 125))
    #expect(k[0].fill == boolBlue)
    #expect(k[0].id == nil, "no operand carried an id, so the fresh result carries none")
    #expect(bSelected(m) == [[0, 0]])
}

@Test func s1E2SubtractFrontKeepsTheBackOperand() {
    let m = s1()
    run(m, "subtract_front")
    let k = bKids(m)
    #expect(k.count == 1)
    #expect(bIsPolygon(k[0]))
    #expect(k[0].fill == boolRed)
    #expect(bCovers(k[0], 25, 25) && !bCovers(k[0], 75, 75))
    #expect(bBoxIs(k[0], 0, 0, 100, 100))
    #expect(bSelected(m) == [[0, 0]])
}

@Test func s1E3IntersectionIsTheOverlapInTheFrontmostPaint() {
    let m = s1()
    run(m, "intersection")
    let k = bKids(m)
    #expect(k.count == 1 && bIsPolygon(k[0]))
    #expect(bBoxIs(k[0], 50, 50, 100, 100))
    #expect(k[0].fill == boolBlue)
}

@Test func s1E4ExcludeIsOneEvenOddPath() {
    let m = s1()
    run(m, "exclude")
    let k = bKids(m)
    #expect(k.count == 1)
    #expect(bIsEvenOddPath(k[0]))
    #expect(bRings(k[0]).count >= 2)
    #expect(bCovers(k[0], 25, 25) && bCovers(k[0], 125, 125) && !bCovers(k[0], 75, 75))
    #expect(k[0].fill == boolBlue)
}

@Test func s1E5DivideOrdersByTheIncrementalSplit() {
    let m = s1()
    run(m, "divide")
    let k = bKids(m)
    #expect(k.count == 3)
    guard k.count == 3 else { return }
    // A ∩ B (B's, minted), A \ B (A's, keeps A: no id), B \ A (B's, minted).
    #expect(bBoxIs(k[0], 50, 50, 100, 100) && k[0].fill == boolBlue && bIsMinted(k[0].id))
    #expect(bCovers(k[1], 25, 25) && !bCovers(k[1], 75, 75) && k[1].fill == boolRed && k[1].id == nil)
    #expect(bCovers(k[2], 125, 125) && !bCovers(k[2], 75, 75) && k[2].fill == boolBlue && bIsMinted(k[2].id))
    #expect(k[0].id != k[2].id)
    #expect(k.allSatisfy(bIsPolygon))
    #expect(bSelected(m) == [[0, 0], [0, 1], [0, 2]])
}

@Test func s1E6TrimKeepsBothAsPolygons() {
    let m = s1()
    run(m, "trim")
    let k = bKids(m)
    #expect(k.count == 2 && k.allSatisfy(bIsPolygon))
    #expect(k[0].fill == boolRed && bCovers(k[0], 25, 25) && !bCovers(k[0], 75, 75))
    #expect(k[1].fill == boolBlue && bBoxIs(k[1], 50, 50, 150, 150) && bCovers(k[1], 75, 75))
    #expect(bSelected(m) == [[0, 0], [0, 1]])
}

@Test func s1E7CropClipsToTheMask() {
    let m = s1()
    run(m, "crop")
    let k = bKids(m)
    #expect(k.count == 1 && bIsPolygon(k[0]))
    #expect(bBoxIs(k[0], 50, 50, 100, 100) && k[0].fill == boolRed)
}

@Test func s1E8SubtractBackKeepsTheFrontOperand() {
    let m = s1()
    run(m, "subtract_back")
    let k = bKids(m)
    #expect(k.count == 1 && bIsPolygon(k[0]))
    #expect(k[0].fill == boolBlue && bCovers(k[0], 125, 125) && !bCovers(k[0], 75, 75))
}

@Test func s1E9MergeJoinsTouchingSameFillSurvivors() {
    let m = bModel([bRect(0, 0, 80, 80, boolRed), bRect(40, 40, 120, 120, boolRed),
                    bRect(100, 0, 150, 60, boolBlue)])
    run(m, "merge")
    let k = bKids(m)
    #expect(k.count == 2)
    guard k.count == 2 else { return }
    #expect(bIsPolygon(k[0]) && k[0].fill == boolRed)
    #expect(bCovers(k[0], 20, 20) && bCovers(k[0], 100, 100) && !bCovers(k[0], 120, 30))
    #expect(bIsPolygon(k[1]) && k[1].fill == boolBlue && bBoxIs(k[1], 100, 0, 150, 60))
}

// MARK: - E10–E44: drafted events

@Test func s1E10DisjointUnionIsOneTwoRingPath() {
    let m = bModel([bRect(0, 0, 50, 50), bRect(200, 0, 250, 50)])
    run(m, "union")
    let k = bKids(m)
    #expect(k.count == 1 && bIsEvenOddPath(k[0], rings: 2))
}

@Test func s1E11EmptyIntersectionLeavesNothing() {
    let m = bModel([bRect(0, 0, 50, 50), bRect(200, 0, 250, 50)])
    run(m, "intersection")
    #expect(bKids(m).isEmpty)
    #expect(m.document.selection.isEmpty)
}

@Test func s1E12E13Nested() {
    let m = bModel([bRect(0, 0, 200, 200), bRect(50, 50, 150, 150)])
    run(m, "union")
    #expect(bKids(m).count == 1 && bBoxIs(bKids(m)[0], 0, 0, 200, 200) && bCovers(bKids(m)[0], 100, 100))
    let n = bModel([bRect(0, 0, 200, 200), bRect(50, 50, 150, 150)])
    run(n, "intersection")
    #expect(bKids(n).count == 1 && bBoxIs(bKids(n)[0], 50, 50, 150, 150))
}

@Test func s1E15EdgeTouchUnionIsOneRing() {
    let m = bModel([bRect(0, 0, 100, 100), bRect(100, 0, 200, 100)])
    run(m, "union")
    let k = bKids(m)
    #expect(k.count == 1 && bIsPolygon(k[0]) && bBoxIs(k[0], 0, 0, 200, 100))
}

@Test func s1E16ExcludeOfF2IsOneTwoRingPath() {
    let m = f2()
    run(m, "exclude")
    let k = bKids(m)
    #expect(k.count == 1 && bIsEvenOddPath(k[0], rings: 2))
    #expect(bCovers(k[0], 25, 50) && bCovers(k[0], 125, 50) && !bCovers(k[0], 75, 50))
}

@Test func s1E19DivideOfF3HasFourFragmentsByTheCardinalityLaw() {
    let m = f3(ids: true)
    run(m, "divide")
    let k = bKids(m)
    #expect(k.count == 4)
    guard k.count == 4 else { return }
    #expect(bBoxIs(k[0], 50, 0, 100, 100) && k[0].id == "b")
    #expect(bBoxIs(k[1], 0, 0, 50, 100) && k[1].id == "a")
    #expect(bBoxIs(k[2], 100, 0, 150, 100) && bIsMinted(k[2].id))
    #expect(bBoxIs(k[3], 150, 0, 200, 100) && bIsMinted(k[3].id))
    #expect(!["a", "b", "c"].contains(k[2].id ?? "") && k[2].id != k[3].id)
}

@Test func s1E20TrimDeletesAFullyCoveredOperand() {
    let m = bModel([bRect(25, 25, 225, 225, id: "a"), bRect(0, 0, 250, 250, id: "b")])
    run(m, "trim")
    let k = bKids(m)
    #expect(k.count == 1 && k[0].id == "b" && bIsPolygon(k[0]))
    #expect(bSelected(m) == [[0, 0]])
}

@Test func s1E21E24MergeNeedsMatchingSolidFills() {
    for fills in [(boolBlue, boolRed), (nil, nil),
                  (Fill(color: Color(r: 1, g: 0, b: 0)), Fill(color: .fromHex("ff0001")!))] as [(Fill?, Fill?)] {
        let m = bModel([bRect(0, 0, 100, 100, fills.0), bRect(50, 0, 150, 100, fills.1)])
        run(m, "merge")
        #expect(bKids(m).count == 2, "fills \(String(describing: fills)) must not merge")
    }
}

@Test func s1E25CropOfF3DeletesAZeroAreaSurvivor() {
    let m = f3()
    run(m, "crop")
    let k = bKids(m)
    #expect(k.count == 1 && bBoxIs(k[0], 100, 0, 150, 100))
}

@Test func s1E29SubtractFrontOfF3() {
    let m = f3(painted: true)
    run(m, "subtract_front")
    let k = bKids(m)
    #expect(k.count == 2)
    #expect(bBoxIs(k[0], 0, 0, 100, 100) && k[0].fill == boolBlue)
    #expect(bBoxIs(k[1], 50, 0, 100, 100) && k[1].fill == boolGreen)
}

@Test func s1E32StrokeIsPaintOnly() {
    let m = bModel([bRect(0, 0, 100, 100, stroke: Stroke(color: .black, width: 5)),
                    bRect(50, 0, 150, 100, stroke: Stroke(color: Color(r: 1, g: 0, b: 0), width: 2))])
    run(m, "union")
    let k = bKids(m)
    #expect(k.count == 1 && bBoxIs(k[0], 0, 0, 150, 100))
    #expect(k[0].stroke?.width == 2)
}

@Test func s1E33ClusterMergesTransitively() {
    let m = bModel([bRect(0, 0, 100, 100, boolRed),
                    bRect(40, 0, 140, 100, boolRed, stroke: Stroke(color: .black, width: 3)),
                    bRect(80, 0, 180, 100, boolRed, stroke: Stroke(color: .white, width: 6))])
    run(m, "merge")
    let k = bKids(m)
    #expect(k.count == 1 && bIsPolygon(k[0]) && bBoxIs(k[0], 0, 0, 180, 100))
    #expect(k[0].stroke?.width == 6 && k[0].fill == boolRed)
}

@Test func s1E34OpacityIsTheFrontmostOperands() {
    let m = bModel([bRect(0, 0, 100, 100, opacity: 0.3), bRect(50, 0, 150, 100, opacity: 0.8)])
    run(m, "union")
    #expect(bKids(m).count == 1 && abs(bKids(m)[0].opacity - 0.8) < 1e-9)
}

@Test func s1E36UndoAndRedoAreOneStepWithTheSameFreshId() {
    let m = f2(ids: true)
    let before = m.document
    run(m, "union")
    let after = m.document
    let minted = bKids(m).first?.id
    #expect(bIsMinted(minted))
    m.undo()
    #expect(m.document.layers == before.layers)
    #expect(bSelected(m) == [[0, 0], [0, 1]])
    m.redo()
    #expect(m.document.layers == after.layers)
    #expect(bKids(m).first?.id == minted)
}

@Test func s1E37OperandsWithDifferentParentsDoNothing() {
    // O-2, chosen: nothing happens (see SYNTH-NOTES.md).
    let doc = Document(layers: [Layer(name: "L", children: [
        bRect(0, 0, 100, 100), .group(Group(children: [bRect(50, 0, 150, 100)]))])])
    let m = Model(document: doc.replacing(selection: [.all([0, 0]), .all([0, 1, 0])]))
    let before = m.document
    run(m, "union")
    #expect(m.document == before)
}

@Test func s1E38ExcludeIsOddCoverage() {
    let m = ft()
    run(m, "exclude")
    let k = bKids(m)
    #expect(k.count == 1 && bIsEvenOddPath(k[0], rings: 3))
    #expect(bCovers(k[0], 10, 50) && bCovers(k[0], 75, 50) && bCovers(k[0], 140, 50))
    #expect(!bCovers(k[0], 40, 50) && !bCovers(k[0], 110, 50))
}

@Test func s1E39DivideMergesByCoveringSet() {
    let m = bModel([bRect(0, 40, 120, 80, id: "a"), bRect(40, 0, 80, 120, id: "b")])
    run(m, "divide")
    let k = bKids(m)
    #expect(k.count == 3)
    guard k.count == 3 else { return }
    #expect(bIsPolygon(k[0]) && bBoxIs(k[0], 40, 40, 80, 80) && bIsMinted(k[0].id))
    #expect(bIsEvenOddPath(k[1], rings: 2) && k[1].id == "a" && bBoxIs(k[1], 0, 40, 120, 80))
    #expect(bIsEvenOddPath(k[2], rings: 2) && bIsMinted(k[2].id) && bBoxIs(k[2], 40, 0, 80, 120))
}

@Test func s1E40ACornerContactJoinsAMerge() {
    let m = bModel([bRect(0, 0, 50, 50, boolRed), bRect(50, 50, 100, 100, boolRed)])
    run(m, "merge")
    let k = bKids(m)
    #expect(k.count == 1 && bIsEvenOddPath(k[0], rings: 2) && k[0].fill == boolRed)
}

@Test func s1E41ANonzeroPathIsReadUnderItsOwnRule() {
    let donut = Element.path(Path(d: [.moveTo(0, 0), .lineTo(100, 0), .lineTo(100, 100), .lineTo(0, 100), .closePath,
                                      .moveTo(25, 25), .lineTo(75, 25), .lineTo(75, 75), .lineTo(25, 75), .closePath],
                                  fill: boolWhite, fillRule: .nonzero))
    let m = bModel([donut, bRect(150, 0, 200, 50)])
    run(m, "union")
    let k = bKids(m)
    #expect(k.count == 1 && bIsEvenOddPath(k[0], rings: 2) && bCovers(k[0], 50, 50))
}

@Test func s1E42APathSurvivorStaysAPath() {
    let m = bModel([bSquarePath(0, 0, 100, 100, id: "a"), bRect(50, 0, 150, 100)])
    run(m, "subtract_front")
    let k = bKids(m)
    #expect(k.count == 1 && bIsEvenOddPath(k[0], rings: 1) && k[0].id == "a")
    #expect(bBoxIs(k[0], 0, 0, 50, 100))
}

@Test func s1E43ANameRidesOnlyByAgreement() {
    let m = bModel([bRect(0, 0, 100, 100, name: "hull"), bRect(50, 0, 150, 100)])
    run(m, "union")
    #expect(bKids(m).first?.name == "hull")
    let n = bModel([bRect(0, 0, 100, 100, name: "hull"), bRect(50, 0, 150, 100, name: "keel")])
    run(n, "union")
    #expect(bKids(n).first?.name == nil)
}

@Test func s1E44ABystanderIsUntouchedAndUnselected() {
    let m = bModel([bRect(0, 0, 100, 100), bRect(50, 0, 150, 100), bRect(300, 0, 350, 50, id: "d")],
                   select: [0, 1])
    let d = bKids(m)[2]
    run(m, "union")
    let k = bKids(m)
    #expect(k.count == 2 && k[1] == d)
    #expect(bSelected(m) == [[0, 0]])
}

// MARK: - E45–E55: id-bearing fixtures

@Test func s1E45E48FreshResultsReadNoOperandId() {
    for op in ["union", "intersection", "exclude"] {
        let m = f2(ids: true)
        run(m, op)
        let k = bKids(m)
        #expect(k.count == 1 && bIsMinted(k[0].id) && k[0].id != "a" && k[0].id != "b", "\(op)")
    }
}

@Test func s1E46E50E51E52SurvivorsKeepTheirIds() {
    let sf = f2(ids: true); run(sf, "subtract_front")
    #expect(bKids(sf).map(\.id) == ["a"])
    let tr = f2(ids: true); run(tr, "trim")
    #expect(bKids(tr).map(\.id) == ["a", "b"])
    let cr = f2(ids: true); run(cr, "crop")
    #expect(bKids(cr).map(\.id) == ["a"] && bBoxIs(bKids(cr)[0], 50, 0, 100, 100))
    let sb = f2(ids: true); run(sb, "subtract_back")
    #expect(bKids(sb).map(\.id) == ["b"] && bBoxIs(bKids(sb)[0], 100, 0, 150, 100))
}

@Test func s1E49E54DivideIdsFollowTheCardinalityLaw() {
    let m = f2(ids: true)
    run(m, "divide")
    let k = bKids(m)
    #expect(k.count == 3)
    guard k.count == 3 else { return }
    #expect(bIsMinted(k[0].id) && k[0].id != "b")
    #expect(k[1].id == "a")
    #expect(bIsMinted(k[2].id) && k[2].id != "b")
}

@Test func s1E53MergeOfWhiteTrimSurvivorsIsOneFreshPolygon() {
    let m = f2(ids: true)
    run(m, "merge")
    let k = bKids(m)
    #expect(k.count == 1 && bIsPolygon(k[0]) && bBoxIs(k[0], 0, 0, 150, 100) && bIsMinted(k[0].id))
}

@Test func s1E55TrimOfThreeDeep() {
    let m = ft(ids: true)
    run(m, "trim")
    let k = bKids(m)
    #expect(k.map(\.id) == ["a", "b", "c"])
    guard k.count == 3 else { return }
    #expect(bBoxIs(k[0], 0, 0, 25, 100) && bBoxIs(k[1], 25, 0, 50, 100) && bBoxIs(k[2], 50, 0, 150, 100))
}

// MARK: - E56–E57 (DRAFT 5): DIVIDE's placement when the operands are not contiguous

/// E17's three fragments, in E17's sequence, starting at `at`.
private func expectE17Fragments(_ k: [Element], at i: Int) {
    #expect(k[i...].prefix(3).allSatisfy(bIsPolygon))
    #expect(bBoxIs(k[i], 50, 0, 100, 100) && bIsMinted(k[i].id))
    #expect(bBoxIs(k[i + 1], 0, 0, 50, 100) && k[i + 1].id == nil)
    #expect(bBoxIs(k[i + 2], 100, 0, 150, 100) && bIsMinted(k[i + 2].id))
}

@Test func s1E56DivideWithABystanderInFront() {
    let m = bModel([bRect(0, 0, 100, 100), bRect(50, 0, 150, 100), bRect(300, 0, 350, 50, id: "d")],
                   select: [0, 1])
    let d = bKids(m)[2]
    run(m, "divide")
    let k = bKids(m)
    #expect(k.count == 4)
    guard k.count == 4 else { return }
    expectE17Fragments(k, at: 0)
    #expect(k[3] == d)
    #expect(bSelected(m) == [[0, 0], [0, 1], [0, 2]])
}

@Test func s1E57DivideWithABystanderBetweenStandsWhereTheBackmostStood() {
    let m = bModel([bRect(0, 0, 100, 100), bRect(300, 0, 350, 50, id: "d"), bRect(50, 0, 150, 100)],
                   select: [0, 2])
    let d = bKids(m)[1]
    run(m, "divide")
    let k = bKids(m)
    #expect(k.count == 4)
    guard k.count == 4 else { return }
    expectE17Fragments(k, at: 0)
    #expect(k[3] == d, "the bystander keeps its own order and stands in front of the fragments")
    #expect(bSelected(m) == [[0, 0], [0, 1], [0, 2]])
}

// MARK: - E58–E66 (DRAFT 6): every product stands where the BACKMOST operand stood
// when the operands are not contiguous, with the elements between them in front.

private let boolYellow = Fill(color: Color(r: 1, g: 1, b: 0))

/// F2pb: A x 0–100 blue; D [300,350]×[0,50] green, not selected; B x 50–150 red.
private func f2pb() -> Model {
    bModel([bRect(0, 0, 100, 100, boolBlue, id: "a"), bRect(300, 0, 350, 50, boolGreen, id: "d"),
            bRect(50, 0, 150, 100, boolRed, id: "b")], select: [0, 2])
}
/// F3pb: F2pb, then C [75,125]×[25,75] yellow in front of B.
private func f3pb() -> Model {
    bModel([bRect(0, 0, 100, 100, boolBlue, id: "a"), bRect(300, 0, 350, 50, boolGreen, id: "d"),
            bRect(50, 0, 150, 100, boolRed, id: "b"), bRect(75, 25, 125, 75, boolYellow, id: "c")],
           select: [0, 2, 3])
}

/// Runs `op` on `m`, then checks: `count` products first, then D unchanged in
/// front of them, and exactly the products selected. Returns the products.
private func runBetween(_ m: Model, _ op: String, products count: Int) -> [Element] {
    let d = bKids(m)[1]
    run(m, op)
    let k = bKids(m)
    #expect(k.count == count + 1, "\(op)")
    guard k.count == count + 1 else { return [] }
    #expect(k[count] == d, "\(op): the bystander stands in front of the products, unchanged")
    #expect(bSelected(m) == (0..<count).map { [0, $0] }, "\(op)")
    return Array(k[0..<count])
}

@Test func s1E58UnionOfNonContiguousOperandsStandsWhereTheBackmostStood() {
    let p = runBetween(f2pb(), "union", products: 1)
    guard p.count == 1 else { return }
    #expect(bIsPolygon(p[0]) && bBoxIs(p[0], 0, 0, 150, 100) && p[0].fill == boolRed)
    #expect(bIsMinted(p[0].id) && p[0].id != "a" && p[0].id != "b")
}

@Test func s1E59IntersectionOfNonContiguousOperands() {
    let p = runBetween(f2pb(), "intersection", products: 1)
    guard p.count == 1 else { return }
    #expect(bIsPolygon(p[0]) && bBoxIs(p[0], 50, 0, 100, 100) && p[0].fill == boolRed)
    #expect(bIsMinted(p[0].id))
}

@Test func s1E60ExcludeOfNonContiguousOperands() {
    let p = runBetween(f2pb(), "exclude", products: 1)
    guard p.count == 1 else { return }
    #expect(bIsEvenOddPath(p[0], rings: 2) && p[0].fill == boolRed && bIsMinted(p[0].id))
    #expect(bCovers(p[0], 25, 50) && !bCovers(p[0], 75, 50) && bCovers(p[0], 125, 50))
}

@Test func s1E61SubtractBackOfNonContiguousOperands() {
    let p = runBetween(f2pb(), "subtract_back", products: 1)
    guard p.count == 1 else { return }
    #expect(bIsPolygon(p[0]) && p[0].id == "b" && bBoxIs(p[0], 100, 0, 150, 100) && p[0].fill == boolRed)
}

@Test func s1E62TrimOfNonContiguousOperandsKeepsTheirOrder() {
    let p = runBetween(f2pb(), "trim", products: 2)
    guard p.count == 2 else { return }
    #expect(p.map(\.id) == ["a", "b"])
    #expect(bIsPolygon(p[0]) && bBoxIs(p[0], 0, 0, 50, 100) && p[0].fill == boolBlue)
    #expect(bIsPolygon(p[1]) && bBoxIs(p[1], 50, 0, 150, 100) && p[1].fill == boolRed)
}

@Test func s1E63MergeOfNonContiguousUnmatchedOperandsIsAsTrim() {
    let p = runBetween(f2pb(), "merge", products: 2)
    guard p.count == 2 else { return }
    #expect(p.map(\.id) == ["a", "b"])
    #expect(bBoxIs(p[0], 0, 0, 50, 100) && p[0].fill == boolBlue)
    #expect(bBoxIs(p[1], 50, 0, 150, 100) && p[1].fill == boolRed)
}

@Test func s1E64SubtractFrontOfNonContiguousOperands() {
    let p = runBetween(f3pb(), "subtract_front", products: 2)
    guard p.count == 2 else { return }
    #expect(p.map(\.id) == ["a", "b"])
    #expect(bIsPolygon(p[0]) && p[0].fill == boolBlue && bBoxIs(p[0], 0, 0, 100, 100))
    #expect(bCovers(p[0], 50, 50) && !bCovers(p[0], 90, 50))
    #expect(bIsEvenOddPath(p[1], rings: 2) && p[1].fill == boolRed && bBoxIs(p[1], 50, 0, 150, 100))
    #expect(bCovers(p[1], 60, 50) && !bCovers(p[1], 100, 50) && bCovers(p[1], 140, 50))
}

@Test func s1E65CropOfNonContiguousOperands() {
    let p = runBetween(f3pb(), "crop", products: 2)
    guard p.count == 2 else { return }
    #expect(p.map(\.id) == ["a", "b"])
    #expect(bIsPolygon(p[0]) && bBoxIs(p[0], 75, 25, 100, 75) && p[0].fill == boolBlue)
    #expect(bIsPolygon(p[1]) && bBoxIs(p[1], 75, 25, 125, 75) && p[1].fill == boolRed)
}

@Test func s1E66TrimOfThreeNonContiguousOperands() {
    let p = runBetween(f3pb(), "trim", products: 3)
    guard p.count == 3 else { return }
    #expect(p.map(\.id) == ["a", "b", "c"])
    #expect(bIsPolygon(p[0]) && bBoxIs(p[0], 0, 0, 50, 100) && p[0].fill == boolBlue)
    #expect(bIsEvenOddPath(p[1], rings: 2) && p[1].fill == boolRed && !bCovers(p[1], 100, 50))
    #expect(bIsPolygon(p[2]) && bBoxIs(p[2], 75, 25, 125, 75) && p[2].fill == boolYellow)
}

@Test func s1ContiguousOperandsStillPlaceByTheContiguousRule() {
    // A bystander BEHIND contiguous operands does not make them non-contiguous:
    // the UNION result still stands where the frontmost stood (S1 §5).
    let m = bModel([bRect(300, 0, 350, 50, id: "d"), bRect(0, 0, 100, 100), bRect(50, 0, 150, 100)],
                   select: [1, 2])
    let d = bKids(m)[0]
    run(m, "union")
    let k = bKids(m)
    #expect(k.count == 2 && k[0] == d && bBoxIs(k[1], 0, 0, 150, 100))
    #expect(bSelected(m) == [[0, 1]])
}

// MARK: - E67–E70 (DRAFT 7): two bystanders; a DIVIDE operand's own part at the end

/// F3pbb: A x 0–100 blue; D [300,350]×[0,50] green; B x 50–150 red;
/// W [300,350]×[60,110] magenta; C [75,125]×[25,75] yellow. D and W not selected.
private func f3pbb(ids: Bool) -> Model {
    let magenta = Fill(color: Color(r: 1, g: 0, b: 1))
    return bModel([bRect(0, 0, 100, 100, boolBlue, id: ids ? "a" : nil),
                   bRect(300, 0, 350, 50, boolGreen, id: ids ? "d" : nil),
                   bRect(50, 0, 150, 100, boolRed, id: ids ? "b" : nil),
                   bRect(300, 60, 350, 110, magenta, id: ids ? "w" : nil),
                   bRect(75, 25, 125, 75, boolYellow, id: ids ? "c" : nil)],
                  select: [0, 2, 4])
}

/// Runs `op` on F3pbb: `count` products first, then D, then W, unchanged;
/// exactly the products selected.
private func runTwoBetween(_ m: Model, _ op: String, products count: Int) -> [Element] {
    let (d, w) = (bKids(m)[1], bKids(m)[3])
    run(m, op)
    let k = bKids(m)
    #expect(k.count == count + 2, "\(op)")
    guard k.count == count + 2 else { return [] }
    #expect(k[count] == d && k[count + 1] == w, "\(op): D, then W, in front of the products")
    #expect(bSelected(m) == (0..<count).map { [0, $0] }, "\(op)")
    return Array(k[0..<count])
}

@Test func s1E67UnionWithTwoBystandersBetween() {
    let p = runTwoBetween(f3pbb(ids: false), "union", products: 1)
    guard p.count == 1 else { return }
    #expect(bIsPolygon(p[0]) && bBoxIs(p[0], 0, 0, 150, 100) && p[0].fill == boolYellow)
    #expect(p[0].id == nil, "MINT-WHERE-CARRIED: no operand carried an id")
}

@Test func s1E68TrimWithTwoBystandersBetween() {
    let p = runTwoBetween(f3pbb(ids: true), "trim", products: 3)
    guard p.count == 3 else { return }
    #expect(p.map(\.id) == ["a", "b", "c"])
    #expect(bIsPolygon(p[0]) && bBoxIs(p[0], 0, 0, 50, 100) && p[0].fill == boolBlue)
    #expect(bIsEvenOddPath(p[1], rings: 2) && p[1].fill == boolRed && !bCovers(p[1], 100, 50)
            && bCovers(p[1], 60, 50) && bCovers(p[1], 140, 50))
    #expect(bIsPolygon(p[2]) && bBoxIs(p[2], 75, 25, 125, 75) && p[2].fill == boolYellow)
}

/// F3cb: A [0,100]² blue, B x 50–150 y 0–100 red, C `c` yellow; all selected.
private func f3c(_ c: (Double, Double, Double, Double)) -> Model {
    bModel([bRect(0, 0, 100, 100, boolBlue, id: "a"), bRect(50, 0, 150, 100, boolRed, id: "b"),
            bRect(c.0, c.1, c.2, c.3, boolYellow, id: "c")])
}

@Test func s1E69DivideAddsAnOwnPartAfterEveryPiece() {
    let m = f3c((25, 50, 75, 150))
    run(m, "divide")
    let k = bKids(m)
    #expect(k.count == 6)
    guard k.count == 6 else { return }
    #expect(k.allSatisfy(bIsPolygon))
    // [50,75]×[50,100], C's.
    #expect(bBoxIs(k[0], 50, 50, 75, 100) && k[0].fill == boolYellow && bIsMinted(k[0].id))
    // x 50–100 y 0–50 with x 75–100 y 50–100, B's.
    #expect(bBoxIs(k[1], 50, 0, 100, 100) && k[1].fill == boolRed && bIsMinted(k[1].id))
    #expect(bCovers(k[1], 60, 25) && bCovers(k[1], 90, 75) && !bCovers(k[1], 60, 75))
    // [25,50]×[50,100], C's.
    #expect(bBoxIs(k[2], 25, 50, 50, 100) && k[2].fill == boolYellow && bIsMinted(k[2].id))
    // x 0–25 y 0–100 with x 25–50 y 0–50, A's: keeps A.
    #expect(bBoxIs(k[3], 0, 0, 50, 100) && k[3].fill == boolBlue && k[3].id == "a")
    #expect(bCovers(k[3], 10, 75) && bCovers(k[3], 40, 25) && !bCovers(k[3], 40, 75))
    // x 100–150, B's.
    #expect(bBoxIs(k[4], 100, 0, 150, 100) && k[4].fill == boolRed && bIsMinted(k[4].id))
    // C's own part, at the end.
    #expect(bBoxIs(k[5], 25, 100, 75, 150) && k[5].fill == boolYellow && bIsMinted(k[5].id))
    #expect(Set(k.compactMap(\.id)).count == 6)
    #expect(bSelected(m) == (0..<6).map { [0, $0] })
}

@Test func s1E70DivideAddsAnOwnPartAfterAPieceLeftUnsplit() {
    let m = f3c((0, 50, 25, 150))
    run(m, "divide")
    let k = bKids(m)
    #expect(k.count == 5)
    guard k.count == 5 else { return }
    #expect(k.allSatisfy(bIsPolygon))
    #expect(bBoxIs(k[0], 50, 0, 100, 100) && k[0].fill == boolRed && bIsMinted(k[0].id))
    #expect(bBoxIs(k[1], 0, 50, 25, 100) && k[1].fill == boolYellow && bIsMinted(k[1].id))
    #expect(bBoxIs(k[2], 0, 0, 50, 100) && k[2].fill == boolBlue && k[2].id == "a")
    #expect(bCovers(k[2], 10, 25) && bCovers(k[2], 40, 75) && !bCovers(k[2], 10, 75))
    #expect(bBoxIs(k[3], 100, 0, 150, 100) && k[3].fill == boolRed && bIsMinted(k[3].id))
    #expect(bBoxIs(k[4], 0, 100, 25, 150) && k[4].fill == boolYellow && bIsMinted(k[4].id))
    #expect(bSelected(m) == (0..<5).map { [0, $0] })
}

// MARK: - §4 (DRAFT 5): FRESH's two id-key rules

@Test func s1FreshIdKeyRules() {
    // MINT-WHERE-CARRIED: a UNION result carries an id key only when an operand did.
    let plain = f2(); run(plain, "union")
    #expect(bKids(plain).first?.id == nil)
    let one = bModel([bRect(0, 0, 100, 100, id: "a"), bRect(50, 0, 150, 100)]); run(one, "union")
    #expect(bIsMinted(bKids(one).first?.id) && bKids(one).first?.id != "a")
    // ALWAYS-MINT: B designates two DIVIDE fragments; each is minted though no operand had an id.
    let div = f2(); run(div, "divide")
    let k = bKids(div)
    #expect(k.count == 3 && bIsMinted(k[0].id) && bIsMinted(k[2].id) && k[0].id != k[2].id)
}

@Test func s1AnEllipseOperandIsFlattenedWithinPrecision() {
    // E14 (FX, reduced): a rect and an ellipse; the union's boundary lies within
    // Precision of the true curve.
    let m = bModel([bRect(0, 0, 100, 100), .ellipse(Ellipse(cx: 100, cy: 50, rx: 50, ry: 50, fill: boolBlue))])
    run(m, "union")
    let k = bKids(m)
    #expect(k.count == 1 && bIsPolygon(k[0]) && k[0].fill == boolBlue)
    let b = bBox(k[0])
    #expect(abs(b.2 - 150) <= DEFAULT_PRECISION + 1e-9 && abs(b.0) < 1e-9)
}
