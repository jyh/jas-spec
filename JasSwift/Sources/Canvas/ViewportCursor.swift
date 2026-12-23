import AppKit

/// The cursor of the Zoom and Hand tools (viewport spec S4.4), as a value: the
/// canvas asks for it after every event and shows it when it changes.
enum ViewportCursor: Equatable {
    case zoomIn(greyed: Bool)
    case zoomOut(greyed: Bool)
    /// The Zoom tool's marquee drag, past 4 px.
    case marquee
    case openHand
    case closedHand

    /// The Zoom tool's cursor from its state. `moved` is its 4 px latch.
    static func zoom(mode: String, moved: Bool, altHeld: Bool, level: Double) -> ViewportCursor {
        if mode == "dragging" && moved && !scrubbyZoom { return .marquee }
        return altHeld
            ? .zoomOut(greyed: level <= readPrefNumber("min_zoom", default: 0.1))
            : .zoomIn(greyed: level >= readPrefNumber("max_zoom", default: 64))
    }

    private static var scrubbyZoom: Bool {
        (Preferences.current()?["viewport"] as? [String: Any])?["scrubby_zoom"] as? Bool ?? true
    }

    var cursor: NSCursor {
        switch self {
        case .zoomIn(let greyed): return greyed ? Self.plusGreyed : Self.plus
        case .zoomOut(let greyed): return greyed ? Self.minusGreyed : Self.minus
        case .marquee: return .crosshair
        case .openHand: return .openHand
        case .closedHand: return .closedHand
        }
    }

    private static let plus = magnifier(plus: true, greyed: false)
    private static let plusGreyed = magnifier(plus: true, greyed: true)
    private static let minus = magnifier(plus: false, greyed: false)
    private static let minusGreyed = magnifier(plus: false, greyed: true)

    /// A magnifying glass with a plus or a minus, its hot spot the lens's
    /// centre. A white edge keeps it readable on dark artwork.
    private static func magnifier(plus: Bool, greyed: Bool) -> NSCursor {
        let image = NSImage(size: NSSize(width: 24, height: 24), flipped: true) { _ in
            let lens = NSBezierPath(ovalIn: NSRect(x: 3, y: 3, width: 14, height: 14))
            let lines = NSBezierPath()
            lines.move(to: NSPoint(x: 15, y: 15))
            lines.line(to: NSPoint(x: 21, y: 21))
            lines.move(to: NSPoint(x: 7, y: 10))
            lines.line(to: NSPoint(x: 13, y: 10))
            if plus {
                lines.move(to: NSPoint(x: 10, y: 7))
                lines.line(to: NSPoint(x: 10, y: 13))
            }
            NSColor.white.withAlphaComponent(0.8).setFill()
            lens.fill()
            for (colour, width) in [(NSColor.white, 3.5), (greyed ? NSColor.lightGray : NSColor.black, 1.5)] {
                colour.setStroke()
                for path in [lens, lines] {
                    path.lineWidth = width
                    path.stroke()
                }
            }
            return true
        }
        return NSCursor(image: image, hotSpot: NSPoint(x: 10, y: 10))
    }
}
