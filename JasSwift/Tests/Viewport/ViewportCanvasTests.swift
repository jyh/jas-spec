import AppKit
import Foundation
import Testing
@testable import JasLib

// S3 and S4 of spec_inputs/VIEWPORT-interaction-spec.md: the Hand tool, Space,
// the wheel, the chords and the cursors, driven through the canvas's own event
// handlers. No test here drags with the Zoom tool (those read the process-wide
// preference store; see ViewportZoomToolTests.swift).

/// A canvas with a document, a tool binding like the app's, and event makers.
@MainActor final class CanvasRig {
    let model: Model
    let view = CanvasNSView()
    var tool: Tool

    init(_ tool: Tool, document: Document = Document.newEmptyDocument()) {
        self.tool = tool
        model = Model(document: document)
        setView(model, 2.5, -140, -65, 900, 640)
        view.document = model.document
        view.controller = Controller(model: model)
        view.currentTool = tool
        view.onToolRead = { [unowned self] in self.tool }
        view.onToolChange = { [unowned self] in self.tool = $0 }
    }

    func key(_ type: NSEvent.EventType, _ chars: String, code: UInt16,
             _ flags: NSEvent.ModifierFlags = [], isRepeat: Bool = false) {
        let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: 0,
                                 windowNumber: 0, context: nil, characters: chars,
                                 charactersIgnoringModifiers: chars, isARepeat: isRepeat, keyCode: code)!
        switch type {
        case .keyDown: view.keyDown(with: e)
        case .keyUp: view.keyUp(with: e)
        default: view.flagsChanged(with: e)
        }
    }
    func spaceDown(isRepeat: Bool = false) { key(.keyDown, " ", code: 49, isRepeat: isRepeat) }
    func spaceUp() { key(.keyUp, " ", code: 49) }
    func alt(_ down: Bool) { key(.flagsChanged, "", code: 58, down ? [.option] : []) }

    func mouse(_ type: NSEvent.EventType, _ x: Double, _ y: Double, _ flags: NSEvent.ModifierFlags = []) {
        let e = NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: y), modifierFlags: flags,
                                   timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0,
                                   clickCount: 1, pressure: 1)!
        switch type {
        case .leftMouseDown: view.mouseDown(with: e)
        case .leftMouseDragged: view.mouseDragged(with: e)
        case .leftMouseUp: view.mouseUp(with: e)
        default: view.mouseMoved(with: e)
        }
    }

    /// The pan a drag between two window points makes, in canvas pixels.
    func travel(_ a: NSPoint, _ b: NSPoint) -> (Double, Double) {
        let p = view.convert(a, from: nil), q = view.convert(b, from: nil)
        return (Double(q.x - p.x), Double(q.y - p.y))
    }
}

// MARK: - S3: the Hand tool (8 events)

@Test func viewportHandEventsHold() throws {
    let cases = try ViewportCases.load("viewport_hand_gestures.json")
    #expect(cases.count == 8)
    for tc in cases {
        try ViewportCases.check(tc, try ViewportCases.runGesture(tc), goldens: "gestures", exact: true)
    }
}

// MARK: - S3.4: Space

@MainActor @Test func spaceBorrowsTheHandAndGivesTheToolBack() {
    let rig = CanvasRig(.selection)
    rig.spaceDown()
    #expect(rig.tool == .hand && rig.view.currentTool == .hand)
    #expect(rig.view.viewportCursor == .openHand)
    #expect(rig.model.toolRequest?.id == "hand", "the toolbar is told")
    rig.spaceDown(isRepeat: true)
    #expect(rig.tool == .hand)
    rig.spaceUp()
    #expect(rig.tool == .selection && rig.view.currentTool == .selection)
    #expect(rig.model.toolRequest?.id == "selection")
}

@MainActor @Test func spaceWithTheHandActiveRestoresNothing() {
    let rig = CanvasRig(.hand)
    rig.spaceDown()
    #expect(rig.tool == .hand)
    rig.spaceUp()
    #expect(rig.tool == .hand)
    #expect(rig.model.toolRequest == nil)
}

@MainActor @Test func aToolLetterDoesNothingWhileSpaceIsHeld() {
    let rig = CanvasRig(.selection)
    rig.spaceDown()
    rig.key(.keyDown, "z", code: 6)
    #expect(rig.model.toolRequest?.id == "hand")
    rig.spaceUp()
    #expect(rig.tool == .selection && rig.model.toolRequest?.id == "selection")
    rig.key(.keyDown, "z", code: 6)
    #expect(rig.model.toolRequest?.id == "zoom", "the control: Z works once Space is up")
}

