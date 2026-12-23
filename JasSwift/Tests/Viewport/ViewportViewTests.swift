import AppKit
import Foundation
import Testing
@testable import JasLib

// S1 of spec_inputs/VIEWPORT-interaction-spec.md: the view, its two
// primitives, the six actions, and the view a document opens with.

// MARK: - Section 9, S1 (23 events)

@Test func viewportActionEventsHold() throws {
    let cases = try ViewportCases.load("viewport_actions.json")
    #expect(cases.count == 23)
    for tc in cases {
        try ViewportCases.check(tc, try ViewportCases.runAction(tc), goldens: "actions", exact: true)
    }
}

// MARK: - The limits are read, not repeated

@Test func theClampFollowsThePreferences() {
    let m = Model()
    setView(m, 2.9, 0, 0, 800, 600)
    ViewportPrefOverride.$values.withValue(["max_zoom": 3]) {
        ViewActions.dispatch("zoom_in", model: m)
    }
    #expect(m.zoomLevel == 3)
    setView(m, 2.1, 0, 0, 800, 600)
    ViewportPrefOverride.$values.withValue(["min_zoom": 2]) {
        ViewActions.dispatch("zoom_out", model: m)
    }
    #expect(m.zoomLevel == 2)
}

// MARK: - fit_in_window's box (S1.3, B16, B17)

private func document(_ children: [Element], artboards: [Artboard] = []) -> Document {
    Document(layers: [Layer(children: children)], selectedLayer: 0, selection: [], artboards: artboards)
}

private func fitted(_ children: [Element], _ vw: Double, _ vh: Double) -> [Double] {
    let m = Model(document: document(children))
    setView(m, 3, 500, 400, vw, vh)
    ViewActions.dispatch("fit_in_window", model: m)
    return viewNumbers(m)
}

@Test func fitInWindowOfNothingCentresTheOriginAtOne() {
    #expect(fitted([], 800, 600) == [1, 400, 300])
    #expect(fitted([.group(Group(children: []))], 800, 600) == [1, 400, 300])
    // Unmeasured: nothing changes, as for every fit (B5).
    #expect(fitted([], 0, 600) == [3, 500, 400])
}

@Test func fitInWindowOfAZeroWidthBoxCountsAsEmpty() {
    let bare = Element.line(Line(x1: 50, y1: 0, x2: 50, y2: 100, stroke: nil))
    #expect(fitted([bare], 800, 600) == [1, 400, 300])
    let flat = Element.line(Line(x1: 0, y1: 50, x2: 100, y2: 50, stroke: nil))
    #expect(fitted([flat], 800, 600) == [1, 400, 300])
}

@Test func fitInWindowCountsHalfTheStrokeOnEverySide() {
    // 80 x 80 at (10, 10) with a 20 wide stroke paints (0, 0, 100, 100), and
    // 140 leaves 100 inside the margins: level 1, corner at (20, 20).
    let r = Element.rect(Rect(x: 10, y: 10, width: 80, height: 80,
                              stroke: Stroke(color: .black, width: 20)))
    #expect(fitted([r], 140, 140) == [1, 20, 20])
}

@Test func fitInWindowMeasuresElementsWhereTheyAreDrawn() {
    // The kept `bounds` ignores transforms; the painted box does not.
    let r = Element.rect(Rect(x: 0, y: 0, width: 50, height: 50,
                              transform: Transform(a: 2, d: 2, e: 100, f: 200)))
    #expect(fitted([r], 140, 140) == [1, -80, -180])
    let g = Element.group(Group(children: [
        .rect(Rect(x: 0, y: 0, width: 100, height: 100))], transform: Transform(e: 30, f: 40)))
    #expect(fitted([g], 140, 140) == [1, -10, -20])
}

@Test func anEmptyLayerAddsNoPointAtTheOrigin() {
    let far = Element.rect(Rect(x: 1000, y: 1000, width: 100, height: 100))
    let m = Model(document: Document(layers: [Layer(children: []), Layer(children: [far])],
                                     selectedLayer: 0, selection: []))
    setView(m, 3, 0, 0, 140, 140)
    ViewActions.dispatch("fit_in_window", model: m)
    #expect(viewNumbers(m) == [1, -980, -980])
}

// MARK: - The current artboard

private func twoBoards() -> [Artboard] {
    [Artboard(id: "a", name: "A", x: 0, y: 0, width: 72, height: 72),
     Artboard(id: "b", name: "B", x: 100, y: 0, width: 36, height: 72)]
}

@Test func fitActiveArtboardFitsThePanelSelectedOne() {
    let m = Model(document: document([], artboards: twoBoards()))
    setView(m, 3, 500, 400, 112, 112)
    m.stateStore.initPanel(artboardsPanelScope, defaults: ["artboards_panel_selection": ["b"]])
    ViewActions.dispatch("fit_active_artboard", model: m)
    #expect(viewNumbers(m) == [1, -62, 20])
}

