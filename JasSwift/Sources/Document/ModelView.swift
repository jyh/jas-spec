import Foundation

// The view of the canvas: S1 of spec_inputs/VIEWPORT-interaction-spec.md. The
// two primitives (ZOOM-APPLY and FIT-RECT) and what the `doc.zoom.*` and
// `doc.pan.apply` effects write. The formulas keep the spec's order of
// arithmetic: the shared cases compare the doubles exactly.

/// A zoom level and the document origin's screen position.
struct ViewTriple: Equatable {
    var zoom: Double
    var offsetX: Double
    var offsetY: Double

    /// This view at level `newZoom`, with the document point under the screen
    /// point (ax, ay) held where it is.
    func holding(_ ax: Double, _ ay: Double, at newZoom: Double) -> ViewTriple {
        let docX = (ax - offsetX) / zoom
        let docY = (ay - offsetY) / zoom
        return ViewTriple(zoom: newZoom, offsetX: ax - docX * newZoom, offsetY: ay - docY * newZoom)
    }

    /// ZOOM-APPLY: the pan comes from the level actually applied, so a clamp
    /// does not make the view jump.
    func zoomed(by factor: Double, about ax: Double, _ ay: Double) -> ViewTriple {
        holding(ax, ay, at: clampZoom(zoom * factor))
    }
}

/// `v` held inside `preferences.viewport`'s min_zoom and max_zoom.
func clampZoom(_ v: Double) -> Double {
    min(max(v, readPrefNumber("min_zoom", default: 0.1)), readPrefNumber("max_zoom", default: 64))
}

extension Model {
    var viewTriple: ViewTriple {
        get { ViewTriple(zoom: zoomLevel, offsetX: viewOffsetX, offsetY: viewOffsetY) }
        // `@Published` announces every assignment, equal or not, and each one
        // re-renders every panel that observes the model.
        set {
            if zoomLevel != newValue.zoom { zoomLevel = newValue.zoom }
            if viewOffsetX != newValue.offsetX { viewOffsetX = newValue.offsetX }
            if viewOffsetY != newValue.offsetY { viewOffsetY = newValue.offsetY }
        }
    }

    /// Both sides of the viewport are known. One side at 0 is unmeasured.
    var viewportIsMeasured: Bool { viewportW > 0 && viewportH > 0 }

    /// `zoom_in` / `zoom_out`. An absent anchor coordinate falls back on its
    /// own axis: the viewport's centre, or, when that side is 0, the origin's
    /// screen position, which leaves that offset unchanged (B1, B3).
    func zoomView(by factor: Double, anchorX: Double?, anchorY: Double?) {
        let ax = anchorX ?? (viewportW > 0 ? viewportW / 2 : viewOffsetX)
        let ay = anchorY ?? (viewportH > 0 ? viewportH / 2 : viewOffsetY)
        viewTriple = viewTriple.zoomed(by: factor, about: ax, ay)
    }

    /// `zoom_to_actual_size`: set the level about the viewport's centre;
    /// unmeasured, the level alone.
    func setViewLevel(_ level: Double) {
        guard viewportIsMeasured else {
            zoomLevel = level
            return
        }
        viewTriple = viewTriple.holding(viewportW / 2, viewportH / 2, at: clampZoom(level))
    }

    /// FIT-RECT: centre the document rectangle in the viewport at the largest
    /// level that fits it inside `margin`. Nothing changes for an empty
    /// rectangle, an unmeasured viewport (B5), or one with no room inside the
    /// margins (B4).
    func fitView(_ rect: BBox, margin: Double) {
        let roomW = viewportW - 2 * margin
        let roomH = viewportH - 2 * margin
        guard rect.width > 0, rect.height > 0, viewportIsMeasured, roomW > 0, roomH > 0 else { return }
        let z = clampZoom(min(roomW / rect.width, roomH / rect.height))
        viewTriple = ViewTriple(zoom: z,
                                offsetX: viewportW / 2 - (rect.x + rect.width / 2) * z,
                                offsetY: viewportH / 2 - (rect.y + rect.height / 2) * z)
    }

