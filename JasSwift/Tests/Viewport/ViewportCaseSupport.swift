import Foundation
import Testing
@testable import JasLib

/// Loads and runs the cases of `spec_inputs/cases/` (the viewport interaction
/// spec's section 9), in its two forms: an action case and a gesture case. The
/// kept corpus runners do not apply a case's `preferences`, so these do.
enum ViewportCases {
    static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    static func text(_ relative: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)
    }

    static func load(_ file: String) throws -> [[String: Any]] {
        let data = Data(try text("spec_inputs/cases/\(file)").utf8)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [[String: Any]])
    }

    /// The case's document at its seeded view; (1, 0, 0) in 800 x 600 when the
    /// case gives no `view` (section 9).
    static func model(_ tc: [String: Any]) throws -> Model {
        let file = try #require(tc["setup_svg"] as? String)
        let model = Model(document: svgToDocument(try text("test_fixtures/svg/\(file)")))
        let view = tc["view"] as? [String: Any] ?? [:]
        func num(_ key: String, _ fallback: Double) -> Double {
            (view[key] as? NSNumber)?.doubleValue ?? fallback
        }
        model.zoomLevel = num("zoom_level", 1)
        model.viewOffsetX = num("view_offset_x", 0)
        model.viewOffsetY = num("view_offset_y", 0)
        model.viewportW = num("viewport_w", 800)
        model.viewportH = num("viewport_h", 600)
        return model
    }

    static func toolContext(_ model: Model) -> ToolContext {
        ToolContext(
            model: model, controller: Controller(model: model),
            hitTestSelection: { _ in false }, hitTestHandle: { _ in nil },
            hitTestText: { _ in nil }, hitTestPathCurve: { _, _ in nil },
            requestUpdate: {}, drawElementOverlay: { _, _, _ in })
    }

    static func runAction(_ tc: [String: Any]) throws -> Model {
        let model = try Self.model(tc)
        let steps = try #require(tc["actions"] as? [[String: Any]])
        for step in steps {
            let action = try #require(step["action"] as? String)
            LayersPanel.dispatchYamlAction(action, model: model,
                                           params: step["params"] as? [String: Any] ?? [:])
        }
        return model
    }

    /// Deliver a gesture case's events exactly as listed. A case with
    /// `preferences` writes the PROCESS-WIDE override store, so only the
    /// serialized suite that owns the store (`PreferenceWriteTests`) may run
    /// one; the store is left empty.
    static func runGesture(_ tc: [String: Any]) throws -> Model {
        let model = try Self.model(tc)
        if let prefs = tc["preferences"] as? [String: Any] {
            let data = try JSONSerialization.data(withJSONObject: prefs)
            Preferences.importOverrides(String(data: data, encoding: .utf8))
        }
        defer { if tc["preferences"] != nil { Preferences.importOverrides(nil) } }

        let ws = try #require(WorkspaceData.load())
        let toolId = try #require(tc["tool"] as? String)
        let tool = try #require(loadYamlTool(toolId, in: ws))
        let ctx = toolContext(model)
        tool.activate(ctx)
        let events = try #require(tc["events"] as? [[String: Any]])
        for ev in events {
            let shift = ev["shift"] as? Bool ?? false, alt = ev["alt"] as? Bool ?? false
            let x = (ev["x"] as? NSNumber)?.doubleValue ?? 0
            let y = (ev["y"] as? NSNumber)?.doubleValue ?? 0
            switch ev["kind"] as? String {
            case "press": tool.onPress(ctx, x: x, y: y, shift: shift, alt: alt)
            case "move":
                tool.onMove(ctx, x: x, y: y, shift: shift, alt: alt,
                            dragging: ev["dragging"] as? Bool ?? false)
            case "release": tool.onRelease(ctx, x: x, y: y, shift: shift, alt: alt)
            case "key":
                let key = try #require(ev["key"] as? String)
                _ = tool.onKeyEvent(ctx, key, KeyMods(shift: shift, alt: alt))
            default: Issue.record("unknown event \(ev)")
            }
        }
        return model
    }

    /// Section 10's comparison: each number within 1e-9 x max(1, |predicted|),
    /// or identical when `exact` (everything but the scrubby exponential); the
    /// document unchanged; and S1.5: nothing in the undo history.
    static func check(_ tc: [String: Any], _ model: Model, goldens: String, exact: Bool) throws {
        let name = tc["name"] as? String ?? "?"
        let want = try #require(tc["expected_view"] as? [String: NSNumber])
        let got = ["zoom_level": model.zoomLevel, "view_offset_x": model.viewOffsetX,
                   "view_offset_y": model.viewOffsetY]
        #expect(want.count == 3, "\(name): the case pins the whole view")
        for (key, value) in got {
            let predicted = try #require(want[key]).doubleValue
            let slack = exact ? 0 : 1e-9 * max(1, abs(predicted))
            #expect(abs(value - predicted) <= slack, "\(name): \(key) is \(value), predicted \(predicted)")
        }
        let file = try #require(tc["expected_json"] as? String)
        let golden = try text("test_fixtures/\(goldens)/\(file)")
        #expect(documentToTestJson(model.document)
                == golden.trimmingCharacters(in: .whitespacesAndNewlines), "\(name): the document changed")
        #expect(!model.canUndo && !model.canRedo && !model.isModified, "\(name): the history moved")
    }
}

/// The view as one comparable value, for the hand-written tests.
func viewNumbers(_ m: Model) -> [Double] { [m.zoomLevel, m.viewOffsetX, m.viewOffsetY] }

func setView(_ m: Model, _ z: Double, _ px: Double, _ py: Double, _ vw: Double, _ vh: Double) {
    (m.zoomLevel, m.viewOffsetX, m.viewOffsetY, m.viewportW, m.viewportH) = (z, px, py, vw, vh)
}
