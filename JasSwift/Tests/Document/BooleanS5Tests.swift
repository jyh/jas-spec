import Testing
@testable import JasLib

// BOOLEAN S5: operands with a transform. One test per S5 §9 event. A
// product's points are its region mapped through the inverse of the
// transform it carries (S5 §2), so `bBox` (which maps the read points back
// through that transform) compares regions, and the local box is checked
// separately where the event names it.

private let shift = Transform.translate(50, 0)

private func run(_ m: Model, _ op: String) { Controller(model: m).applyDestructiveBoolean(op) }

private func localBox(_ e: Element) -> (Double, Double) {
    let xs = bRings(e).flatMap { $0 }.map(\.0)
    return (xs.min() ?? .nan, xs.max() ?? .nan)
}

@Test func s5T1DifferentTransformsGiveNoneAndParentPoints() {
    let m = bModel([bRect(0, 0, 100, 100, transform: shift), bRect(100, 0, 200, 100)])
    run(m, "union")
    let k = bKids(m)
    #expect(k.count == 1 && bIsPolygon(k[0]) && k[0].transform == nil)
    #expect(bBoxIs(k[0], 50, 0, 200, 100))
}

@Test func s5T2ASharedTransformIsCarried() {
    let m = bModel([bRect(0, 0, 100, 100, transform: shift), bRect(50, 0, 150, 100, transform: shift)])
    run(m, "union")
    let k = bKids(m)
    #expect(k.count == 1 && bIsPolygon(k[0]) && k[0].transform == shift)
    #expect(localBox(k[0]) == (0, 150))
    #expect(bBoxIs(k[0], 50, 0, 200, 100))
}

@Test func s5T3TheCuttersTransformIsPartOfItsRegion() {
    let m = bModel([bRect(0, 0, 100, 100, id: "a"), bRect(0, 0, 100, 100, transform: shift)])
    run(m, "subtract_front")
    let k = bKids(m)
    #expect(k.count == 1 && k[0].id == "a" && k[0].transform == nil)
    #expect(bBoxIs(k[0], 0, 0, 50, 100))
}

@Test func s5T4ASurvivorKeepsItsTransformAndLocalPoints() {
    let m = bModel([bRect(0, 0, 100, 100, id: "a", transform: shift), bRect(100, 0, 200, 100)])
    run(m, "subtract_front")
    let k = bKids(m)
    #expect(k.count == 1 && bIsPolygon(k[0]) && k[0].id == "a" && k[0].transform == shift)
    #expect(localBox(k[0]) == (0, 50))
    #expect(bBoxIs(k[0], 50, 0, 100, 100))
}

@Test func s5T5AScaleIsPartOfTheRegion() {
    let m = bModel([bRect(0, 0, 50, 50, transform: .scale(2)), bRect(50, 0, 150, 100)])
    run(m, "intersection")
    let k = bKids(m)
    #expect(k.count == 1 && k[0].transform == nil && bBoxIs(k[0], 50, 0, 100, 100))
}

@Test func s5T6DivideFragmentsCopyTheirDesignatedTransform() {
    let m = bModel([bRect(0, 0, 100, 100, id: "a", transform: shift), bRect(100, 0, 200, 100, id: "b")])
    run(m, "divide")
    let k = bKids(m)
    #expect(k.count == 3)
    guard k.count == 3 else { return }
    #expect(k[0].transform == nil && bBoxIs(k[0], 100, 0, 150, 100) && bIsMinted(k[0].id))
    #expect(k[1].transform == shift && k[1].id == "a" && localBox(k[1]) == (0, 50))
    #expect(bBoxIs(k[1], 50, 0, 100, 100))
    #expect(k[2].transform == nil && bBoxIs(k[2], 150, 0, 200, 100) && bIsMinted(k[2].id))
}

@Test func s5ACompoundReadsItsOperandsTransforms() {
    let cs = CompoundShape(operation: .union,
                           operands: [bRect(0, 0, 100, 100, transform: shift), bRect(100, 0, 200, 100)],
                           name: nil)
    let b = boundsOfPolygonSet(cs.evaluate(precision: DEFAULT_PRECISION))
    #expect(b.x == 50 && b.width == 150)
}