@MainActor @Test func spaceReleasedDuringTheDragWaitsForTheRelease() {
    let rig = CanvasRig(.selection)
    rig.spaceDown()
    rig.mouse(.leftMouseDown, 10, 10)
    #expect(rig.view.viewportCursor == .closedHand)
    rig.mouse(.leftMouseDragged, 40, 25)
    rig.spaceUp()
    #expect(rig.tool == .hand, "the drag goes on")
    rig.mouse(.leftMouseDragged, 60, 30)
    rig.mouse(.leftMouseUp, 60, 30)
    #expect(rig.tool == .selection)
    let (dx, dy) = rig.travel(NSPoint(x: 10, y: 10), NSPoint(x: 60, y: 30))
    #expect(viewNumbers(rig.model) == [2.5, -140 + dx, -65 + dy], "the pan is kept")
}

@MainActor @Test func spacePressedAgainBeforeTheReleaseKeepsTheHand() {
    let rig = CanvasRig(.selection)
    rig.spaceDown()
    rig.mouse(.leftMouseDown, 10, 10)
    rig.spaceUp()
    rig.spaceDown()
    rig.mouse(.leftMouseUp, 10, 10)
    #expect(rig.tool == .hand)
    rig.spaceUp()
    #expect(rig.tool == .selection)
}

@MainActor @Test func losingTheKeyboardGivesTheToolBack() {
    let rig = CanvasRig(.selection)
    rig.spaceDown()
    NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: nil)
    #expect(rig.tool == .selection)
    // B15, chosen: a Space still held when the keyboard comes back only
    // repeats, and a repeat borrows nothing.
    rig.spaceDown(isRepeat: true)
    #expect(rig.tool == .selection)
    rig.spaceUp()
    rig.spaceDown()
    #expect(rig.tool == .hand, "a new press borrows again")
    _ = rig.view.resignFirstResponder()
    #expect(rig.tool == .selection, "another view took the keyboard")
}

@MainActor @Test func spaceDuringAnotherToolsDragIsIgnored() {
    // B13, chosen: the drag keeps its tool, and that hold of Space does nothing.
    let rig = CanvasRig(.rect)
    rig.mouse(.leftMouseDown, 10, 10)
    rig.spaceDown()
    #expect(rig.tool == .rect)
    rig.mouse(.leftMouseUp, 10, 10)
    rig.spaceDown(isRepeat: true)
    #expect(rig.tool == .rect)
    rig.spaceUp()
    #expect(rig.tool == .rect)
}

@MainActor @Test func aTextFieldTakesSpaceAndLetsAViewChordThrough() throws {
    // P4 and C6, with the Type tool's in-place editor holding the keyboard.
    let rig = CanvasRig(.typeTool)
    rig.mouse(.leftMouseDown, 200, 200)
    rig.mouse(.leftMouseUp, 200, 200)
    try #require(rig.view.activeTool.capturesKeyboard())
    let session = try #require(rig.model.currentEditSession)
    let before = session.content
    rig.spaceDown()
    #expect(rig.tool == .typeTool)
    #expect(session.content.count == before.count + 1 && session.content.contains(" "))
    let typed = session.content
    rig.key(.keyDown, "0", code: 29, [.command])
    #expect(rig.model.zoomLevel == 600.0 / 792.0, "fit_active_artboard ran")
    #expect(session.content == typed && rig.view.activeTool.capturesKeyboard())
}

// MARK: - S4.1: the wheel

@MainActor @Test func theWheelPansAndNeverZoomsWithoutAlt() {
    let rig = CanvasRig(.rect)
    let at = NSPoint(x: 300, y: 200)
    for flags: NSEvent.ModifierFlags in [[], [.control]] {
        setView(rig.model, 2.5, -140, -65, 900, 640)
        rig.view.wheelMoved(deltaY: 1, precise: false, flags: flags, at: at)
        #expect(rig.model.zoomLevel == 2.5 && rig.model.viewOffsetX == -140)
        #expect(rig.model.viewOffsetY > -65, "up moves the content down")
        rig.view.wheelMoved(deltaY: -1, precise: false, flags: flags, at: at)
        #expect(rig.model.viewOffsetY == -65)
    }
    rig.view.wheelMoved(deltaY: 1, precise: false, flags: [.command], at: at)
    #expect(rig.model.zoomLevel == 2.5 && rig.model.viewOffsetY == -65)
    #expect(rig.model.viewOffsetX > -140, "up moves the content right")
}

@MainActor @Test func altAndTheWheelStepTheZoomAtTheCursor() {
    let rig = CanvasRig(.rect)
    let at = NSPoint(x: 300, y: 200)
    rig.view.wheelMoved(deltaY: 3, precise: false, flags: [.option], at: at)
    #expect(viewNumbers(rig.model) == [3, -228, -118], "one step a notch, however many lines it reports")
    setView(rig.model, 2.5, -140, -65, 900, 640)
    rig.view.wheelMoved(deltaY: -1, precise: false, flags: [.option], at: at)
    #expect(viewNumbers(rig.model) == [2.0833333333333335, -66.66666666666669, -20.833333333333343])
}