// MARK: - S1.4: the view a document opens with

@Test func aSmallArtboardOpensCentredAtOne() {
    let m = Model(document: document([], artboards: twoBoards()))
    setView(m, 3, 9, 9, 800, 600)
    m.centerViewOnCurrentArtboard(artboardsPanelSelection: [])
    #expect(viewNumbers(m) == [1, 364, 264])
    m.centerViewOnCurrentArtboard(artboardsPanelSelection: ["b"])
    #expect(viewNumbers(m) == [1, 282, 264], "the current artboard is the selected one")
}

@Test func anArtboardFitsWithNoMargin() {
    // B12: exactly the viewport's size fits; one unit more does not.
    let exact = Model(document: document([], artboards: [Artboard(id: "a", width: 800, height: 600)]))
    setView(exact, 1, 0, 0, 800, 600)
    exact.centerViewOnCurrentArtboard(artboardsPanelSelection: [])
    #expect(viewNumbers(exact) == [1, 0, 0])

    let over = Model(document: document([], artboards: [Artboard(id: "a", width: 801, height: 600)]))
    setView(over, 1, 0, 0, 800, 600)
    over.centerViewOnCurrentArtboard(artboardsPanelSelection: [])
    let fit = Model(document: over.document)
    setView(fit, 1, 0, 0, 800, 600)
    ViewActions.dispatch("fit_active_artboard", model: fit)
    #expect(viewNumbers(over) == viewNumbers(fit))
    #expect(over.zoomLevel < 1)
}

@Test func openingWaitsForAMeasuredViewportAndAnArtboard() {
    let m = Model(document: document([], artboards: twoBoards()))
    setView(m, 1, 0, 0, 800, 0)
    m.centerViewOnCurrentArtboard(artboardsPanelSelection: [])
    #expect(viewNumbers(m) == [1, 0, 0])
    let none = Model(document: document([]))
    setView(none, 1, 0, 0, 800, 600)
    none.centerViewOnCurrentArtboard(artboardsPanelSelection: [])
    #expect(viewNumbers(none) == [1, 0, 0])
}

/// Draw `model` in a canvas of w x h, which is how a canvas reports its size.
/// False when this environment cannot render off screen.
@MainActor private func reportSize(_ model: Model, _ w: Int, _ h: Int) -> Bool {
    let view = CanvasNSView()
    view.frame = NSRect(x: 0, y: 0, width: w, height: h)
    view.document = model.document
    view.controller = Controller(model: model)
    guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return false }
    view.cacheDisplay(in: view.bounds, to: rep)
    return model.viewportW == Double(w) && model.viewportH == Double(h)
}

@MainActor @Test func theOpeningViewIsTakenAtTheCanvasesFirstReportOnly() {
    // O1 to O3. The kept call in `addCanvas` runs before the canvas has a size.
    let ws = WorkspaceState()
    let m = Model(document: document([], artboards: twoBoards()))
    ws.addCanvas(m)
    guard reportSize(m, 500, 400) else {
        Issue.record("offscreen render unavailable in this environment")
        return
    }
    #expect(viewNumbers(m) == [1, 214, 164], "S1.4 from the size reported, not the default one")
    // A later size, or another canvas on the same document (a tab brought
    // back to the front), keeps the document's view.
    setView(m, 2, 10, 20, 500, 400)
    #expect(reportSize(m, 700, 300))
    #expect(viewNumbers(m) == [2, 10, 20])

    let big = Model(document: document([], artboards: [Artboard(id: "a", width: 612, height: 792)]))
    ws.addCanvas(big)
    #expect(reportSize(big, 500, 400))
    let fit = Model(document: big.document)
    setView(fit, 1, 0, 0, 500, 400)
    ViewActions.dispatch("fit_active_artboard", model: fit)
    #expect(viewNumbers(big) == viewNumbers(fit))
    #expect(viewNumbers(m) == [2, 10, 20], "each document keeps its own view")
}

// MARK: - S1.5

@Test func noViewActionTouchesTheHistory() {
    let m = Model(document: document([], artboards: twoBoards()))
    let controller = Controller(model: m)
    controller.addElement(.rect(Rect(x: 0, y: 0, width: 10, height: 10)))
    controller.addElement(.rect(Rect(x: 20, y: 0, width: 10, height: 10)))
    m.undo()
    let before = m.document
    setView(m, 2, 5, 5, 800, 600)
    for name in ViewActions.names { ViewActions.dispatch(name, model: m) }
    #expect(m.document == before)
    #expect(m.canRedo, "a view change leaves redo standing")
    m.redo()
    #expect(m.document.layers[0].children.count == 2)
}