    /// `fit_in_window`. A document with nothing in it, or whose box has no
    /// width or no height (B16), goes to level 1 with its origin centred.
    func fitViewToElements(margin: Double) {
        guard viewportIsMeasured else { return }
        if let box = paintedBounds(document, IdIndexResolver(index: idIndex)),
           box.width > 0, box.height > 0 {
            fitView(box, margin: margin)
        } else {
            viewTriple = ViewTriple(zoom: 1, offsetX: viewportW / 2, offsetY: viewportH / 2)
        }
    }

    /// `fit_all_artboards`: the smallest rectangle holding every artboard.
    func fitViewToAllArtboards(margin: Double) {
        let boards = document.artboards
        guard let x0 = boards.map(\.x).min(), let y0 = boards.map(\.y).min(),
              let x1 = boards.map({ $0.x + $0.width }).max(),
              let y1 = boards.map({ $0.y + $0.height }).max() else { return }
        fitView((x0, y0, x1 - x0, y1 - y0), margin: margin)
    }

    /// The Zoom tool's marquee, two opposite corners on screen (S2.6). Under
    /// 10 px on either side it does nothing (B9).
    func fitViewToMarquee(_ ax: Double, _ ay: Double, _ bx: Double, _ by: Double) {
        let w = abs(bx - ax), h = abs(by - ay)
        guard w >= 10, h >= 10 else { return }
        let v = viewTriple
        fitView(((min(ax, bx) - v.offsetX) / v.zoom, (min(ay, by) - v.offsetY) / v.zoom,
                 w / v.zoom, h / v.zoom), margin: 0)
    }
}

/// The document-space box of everything `doc` paints, or nil when it paints
/// nothing. Not `Document.bounds`: that ignores every transform, reads a
/// symbol instance as a point at the origin, and counts an empty layer as one.
private func paintedBounds(_ doc: Document, _ resolver: ElementResolver) -> BBox? {
    var union: BBox?
    func add(_ b: BBox) {
        guard let u = union else { union = b; return }
        let x0 = min(u.x, b.x), y0 = min(u.y, b.y)
        let x1 = max(u.x + u.width, b.x + b.width), y1 = max(u.y + u.height, b.y + b.height)
        union = (x0, y0, x1 - x0, y1 - y0)
    }
    func compose(_ outer: Transform?, _ inner: Transform?) -> Transform? {
        guard let outer, let inner else { return outer ?? inner }
        return outer.multiply(inner)
    }
    func walk(_ e: Element, _ outer: Transform?) {
        let frame = compose(outer, e.transform)
        switch e {
        case .group(let g): g.children.forEach { walk($0, frame) }
        case .layer(let l): l.children.forEach { walk($0, frame) }
        case .live(.transformed(let t)):
            // As the canvas draws it: Scale Strokes off keeps the authored
            // stroke width, so the matrix goes into the coordinates.
            if t.scaleStrokes {
                walk(t.child, compose(frame, t.matrix))
            } else {
                walk(mapElementGeometry(t.child, t.matrix), frame)
            }
        default:
            guard let b = paintedLeafBounds(e, resolver) else { return }
            add(frame.map { aabbThrough(b, $0) } ?? b)
        }
    }
    for layer in doc.layers { walk(.layer(layer), nil) }
    return union
}

/// One leaf's box in its own space: its geometry, with half its stroke's width
/// on every side (B17).
private func paintedLeafBounds(_ e: Element, _ resolver: ElementResolver) -> BBox? {
    switch e {
    case .text, .textPath: return e.bounds
    case .polyline(let v) where v.points.isEmpty: return nil
    case .polygon(let v) where v.points.isEmpty: return nil
    case .path(let v) where v.d.isEmpty: return nil
    default: break
    }
    guard let b = resolvedGeometricBounds(e, resolver) else { return nil }
    guard let width = e.stroke?.width else { return b }
    return (b.x - width / 2, b.y - width / 2, b.width + width, b.height + width)
}
