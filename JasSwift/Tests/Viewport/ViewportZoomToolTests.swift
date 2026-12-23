import AppKit
import Foundation
import Testing
@testable import JasLib

// S2 of spec_inputs/VIEWPORT-interaction-spec.md: the Zoom tool.
//
// In `PreferenceWriteTests`, which is `.serialized` and owns the process-wide
// override store: a Zoom drag reads `scrubby_zoom` from it, and the marquee
// cases switch it. Every test here leaves the store empty.
extension PreferenceWriteTests {

    // MARK: Section 9, S2 (18), the cancels (3) and the marquee (12)

    @Test func viewportZoomEventsHold() throws {
        let cases = try ViewportCases.load("viewport_zoom_gestures.json")
        #expect(cases.count == 18)
        for tc in cases {
            try ViewportCases.check(tc, try ViewportCases.runGesture(tc), goldens: "gestures", exact: false)
        }
    }

    @Test func viewportCancelEventsHold() throws {
        let cases = try ViewportCases.load("viewport_key_gestures.json")
        #expect(cases.count == 3)
        for tc in cases {
            try ViewportCases.check(tc, try ViewportCases.runGesture(tc), goldens: "gestures", exact: true)
        }
    }

    @Test func viewportMarqueeEventsHold() throws {
        let cases = try ViewportCases.load("viewport_marquee_gestures.json")
        #expect(cases.count == 12)
        for tc in cases {
            try ViewportCases.check(tc, try ViewportCases.runGesture(tc), goldens: "gestures", exact: true)
        }
        #expect(Preferences.exportOverrides() == "{}", "the store is left empty")
    }

    // MARK: What no event reads

    private func zoomRig() throws -> (YamlTool, ToolContext, Model) {
        let model = Model()
        setView(model, 2.5, -140, -65, 900, 640)
        let ws = try #require(WorkspaceData.load())
        let tool = try #require(loadYamlTool("zoom", in: ws))
        let ctx = ViewportCases.toolContext(model)
        tool.activate(ctx)
        return (tool, ctx, model)
    }

    @Test func aMarqueeOnAnUnmeasuredViewportChangesNothing() throws {
        Preferences.importOverrides(#"{"viewport.scrubby_zoom": false}"#)
        defer { Preferences.importOverrides(nil) }
        let (tool, ctx, model) = try zoomRig()
        model.viewportH = 0
        tool.onPress(ctx, x: 100, y: 100, shift: false, alt: false)
        tool.onMove(ctx, x: 300, y: 250, shift: false, alt: false, dragging: true)
        tool.onRelease(ctx, x: 300, y: 250, shift: false, alt: false)
        #expect(viewNumbers(model) == [2.5, -140, -65])
    }

    @Test func anEscapedMarqueeChangesNothing() throws {
        Preferences.importOverrides(#"{"viewport.scrubby_zoom": false}"#)
        defer { Preferences.importOverrides(nil) }
        let (tool, ctx, model) = try zoomRig()
        tool.onPress(ctx, x: 100, y: 100, shift: false, alt: false)
        tool.onMove(ctx, x: 300, y: 250, shift: false, alt: false, dragging: true)
        _ = tool.onKeyEvent(ctx, "Escape", KeyMods())
        tool.onRelease(ctx, x: 300, y: 250, shift: false, alt: false)
        #expect(viewNumbers(model) == [2.5, -140, -65])
    }

    @Test func lettingGoOfAltMidDragFlipsAboutThePressLevel() throws {
        // S2.4: Alt from before the press and held zooms in to the right; the
        // next move without Alt is on the other side of the press-time level.
        let (tool, ctx, model) = try zoomRig()
        tool.onPress(ctx, x: 300, y: 200, shift: false, alt: true)
        tool.onMove(ctx, x: 400, y: 200, shift: false, alt: true, dragging: true)
        #expect(model.zoomLevel > 2.5)
        tool.onMove(ctx, x: 401, y: 200, shift: false, alt: false, dragging: true)
        #expect(model.zoomLevel < 2.5)
    }

    // MARK: S4.4: the cursor through a drag

    @MainActor @Test func theZoomCursorThroughAScrubbyDragIsTheIdleOne() {
        let rig = CanvasRig(.zoom)
        rig.mouse(.leftMouseDown, 300, 200)
        rig.mouse(.leftMouseDragged, 340, 200)
        #expect(rig.view.viewportCursor == .zoomIn(greyed: false))
        rig.mouse(.leftMouseDragged, 341, 200, [.option])
        #expect(rig.view.viewportCursor == .zoomOut(greyed: false))
        rig.mouse(.leftMouseUp, 341, 200)
    }

    @MainActor @Test func theZoomCursorIsACrosshairPastFourPixelsOfAMarquee() {
        Preferences.importOverrides(#"{"viewport.scrubby_zoom": false}"#)
        defer { Preferences.importOverrides(nil) }
        let rig = CanvasRig(.zoom)
        rig.mouse(.leftMouseDown, 300, 200)
        rig.mouse(.leftMouseDragged, 304, 200)
        #expect(rig.view.viewportCursor == .zoomIn(greyed: false))
        rig.mouse(.leftMouseDragged, 305, 200)
        #expect(rig.view.viewportCursor == .marquee)
        rig.mouse(.leftMouseUp, 305, 200)
        #expect(rig.view.viewportCursor == .zoomIn(greyed: false))
    }
}