@MainActor @Test func aTrackpadsPointsAddUpToOneNotch() {
    let rig = CanvasRig(.rect)
    let at = NSPoint(x: 300, y: 200)
    for _ in 0..<3 { rig.view.wheelMoved(deltaY: 10, precise: true, flags: [.option], at: at) }
    #expect(rig.model.zoomLevel == 2.5)
    rig.view.wheelMoved(deltaY: 10, precise: true, flags: [.option], at: at)
    #expect(rig.model.zoomLevel == 3)
}

// MARK: - S4.2: the chords and the menu

@MainActor @Test func theFiveChordsRunTheirActionsWithNoAnchor() {
    let chords: [(String, UInt16, NSEvent.ModifierFlags, String)] = [
        ("=", 24, [.command], "zoom_in"), ("-", 27, [.command], "zoom_out"),
        ("1", 18, [.command], "zoom_to_actual_size"), ("0", 29, [.command], "fit_active_artboard"),
        ("0", 29, [.command, .option], "fit_all_artboards"),
    ]
    let boards = [Artboard(id: "a", width: 72, height: 72), Artboard(id: "b", x: 200, width: 72, height: 72)]
    let doc = Document(layers: [Layer(children: [])], selectedLayer: 0, selection: [], artboards: boards)
    for (chars, code, flags, action) in chords {
        let rig = CanvasRig(.selection, document: doc)
        rig.key(.keyDown, chars, code: code, flags)
        let want = Model(document: doc)
        setView(want, 2.5, -140, -65, 900, 640)
        ViewActions.dispatch(action, model: want)
        #expect(viewNumbers(rig.model) == viewNumbers(want), "\(action)")
        #expect(viewNumbers(rig.model) != [2.5, -140, -65], "\(action) moved the view")
        #expect(rig.tool == .selection && rig.model.toolRequest == nil, "\(action) keeps the tool")
    }
}

@MainActor @Test func theLettersPickTheTwoTools() {
    let rig = CanvasRig(.selection)
    rig.key(.keyDown, "h", code: 4)
    #expect(rig.model.toolRequest?.id == "hand")
    rig.key(.keyDown, "z", code: 6)
    #expect(rig.model.toolRequest?.id == "zoom")
}

@Test func theViewMenuListsTheSixActionsInOrder() {
    let entries = menuBarModel().first { $0.label == "&View" }?.entries ?? []
    let rows = entries.compactMap { entry -> [String]? in
        guard case .action(let label, let action, _, let shortcut, _, _) = entry else { return nil }
        return [stripMnemonic(label), action, shortcut]
    }
    #expect(rows == [
        ["Zoom In", "zoom_in", "Ctrl+="], ["Zoom Out", "zoom_out", "Ctrl+-"],
        ["Actual Size", "zoom_to_actual_size", "Ctrl+1"],
        ["Fit Artboard in Window", "fit_active_artboard", "Ctrl+0"],
        ["Fit All in Window", "fit_all_artboards", "Ctrl+Alt+0"],
        ["Fit in Window", "fit_in_window", ""],
    ])
}

// MARK: - S4.4: the cursors

@MainActor @Test func altFlipsTheZoomCursorWithTheMouseStill() {
    let rig = CanvasRig(.zoom)
    rig.mouse(.mouseMoved, 300, 200)
    #expect(rig.view.viewportCursor == .zoomIn(greyed: false))
    rig.alt(true)
    #expect(rig.view.viewportCursor == .zoomOut(greyed: false))
    rig.alt(false)
    #expect(rig.view.viewportCursor == .zoomIn(greyed: false))
}

@MainActor @Test func theZoomCursorIsGreyedAtTheLimitItFaces() {
    let rig = CanvasRig(.zoom)
    rig.mouse(.mouseMoved, 300, 200)
    rig.model.zoomLevel = 64
    #expect(rig.view.viewportCursor == .zoomIn(greyed: true))
    rig.alt(true)
    #expect(rig.view.viewportCursor == .zoomOut(greyed: false))
    rig.model.zoomLevel = 0.1
    #expect(rig.view.viewportCursor == .zoomOut(greyed: true))
}

@MainActor @Test func theHandClosesFromPressToRelease() {
    let rig = CanvasRig(.hand)
    #expect(rig.view.viewportCursor == .openHand)
    rig.mouse(.leftMouseDown, 10, 10)
    #expect(rig.view.viewportCursor == .closedHand)
    rig.mouse(.leftMouseUp, 10, 10)
    #expect(rig.view.viewportCursor == .openHand)
    let other = CanvasRig(.rect)
    #expect(other.view.viewportCursor == nil, "no other tool has one")
}
