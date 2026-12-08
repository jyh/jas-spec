import Foundation

/// Document controller (MVC pattern).
///
/// The Controller provides mutation operations on the Model's document.
/// Since Document is immutable (a struct), mutations produce a new
/// Document that replaces the old one in the Model.

// MARK: - Boolean-result common properties

/// Every field a boolean product carries besides its geometry, kind, fill
/// rule and id (BOOLEAN S1 §4).
///
/// The first block is what a FRESH result (UNION, INTERSECTION, EXCLUDE, a
/// MERGE group) carries BY AGREEMENT: each is carried when every voter has
/// the same value, else it is the new element's default (no name, unlocked,
/// visible, no transform, no mask, no tool origin). `name` is the one
/// exception: only voters that HAVE a name vote. `transform` rides here by
/// unanimity too (S5 §2).
///
/// The second block is the PAINT (fill, stroke — every stroke property —
/// opacity, blend mode), which is never voted on: it is the frontmost
/// operand's (S1 §4), resolved through a group by S4 §1. It travels in the
/// same value so one builder makes every product.
struct BooleanCommon {
    // Carried by agreement.
    var name: String? = nil
    var locked: Bool = false
    var visibility: Visibility = .preview
    var transform: Transform? = nil
    var mask: Mask? = nil
    var toolOrigin: String? = nil
    // Paint.
    var fill: Fill? = nil
    var stroke: Stroke? = nil
    var fillGradient: Gradient? = nil
    var strokeGradient: Gradient? = nil
    var opacity: Double = 1.0
    var blendMode: BlendMode = .normal
    var widthPoints: [StrokeWidthPoint] = []
    var strokeBrush: String? = nil
    var strokeBrushOverrides: String? = nil
}

/// The `jas:tool-origin` tag of a leaf (a Path carries one; nothing else
/// does). Voted on by agreement like every non-paint field (S1 §4).
private func booleanToolOrigin(_ e: Element) -> String? {
    if case .path(let p) = e { return p.toolOrigin }
    return nil
}

/// The paint of `operand` written into `c`: fill and stroke (every stroke
/// property, a path's width profile and brush included) from its paint-source
/// leaf, the composed opacity, and the operand's OWN blend mode (S4 §1: a
/// group keeps its own mode).
private func booleanApplyPaint(_ c: inout BooleanCommon, source: Element, operand: Element) {
    c.fill = source.fill
    c.stroke = source.stroke
    c.fillGradient = source.fillGradient
    c.strokeGradient = source.strokeGradient
    c.opacity = booleanComposedOpacity(operand)
    c.blendMode = operand.blendMode
    if case .path(let p) = source {
        c.widthPoints = p.widthPoints
        c.strokeBrush = p.strokeBrush
        c.strokeBrushOverrides = p.strokeBrushOverrides
    } else {
        c.widthPoints = []
        c.strokeBrush = nil
        c.strokeBrushOverrides = nil
    }
}

/// The fields a product keeps from ONE operand: a leaf survivor's (S1 §4:
/// every field kept) and a DIVIDE fragment's (copied from its designated
/// operand). For a fragment designated by a group, the group answers through
/// its paint-source leaf (S4 §1, §3, A29), with the composed opacity; its own
/// name never rides. (A group SURVIVOR is voted by its members instead:
/// ``booleanMergedCommon``, S4 §3 DRAFT 2.)
private func booleanOwnCommon(_ operand: Element) -> BooleanCommon {
    let src = booleanPaintSource(operand)
    var c = BooleanCommon()
    c.name = src.name
    c.locked = src.isLocked
    c.visibility = src.visibility
    c.transform = src.transform
    c.mask = src.mask
    c.toolOrigin = booleanToolOrigin(src)
    booleanApplyPaint(&c, source: src, operand: operand)
    return c
}

/// Whether an operand, or any leaf under it, carried an id: the condition for
/// a FRESH product to be given a newly minted id (S1 §4, gap A-G2).
private func booleanCarriesId(_ operand: Element) -> Bool {
    operand.id != nil || booleanOperandLeaves(operand).contains { $0.id != nil }
}

private func booleanIsContainer(_ e: Element) -> Bool {
    switch e {
    case .group, .layer: return true
    default: return false
    }
}

/// Build one product from a region in the operands' PARENT coordinates. Its
/// points are the region mapped through the inverse of the transform it
/// carries (S5 §2). One ring and not continuing a path: a Polygon; otherwise
/// an even-odd Path with one closed subpath per ring (S1 §3). With Remove
/// Redundant Points on, each ring is collapsed within Precision (S2 §6).
/// `nil` when nothing is left.
private func booleanProduct(_ region: BoolPolygonSet, _ common: BooleanCommon, id: String?,
                            continuesPath: Bool, options: BooleanOptions) -> Element? {
    var c = common
    var rings = region
    if let t = c.transform {
        if let inv = t.inverse() {
            rings = transformPolygonSet(rings, inv)
        } else {
            c.transform = nil  // a singular transform cannot hold points
        }
    }
    if options.removeRedundantPoints {
        rings = rings.map { collapseCollinearPoints($0, tolerance: options.effectivePrecision) }
            .filter { $0.count >= 3 }
    }
    guard !rings.isEmpty else { return nil }
    if rings.count == 1 && !continuesPath {
        return .polygon(Polygon(
            points: rings[0], fill: c.fill, stroke: c.stroke, opacity: c.opacity,
            transform: c.transform, locked: c.locked, visibility: c.visibility,
            blendMode: c.blendMode, mask: c.mask, fillGradient: c.fillGradient,
            strokeGradient: c.strokeGradient, name: c.name, id: id))
    }
    return .path(Path(
        d: booleanRingsToPathCommands(rings), fill: c.fill, stroke: c.stroke,
        widthPoints: c.widthPoints, opacity: c.opacity, transform: c.transform,
        locked: c.locked, visibility: c.visibility, blendMode: c.blendMode, mask: c.mask,
        fillGradient: c.fillGradient, strokeGradient: c.strokeGradient,
        strokeBrush: c.strokeBrush, strokeBrushOverrides: c.strokeBrushOverrides,
        toolOrigin: c.toolOrigin, name: c.name, id: id,
        fillRule: FillRule(boolResultFillRule)))
}

/// MERGE's "match" (S1 §2): both fills solid colours whose canonical hex
/// (RGB plus normalised alpha) is exactly equal. A gradient, a pattern or no
/// fill never matches, not even itself. Only the fill is compared.
private func booleanFillsMatch(_ a: Element, _ b: Element) -> Bool {
    let sa = booleanPaintSource(a), sb = booleanPaintSource(b)
    guard let fa = sa.fill, let fb = sb.fill,
          sa.fillGradient == nil, sb.fillGradient == nil else { return false }
    func alpha(_ f: Fill) -> Int { quantise8(f.color.alpha * f.opacity) }
    return fa.color.toHex() == fb.color.toHex() && alpha(fa) == alpha(fb)
}

/// Distance between two segments (0 when they cross or touch).
private func booleanSegmentDistance(_ a: (Double, Double), _ b: (Double, Double),
                                    _ c: (Double, Double), _ d: (Double, Double)) -> Double {
    func orient(_ p: (Double, Double), _ q: (Double, Double), _ r: (Double, Double)) -> Double {
        (q.0 - p.0) * (r.1 - p.1) - (q.1 - p.1) * (r.0 - p.0)
    }
    let o1 = orient(a, b, c), o2 = orient(a, b, d), o3 = orient(c, d, a), o4 = orient(c, d, b)
    if ((o1 > 0 && o2 < 0) || (o1 < 0 && o2 > 0)) && ((o3 > 0 && o4 < 0) || (o3 < 0 && o4 > 0)) {
        return 0
    }
    return min(pointSegmentDistance(a, c, d), pointSegmentDistance(b, c, d),
               pointSegmentDistance(c, a, b), pointSegmentDistance(d, a, b))
}

/// MERGE's "touch" (S1 §2, DECISION DRAFT 3): the two CLOSED regions share at
/// least one point — a shared edge, or a single shared corner.
private func booleanRegionsTouch(_ a: BoolPolygonSet, _ b: BoolPolygonSet) -> Bool {
    let tol = 1e-7
    for ra in a {
        for i in 0..<ra.count {
            let p = ra[i], q = ra[(i + 1) % ra.count]
            for rb in b {
                for j in 0..<rb.count
                where booleanSegmentDistance(p, q, rb[j], rb[(j + 1) % rb.count]) <= tol {
                    return true
                }
            }
        }
    }
    // No boundary contact: they share a point only if one lies inside the other.
    return !booleanDropEmptyRings(booleanIntersect(a, b)).isEmpty
}

/// The nine destructive operations (S1 §2), by their action names.
private enum DestructiveBoolean: String {
    case union, intersection, exclude
    case subtractFront = "subtract_front", subtractBack = "subtract_back", crop
    case trim, merge, divide
}

/// How a product's id is decided (S1 §4).
private enum BooleanIdPolicy {
    case keep(String?)  // an operand's own id, or its lack of one
    case mint           // a newly minted id
}

private struct BooleanPlannedProduct {
    var slot: Int
    var region: BoolPolygonSet
    var common: BooleanCommon
    var idPolicy: BooleanIdPolicy
    var continuesPath: Bool
}

/// The three stroke-PROFILE fields a `Polygon` has no slot for, resolved
/// through a container exactly as ``booleanPaintSource`` resolves paint.
///
/// `nil` when the source carries none of them — the common case, which keeps a
/// profile-less survivor demoting to `Polygon` exactly as before. When it is
/// non-nil a boolean survivor MUST emit `Path`: EDIT_SEMANTICS_FREEZE.md §3.5
/// rules the demotion a VIOLATION of §3.1 for the 1 -> 1 arms, because the
/// output representation has nowhere to put these. Twin of Rust's
/// `resolved_stroke_profile`.
struct StrokeProfile {
    var widthPoints: [StrokeWidthPoint]
    var strokeBrush: String?
    var strokeBrushOverrides: String?
}

func resolvedStrokeProfile(_ e: Element) -> StrokeProfile? {
    guard case .path(let p) = booleanPaintSource(e) else { return nil }
    if p.widthPoints.isEmpty && p.strokeBrush == nil && p.strokeBrushOverrides == nil {
        return nil
    }
    return StrokeProfile(widthPoints: p.widthPoints,
                         strokeBrush: p.strokeBrush,
                         strokeBrushOverrides: p.strokeBrushOverrides)
}

/// The ONE leaf a boolean operand's paint comes from (S4 §1): a leaf answers
/// for itself; a group (or layer) answers with its FIRST PAINTABLE LEAF — the
/// first member that is not itself a container, depth-first through its
/// children back to front. A leaf with no fill still counts (S4 §7 A28). A
/// container that reaches no leaf answers with itself, which holds no paint
/// (S4 §8 B28). A compound shape is its own paint source (its wrapper paint,
/// S3 §5).
func booleanPaintSource(_ e: Element) -> Element {
    func firstLeaf(_ kids: [Element]) -> Element? {
        for k in kids {
            switch k {
            case .group(let g): if let f = firstLeaf(g.children) { return f }
            case .layer(let l): if let f = firstLeaf(l.children) { return f }
            default: return k
            }
        }
        return nil
    }
    switch e {
    case .group(let g): return firstLeaf(g.children) ?? e
    case .layer(let l): return firstLeaf(l.children) ?? e
    default: return e
    }
}

/// The voters a boolean operand contributes to a field carried by agreement
/// (S4 §3): a leaf votes for itself; a container's MEMBERS vote in its place,
/// at every depth — its leaves, depth-first. The container's own name and id
/// never vote.
func booleanOperandLeaves(_ e: Element) -> [Element] {
    switch e {
    case .group(let g): return g.children.flatMap(booleanOperandLeaves)
    case .layer(let l): return l.children.flatMap(booleanOperandLeaves)
    default: return [e]
    }
}

/// The opacity a product takes from `e` (S4 §1, ruled; §7 A27): a leaf's own;
/// for a container, its paint-source leaf's opacity times the opacity of
/// every container between that leaf and the operand, the operand included.
/// A container that reaches no leaf composes with nothing: its own opacity.
func booleanComposedOpacity(_ e: Element) -> Double {
    func chain(_ el: Element) -> Double? {
        switch el {
        case .group(let g):
            for c in g.children { if let o = chain(c) { return g.opacity * o } }
            return nil
        case .layer(let l):
            for c in l.children { if let o = chain(c) { return l.opacity * o } }
            return nil
        default:
            return el.opacity
        }
    }
    return chain(e) ?? e.opacity
}

/// The fields of a FRESH product (S1 §4): `sources` are the voters (every
/// operand's ``booleanOperandLeaves``), `front` the frontmost operand's paint
/// source and `frontOperand` the frontmost operand itself (whose composed
/// opacity and own blend mode ride with the paint).
func booleanMergedCommon(_ sources: [Element], front: Element,
                         frontOperand: Element) -> BooleanCommon {
    var c = BooleanCommon()
    let names = sources.compactMap(\.name)
    if let n = names.first, names.allSatisfy({ $0 == n }) { c.name = n }
    if let f = sources.first {
        if sources.allSatisfy({ $0.isLocked == f.isLocked }) { c.locked = f.isLocked }
        if sources.allSatisfy({ $0.visibility == f.visibility }) { c.visibility = f.visibility }
        if sources.allSatisfy({ $0.transform == f.transform }) { c.transform = f.transform }
        if sources.allSatisfy({ $0.mask == f.mask }) { c.mask = f.mask }
        let origin = booleanToolOrigin(f)
        if sources.allSatisfy({ booleanToolOrigin($0) == origin }) { c.toolOrigin = origin }
    }
    booleanApplyPaint(&c, source: front, operand: frontOperand)
    return c
}

public class Controller {
    public let model: Model

    public init(model: Model = Model()) {
        self.model = model
    }

    public var document: Document {
        model.document
    }

    public func setDocument(_ document: Document) {
        model.editDocument(document)
    }

    public func setFilename(_ filename: String) {
        model.filename = filename
    }

    /// Append a layer. T4: this speaks to `layers` and nothing else, so it goes
    /// through `Document.replacing`. The inline `Document(...)` it replaced
    /// passed five of eight fields, and the designated init defaults the rest,
    /// so a call to THIS METHOD erased the off-canvas symbol masters
    /// (SYMBOLS.md §6), the Document Setup record and the Print preferences —
    /// the same failure mode `addElement` below carries a comment about.
    /// Scoped exactly: no production caller reaches this method today (its only
    /// callers are tests; the interactive add-layer path is `op_apply`'s
    /// `wrap_in_layer` / layer-insert arms, and Rust has no `add_layer` on
    /// Controller at all), so this repair removes a loaded trap rather than a
    /// user-visible bug.
    public func addLayer(_ layer: Layer) {
        let old = model.document
        model.editDocument(old.replacing(layers: old.layers + [layer]))
    }

    public func removeLayer(at index: Int) {
        var layers = model.document.layers
        layers.remove(at: index)
        model.editDocument(model.document.replacing(layers: layers))
    }

    /// Add an element to the current editing target and select the
    /// new element. In content-mode (the default), the element is
    /// appended to the selected layer. In mask-editing mode
    /// (OPACITY.md §Preview interactions) the element is appended
    /// to the masked element's mask subtree instead — mask-mode
    /// falls back to the layer path when the mask subtree isn't a
    /// container (shouldn't happen with masks created via
    /// ``makeMaskOnSelection``, but protects against
    /// externally-built masks).
    public func addElement(_ element: Element) {
        // Mask-mode: append to mask subtree and bail out on
        // success. On any "can't route here" failure we fall
        // through to the content path so the user's stroke isn't
        // lost.
        if case .mask(let path) = model.editingTarget {
            if addElementToMask(element, at: path) {
                return
            }
        }
        let doc = model.document
        let idx = doc.selectedLayer
        let target = doc.layers[idx]
        let childIdx = target.children.count
        // T4: the layer names no part of this edit — the op only appends to it —
        // so every one of ITS fields comes back unchanged. The inline
        // `Layer(name:children:opacity:transform:)` this replaced kept four of
        // eleven, silently erasing the target layer's `id`, `locked`,
        // `visibility`, `blendMode`, `isolatedBlending`, `knockoutGroup` and
        // `mask`. Scoped exactly: this is the commit path behind the
        // `doc.add_element` YAML effect (so every YAML drawing tool), plus
        // TypeTool, TypeOnPathTool and two path-committing arms in
        // YamlToolEffects — i.e. it fired on the artist's every shape. Rust
        // never had the hole: `add_element` appends through
        // `layers[idx].children_mut()`, so the layer is mutated, not rebuilt.
        let newLayer = target.withChildren(target.children + [element])
        var layers = doc.layers
        layers[idx] = newLayer
        let es = ElementSelection.all([idx, childIdx])
        // Preserve every non-layer document field the same structural way:
        // Document's designated initializer defaults symbols / artboards /
        // artboardOptions / documentSetup / printPreferences when they aren't
        // passed, so a shorter call wiped the artboard out from under the user
        // the moment they drew their first shape. `replacing` forwards
        // everything not named, so the off-canvas master store (SYMBOLS.md §6)
        // and the setup/print records survive without a field list to maintain.
        model.editDocument(doc.replacing(layers: layers,
                                         selectedLayer: idx,
                                         selection: [es]))
    }

    /// Stamp a stable `id` onto the element at `path` — the lazy
    /// assign-on-create primitive (REFERENCE_GRAPH.md §4). The id is
    /// minted by the initiator and carried in the operation payload,
    /// never minted here, so every app applies the identical value. A
    /// no-op when the path is invalid. The caller owns identity: this
    /// overwrites any existing id (re-identification is the initiator's
    /// responsibility; reference remapping arrives with the graph).
    public func assignId(_ path: ElementPath, id: String) {
        let doc = model.document
        guard let elem = doc.tryGetElement(path) else { return }
        model.editDocument(doc.replaceElement(path, with: elem.withId(id)))
    }

    /// Create a by-id reference to the element at `targetPath`
    /// (REFERENCE_GRAPH.md §4). Assign-on-create: stamp `targetId` onto the
    /// target *iff* it has no id yet (the lazy-mint trigger); if it already
    /// has one, that id names the edge and `targetId` is ignored. A new
    /// `ReferenceElem` (its own id = `refId`) is then appended via
    /// ``addElement``. Both ids are minted by the initiator and carried in
    /// the operation payload — never minted here — so every app applies the
    /// identical values. A no-op when `targetPath` is invalid. Mirrors Rust
    /// `Controller::create_reference`.
    public func createReference(_ targetPath: ElementPath, targetId: String, refId: String) {
        let doc = model.document
        guard let target = doc.tryGetElement(targetPath) else { return }
        let resolvedId: String
        if let existing = target.id {
            resolvedId = existing
        } else {
            model.editDocument(doc.replaceElement(targetPath, with: target.withId(targetId)))
            resolvedId = targetId
        }
        // A created reference is a 0 -> 1 BIRTH: it wears no operand's
        // identity (EDIT_SEMANTICS_FREEZE.md §3.4), so it is born unnamed.
        // Rust passes `CommonProps { id: Some(ref_id), ..default() }` here,
        // whose `name` is None.
        let reference = Element.live(.reference(ReferenceElem(
            target: ElementRef(resolvedId), name: nil, id: refId)))
        addElement(reference)
    }

    // MARK: - Symbols P2 — operations (SYMBOLS.md §7)
    //
    // Value-in-op: every id is minted by the initiator/UI and carried in the
    // op payload, never minted inside the Controller (same rule as
    // createReference / assignId), so all apps apply identical values. Each
    // clones the doc, mutates, and setDocument — no internal snapshot; the
    // caller owns undo.

    /// Make Symbol (promote): move the element at `path` into `doc.symbols` as
    /// a master and leave a `ReferenceElem` instance in its place (SYMBOLS.md
    /// §7, Fork S6 — the dual of Detach). Assign-on-create: if the element
    /// already has an id, that id is KEPT as the master key and `masterId` is
    /// ignored (mirrors createReference's target rule); otherwise `masterId`
    /// is stamped. The instance carries `id = refId` and targets the master
    /// id. Net: the master lives off-canvas in `symbols`, an instance sits
    /// where the element was, so the canvas looks unchanged (the instance
    /// resolves to the master geometry). A no-op on an invalid path. Mirrors
    /// Rust `Controller::make_symbol`.
    public func makeSymbol(_ path: ElementPath, masterId: String, refId: String) {
        let doc = model.document
        guard let target = doc.tryGetElement(path) else { return }
        // Resolve the master id: keep the element's own id if it has one, else
        // stamp the carried masterId (assign-on-create).
        let resolvedId = target.id ?? masterId
        // The master carries the resolved id.
        let master = target.withId(resolvedId)
        // The in-place instance targets the master id, with its own refId.
        // Born unnamed: the NAME rides with the master, which is `target`
        // itself (only its id is re-stamped). Rust passes a default
        // `CommonProps` here for the same reason.
        let reference = Element.live(.reference(ReferenceElem(
            target: ElementRef(resolvedId), name: nil, id: refId)))
        // Replace the element in place with the instance, then push the master
        // into the off-canvas store.
        let newDoc = doc.replaceElement(path, with: reference)
        model.editDocument(newDoc.replacing(symbols: newDoc.symbols + [master]))
    }

    /// Place Instance: append a `ReferenceElem` targeting an existing master
    /// (`masterId`) to the active layer via ``addElement`` (which auto-selects
    /// it) — exactly like createReference's final step (SYMBOLS.md §7). No
    /// offset: placement offset is a UI concern. It is fine if `masterId` does
    /// not currently exist; the instance simply renders empty until the master
    /// appears (dangling is already handled by the resolver). The instance
    /// carries `id = refId`, minted by the initiator. Mirrors Rust
    /// `Controller::place_instance`.
    public func placeInstance(masterId: String, refId: String) {
        // A placed instance is a 0 -> 1 birth; born unnamed, like Rust's
        // `place_instance` (default `CommonProps` but for the id).
        let reference = Element.live(.reference(ReferenceElem(
            target: ElementRef(masterId), name: nil, id: refId)))
        addElement(reference)
    }

    /// Append a new generated instance of `conceptId` (with the given default
    /// `params`) to the active layer and select it (CONCEPTS.md §6). The element
    /// id is minted by the initiator (value-in-op). Mirrors Rust
    /// `Controller::place_concept_instance`.
    public func placeConceptInstance(conceptId: String, params: [String: Any], elemId: String) {
        // A placed concept instance is a 0 -> 1 birth; born unnamed, like
        // Rust's `place_concept_instance` (default `CommonProps` but for id).
        let generated = Element.live(.generated(GeneratedElem(
            conceptId: conceptId, params: params, name: nil, id: elemId)))
        addElement(generated)
    }

    /// Set one parameter on the `GeneratedElem` at `path` to `value`, so the
    /// concept instance re-generates its geometry live (CONCEPTS.md §6.4 — "tune
    /// the same parameters without redoing anything"). Value-in-op: the new
    /// value is carried in the payload. No-op when `path` is invalid or the
    /// element there is not a generated instance. Mirrors Rust
    /// `Controller::set_concept_param`.
    public func setConceptParam(_ path: ElementPath, name: String, value: Double) {
        let doc = model.document
        guard let elem = doc.tryGetElement(path) else { return }
        guard case .live(.generated(var gen)) = elem else { return }
        gen.params[name] = value
        model.editDocument(doc.replaceElement(path, with: .live(.generated(gen))))
    }

    /// Apply a concept operation's RESOLVED `changes` to the generated instance
    /// at `path` (CONCEPTS.md §9): merge each `name -> value` of `changes` into
    /// the `GeneratedElem`'s params (a multi-param generalization of
    /// `setConceptParam`). `changes` is the production-resolved effect of an
    /// operation (value-in-op), so this performs no expression evaluation — it
    /// just writes the values; the geometry re-derives from the generator at the
    /// next render. No-op if `path` is invalid, the element there is not a
    /// generated instance, or `changes` is empty. Mirrors Rust
    /// `Controller::apply_concept_operation`.
    public func applyConceptOperation(_ path: ElementPath, changes: [String: Any]) {
        guard !changes.isEmpty else { return }
        let doc = model.document
        guard let elem = doc.tryGetElement(path) else { return }
        guard case .live(.generated(var gen)) = elem else { return }
        for (name, value) in changes {
            gen.params[name] = value
        }
        model.editDocument(doc.replaceElement(path, with: .live(.generated(gen))))
    }

    /// Promote the raw element at `path` to a live `GeneratedElem` of
    /// `conceptId` with the fitted `params` and placement `transform`
    /// (CONCEPTS.md §10 — the fitter / `promote`). The recovered params + the
    /// origin-centered generator + the placement transform re-render the same
    /// geometry the raw element drew. The original element's identity (id,
    /// opacity, locked, visibility, blend mode, mask) is PRESERVED; only the
    /// placement transform is (re)set. Every operand is value-in-op — the
    /// detection already happened at production time — so this just builds the
    /// element. No-op if `path` is missing. Mirrors Rust
    /// `Controller::promote_to_concept`.
    public func promoteToConcept(
        _ path: ElementPath, conceptId: String,
        params: [String: Any], transform: Transform
    ) {
        let doc = model.document
        guard let existing = doc.tryGetElement(path) else { return }
        // Preserve the raw element's identity; (re)set only the placement. The
        // promotable kinds (Polygon / Polyline) carry an opacity slot the flat
        // Element accessors do not expose, so read it from the concrete struct.
        let opacity: Double = {
            switch existing {
            case .polygon(let p): return p.opacity
            case .polyline(let p): return p.opacity
            default: return 1.0
            }
        }()
        let generated = GeneratedElem(
            conceptId: conceptId,
            params: params,
            // PROMOTE is 1 -> 1 and speaks to the GENERATOR, not the identity:
            // Rust clones the whole `common` here (its own battery is named
            // "preserving the original element's identity (id/name)"). This
            // port hand-listed six fields and could not list `name` at all,
            // so a promoted element silently came back unnamed.
            name: existing.name,
            // A promote re-describes the shape, it does not repaint it.
            fill: existing.fill,
            stroke: existing.stroke,
            id: existing.id,
            transform: transform,
            opacity: opacity,
            locked: existing.isLocked,
            visibility: existing.visibility,
            blendMode: existing.blendMode,
            mask: existing.mask)
        model.editDocument(doc.replaceElement(path, with: .live(.generated(generated))))
    }

    /// Detach (break the link / expand): replace the `ReferenceElem` instance
    /// at `path` with an INDEPENDENT copy of its resolved target (SYMBOLS.md
    /// §7, Fork S6 — the inverse of Make Symbol). The target id is resolved by
    /// a pure lookup over ALL id-bearing elements (`doc.symbols` AND `layers`;
    /// deterministic, no entropy). The copy is born id-less (``clearingIds``,
    /// per the duplication rule) and the instance's own overrides are applied
    /// onto it: its `transform` (set, or compose if the copy already has one)
    /// and its paint (`fill`/`stroke` applied only when non-nil). The master
    /// and every other instance are untouched, and nothing is minted. A no-op
    /// when the path is invalid, not a reference, or the target is
    /// unresolvable. Mirrors Rust `Controller::detach`.
    public func detach(_ path: ElementPath) {
        let doc = model.document
        guard let elem = doc.tryGetElement(path) else { return }
        // Must be a reference instance.
        guard case .live(.reference(let instance)) = elem else { return }
        // Resolve the target id over symbols + layers (a pure id->element map).
        guard let target = findElementById(doc, instance.target.id) else { return }

        // Independent copy of the resolved target, born id-less.
        var copy = target.clearingIds()

        // Apply the instance's transform overrides. The render composition is
        // `transform` (the render CTM) ∘ `instanceTransform` (Symbols P4 /
        // Fork F2); detach must fold BOTH onto the copy so neither is dropped.
        // Build the instance-side transform first (CTM ∘ instance field), then
        // pre-multiply onto any transform the copy already carries
        // (withTransformPremultiplied computes instCombined * (copy.transform ??
        // identity), matching the reference).
        let instCombined: Transform?
        switch (instance.transform, instance.instanceTransform) {
        case let (ct?, it?): instCombined = ct.multiply(it)
        case let (ct?, nil): instCombined = ct
        case let (nil, it?): instCombined = it
        case (nil, nil): instCombined = nil
        }
        if let instT = instCombined {
            copy = copy.withTransformPremultiplied(instT)
        }
        // Apply the instance's paint overrides (only when non-nil).
        if instance.fill != nil {
            copy = withFill(copy, fill: instance.fill)
        }
        if instance.stroke != nil {
            copy = withStroke(copy, stroke: instance.stroke)
        }

        model.editDocument(doc.replaceElement(path, with: copy))
    }

    /// Set the instance `transform` of the `ReferenceElem` at `path` (Symbols
    /// P4, SYMBOLS.md §4 / Fork F2). Value-in-op: the `transform` is carried in
    /// the payload (not minted), letting an instance be mirrored/scaled relative
    /// to its master. This is the instance transform, distinct from the render
    /// CTM (`transform`); the render composition is
    /// `transform` (CTM) ∘ instance `transform`. No-op when `path` is invalid
    /// or the element there is not a reference. Mirrors Rust
    /// `Controller::set_instance_transform`.
    public func setInstanceTransform(_ path: ElementPath, transform: Transform) {
        let doc = model.document
        guard let elem = doc.tryGetElement(path) else { return }
        guard case .live(.reference(var instance)) = elem else { return }
        // Rebuild the reference with the instance transform set, preserving the
        // target, render CTM, paint overrides, and common props.
        instance.instanceTransform = transform
        model.editDocument(doc.replaceElement(path, with: .live(.reference(instance))))
    }

    /// Redefine: replace the master with id `masterId` in `doc.symbols` with a
    /// clone of the element at `path` (re-id the clone to `masterId`), then
    /// replace the element at `path` in place with a `ReferenceElem` instance
    /// (`id = refId`, targeting `masterId`) — the selection becomes an
    /// instance of the redefined master (SYMBOLS.md §7, Fork S2). All other
    /// instances of `masterId` re-resolve to the new definition on the next
    /// paint. A no-op when `masterId` is not in `symbols` or `path` is
    /// invalid. Mirrors Rust `Controller::redefine`.
    public func redefine(masterId: String, _ path: ElementPath, refId: String) {
        let doc = model.document
        // The master must already exist.
        guard let masterIdx = doc.symbols.firstIndex(where: { $0.id == masterId })
        else { return }
        guard let source = doc.tryGetElement(path) else { return }

        // New master = clone of the selection, re-id'd to masterId.
        let newMaster = source.withId(masterId)

        // The selection becomes an instance of the redefined master. Born
        // unnamed — the name went to `newMaster`, which is the clone. Rust's
        // `redefine` passes a default `CommonProps` but for the id.
        let reference = Element.live(.reference(ReferenceElem(
            target: ElementRef(masterId), name: nil, id: refId)))
        let newDoc = doc.replaceElement(path, with: reference)
        var newSymbols = newDoc.symbols
        newSymbols[masterIdx] = newMaster
        model.editDocument(newDoc.replacing(symbols: newSymbols))
    }

    /// Delete Symbol: remove the master whose `common.id == masterId` from
    /// `doc.symbols` (SYMBOLS.md §7). No-op when no master carries that id.
    /// The instances (`ReferenceElem`s targeting `masterId`) are left
    /// untouched — they simply become dangling and resolve to empty until the
    /// master returns (recoverable via undo, since the caller owns the
    /// snapshot). The Symbols-panel confirm-before-delete warning is a UI
    /// concern, not part of this op. Mirrors Rust `Controller::delete_symbol`.
    public func deleteSymbol(masterId: String) {
        let doc = model.document
        guard let idx = doc.symbols.firstIndex(where: { $0.id == masterId })
        else { return }
        var newSymbols = doc.symbols
        newSymbols.remove(at: idx)
        model.editDocument(doc.replacing(symbols: newSymbols))
    }

    /// Append ``element`` to the mask subtree of the element at
    /// ``path``. Returns ``true`` when the append succeeded,
    /// ``false`` when the target element has no mask or the mask
    /// subtree root isn't a ``group`` element — the caller then
    /// falls back to layer-append. OPACITY.md §Preview
    /// interactions.
    private func addElementToMask(_ element: Element, at path: [Int]) -> Bool {
        let doc = model.document
        let target = doc.getElement(path)
        guard let mask = target.mask else { return false }
        // Only Group / Layer accept new children; on any other root
        // the caller falls back to layer-append.
        guard case .group(let g) = mask.subtreeElement else { return false }
        // T4: the mask's subtree root is a bystander this append rebuilds to
        // reach its children. The nine-argument literal this replaced looked
        // exhaustive and still dropped the two fields it never named — the
        // group's `name` and its `id` — which is precisely why the fix is a
        // structural one and not a longer list.
        let newGroup = g.withChildren(g.children + [element])
        let newMask = Mask(
            subtreeElement: .group(newGroup),
            clip: mask.clip,
            invert: mask.invert,
            disabled: mask.disabled,
            linked: mask.linked,
            unlinkTransform: mask.unlinkTransform
        )
        let newTarget = withMask(target, mask: newMask)
        var newDoc = doc.replaceElement(path, with: newTarget)
        // No canonical path for "inside a mask" — select the
        // mask-target element itself after the add.
        newDoc = newDoc.replacing(selection: [ElementSelection.all(path)])
        model.editDocument(newDoc)
        return true
    }

    /// XOR two selections per element. See the Rust port for the semantic
    /// table; mixed `.all` / `.partial` cases collapse to `.all`.
    ///
    /// ORDER IS PART OF THE RESULT (LAYER_STRUCTURE.md §10, D6). This used to
    /// iterate the two `Dictionary`s, so the surviving entries came out in hash
    /// order — the same defect twice over, since the result was a `Set` as well.
    /// The dictionaries are lookup-only now and emission walks `current` then
    /// `newSel` IN THEIR OWN ORDER. Byte-identical to Rust `toggle_selection`,
    /// which was repaired in the same shape and for the same reason.
    private func toggleSelection(_ current: Selection, _ newSel: Selection) -> Selection {
        let currentByPath = Dictionary(current.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        let newByPath = Dictionary(newSel.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        var result: Selection = []
        // Walk CURRENT in its own order: survivors keep their existing
        // z-position in the selection, and elements in BOTH are resolved here.
        for curEs in current {
            guard let newEs = newByPath[curEs.path] else {
                result.append(curEs)
                continue
            }
            switch (curEs.kind, newEs.kind) {
            case (.all, .all):
                // Cancel out — element drops out of selection.
                continue
            case (.partial(let a), .partial(let b)):
                // Keep the element even when the XOR is empty — it
                // stays selected as `.partial([])` ("element
                // selected, no CPs highlighted"). `.all` XOR `.all`
                // still drops above; that is the element-level
                // deselect gesture.
                let xor = a.symmetricDifference(b)
                result.append(ElementSelection(path: curEs.path, kind: .partial(xor)))
            default:
                // Mixed `.all` / `.partial` — keep `.all` to preserve
                // pre-refactor behavior for this rare case.
                result.append(ElementSelection.all(curEs.path))
            }
        }
        // Then NEW in its own order: newly-hit elements append behind them.
        for newEs in newSel where currentByPath[newEs.path] == nil {
            result.append(newEs)
        }
        return result
    }

    // MARK: - Selection helpers

    /// Flat 2-level selection with group expansion. Used by `selectRect`
    /// and `selectPolygon` — the only difference between them is the
    /// hit-test predicate.
    /// A DOCUMENT-space polygon mapped into the space `parent` maps to document
    /// space; `nil` when the frame is singular. Twin of Rust
    /// `polygon_in_parent_space`.
    private func polygonInParentSpace(_ poly: [(Double, Double)], _ parent: Transform) -> [(Double, Double)]? {
        guard let inv = parent.inverse() else { return nil }
        return poly.map { inv.applyPoint($0.0, $0.1) }
    }

    /// The predicate's second argument is the element's PARENT frame: the
    /// transform mapping its parent's space to document space (`nil` is the
    /// identity) — the layer's transform for a layer child, layer · group for
    /// a group member (transform-correct path verbs S6). Twin of Rust
    /// `select_flat`.
    private func selectFlat(_ model: Model, predicate: (Element, Transform?) -> Bool, extend: Bool) {
        let doc = model.document
        var selection: Selection = []
        for (li, layer) in doc.layers.enumerated() {
            let layerVis = layer.visibility
            // A locked layer's subtree is non-selectable by INHERITANCE — lock
            // is not materialized onto children (transcripts/LAYER_STRUCTURE.md
            // §13, RULED 2026-07-28), so the guard has to be an ancestor-aware
            // read at every level rather than a flag on each element. Mirrors
            // this port's own `docHitTest` / `docHitTestDeep` and jas_dioxus
            // `select_flat`.
            //
            // HONEST NOTE ON WHAT IS WATCHED. This walk is three levels deep,
            // and the layer guard on this line is the one that enforces at
            // levels 1 and 2: under it, `effectiveLocked` at those depths is
            // ALGEBRAICALLY the element's own flag, so those two reads are
            // expressive rather than behavioural and no mutation can turn them
            // red (measured: reverting either to `.isLocked` leaves the whole
            // suite green). The GRANDCHILD read below is the behavioural
            // change, and it does red.
            if doc.effectiveLocked([li]) || layerVis == .invisible { continue }
            let layerFrame = layer.transform
            for (ci, child) in layer.children.enumerated() {
                if doc.effectiveLocked([li, ci]) { continue }
                let childVis = min(layerVis, child.visibility)
                if childVis == .invisible { continue }
                if case .group(let g) = child {
                    // A locked grandchild neither TRIGGERS the group selection
                    // nor JOINS it. Before §13 the predicate ran over every
                    // grandchild unguarded, so a rubber band that touched only
                    // a locked member dragged the group and its unlocked
                    // siblings into the selection with it.
                    //
                    // §16.4 (RULED 2026-07-29): the band ASKS about members,
                    // but ANSWERS with the group alone. This branch used to
                    // push the group AND every unlocked member, which is the
                    // one selection shape no operation reads coherently:
                    // `copySelection` copies the group whole and then copies
                    // each member INTO the source group, so marquee-then-
                    // duplicate left the SOURCE holding four children instead
                    // of two. Move and delete survived it only by accident.
                    let groupFrame: Transform? = {
                        switch (layerFrame, g.transform) {
                        case let (l?, t?): return l.multiply(t)
                        case let (l, t): return l ?? t
                        }
                    }()
                    // A hidden member does not answer for its group
                    // (INVISIBLE, 2026-10-17). Twin of Rust `select_flat`.
                    let anyHit = g.children.enumerated().contains {
                        !doc.effectiveLocked([li, ci, $0.offset])
                            && min(childVis, $0.element.visibility) != .invisible
                            && predicate($0.element, groupFrame)
                    }
                    if anyHit {
                        selection.append(ElementSelection.all([li, ci]))
                    }
                } else {
                    if predicate(child, layerFrame) {
                        selection.append(ElementSelection.all([li, ci]))
                    }
                }
            }
        }
        let finalSel = extend ? toggleSelection(doc.selection, selection) : selection
        // Selection-only: a non-undoable write (OP_LOG.md §7/§8).
        model.setDocumentUnbracketed(doc.replacing(selection: finalSel), intent: .selection)
    }

    /// Recursive selection with customizable leaf handling. Used by
    /// `groupSelectRect` and `directSelectRect` — they differ only in
    /// what happens when a leaf element is reached.
    ///
    /// The handler's third argument is the element's PARENT frame: the
    /// transform mapping its parent's space to DOCUMENT space (`nil` is the
    /// identity), composed from every ancestor. When `isolated` is given, a
    /// Transformed wrapper that IS that entry is entered and its child is the
    /// leaf, under the frame `W·M` (the `findElementCpNear` rule); otherwise a
    /// wrapper is one leaf. Twin of Rust `select_recursive`.
    private func selectRecursive(_ model: Model,
                                 isolated: [Int]? = nil,
                                 leafHandler: ([Int], Element, Transform?) -> ElementSelection?,
                                 extend: Bool) {
        let doc = model.document
        var selection: Selection = []

        func compose(_ outer: Transform?, _ inner: Transform?) -> Transform? {
            guard let o = outer else { return inner }
            guard let i = inner else { return o }
            return o.multiply(i)
        }
        func check(_ path: [Int], _ elem: Element, _ ancestorVis: Visibility, _ frame: Transform?) {
            if elem.isLocked { return }
            let effective = min(ancestorVis, elem.visibility)
            if effective == .invisible { return }
            if case .live(.transformed(let t)) = elem, let iso = isolated, iso == path {
                check(path + [0], t.child, effective, compose(frame, elem.childFrameTransform))
                return
            }
            switch elem {
            case .layer(let v):
                let childFrame = compose(frame, v.transform)
                for (i, child) in v.children.enumerated() { check(path + [i], child, effective, childFrame) }
            case .group(let v):
                let childFrame = compose(frame, v.transform)
                for (i, child) in v.children.enumerated() { check(path + [i], child, effective, childFrame) }
            default:
                if let es = leafHandler(path, elem, frame) {
                    selection.append(es)
                }
            }
        }

        for (li, layer) in doc.layers.enumerated() {
            check([li], .layer(layer), .preview, nil)
        }
        let finalSel = extend ? toggleSelection(doc.selection, selection) : selection
        // Selection-only: a non-undoable write (OP_LOG.md §7/§8).
        model.setDocumentUnbracketed(doc.replacing(selection: finalSel), intent: .selection)
    }

    // MARK: - Public selection methods

    // RESOLVEDHIT: every selection path resolves through the Model's id index,
    // so an element whose geometry lives behind a stable id (a symbol
    // instance, a recorded or generated element) is caught where it is DRAWN.
    // The canvas has always resolved these; selection had not, so an instance
    // was visible and uncatchable. Mirrors Rust's `IndexResolver` at the
    // matching call sites in `document/controller.rs`.
    ///
    /// Epoching the recompute cache here is not optional bookkeeping: this is a
    /// SECOND READER of a cache whose only other reader (paint) owned the
    /// epoch. A reader that consumes a cache without stating which document
    /// state it wants is asking to be served someone else's answer.
    private var hitResolver: ElementResolver {
        setRecomputeCacheEpoch(owner: model.recomputeIdentity, generation: model.generation)
        return IdIndexResolver(
            index: model.idIndex,
            identity: recomputeIdentity(owner: model.recomputeIdentity,
                                        generation: model.generation))
    }

    public func selectRect(x: Double, y: Double, width: Double, height: Double, extend: Bool = false) {
        let resolver = hitResolver
        // Compared where each element is DRAWN (transform-correct path verbs
        // S6): with a parent frame the rect's corners are mapped into the
        // parent space and tested as a polygon; with none this is the old call.
        let corners = [(x, y), (x + width, y), (x + width, y + height), (x, y + height)]
        selectFlat(model,
                   predicate: { elem, parent in
                       guard let p = parent else { return elementIntersectsRectWith(elem, x, y, width, height, resolver) }
                       guard let poly = polygonInParentSpace(corners, p) else { return false }
                       return elementIntersectsPolygonWith(elem, poly, resolver)
                   },
                   extend: extend)
    }

    public func selectPolygon(polygon: [(Double, Double)], extend: Bool = false) {
        let resolver = hitResolver
        // Where each element is DRAWN (S6), as `selectRect` above.
        selectFlat(model,
                   predicate: { elem, parent in
                       guard let p = parent else { return elementIntersectsPolygonWith(elem, polygon, resolver) }
                       guard let poly = polygonInParentSpace(polygon, p) else { return false }
                       return elementIntersectsPolygonWith(elem, poly, resolver)
                   },
                   extend: extend)
    }

    public func groupSelectRect(x: Double, y: Double, width: Double, height: Double, extend: Bool = false) {
        let resolver = hitResolver
        selectRecursive(model, leafHandler: { path, elem, _ in
            elementIntersectsRectWith(elem, x, y, width, height, resolver)
                ? ElementSelection.all(path) : nil
        }, extend: extend)
    }

    public func directSelectRect(x: Double, y: Double, width: Double, height: Double, extend: Bool = false) {
        let resolver = hitResolver
        selectRecursive(model, isolated: model.layersIsolationStack.last, leafHandler: { path, elem, parent in
            // The marquee is in DOCUMENT space and is compared where the
            // element is DRAWN (transform-correct path verbs S3): each control
            // point through the full frame (`parent` · own), the body by mapping
            // the rect's corners into the PARENT space, where
            // `elementIntersectsPolygonWith` applies the element's own
            // transform. With no parent frame this is exactly the old call. A
            // singular frame selects nothing. Twin of Rust `partial_select_rect`.
            let full: Transform? = {
                switch (parent, elem.transform) {
                case let (p?, o?): return p.multiply(o)
                case let (p, o): return p ?? o
                }
            }()
            if let f = full, f.inverse() == nil { return nil }
            // RESOLVED: the resolver-less form collapses a symbol instance's
            // four corners onto the document ORIGIN, so a direct-select
            // marquee dropped anywhere near (0,0) partially-selected every
            // instance in the document.
            let cps = elem.controlPointPositions(resolvedBy: resolver)
            let hitCPs: [Int] = cps.enumerated().compactMap { (i, local) in
                let pt = full.map { $0.applyPoint(local.0, local.1) } ?? local
                return pointInRect(pt.0, pt.1, x, y, width, height) ? i : nil
            }
            let bodyHit: Bool = {
                guard let p = parent else {
                    return elementIntersectsRectWith(elem, x, y, width, height, resolver)
                }
                guard let inv = p.inverse() else { return false }
                let poly = [inv.applyPoint(x, y), inv.applyPoint(x + width, y),
                            inv.applyPoint(x + width, y + height), inv.applyPoint(x, y + height)]
                return elementIntersectsPolygonWith(elem, poly, resolver)
            }()
            if !hitCPs.isEmpty {
                return ElementSelection.partial(path, hitCPs)
            } else if bodyHit {
                // Marquee covers the body but no CPs. Select the
                // element with an empty CP set — the Direct
                // Selection tool must not promote "body
                // intersects" to "every CP selected" (which is
                // what `.all` would mean).
                return ElementSelection.partial(path, [])
            }
            return nil
        }, extend: extend)
    }

    /// Select every TOP-LEVEL object: one entry per direct child of a layer,
    /// **a group counting as ONE**. RULED 2026-07-28 (JYH: "keep the Rust
    /// shape") — transcripts/LAYER_STRUCTURE.md §16. Locked and invisible
    /// objects are excluded, and "locked" is INHERITED (§13).
    ///
    /// THIS USED TO DELEGATE TO `selectFlat`, and that was the whole defect.
    /// `selectFlat`'s group branch inserts the group AND every unlocked
    /// grandchild, so a group of three yielded FOUR entries — a selection
    /// containing an element and its own descendants, which no operation has a
    /// coherent reading of: translate it and the group moves by 24 while each
    /// child, already carried by its parent, moves 24 again. The branch is not
    /// wrong; it was written for the MARQUEE, where "did anything inside the
    /// band match?" is the right question and the members belong in the answer.
    /// Select All called it with `predicate: { _ in true }`, so every group
    /// always hit and a rubber-band rule fired universally. jas_dioxus never had
    /// the bug because `select_all` is its own loop — so this is now its own
    /// loop too, and `selectRect` / `selectPolygon` keep `selectFlat` unchanged.
    ///
    /// ONE lock read, deliberately, exactly as Rust does it: `effectiveLocked`
    /// on the CHILD path already folds in the layer's own flag, so a layer-level
    /// short-circuit above the inner loop would be redundant — and a redundant
    /// guard is one no mutation can turn red, which is how a guard rots.
    public func selectAll() {
        let doc = model.document
        var entries: Selection = []
        for (li, layer) in doc.layers.enumerated() {
            let layerVis = layer.visibility
            if layerVis == .invisible { continue }
            for (ci, child) in layer.children.enumerated() {
                if doc.effectiveLocked([li, ci]) { continue }
                if min(layerVis, child.visibility) == .invisible { continue }
                entries.append(ElementSelection.all([li, ci]))
            }
        }
        // Selection-only: a non-undoable write (OP_LOG.md §7/§8).
        model.setDocumentUnbracketed(doc.replacing(selection: entries), intent: .selection)
    }

    public func setSelection(_ selection: Selection) {
        // Selection-only: a non-undoable write (OP_LOG.md §7/§8).
        model.setDocumentUnbracketed(model.document.replacing(selection: selection), intent: .selection)
    }

    /// Append `path` to the selection, IDEMPOTENTLY — a path already selected
    /// is a no-op. This is shift-click's additive seam (`doc.add_to_selection`).
    ///
    /// Rust has carried `Controller::add_to_selection` since the Vec selection
    /// was written, guard and all, because a `Vec` has no free dedup. This port
    /// inlined the same body in the YAML effect instead, so the guard lived in
    /// the interpreter rather than the Controller and nothing shared could reach
    /// it. Now the effect calls THIS, and the shared `add_to_selection` op verb
    /// drives the same function — LAYER_STRUCTURE.md §10 "THE MIGRATION HAZARD".
    /// Mirrors Rust `Controller::add_to_selection`.
    public func addToSelection(_ path: ElementPath) {
        let doc = model.document
        if doc.selection.contains(where: { $0.path == path }) { return }
        // §16.4: a selected ancestor already covers this path.
        guard let sel = selectionWithPathAdded(doc.selection, path) else { return }
        // Selection-only: a non-undoable write (OP_LOG.md §7/§8).
        model.setDocumentUnbracketed(doc.replacing(selection: sel), intent: .selection)
    }

    public func selectElement(_ path: ElementPath) {
        guard !path.isEmpty else { fatalError("Path must be non-empty") }
        let doc = model.document
        let elem = doc.getElement(path)
        // Both reads below are INHERITED down the path. Until LOCKINHERIT the
        // first one read the element's OWN `isLocked` flag, one line above an
        // ancestor-aware visibility read — so a click on a child of a locked
        // layer selected it. transcripts/LAYER_STRUCTURE.md §13.
        if doc.effectiveLocked(path) { return }
        if doc.effectiveVisibility(path) == .invisible { return }
        if path.count >= 2 {
            let parentPath = Array(path.dropLast())
            let parent = doc.getElement(parentPath)
            if case .group(let g) = parent {
                // THE GROUP ALONE (§20, implemented 2026-07-29). This used to
                // write the group AND every sibling into the selection — the
                // second producer of the expanded shape, after doc.set_selection.
                //
                // The artist's experience is unchanged: clicking a child still
                // selects the whole group, operations still reach every member
                // (mapPaintable), and the panel still marks every member's row
                // (pathIsSelectedOrUnder). What changes is that the MODEL no
                // longer holds a group and its own children as peers.
                let selection: Selection = [ElementSelection.all(parentPath)]
                // Selection-only: a non-undoable write (OP_LOG.md §7/§8).
                model.setDocumentUnbracketed(doc.replacing(selection: selection), intent: .selection)
                return
            }
        }
        let _ = elem
        // Selection-only: a non-undoable write (OP_LOG.md §7/§8).
        model.setDocumentUnbracketed(doc.replacing(selection: [ElementSelection.all(path)]), intent: .selection)
    }

    public func selectControlPoint(path: ElementPath, index: Int) {
        guard !path.isEmpty else { fatalError("Path must be non-empty") }
        let es = ElementSelection.partial(path, [index])
        // Selection-only: a non-undoable write (OP_LOG.md §7/§8).
        model.setDocumentUnbracketed(model.document.replacing(selection: [es]), intent: .selection)
    }

    public func movePathHandle(_ path: ElementPath, anchorIdx: Int,
                              handleType: String, dx: Double, dy: Double) {
        var doc = model.document
        let elem = doc.getElement(path)
        if case .path(let v) = elem {
            // The drag arrives in DOCUMENT space; handles live in the path's
            // LOCAL space (the S-3 mapping `moveSelection` uses). Twin of Rust
            // `Controller::move_path_handle`.
            let (dx, dy) = documentDeltaToPathLocal(doc, path, dx, dy)
            let newD = JasLib.movePathHandle(v.d, anchorIdx: anchorIdx, handleType: handleType, dx: dx, dy: dy)
            // Rust's twin is `PathElem { d: new_cmds, ..elem.clone() }`
            // (geometry/element.rs, move_path_handle) and so preserves
            // every field structurally. Swift has no `..clone()`, so this
            // rebuild must restate all 17 non-`d` fields by hand; the
            // earlier version forwarded only eight and silently promoted
            // outline/invisible paths to `.preview` and erased name/id.
            // Pinned by Tests/Document/MovePathHandleFieldsTests.swift,
            // whose Mirror walk covers fields added to Path later.
            let newElem = Element.path(Path(d: newD, fill: v.fill, stroke: v.stroke,
                                               widthPoints: v.widthPoints,
                                               opacity: v.opacity, transform: v.transform,
                                               locked: v.locked,
                                               visibility: v.visibility,
                                               blendMode: v.blendMode,
                                               mask: v.mask,
                                               fillGradient: v.fillGradient,
                                               strokeGradient: v.strokeGradient,
                                               strokeBrush: v.strokeBrush,
                                               strokeBrushOverrides: v.strokeBrushOverrides,
                                               toolOrigin: v.toolOrigin,
                                               name: v.name,
                                               id: v.id,
                                               fillRule: v.fillRule))
            doc = doc.replaceElement(path, with: newElem)
            model.editDocument(doc)
        }
    }

    /// True when `moveControlPoints` implements this move by translating the
    /// element's OWN `transform` rather than its local control points.
    ///
    /// A reference has no geometry of its own, so a whole-element move adds the
    /// delta to its `transform`'s `e`/`f`. That lands the element in its
    /// PARENT's space already, so the element's own transform must be left OUT
    /// of the conversion — while every ancestor's is still applied. Converting
    /// a reference by the full chain moves it along its own rotated axes: the
    /// exact defect this repair exists to remove, reintroduced one level down.
    ///
    /// The predicate must agree with the MOVER it predicts, or the conversion
    /// is applied to a move that does not happen (or withheld from one that
    /// does), silently. `Element.moveControlPoints` moves a reference whole
    /// for `.all` (its reference arm) AND for `.partial([0,1,2,3])` (the
    /// `.group, .layer, .live` arm, which reads the element's OWN
    /// control-point count — 4 for a reference, `controlPointCount`'s
    /// `default`). So this reads the same count. Until 2026-09-21 it read
    /// `isAll(total: 0)` and converted the corners spelling through the
    /// reference's own transform: a scaled instance moved by half the delta.
    /// Twin: Rust's `moves_in_parent_space`, the reference's
    /// `_moves_in_parent_space`.
    private func movesInParentSpace(_ elem: Element, _ kind: SelectionKind) -> Bool {
        if case .live(.reference) = elem { return kind.isAll(total: elem.controlPointCount) }
        return false
    }

    /// Map a DOCUMENT-space delta to `path`'s LOCAL space.
    ///
    /// With `M` the linear part of the accumulated transform, a local move of
    /// `v` displaces the rendered element by `M v`; so to displace it by
    /// `(dx, dy)` the local move is `M^-1 (dx, dy)`. ⛔ ONLY THE LINEAR PART
    /// PARTICIPATES — a translation component moves points, not the vectors
    /// between them, so it must never be added to a delta. (`inverse()` returns
    /// a full affine inverse; this reads only `a`/`b`/`c`/`d` from it, which is
    /// what makes the translation-bearing arms pass.)
    ///
    /// Returns the delta unchanged when there is no transform — so the
    /// untransformed path is bit-for-bit what it always was — and when the
    /// matrix is SINGULAR: a degenerate transform collapses the element onto a
    /// line or a point, where no local delta can produce an arbitrary
    /// document-space displacement. Leaving the delta alone there preserves the
    /// long-standing behaviour rather than inventing one, and is stated here
    /// because it is a choice, not an oversight.
    private func documentDeltaToLocal(
        _ doc: Document, _ path: ElementPath, dx: Double, dy: Double,
        _ elem: Element, _ kind: SelectionKind
    ) -> (Double, Double) {
        let includeOwn = !movesInParentSpace(elem, kind)
        guard let combined = accumulatedTransform(doc, path, includeOwn: includeOwn),
              let inv = combined.inverse() else { return (dx, dy) }
        return (inv.a * dx + inv.c * dy, inv.b * dx + inv.d * dy)
    }

    /// Move all selected control points by the DOCUMENT-space delta (dx, dy).
    ///
    /// The delta is expressed in document (page) space — the space the
    /// Properties panel's X/Y fields, the canvas drag and a journaled
    /// `move_selection` op all speak. Control points live in the element's
    /// LOCAL space, so each element's delta is mapped through
    /// `documentDeltaToLocal` before it reaches `moveControlPoints` (which is
    /// local-space by contract and is not the site of this correction).
    /// Without that mapping a transformed element travels along its own
    /// rotated / scaled axes — the S-3 transform-blind class,
    /// `transcripts/EDIT_SEMANTICS_FREEZE.md` §3.3.
    public func moveSelection(dx: Double, dy: Double) {
        var doc = model.document
        let entries = doc.selection
        for es in entries {
            // AN ANCESTOR IN THE SELECTION COVERS ITS DESCENDANTS (§16.4).
            //
            // Moving a container moves its members, so a descendant entry
            // beneath a selected ancestor would apply the move a second time —
            // or, worse, apply a control-point edit that supersedes it. A group
            // dragged with one member's control point also selected left that
            // member rebuilt as a Polygon with the group's translation lost.
            //
            // §16.4 rules such a selection out, but it is not yet enforced at
            // the extend/add seams or at `doc.set_selection`'s container
            // expansion (§20). Applying the rule here makes the operation
            // correct whatever produced the selection.
            //
            // It also closes the observable window on a second difference: this
            // loop reads each element from the RUNNING document while Rust's
            // `move_selection` reads from the pristine pre-move one. That is
            // only observable when two entries overlap, and after this skip
            // they cannot. Twin: `an_ancestor_in_the_selection_covers_its_descendants`.
            if entries.contains(where: { other in
                other.path.count < es.path.count
                    && Array(es.path.prefix(other.path.count)) == other.path
            }) { continue }
            let elem = doc.getElement(es.path)
            // S-3: the delta arrives in DOCUMENT space; control points live in
            // the element's LOCAL space.
            let (ldx, ldy) = documentDeltaToLocal(doc, es.path, dx: dx, dy: dy, elem, es.kind)
            let newElem = elem.moveControlPoints(es.kind, dx: ldx, dy: ldy)
            doc = doc.replaceElement(es.path, with: newElem)
            // A sample that PROMOTES the element (Rect -> Polygon) must carry
            // the control-point selection across the promotion, or the next
            // sample of the same drag addresses indices that no longer mean
            // what they did. Twin of Rust's `move_selection`.
            let kind = remapCpSelectionAfterMove(elem, newElem, es.kind)
            if kind != es.kind {
                doc = doc.replacing(selection: doc.selection.map {
                    $0.path == es.path ? ElementSelection(path: es.path, kind: kind) : $0
                })
            }
        }
        model.editDocument(doc)
    }

    /// Simplify the geometry of each selected Polygon / Path element in
    /// place by running the Schneider curve fit (`simplifyPolyline`) on
    /// its vertices. Other element kinds are left alone. Used by
    /// Object → Simplify and (in future) other refit entry points.
    /// `precision` is the Schneider max-error tolerance in points.
    ///
    /// Polygons are replaced with Paths carrying the refitted CurveTo /
    /// LineTo commands; existing Paths are re-issued with refitted
    /// geometry. Selection is preserved.
    ///
    /// Faithful port of jas_dioxus controller.rs `simplify_selection`.
    /// Like `moveSelection`, this mutates `model.document` directly and
    /// does not push its own undo snapshot — the caller/harness brackets.
    public func simplifySelection(precision: Double) {
        let doc = model.document
        guard !doc.selection.isEmpty else { return }
        var newDoc = doc
        for es in doc.selection {
            let elem = newDoc.getElement(es.path)
            switch elem {
            case .polygon(let p):
                let cmds = simplifyPolyline(p.points, precision: precision, closed: true)
                if cmds.isEmpty { continue }
                let newPath = Element.path(Path(
                    d: cmds,
                    fill: p.fill,
                    stroke: p.stroke,
                    widthPoints: [],
                    opacity: p.opacity,
                    transform: p.transform,
                    locked: p.locked,
                    visibility: p.visibility,
                    blendMode: p.blendMode,
                    mask: p.mask,
                    fillGradient: p.fillGradient,
                    strokeGradient: p.strokeGradient,
                    name: p.name,
                    id: p.id,
                    // A Polygon carries no fill rule, so the refit Path is
                    // a fresh nonzero one. Matches Rust's Polygon arm.
                    fillRule: .nonzero
                ))
                newDoc = newDoc.replaceElement(es.path, with: newPath)
            case .path(let p):
                // Walk the path command list, splitting at every moveTo /
                // closePath into subpaths of 2D points. Each subpath is
                // refit independently; other command kinds (curveTo,
                // arcTo, ...) are passed through as-is.
                var newCmds: [PathCommand] = []
                var buf: [(Double, Double)] = []
                var closed = false
                func flush() {
                    if buf.count >= 2 {
                        let sub = simplifyPolyline(buf, precision: precision, closed: closed)
                        newCmds.append(contentsOf: sub)
                    }
                    buf.removeAll(keepingCapacity: true)
                    closed = false
                }
                for c in p.d {
                    switch c {
                    case .moveTo(let x, let y):
                        flush()
                        buf.append((x, y))
                    case .lineTo(let x, let y):
                        buf.append((x, y))
                    case .closePath:
                        closed = true
                        flush()
                    default:
                        // Already-curved commands stay verbatim; splice
                        // the buffered run before emitting them so refit
                        // and pre-existing curves sit in order.
                        flush()
                        newCmds.append(c)
                    }
                }
                flush()
                if newCmds.isEmpty { continue }
                let newPath = Element.path(Path(
                    d: newCmds,
                    fill: p.fill,
                    stroke: p.stroke,
                    widthPoints: p.widthPoints,
                    opacity: p.opacity,
                    transform: p.transform,
                    locked: p.locked,
                    visibility: p.visibility,
                    blendMode: p.blendMode,
                    mask: p.mask,
                    fillGradient: p.fillGradient,
                    strokeGradient: p.strokeGradient,
                    strokeBrush: p.strokeBrush,
                    strokeBrushOverrides: p.strokeBrushOverrides,
                    toolOrigin: p.toolOrigin,
                    name: p.name,
                    id: p.id,
                    fillRule: p.fillRule
                ))
                newDoc = newDoc.replaceElement(es.path, with: newPath)
            default:
                break
            }
        }
        model.editDocument(newDoc)
    }

    /// `Object > Lock` (Ctrl+2, `workspace/actions.yaml` §lock): set the
    /// `locked` flag on each selected element and clear the selection.
    ///
    /// **ON EACH SELECTED ELEMENT, AND ON NOTHING ELSE.** A Group or Layer's
    /// lock reaches its contents by INHERITANCE (``Document/effectiveLocked(_:)``),
    /// never by being written onto them — this is step 1 of
    /// ``Document/togglingElementLock(at:)``, the Layers-panel lock button,
    /// applied once per selected path, and it uses the very same
    /// ``Element/withLocked(_:)`` helper. It is deliberately the same shape
    /// rather than a second one: until LOCKMAT this function kept its own
    /// recursive `lockRecursive` whose `case .group` arm stamped
    /// `locked = true` onto every descendant, which is the MATERIALIZATION
    /// transcripts/LAYER_STRUCTURE.md §13 repealed (RULED by JYH 2026-07-28).
    /// §13 repaired the panel path and left this one, and the two then said
    /// different things about the same artist action.
    ///
    /// Why the residue could not simply be left: §13.1 landed `jas:locked`, so
    /// stamped flags SURVIVE SAVE AND RELOAD, and under inheritance nothing
    /// clears a single one of them — opening the parent leaves every child
    /// locked, and `Unlock All` is the whole document or nothing.
    ///
    /// The selection is cleared WHOLESALE, which is `togglingElementLock`'s
    /// step 2 in the case where every selected path was just locked: it is not
    /// cosmetic, because nothing downstream refuses to move or delete a locked
    /// element, so a lock that left the selection alone would leave locked
    /// content draggable.
    ///
    /// `withLocked` is clone-then-mutate on all twelve Element cases, so the
    /// copy-site omission class cannot reach this walk — the group arm it
    /// replaced needed a hand-written comment to stay honest about eleven
    /// fields, and this one has no rebuild to get wrong. `tryGetElement` rather
    /// than `getElement`, matching `togglingElementLock`'s guard: a selection
    /// entry naming no element is skipped, not trapped on.
    ///
    /// The twin is jas_dioxus `Controller::lock_selection`.
    public func lockSelection() {
        var doc = model.document
        for es in doc.selection {
            guard let elem = doc.tryGetElement(es.path) else { continue }
            doc = doc.replaceElement(es.path, with: elem.withLocked(true))
        }
        model.editDocument(doc.replacing(selection: []))
    }

    public func unlockAll() {
        let doc = model.document

        func unlockChildren(_ elements: [Element]) -> [Element] {
            elements.map { elem in
                switch elem {
                // T4: unlocking speaks to `locked`; every other field of every
                // container this walk rebuilds comes back untouched. The three
                // inline literals this replaced kept five or six of eleven
                // fields, so unlock-all destroyed the `id` of EVERY layer and
                // group in the document (and a Group's `name` besides). Rust's
                // `unlock_element` is clone-then-mutate and never had the hole.
                case .group(let g):
                    var v = g.withChildren(unlockChildren(g.children))
                    v.locked = false
                    return Element.group(v)
                case .layer(let l):
                    var v = l.withChildren(unlockChildren(l.children))
                    v.locked = false
                    return Element.layer(v)
                default:
                    return elem.isLocked ? elem.withLocked(false) : elem
                }
            }
        }
        let newLayers = doc.layers.map { layer -> Layer in
            var v = layer.withChildren(unlockChildren(layer.children))
            v.locked = false
            return v
        }
        // UNLOCK ALL PRESERVES THE SELECTION (RULED 2026-07-29). This used to
        // REPLACE it with every path just unlocked, while Rust CLEARED it — a
        // live divergence on a shared verb, and `actions.yaml` describes
        // `unlock_all` without mentioning the selection at all.
        //
        // The PRESERVATION LAW settles it: an edit changes what it speaks to
        // and preserves the rest, and selection order is part of the document
        // (§10/D6). Unlock All speaks to `locked`; the selection is the rest.
        //
        // Lock and Hide DO clear, and actions.yaml gives the reason — "because
        // nothing downstream refuses to move or delete a selected element for
        // being locked". That is a workaround for the enforcement §15 will
        // add, and it does not apply here: unlocking makes nothing
        // unselectable, so clearing would destroy artist state for nothing.
        //
        // Deleting the re-selection also retires a second defect inside the
        // first: `collectLocked` began at depth 2, so a LAYER's own lock was
        // never collected and the replacement selection silently omitted it.
        model.editDocument(doc.replacing(layers: newLayers))
    }

    /// Set every element in the current selection to
    /// `Visibility.invisible` and clear the selection.
    ///
    /// If an element is a Group or Layer, only the container's own
    /// flag is set — a parent's `.invisible` caps every descendant,
    /// so the effect reaches the whole subtree without rewriting
    /// every node.
    public func hideSelection() {
        var doc = model.document
        if doc.selection.isEmpty { return }
        for es in doc.selection {
            let elem = doc.getElement(es.path)
            doc = doc.replaceElement(es.path, with: elem.withVisibility(.invisible))
        }
        model.editDocument(doc.replacing(selection: []))
    }

    /// Traverse the document, set every element whose own visibility
    /// is `Visibility.invisible` back to `Visibility.preview`, and
    /// replace the current selection with exactly the paths that were
    /// shown. Elements that are effectively invisible only because an
    /// ancestor is invisible are *not* individually modified — it is
    /// the ancestor whose own flag is unset, and that cascades.
    public func showAll() {
        let doc = model.document
        var shownPaths: [ElementPath] = []

        func showIn(_ elem: Element, _ path: ElementPath) -> Element {
            var newElem = elem
            if elem.visibility == .invisible {
                newElem = elem.withVisibility(.preview)
                shownPaths.append(path)
            }
            // T4: show-all speaks to `visibility`, already written onto
            // `newElem` above. Rebuilding the container to carry the rewritten
            // children must change NOTHING else — the two inline literals this
            // replaced kept five or six of eleven fields, so showing all
            // destroyed the `id` of every layer and group in the document (and
            // a Group's `name`). Rust's `show_all_in` is clone-then-mutate.
            switch newElem {
            case .group(let g):
                return .group(g.withChildren(g.children.enumerated().map { (i, c) in
                    showIn(c, path + [i])
                }))
            case .layer(let l):
                return .layer(l.withChildren(l.children.enumerated().map { (i, c) in
                    showIn(c, path + [i])
                }))
            default:
                return newElem
            }
        }

        let newLayers: [Layer] = doc.layers.enumerated().map { (li, layer) in
            let shown = showIn(.layer(layer), [li])
            // showIn preserves the Element variant: a .layer input always produces a .layer output.
            guard case .layer(let l) = shown else { fatalError("unreachable") }
            return l
        }
        var newSelection: Selection = []
        for path in shownPaths {
            newSelection.append(ElementSelection.all(path))
        }
        model.editDocument(doc.replacing(layers: newLayers, selection: newSelection))
    }

    /// Recursively flatten every unlocked group across all layers (locked
    /// groups are kept, but their children are still flattened). Moved here
    /// from `MenuActions` 2026-10-25 so the op layer (`ungroup_all`, reached by
    /// the YAML's `doc.op`) runs this law; Rust `Controller::ungroup_all`. No-op (no undo
    /// step) when nothing changed. Undoable: editDocument self-brackets one undo
    /// step.
    ///
    /// PRESERVATION. Ungroup All speaks to group NESTING and to the selection.
    /// Everything else — a kept locked group's name, id, mask, blend mode and
    /// opacity flags; every layer's own attributes; the document's symbols,
    /// artboards, artboard options, Document Setup and print preferences — is a
    /// bystander and comes back untouched. That is structural here, not a
    /// checklist: the three writes below are clone-then-mutate
    /// (``Group/withChildren(_:)``, ``Layer/withChildren(_:)``,
    /// ``Document/replacing(layers:symbols:selectedLayer:selection:artboards:artboardOptions:documentSetup:printPreferences:)``),
    /// so there is no field list that can fall behind the structs.
    ///
    /// This body used to rebuild all three through their memberwise
    /// initializers naming 4 of 11, 5 of 11 and 3 of 8 fields — the Swift
    /// copy-site omission class (EDIT_SEMANTICS_FREEZE.md §3.1), landing at a
    /// shipping menu action. Ungroup All DELETED every artboard and reset the
    /// Print dialog; a kept locked group lost its name, id and mask. Rust never
    /// had the defect (`(**child).clone()` / `new_doc.layers = new_layers`,
    /// `controller.rs:2348,2376` — the same in-place shape). Gated by
    /// `UngroupAllPreservationTests`, which asserts BY VALUE.
    ///
    /// "Unlocked" is INHERITED (transcripts/LAYER_STRUCTURE.md §13): a Group
    /// inside a locked layer or a locked group is left alone, structure
    /// included, exactly as one with its own flag set is.
    public func ungroupAll() {
        let doc = model.document
        var changed = false

        // `ancestorLocked` is the INHERITED half of the lock read
        // (transcripts/LAYER_STRUCTURE.md §13): a Group survives when its own
        // flag is set OR when anything it sits inside is locked. This is the
        // same `effectiveLocked` fold, threaded through a walk that already has
        // the ancestors in hand. It is NOT a new guard — `ungroup_all` always
        // read lock; §13 changed what the word means.
        func flatten(_ children: [Element], _ ancestorLocked: Bool) -> [Element] {
            var result: [Element] = []
            for child in children {
                switch child {
                case .group(let g) where !(ancestorLocked || g.locked):
                    changed = true
                    result.append(contentsOf: flatten(g.children, false))
                case .group(let g):
                    // Locked group: recurse into children but keep the group
                    result.append(.group(g.withChildren(flatten(g.children, true))))
                default:
                    result.append(child)
                }
            }
            return result
        }

        let newLayers = doc.layers.map { $0.withChildren(flatten($0.children, $0.locked)) }
        guard changed else { return }
        // Undoable: editDocument self-brackets one undo step.
        model.editDocument(doc.replacing(layers: newLayers, selection: []))
    }

    /// Group the selected elements into a new Group. **R1 — group ALWAYS
    /// flattens** (transcripts/LAYER_STRUCTURE.md §3, ratified 2026-07-28).
    ///
    /// Every selected element becomes a child of the new Group regardless of
    /// where it came from — across layers, across sibling groups, at any
    /// depth. There is no refusal and no silent no-op. This replaced a guard
    /// that required all selected paths to share one parent prefix; with it,
    /// Cmd+G on a selection spanning two layers did nothing and said nothing
    /// (defect D2). The guard was about PARENTS, not layers: a selection
    /// spanning two different Groups failed identically.
    ///
    /// **Why flattening rather than preservation.** A Group is an element and
    /// its children are its children; there is no representation in which one
    /// Group's children live in two different parents. Unlike paste there is
    /// no structure-preserving option to choose between, so this is the
    /// Preservation Law's *what it cannot preserve it must not guess* clause
    /// resolved by T3's documented default.
    ///
    /// **Placement: the FRONTMOST selected element's parent, at the z-slot
    /// that element vacates.** Frontmost is the GREATEST path — paths sort
    /// ascending and the canvas paints layers forward, so a higher index
    /// paints later and therefore on top. Same rule BOOLEAN.md fixes and
    /// `makeCompoundShape` already implements with the last operand. Placing
    /// the group frontmost minimises visual change: it renders roughly where
    /// the frontmost member already rendered, instead of hurling the selection
    /// backward past unrelated content.
    ///
    /// Note this half of R1 also corrects the SAME-PARENT case. `actions.yaml`
    /// §group has always said the group "inherits the z-order position of the
    /// frontmost selected object"; both ports inserted at `paths[0]`, the
    /// BACKMOST. The two agree only when the selection is contiguous, which is
    /// why the existing corpus golden never saw it.
    ///
    /// **On electing a winner from geometry.** The Preservation Law forbids
    /// electing an IDENTITY winner from geometry, z-order included, and this
    /// is deliberately NOT that. Identity here is a FRESH group — a 0 -> 1
    /// creation under the cardinality law, wearing default properties and
    /// never a member's id — while z-order is being used for PLACEMENT, which
    /// is inherently an ordering concern. The surface resemblance will
    /// otherwise read as a contradiction.
    ///
    /// **Emptied source containers are KEPT — both layers and groups.** A
    /// container the selection drained was never what the edit spoke to; it is
    /// a bystander (T4), and it carries a name, an id and blend flags that
    /// deleting would destroy on an unrequested 1 -> 0. This is NOT the orphan
    /// D3 was fixed for: there a container was emptied by a WRONG insert that
    /// should have landed inside it, whereas here the emptying is the correct
    /// consequence of a move the artist asked for.
    ///
    /// Twin probes: `Tests/Document/GroupFlattenTests.swift` and the Rust
    /// `r1_*` tests in `jas_dioxus/src/document/controller.rs`, case for case,
    /// plus the shared corpus family `test_fixtures/actions/group_flatten.json`.
    public func groupSelection() {
        let doc = model.document
        guard !doc.selection.isEmpty else { return }
        // `Selection` is a Set here and a Vec in Rust, so this sort is what
        // makes the two ports agree on document order at all.
        let sorted = doc.selection.map(\.path).sorted { $0.lexicographicallyPrecedes($1) }
        var paths: [ElementPath] = []
        for p in sorted where paths.last != p { paths.append(p) }
        // An ancestor carries its own children, so a selected path that sits
        // UNDER another selected path is dropped from the move. Without this,
        // selecting a Group and one of its children would clone the child into
        // the new group AND leave it inside the cloned subtree: the same
        // element twice, one live id duplicated.
        //
        // UNRULED, and taken as the conservative reading rather than as law:
        // brief §6 open question 3 (mixed DEPTHS) is not settled, and this is
        // the sub-case where the naive reading is not merely debatable but
        // unsafe. Banked for JYH.
        let roots = paths.filter { p in
            !paths.contains { q in
                q != p && p.count > q.count && Array(p.prefix(q.count)) == q
            }
        }
        guard roots.count >= 2 else { return }
        // Rust resolves each path with `get_element`, which returns None for a
        // stale path and makes the whole operation a silent no-op. Swift's
        // `getElement` INDEXES and would trap, so the same staleness that is
        // quiet in Rust would be a crash here. Check resolvability first.
        guard roots.allSatisfy({ pathResolves(doc, $0) }) else { return }
        let elements = roots.map { doc.getElement($0) }
        // The destination: the FRONTMOST root's own path, with each component
        // shifted down by the deletions that land EARLIER in that same
        // container. A deleted path shifts `front[k]` exactly when it is a
        // direct child of `front[..k]` with a smaller index — deleting a whole
        // subtree removes one entry from its parent, so every later sibling
        // (including an ANCESTOR of the frontmost element) slides back one.
        let front = roots[roots.count - 1]
        var insertPath = front
        for k in 0..<front.count {
            let shift = roots.filter { d in
                d != front && d.count == k + 1
                    && Array(d.prefix(k)) == Array(front.prefix(k)) && d[k] < front[k]
            }.count
            insertPath[k] -= shift
        }
        // Delete the sources in reverse document order (descending paths keep
        // the remaining indices valid). `deleteElement` recurses.
        var newDoc = doc
        for path in roots.reversed() {
            newDoc = newDoc.deleteElement(path)
        }
        // The new Group is a fresh 0 -> 1 container: it never wears a member's
        // identity.
        let group = Element.group(Group(children: elements))
        // Insert at the destination's TRUE depth. This previously read only
        // `insertPath[1]` and inserted into `layers[insertPath[0]].children`,
        // discarding every deeper component -- so grouping a selection that
        // already lived inside a Group placed the new group one level too high
        // AND left the emptied container behind as an orphan (D3).
        // `deleteElement` recurses correctly, so the delete and the insert
        // disagreed about depth inside a single operation. Mirrors Rust's
        // `insert_element_at`, which recurses on `&path[1..]`.
        // Gate: Tests/Document/NestedGroupProbeTests.swift, and its Rust twin
        // `grouping_inside_a_group_stays_inside_that_group`.
        let parentPath = Array(insertPath.dropLast())
        let childIdx = insertPath.last ?? 0
        let inserted = insertElementAtPath(newDoc, parentPath, childIdx, group)
        let newSelection: Selection = [ElementSelection.all(insertPath)]
        model.editDocument(inserted.replacing(selection: newSelection))
    }

    /// True when every component of `path` addresses a real child, so
    /// `Document.getElement` will not trap. Rust's `get_element` returns an
    /// Option and its callers no-op on None; this is the Swift equivalent of
    /// that check, kept local to the one caller that needs it.
    private func pathResolves(_ doc: Document, _ path: ElementPath) -> Bool {
        guard let first = path.first, first >= 0, first < doc.layers.count else { return false }
        var node: Element = .layer(doc.layers[first])
        for idx in path.dropFirst() {
            let kids = groupChildContainer(node)
            guard idx >= 0, idx < kids.count else { return false }
            node = kids[idx]
        }
        return true
    }

    /// The children of `elem` if it is a container, else []. Mirrors the same
    /// container set `Document.getElement` walks.
    private func groupChildContainer(_ elem: Element) -> [Element] {
        switch elem {
        case .group(let g): return g.children
        case .layer(let l): return l.children
        case .live(.compoundShape(let c)): return c.operands
        default: return []
        }
    }

    /// Ungroup all selected Group elements, replacing each with its children.
    /// After ungrouping, the selection contains the formerly-grouped children.
    public func ungroupSelection() {
        let doc = model.document
        guard !doc.selection.isEmpty else { return }
        // Collect selected paths that are Groups
        var groupPaths: [ElementPath] = []
        for es in doc.selection {
            let elem = doc.getElement(es.path)
            if case .group = elem {
                groupPaths.append(es.path)
            }
        }
        guard !groupPaths.isEmpty else { return }
        groupPaths.sort { $0.lexicographicallyPrecedes($1) }
        // Reverse path order ungroups a descendant before its ancestor, and
        // ungrouping a path edits only its parent at indices >= its own. The
        // members splice into the group's OWN parent (MENU.md), and the
        // selection is remapped in the same walk (STATUS-jas item 20: a
        // separate offset pass carried one parent's shift into the next).
        var newDoc = doc
        var recorded: [ElementPath] = []
        for gpath in groupPaths.reversed() where gpath.count >= 2 {
            guard case .group(let g) = newDoc.getElement(gpath) else { continue }
            let n = g.children.count
            let parent = Array(gpath.dropLast())
            let idx = gpath[gpath.count - 1]
            newDoc = newDoc.deleteElement(gpath)
            var siblings = childrenOfPath(newDoc, parent)
            siblings.insert(contentsOf: g.children, at: idx)
            // setChildrenOfPath rebuilds the container with withChildren, so a
            // layer keeps every field (the T4 bystander clause).
            newDoc = setChildrenOfPath(newDoc, parent, siblings)
            recorded = recorded.map { p in
                if p.count > gpath.count && Array(p.prefix(gpath.count)) == gpath {
                    return parent + [idx + p[gpath.count]] + Array(p.dropFirst(gpath.count + 1))
                }
                if p.count > parent.count && Array(p.prefix(parent.count)) == parent && p[parent.count] > idx {
                    var q = p
                    q[parent.count] += n - 1
                    return q
                }
                return p
            }
            recorded += (0..<n).map { parent + [idx + $0] }
        }
        var seen = Set<ElementPath>()
        let newSelection: Selection = recorded
            .filter { seen.insert($0).inserted }
            .sorted { $0.lexicographicallyPrecedes($1) }
            .map { ElementSelection.all($0) }
        model.editDocument(newDoc.replacing(selection: newSelection))
    }

    /// MAKE COMPOUND SHAPE (S3 §2): Alt/Option-click on UNION, without the
    /// `last_boolean_op` write (that write is the yaml's, and Make's action
    /// has none).
    public func makeCompoundShape() {
        makeCompoundShape(operation: .union)
    }

    /// Create a live compound shape from the selection (S3 §2). The selected
    /// elements (roots only: a selected descendant of a selected element rides
    /// inside it) leave their parent and become the operands, back to front,
    /// each keeping its id and every field. The compound stands where the
    /// BACKMOST operand stood (S3 §2, DRAFT 5), wears a FRESH identity (minted only when an
    /// operand carried an id, exactly as a fresh UNION result: S1 §4) and the
    /// frontmost operand's paint (resolved by S4 §1), and is alone selected.
    /// Fewer than two operands, or operands that do not share one parent:
    /// nothing happens and no undo step is added (S3 §2, A9).
    public func makeCompoundShape(operation: CompoundOperation) {
        let doc = model.document
        guard let found = booleanSiblingOperands(doc, eligible: { _ in true }) else { return }
        let (parent, indices) = (found.parent, found.indices)
        let kids = childrenOfPath(doc, parent)
        let operands = indices.map { kids[$0] }
        guard let front = operands.last else { return }
        var id: String? = nil
        if operands.contains(where: booleanCarriesId) {
            var existing = doc.elementIds
            guard let minted = mintUniqueIds(1, existing: &existing, mint: { generateElementId() })
            else { return }
            id = minted[0]
        }
        let src = booleanPaintSource(front)
        let compound = Element.live(.compoundShape(CompoundShape(
            operation: operation, operands: operands, name: nil, id: id,
            fill: src.fill, stroke: src.stroke, opacity: booleanComposedOpacity(front),
            blendMode: front.blendMode)))
        // The compound stands where the BACKMOST operand stood (S3 §2, DRAFT 5,
        // A27: S1 §5's one rule). With contiguous operands that is the
        // frontmost's place too; an element that stood between the operands
        // stands in front of the compound.
        let opSet = Set(indices)
        var newKids: [Element] = []
        var at = 0
        for (i, child) in kids.enumerated() {
            if i == indices[0] {
                at = newKids.count
                newKids.append(compound)
            } else if !opSet.contains(i) {
                newKids.append(child)
            }
        }
        let newDoc = setChildrenOfPath(doc, parent, newKids)
        model.editDocument(newDoc.replacing(selection: [.all(parent + [at])]))
    }

    /// Alt/Option-click on UNION, SUBTRACT_FRONT, INTERSECTION or EXCLUDE
    /// (S3 §2): a compound with that operation. Any other name does nothing.
    public func applyCompoundCreation(_ opName: String) {
        guard let op = CompoundOperation(rawValue: opName) else { return }
        makeCompoundShape(operation: op)
    }

    /// The selected compound shapes, reached through selected groups and
    /// layers (a selected group's compound is released or expanded too), each
    /// in a group or layer, outermost only, in document order.
    private func selectedCompoundPaths(_ doc: Document) -> [ElementPath] {
        func walk(_ elem: Element, _ path: ElementPath, _ out: inout [ElementPath]) {
            switch elem {
            case .live(.compoundShape): out.append(path)
            case .group(let g): for (i, c) in g.children.enumerated() { walk(c, path + [i], &out) }
            case .layer(let l): for (i, c) in l.children.enumerated() { walk(c, path + [i], &out) }
            default: break
            }
        }
        var found: [ElementPath] = []
        for es in doc.selection {
            if let e = doc.tryGetElement(es.path) { walk(e, es.path, &found) }
        }
        let unique = Array(Set(found)).sorted { $0.lexicographicallyPrecedes($1) }
        return unique.filter { p in
            guard p.count >= 2, let parent = doc.tryGetElement(Array(p.dropLast())),
                  booleanIsContainer(parent) else { return false }
            return !unique.contains { q in q.count < p.count && Array(p.prefix(q.count)) == q }
        }
    }

    /// Replace each compound at `paths` (document order) by `replacement(i)`,
    /// in its own slot, and select exactly the replacements. One undo step.
    private func replaceCompounds(_ doc: Document, _ paths: [ElementPath],
                                  _ replacement: (Int) -> [Element]) {
        var newDoc = doc
        var recorded: [ElementPath] = []
        for (i, path) in paths.enumerated().reversed() {
            let parent = Array(path.dropLast())
            let idx = path[path.count - 1]
            let items = replacement(i)
            var siblings = childrenOfPath(newDoc, parent)
            siblings.replaceSubrange(idx...idx, with: items)
            newDoc = setChildrenOfPath(newDoc, parent, siblings)
            let shift = items.count - 1
            recorded = recorded.map { p in
                if p.count > parent.count && Array(p.prefix(parent.count)) == parent
                    && p[parent.count] > idx {
                    var q = p
                    q[parent.count] += shift
                    return q
                }
                return p
            }
            recorded += (0..<items.count).map { parent + [idx + $0] }
        }
        let selection: Selection = recorded
            .sorted { $0.lexicographicallyPrecedes($1) }
            .map { ElementSelection.all($0) }
        model.editDocument(newDoc.replacing(selection: selection))
    }

    /// RELEASE TRANSFORM (council 2026-10-16, ruling 4; route 4 slice 3):
    /// every selected Transformed wrapper, through groups and layers, is
    /// replaced IN PLACE by `TransformedElem.released()`. 1 -> 1, so the
    /// selection is kept. One undo step; nothing to release is a no-op with
    /// no step. Mirrors jas_dioxus `Controller::release_transform`.
    public func releaseTransform() {
        let doc = model.document
        func wrappers(_ elem: Element, _ path: ElementPath, _ out: inout [ElementPath]) {
            switch elem {
            case .live(.transformed): out.append(path)
            case .group(let g): for (i, c) in g.children.enumerated() { wrappers(c, path + [i], &out) }
            case .layer(let l): for (i, c) in l.children.enumerated() { wrappers(c, path + [i], &out) }
            default: break
            }
        }
        var paths: [ElementPath] = []
        for es in doc.selection { wrappers(doc.getElement(es.path), es.path, &paths) }
        guard !paths.isEmpty else { return }
        var newDoc = doc
        for path in Set(paths) {
            if case .live(.transformed(let t)) = newDoc.getElement(path) {
                newDoc = newDoc.replaceElement(path, with: t.released())
            }
        }
        model.editDocument(newDoc)
    }

    /// RELEASE COMPOUND SHAPE (S3 §4): each selected compound is replaced, in
    /// its own slot, by its operands in operand-list order, each keeping its
    /// own id, fields and opacity (S3 §7 A23); the compound's id and paint end.
    /// Exactly the released operands are selected afterwards. One undo step;
    /// with no compound selected, nothing happens.
    public func releaseCompoundShape() {
        let doc = model.document
        let paths = selectedCompoundPaths(doc)
        guard !paths.isEmpty else { return }
        replaceCompounds(doc, paths) { i in
            guard case .live(.compoundShape(let cs)) = doc.getElement(paths[i]) else { return [] }
            return cs.release()
        }
    }

    /// EXPAND COMPOUND SHAPE (S3 §3): each selected compound is replaced, in
    /// its own slot, by one product per connected piece of R(c)
    /// (``CompoundShape/expand(precision:)``). One piece keeps the compound's
    /// id; two or more are each minted, in document order. An empty compound
    /// is deleted. Exactly the products are selected afterwards. One undo
    /// step; with no compound selected, nothing happens.
    public func expandCompoundShape() {
        let doc = model.document
        let paths = selectedCompoundPaths(doc)
        guard !paths.isEmpty else { return }
        var products: [[Element]] = paths.map { p in
            guard case .live(.compoundShape(let cs)) = doc.getElement(p) else { return [] }
            return cs.expand(precision: DEFAULT_PRECISION)
        }
        let need = products.filter { $0.count >= 2 }.reduce(0) { $0 + $1.count }
        if need > 0 {
            var existing = doc.elementIds
            guard var minted = mintUniqueIds(need, existing: &existing, mint: { generateElementId() })
            else { return }
            for i in products.indices where products[i].count >= 2 {
                products[i] = products[i].map { $0.withId(minted.removeFirst()) }
            }
        }
        replaceCompounds(doc, paths) { products[$0] }
    }

    /// The operands of a boolean operation (S1 §1): the selected ROOTS (a
    /// selected element inside another selected element rides inside it),
    /// those `eligible`, in document order. They must number at least two and
    /// share one parent, a group or a layer; otherwise `nil`, and the
    /// operation does nothing (S1 §9 O-2 and S3 §2 A9, chosen alike).
    private func booleanSiblingOperands(
        _ doc: Document, eligible: (Element) -> Bool
    ) -> (parent: ElementPath, indices: [Int])? {
        let sorted = doc.selection.map(\.path).sorted { $0.lexicographicallyPrecedes($1) }
        var paths: [ElementPath] = []
        for p in sorted where paths.last != p { paths.append(p) }
        let roots = paths.filter { p in
            !paths.contains { q in q != p && p.count > q.count && Array(p.prefix(q.count)) == q }
        }
        let candidates = roots.filter { p in
            guard p.count >= 2, pathResolves(doc, p) else { return false }
            return eligible(doc.getElement(p))
        }
        guard candidates.count >= 2 else { return nil }
        let parent = Array(candidates[0].dropLast())
        guard candidates.allSatisfy({ Array($0.dropLast()) == parent }),
              let parentElem = doc.tryGetElement(parent), booleanIsContainer(parentElem)
        else { return nil }
        return (parent, candidates.map { $0[$0.count - 1] })
    }

    /// Whether an element can be a destructive operand: a shape with a region
    /// (rect, ellipse, polygon, polyline, path; a line's region is empty), a
    /// group (S4) or a compound shape (S3 §5). Text and the other live kinds
    /// are not (outside the feature) and stay as they are.
    private static func booleanEligible(_ e: Element) -> Bool {
        switch e {
        case .rect, .ellipse, .polygon, .polyline, .path, .line, .group: return true
        case .live(.compoundShape): return true
        default: return false
        }
    }

    /// THE NINE DESTRUCTIVE OPERATIONS (S1 §2–§5), with the options of S2 §6.
    ///
    /// Operands are e1 (backmost) … en (frontmost), all children of one
    /// parent. Each product is regenerated from its region (S1 §3), placed by
    /// S1 §5, and identified by S1 §4. Afterwards exactly the products are
    /// selected. The whole click is one undo step; a click with fewer than
    /// two eligible sibling operands, or an unknown name, changes nothing and
    /// adds no step.
    public func applyDestructiveBoolean(
        _ opName: String, options: BooleanOptions = BooleanOptions()
    ) {
        guard let op = DestructiveBoolean(rawValue: opName) else { return }
        let doc = model.document
        guard let found = booleanSiblingOperands(doc, eligible: Controller.booleanEligible)
        else { return }
        let (parent, indices) = (found.parent, found.indices)
        let kids = childrenOfPath(doc, parent)
        let operands = indices.map { kids[$0] }
        let n = operands.count
        let precision = options.effectivePrecision
        let regions = operands.map {
            booleanDropEmptyRings(booleanOperandRegion($0, precision: precision))
        }
        func continuesPath(_ e: Element) -> Bool {
            if case .path = booleanPaintSource(e) { return true }
            return false
        }
        func survivor(_ k: Int, _ region: BoolPolygonSet) -> BooleanPlannedProduct {
            let e = operands[k]
            // A leaf survivor keeps every field. A GROUP survivor takes the
            // fields its MEMBERS vote for, never one leaf's (S4 §3, DRAFT 2);
            // its paint is still S4 §1's. Its id: the group's own (S4 leaves
            // it open; see SYNTH-NOTES.md).
            let common = booleanIsContainer(e)
                ? booleanMergedCommon(booleanOperandLeaves(e), front: booleanPaintSource(e),
                                      frontOperand: e)
                : booleanOwnCommon(e)
            return BooleanPlannedProduct(slot: k, region: region, common: common,
                                         idPolicy: .keep(e.id), continuesPath: continuesPath(e))
        }
        func fresh(_ members: [Int], _ region: BoolPolygonSet) -> BooleanPlannedProduct {
            let front = operands[members[members.count - 1]]
            let voters = members.flatMap { booleanOperandLeaves(operands[$0]) }
            let common = booleanMergedCommon(voters, front: booleanPaintSource(front),
                                             frontOperand: front)
            let anyId = members.contains { booleanCarriesId(operands[$0]) }
            return BooleanPlannedProduct(slot: members[members.count - 1], region: region,
                                         common: common, idPolicy: anyId ? .mint : .keep(nil),
                                         continuesPath: false)
        }
        // TRIM's visible parts: R(ei) \ ∪(j > i) R(ej). The frontmost is unchanged.
        func trimmed() -> [BoolPolygonSet] {
            var out = Array(repeating: BoolPolygonSet(), count: n)
            var cover = regions[n - 1]
            out[n - 1] = regions[n - 1]
            for i in stride(from: n - 2, through: 0, by: -1) {
                out[i] = booleanDropEmptyRings(booleanSubtract(regions[i], cover))
                cover = booleanUnion(cover, regions[i])
            }
            return out
        }

        var planned: [BooleanPlannedProduct] = []
        switch op {
        case .union, .intersection, .exclude:
            let cop: CompoundOperation = op == .union ? .union : op == .intersection ? .intersection : .exclude
            let region = booleanDropEmptyRings(applyOperation(cop, regions))
            if !region.isEmpty { planned.append(fresh(Array(0..<n), region)) }
        case .subtractFront:
            for k in 0..<(n - 1) {
                let r = booleanDropEmptyRings(booleanSubtract(regions[k], regions[n - 1]))
                if !r.isEmpty { planned.append(survivor(k, r)) }
            }
        case .subtractBack:
            for k in 1..<n {
                let r = booleanDropEmptyRings(booleanSubtract(regions[k], regions[0]))
                if !r.isEmpty { planned.append(survivor(k, r)) }
            }
        case .crop:
            for k in 0..<(n - 1) {
                let r = booleanDropEmptyRings(booleanIntersect(regions[k], regions[n - 1]))
                if !r.isEmpty { planned.append(survivor(k, r)) }
            }
        case .trim:
            for (k, r) in trimmed().enumerated() where !r.isEmpty { planned.append(survivor(k, r)) }
        case .merge:
            let visible = trimmed()
            let alive = (0..<n).filter { !visible[$0].isEmpty }
            // Union-find over the survivors that touch and whose fills match.
            var root = Array(0..<n)
            func find(_ x: Int) -> Int {
                var x = x
                while root[x] != x { root[x] = root[root[x]]; x = root[x] }
                return x
            }
            for (ai, a) in alive.enumerated() {
                for b in alive[(ai + 1)...]
                where find(a) != find(b) && booleanFillsMatch(operands[a], operands[b])
                    && booleanRegionsTouch(visible[a], visible[b]) {
                    root[find(b)] = find(a)
                }
            }
            var groups: [Int: [Int]] = [:]
            for k in alive { groups[find(k), default: []].append(k) }
            for k in alive {
                let members = groups[find(k)]!
                if members.count == 1 {
                    planned.append(survivor(k, visible[k]))
                } else if k == members[members.count - 1] {
                    let region = booleanDropEmptyRings(booleanUnionAll(members.map { visible[$0] }))
                    if !region.isEmpty { planned.append(fresh(members, region)) }
                }
            }
        case .divide:
            // The incremental split, back to front (S1 §5, DRAFT 4): each
            // later operand splits every piece it overlaps into the overlap,
            // then the remainder, in place; then its part no operand behind it
            // covers is added at the END of the whole sequence, after every
            // piece, split or not (S1 §5, DRAFT 7; E69, E70). Covering sets
            // stay distinct, so each piece
            // is already everything its covering set covers (S1 §2).
            var pieces: [(region: BoolPolygonSet, cover: [Int])] = []
            if !regions[0].isEmpty { pieces.append((regions[0], [0])) }
            for k in 1..<n {
                var next: [(region: BoolPolygonSet, cover: [Int])] = []
                for p in pieces {
                    let overlap = booleanDropEmptyRings(booleanIntersect(p.region, regions[k]))
                    let rest = booleanDropEmptyRings(booleanSubtract(p.region, regions[k]))
                    if !overlap.isEmpty { next.append((overlap, p.cover + [k])) }
                    if !rest.isEmpty { next.append((rest, p.cover)) }
                }
                let behind = booleanUnionAll(Array(regions[0..<k]))
                let own = booleanDropEmptyRings(booleanSubtract(regions[k], behind))
                if !own.isEmpty { next.append((own, [k])) }
                pieces = next
            }
            // A fragment's designated operand is the frontmost of its set.
            var kept = pieces.map { (region: $0.region, designated: $0.cover[$0.cover.count - 1]) }
            if options.divideRemoveUnpainted {
                kept = kept.filter { f in
                    let s = booleanPaintSource(operands[f.designated])
                    return s.fill != nil || s.stroke != nil
                        || s.fillGradient != nil || s.strokeGradient != nil
                }
            }
            var designates: [Int: Int] = [:]
            for f in kept { designates[f.designated, default: 0] += 1 }
            for f in kept {
                let d = operands[f.designated]
                let policy: BooleanIdPolicy
                if designates[f.designated]! >= 2 {
                    policy = .mint  // ALWAYS-MINT (S1 §4, the cardinality law)
                } else if booleanIsContainer(d) {
                    // S4 §3: a group's own id never rides; MINT-WHERE-CARRIED.
                    policy = booleanCarriesId(d) ? .mint : .keep(nil)
                } else {
                    policy = .keep(d.id)
                }
                // Every fragment stands, in the incremental-split sequence,
                // where the BACKMOST operand stood (S1 §5, DRAFT 5; E56, E57).
                planned.append(BooleanPlannedProduct(
                    slot: 0, region: f.region, common: booleanOwnCommon(d),
                    idPolicy: policy, continuesPath: continuesPath(d)))
            }
        }

        // Ids, minted in product order (slot, then sequence).
        planned = planned.enumerated()
            .sorted { ($0.element.slot, $0.offset) < ($1.element.slot, $1.offset) }
            .map(\.element)
        // Operands that are not contiguous in their parent (S1 §5, DRAFT 6;
        // E58–E66; S4 §4, a group counting as one operand): EVERY product
        // stands where the backmost operand stood, together, in the order the
        // contiguous rule gives them; the elements between stand in front.
        let contiguous = zip(indices, indices.dropFirst()).allSatisfy { $1 == $0 + 1 }
        if !contiguous {
            for i in planned.indices { planned[i].slot = 0 }
        }
        let mintCount = planned.filter { if case .mint = $0.idPolicy { return true }; return false }.count
        var minted: [String] = []
        if mintCount > 0 {
            var existing = doc.elementIds
            guard let ids = mintUniqueIds(mintCount, existing: &existing, mint: { generateElementId() })
            else { return }
            minted = ids
        }
        var slots = Array(repeating: [Element](), count: n)
        for p in planned {
            let id: String?
            switch p.idPolicy {
            case .keep(let kept): id = kept
            case .mint: id = minted.removeFirst()
            }
            if let e = booleanProduct(p.region, p.common, id: id, continuesPath: p.continuesPath,
                                      options: options) {
                slots[p.slot].append(e)
            }
        }
        // Placement (S1 §5): each product in its slot; consumed operands go.
        var slotOf: [Int: Int] = [:]
        for (k, i) in indices.enumerated() { slotOf[i] = k }
        var newKids: [Element] = []
        var selected: [Int] = []
        for (i, child) in kids.enumerated() {
            if let k = slotOf[i] {
                for e in slots[k] {
                    selected.append(newKids.count)
                    newKids.append(e)
                }
            } else {
                newKids.append(child)
            }
        }
        let newDoc = setChildrenOfPath(doc, parent, newKids)
        model.editDocument(newDoc.replacing(selection: selected.map { .all(parent + [$0]) }))
    }

    /// REPEAT BOOLEAN OPERATION (S2 §3): run the operation `lastOp` names on
    /// the CURRENT selection, exactly as a click on its button would (a
    /// `"<op>_compound"` name creates a compound, S3 §5). It runs only under
    /// S2 §2's rule — something remembered and at least two selected — and is
    /// exactly one undo step, because the operation it runs is (the action's
    /// `snapshot` adds none on this route); a Repeat that changes nothing adds
    /// no step.
    public func applyRepeatBooleanOperation(
        _ lastOp: String?, options: BooleanOptions = BooleanOptions()
    ) {
        guard let last = lastOp, model.document.selection.count >= 2 else { return }
        let suffix = "_compound"
        if last.hasSuffix(suffix) {
            applyCompoundCreation(String(last.dropLast(suffix.count)))
        } else {
            applyDestructiveBoolean(last, options: options)
        }
    }

    /// Build the document with `fill` applied to every selected element,
    /// WITHOUT committing it. Used by the undoable ``setSelectionFill(_:)``.
    /// Mirrors the Rust `Controller::fill_applied`.
    private func fillApplied(_ fill: Fill?) -> Document {
        var doc = model.document
        if doc.selection.isEmpty { return doc }
        for es in doc.selection {
            let elem = doc.getElement(es.path)
            let newElem = elem.mapPaintable { withFill($0, fill: fill) }
            doc = doc.replaceElement(es.path, with: newElem)
        }
        return doc
    }

    /// Set the fill of every element in the current selection (undoable,
    /// self-bracketing via ``Model/editDocument(_:)``).
    public func setSelectionFill(_ fill: Fill?) {
        if model.document.selection.isEmpty { return }
        model.editDocument(fillApplied(fill))
    }

    /// Build the document with `stroke` applied to every selected element,
    /// WITHOUT committing it. Mirrors the Rust `Controller::stroke_applied`.
    private func strokeApplied(_ stroke: Stroke?) -> Document {
        var doc = model.document
        if doc.selection.isEmpty { return doc }
        for es in doc.selection {
            let elem = doc.getElement(es.path)
            let newElem = elem.mapPaintable { withStroke($0, stroke: stroke) }
            doc = doc.replaceElement(es.path, with: newElem)
        }
        return doc
    }

    /// Set the stroke of every element in the current selection (undoable,
    /// self-bracketing).
    public func setSelectionStroke(_ stroke: Stroke?) {
        if model.document.selection.isEmpty { return }
        model.editDocument(strokeApplied(stroke))
    }

    /// Rewrite each selected element's stroke through `f`, which receives
    /// that element's OWN current stroke (`nil` when it has none).
    ///
    /// Unlike ``setSelectionStroke(_:)`` — which stamps one identical
    /// Stroke across the whole selection — this preserves the per-element
    /// fields `f` leaves alone, so a Stroke-panel edit to one attribute
    /// cannot carry the first element's width / colour onto its siblings.
    /// Used by `applyStrokePanelToSelection`. Mirrors the Rust
    /// `Controller::map_selection_stroke`.
    public func mapSelectionStroke(_ f: (Stroke?) -> Stroke?) {
        guard let doc = strokeMapped(f) else { return }
        model.editDocument(doc)
    }

    /// Live, NON-undoable ``mapSelectionStroke(_:)`` for per-tick
    /// colour-slider drag: undo is captured once on pointer-up by
    /// `setActiveColor`, so the drag must not push checkpoints.
    public func mapSelectionStrokeLive(_ f: (Stroke?) -> Stroke?) {
        guard let doc = strokeMapped(f) else { return }
        model.beginLiveGesture()
        model.setDocumentUnbracketed(doc, intent: .liveDrag)
    }

    private func strokeMapped(_ f: (Stroke?) -> Stroke?) -> Document? {
        var doc = model.document
        if doc.selection.isEmpty { return nil }
        for es in doc.selection {
            let elem = doc.getElement(es.path)
            // The RECOLOUR path, and it must recurse too. `fillMapped` /
            // `strokeMapped` read each element's OWN paint and rewrite it, which
            // is how per-element opacity survives a colour change — and it is
            // the path the COLOR PANEL actually uses (`applyActiveColorWrite`),
            // not the stamp-one-value path. Routing only the stamp path left
            // clicking a swatch with a group selected doing nothing. Found by
            // JYH clicking it, 2026-07-29.
            //
            // The closure reads the LEAF's own paint, so each member is
            // recoloured individually and keeps its own opacity.
            let newElem = elem.mapPaintable { withStroke($0, stroke: f($0.stroke)) }
            doc = doc.replaceElement(es.path, with: newElem)
        }
        return doc
    }

    /// Rewrite each selected element's fill through `f`, which receives
    /// that element's OWN current fill (`nil` when it has none). The
    /// per-element counterpart of ``setSelectionFill(_:)``: preserves the
    /// fields `f` leaves alone (e.g. a colour pick must not reset each
    /// element's fill opacity). Mirrors Rust `map_selection_fill`.
    public func mapSelectionFill(_ f: (Fill?) -> Fill?) {
        guard let doc = fillMapped(f) else { return }
        model.editDocument(doc)
    }

    /// Live, NON-undoable ``mapSelectionFill(_:)`` for per-tick drag.
    public func mapSelectionFillLive(_ f: (Fill?) -> Fill?) {
        guard let doc = fillMapped(f) else { return }
        model.beginLiveGesture()
        model.setDocumentUnbracketed(doc, intent: .liveDrag)
    }

    private func fillMapped(_ f: (Fill?) -> Fill?) -> Document? {
        var doc = model.document
        if doc.selection.isEmpty { return nil }
        for es in doc.selection {
            let elem = doc.getElement(es.path)
            let newElem = elem.mapPaintable { withFill($0, fill: f($0.fill)) }
            doc = doc.replaceElement(es.path, with: newElem)
        }
        return doc
    }

    /// Swap the fill and stroke COLOURS — `workspace/actions.yaml`
    /// `swap_fill_stroke` (Shift+X, the fill/stroke widget arrow, the
    /// Color-panel button).
    ///
    /// Colour-only: each side keeps every one of its own non-colour
    /// attributes (width / cap / join / dash / arrowheads / align / miter,
    /// and each opacity) and takes only the other's colour. It used to build
    /// a bare `Stroke(color:)` / `Fill(color:)` and stamp it over the
    /// selection, so the arrow reset a 5pt dashed arrowheaded line.
    ///
    /// The two colours are sourced from the tab DEFAULTS, which is also what
    /// decides `nil` (no fill / no stroke swaps too). Sourcing them from the
    /// selection instead — which one of the two Swift call sites did — is
    /// wrong per element: a Line holds no fill, so a per-element swap would
    /// hand its stroke a nil colour and swap the stroke away to nothing.
    /// Mirrors the Rust `AppState::swap_fill_stroke` (app_state.rs), which
    /// this is the single Swift statement of: both view call sites route
    /// here rather than each holding a copy of the law.
    public func swapFillStrokeColors() {
        let oldFill = model.defaultFill
        let oldStroke = model.defaultStroke
        let fillColor = oldFill?.color
        let strokeColor = oldStroke?.color
        model.defaultFill = strokeColor.map { ColorPanel.recolorFill(oldFill, $0) }
        model.defaultStroke = fillColor.map { ColorPanel.recolorStroke(oldStroke, $0) }
        guard !model.document.selection.isEmpty else { return }
        // Fill + stroke swap as ONE undo step: withTxn opens the bracket,
        // each mapSelection* (editDocument) joins it. Each mapper hands the
        // element its OWN fill / stroke, so recolouring preserves the rest.
        model.withTxn {
            self.mapSelectionFill { f in strokeColor.map { ColorPanel.recolorFill(f, $0) } }
            self.mapSelectionStroke { s in fillColor.map { ColorPanel.recolorStroke(s, $0) } }
        }
    }

    /// Set strokeBrush on every selected element (paths only). Used
    /// by apply_brush_to_selection / remove_brush_from_selection.
    public func setSelectionStrokeBrush(_ slug: String?) {
        var doc = model.document
        if doc.selection.isEmpty { return }
        for es in doc.selection {
            let elem = doc.getElement(es.path)
            let newElem = elem.mapPaintable { withStrokeBrush($0, strokeBrush: slug) }
            doc = doc.replaceElement(es.path, with: newElem)
        }
        model.editDocument(doc)
    }

    /// Set strokeBrushOverrides on every selected element (paths only).
    public func setSelectionStrokeBrushOverrides(_ overrides: String?) {
        var doc = model.document
        if doc.selection.isEmpty { return }
        for es in doc.selection {
            let elem = doc.getElement(es.path)
            let newElem = elem.mapPaintable { withStrokeBrushOverrides($0, overrides: overrides) }
            doc = doc.replaceElement(es.path, with: newElem)
        }
        model.editDocument(doc)
    }

    /// Set the fillGradient of every element in the current selection.
    /// Phase 5 — pass `nil` to demote (clear gradient; existing solid
    /// fill remains).
    public func setSelectionFillGradient(_ gradient: Gradient?) {
        var doc = model.document
        if doc.selection.isEmpty { return }
        for es in doc.selection {
            let elem = doc.getElement(es.path)
            let newElem = elem.mapPaintable { withFillGradient($0, fillGradient: gradient) }
            doc = doc.replaceElement(es.path, with: newElem)
        }
        model.editDocument(doc)
    }

    /// Every selected paintable member whose active attribute (fill when
    /// `fillOnTop`, else stroke) holds no gradient takes the seed of its own
    /// solid colour; a member holding one keeps it (the fill/stroke widget's
    /// Gradient button, GRADIENT.md §Fill-type coupling). Nothing to promote:
    /// the document is not edited. Rust's
    /// `Controller::promote_selection_to_gradient`.
    public func promoteSelectionToGradient(fillOnTop: Bool) {
        var doc = model.document
        var changed = false
        for es in doc.selection {
            guard let elem = doc.tryGetElement(es.path) else { continue }
            let promoted = elem.mapPaintable { promoteLeafToGradient($0, fillOnTop: fillOnTop) }
            if promoted != elem {
                doc = doc.replaceElement(es.path, with: promoted)
                changed = true
            }
        }
        if changed { model.editDocument(doc) }
    }

    /// Every selected paintable member whose active attribute holds a
    /// gradient takes its first stop as the solid and loses the gradient (the
    /// fill/stroke widget's Color button, GRADIENT.md §Demotion to solid).
    /// Nothing to demote: the document is not edited. Rust's
    /// `Controller::demote_selection_to_solid`.
    public func demoteSelectionToSolid(fillOnTop: Bool) {
        var doc = model.document
        var changed = false
        for es in doc.selection {
            guard let elem = doc.tryGetElement(es.path) else { continue }
            let demoted = elem.mapPaintable { demoteLeafToSolid($0, fillOnTop: fillOnTop) }
            if demoted != elem {
                doc = doc.replaceElement(es.path, with: demoted)
                changed = true
            }
        }
        if changed { model.editDocument(doc) }
    }

    /// Set the strokeGradient of every element in the current selection.
    public func setSelectionStrokeGradient(_ gradient: Gradient?) {
        var doc = model.document
        if doc.selection.isEmpty { return }
        for es in doc.selection {
            let elem = doc.getElement(es.path)
            let newElem = elem.mapPaintable { withStrokeGradient($0, strokeGradient: gradient) }
            doc = doc.replaceElement(es.path, with: newElem)
        }
        model.editDocument(doc)
    }

    // ── Opacity mask lifecycle (OPACITY.md § States) ───────────

    /// Create an opacity mask on every selected element that does not
    /// already have one. The subtree starts as an empty ``Group``;
    /// users populate it via the MASK_PREVIEW click (Phase 4).
    /// ``clip`` and ``invert`` come from the document preferences
    /// ``new_masks_clipping`` / ``new_masks_inverted``.
    public func makeMaskOnSelection(clip: Bool, invert: Bool) {
        var doc = model.document
        if doc.selection.isEmpty { return }
        for es in doc.selection {
            let elem = doc.getElement(es.path)
            if elem.mask != nil { continue }
            let m = Mask(
                subtreeElement: .group(Group(children: [])),
                clip: clip,
                invert: invert,
                disabled: false,
                linked: true,
                unlinkTransform: nil
            )
            doc = doc.replaceElement(es.path, with: withMask(elem, mask: m))
        }
        model.editDocument(doc)
    }

    /// Remove the opacity mask from every selected element.
    public func releaseMaskOnSelection() {
        var doc = model.document
        if doc.selection.isEmpty { return }
        for es in doc.selection {
            let elem = doc.getElement(es.path)
            if elem.mask == nil { continue }
            doc = doc.replaceElement(es.path, with: withMask(elem, mask: nil))
        }
        model.editDocument(doc)
    }

    /// Set `mask.clip` on every selected element that has a mask.
    public func setMaskClipOnSelection(_ clip: Bool) {
        updateMaskOnSelection { old in
            Mask(subtreeElement: old.subtreeElement,
                 clip: clip, invert: old.invert,
                 disabled: old.disabled, linked: old.linked,
                 unlinkTransform: old.unlinkTransform)
        }
    }

    /// Set `mask.invert` on every selected element that has a mask.
    public func setMaskInvertOnSelection(_ invert: Bool) {
        updateMaskOnSelection { old in
            Mask(subtreeElement: old.subtreeElement,
                 clip: old.clip, invert: invert,
                 disabled: old.disabled, linked: old.linked,
                 unlinkTransform: old.unlinkTransform)
        }
    }

    /// Toggle `mask.disabled` on every selected mask, driven by the
    /// first selected element's current state.
    public func toggleMaskDisabledOnSelection() {
        guard let current = firstMask(model.document)?.disabled else { return }
        let newState = !current
        updateMaskOnSelection { old in
            Mask(subtreeElement: old.subtreeElement,
                 clip: old.clip, invert: old.invert,
                 disabled: newState, linked: old.linked,
                 unlinkTransform: old.unlinkTransform)
        }
    }

    /// Toggle `mask.linked` on every selected mask. On unlink, captures
    /// each element's current transform into `unlink_transform`. On
    /// relink, clears `unlink_transform`.
    public func toggleMaskLinkedOnSelection() {
        guard let currentLinked = firstMask(model.document)?.linked else { return }
        let newLinked = !currentLinked
        var doc = model.document
        for es in doc.selection {
            let elem = doc.getElement(es.path)
            guard let old = elem.mask else { continue }
            let newMask = Mask(
                subtreeElement: old.subtreeElement,
                clip: old.clip, invert: old.invert,
                disabled: old.disabled,
                linked: newLinked,
                unlinkTransform: newLinked ? nil : elem.transform
            )
            doc = doc.replaceElement(es.path, with: withMask(elem, mask: newMask))
        }
        model.editDocument(doc)
    }

    /// Internal helper: apply `transform` to every selected element's
    /// mask. Elements without a mask are skipped.
    private func updateMaskOnSelection(_ transform: (Mask) -> Mask) {
        var doc = model.document
        for es in doc.selection {
            let elem = doc.getElement(es.path)
            guard let old = elem.mask else { continue }
            doc = doc.replaceElement(es.path, with: withMask(elem, mask: transform(old)))
        }
        model.editDocument(doc)
    }

    /// Write Character-panel text attributes to every `Text` /
    /// `TextPath` element in the current selection. Non-text elements
    /// in the selection are left alone. Fields not present in `attrs`
    /// preserve their current value on each element. Mirrors the Rust
    /// `apply_character_panel_to_selection` pipeline.
    ///
    /// Recognised keys (mostly string): `font_family`, `font_size`
    /// (number), `font_weight`, `font_style`, `text_decoration`,
    /// `text_transform`, `font_variant`, `baseline_shift`,
    /// `line_height`, `letter_spacing`, `xml_lang`, `aa_mode`,
    /// `rotate`, `horizontal_scale`, `vertical_scale`, `kerning`.
    /// Unknown keys are silently ignored.
    public func setSelectionTextAttributes(_ attrs: [String: Any]) {
        setSelectionTextAttributes(perElement: { _ in attrs })
    }

    /// Apply a PER-ELEMENT character-attribute dict to every selected Text /
    /// TextPath. `build` receives each element, so a field-scoped
    /// Character-panel apply can derive its values from THAT element — the
    /// Leading group's Auto test reads the element's own font size, which one
    /// shared dict cannot express across a mixed selection. Keys the dict
    /// omits are left untouched on the element.
    public func setSelectionTextAttributes(
        perElement build: (Element) -> [String: Any]
    ) {
        var doc = model.document
        if doc.selection.isEmpty { return }
        var changed = false
        for es in doc.selection {
            let elem = doc.getElement(es.path)
            let attrs = build(elem)
            let newElem: Element
            switch elem {
            case .text(let t):
                newElem = .text(Self.applyTextAttrs(t, attrs: attrs))
            case .textPath(let tp):
                newElem = .textPath(Self.applyTextPathAttrs(tp, attrs: attrs))
            default:
                continue
            }
            doc = doc.replaceElement(es.path, with: newElem)
            changed = true
        }
        // Nothing in the selection was text, so there is no edit — and an
        // edit that changes nothing must not become an undo step. Matches
        // the Rust apply's `if changed` guard.
        if changed { model.editDocument(doc) }
    }

    /// Apply a character-attribute dict onto a single `Text`, returning
    /// a new value with only the overlapping keys replaced.
    ///
    /// CLONE-THEN-MUTATE, and it must stay that way. This was an open-coded
    /// rebuild naming 27 of `Text`'s 31 stored properties, so every
    /// Character-panel apply silently destroyed the element's `name`, `id`,
    /// `blendMode` and `mask` — the Swift copy-site omission class
    /// (EDIT_SEMANTICS_FREEZE.md §3.1). The `id` loss is a direct violation of
    /// the Preservation Law: setting a font does not speak to a text element's
    /// identity. Rust's twin
    /// (`app_state.rs::apply_character_panel_to_selection`) is
    /// `let mut new_t = t.clone(); set_character_attrs!(new_t, attrs);` and
    /// always conformed, so the rebuild was also a live port divergence.
    ///
    /// Do NOT repair this shape by adding the four missing arguments — that
    /// is the repair that has failed twice in this class, because the next new
    /// field lands right back in the same place. With `var out = t` there is
    /// no field list left to fall behind. Gated by
    /// `CopySiteOmissionTests.characterApplyKeepsTextIdentityAndPaint` and
    /// structurally by `scripts/check_swift_copy_sites.py`.
    private static func applyTextAttrs(_ t: Text, attrs: [String: Any]) -> Text {
        var out = t
        out.fontFamily = (attrs["font_family"] as? String) ?? t.fontFamily
        out.fontSize = (attrs["font_size"] as? NSNumber)?.doubleValue ?? t.fontSize
        out.fontWeight = (attrs["font_weight"] as? String) ?? t.fontWeight
        out.fontStyle = (attrs["font_style"] as? String) ?? t.fontStyle
        out.textDecoration = (attrs["text_decoration"] as? String) ?? t.textDecoration
        out.textTransform = (attrs["text_transform"] as? String) ?? t.textTransform
        out.fontVariant = (attrs["font_variant"] as? String) ?? t.fontVariant
        out.baselineShift = (attrs["baseline_shift"] as? String) ?? t.baselineShift
        out.lineHeight = (attrs["line_height"] as? String) ?? t.lineHeight
        out.letterSpacing = (attrs["letter_spacing"] as? String) ?? t.letterSpacing
        out.xmlLang = (attrs["xml_lang"] as? String) ?? t.xmlLang
        out.aaMode = (attrs["aa_mode"] as? String) ?? t.aaMode
        out.rotate = (attrs["rotate"] as? String) ?? t.rotate
        out.horizontalScale = (attrs["horizontal_scale"] as? String) ?? t.horizontalScale
        out.verticalScale = (attrs["vertical_scale"] as? String) ?? t.verticalScale
        out.kerning = (attrs["kerning"] as? String) ?? t.kerning
        return out
    }

    /// Apply a character-attribute dict onto a single `TextPath`,
    /// returning a new value with overlapping keys replaced.
    ///
    /// Same clause and same repair as ``applyTextAttrs(_:attrs:)`` — see its
    /// note. The rebuild this replaced named 25 of `TextPath`'s 29 stored
    /// properties and lost the identical four.
    private static func applyTextPathAttrs(_ tp: TextPath, attrs: [String: Any]) -> TextPath {
        var out = tp
        out.fontFamily = (attrs["font_family"] as? String) ?? tp.fontFamily
        out.fontSize = (attrs["font_size"] as? NSNumber)?.doubleValue ?? tp.fontSize
        out.fontWeight = (attrs["font_weight"] as? String) ?? tp.fontWeight
        out.fontStyle = (attrs["font_style"] as? String) ?? tp.fontStyle
        out.textDecoration = (attrs["text_decoration"] as? String) ?? tp.textDecoration
        out.textTransform = (attrs["text_transform"] as? String) ?? tp.textTransform
        out.fontVariant = (attrs["font_variant"] as? String) ?? tp.fontVariant
        out.baselineShift = (attrs["baseline_shift"] as? String) ?? tp.baselineShift
        out.lineHeight = (attrs["line_height"] as? String) ?? tp.lineHeight
        out.letterSpacing = (attrs["letter_spacing"] as? String) ?? tp.letterSpacing
        out.xmlLang = (attrs["xml_lang"] as? String) ?? tp.xmlLang
        out.aaMode = (attrs["aa_mode"] as? String) ?? tp.aaMode
        out.rotate = (attrs["rotate"] as? String) ?? tp.rotate
        out.horizontalScale = (attrs["horizontal_scale"] as? String) ?? tp.horizontalScale
        out.verticalScale = (attrs["vertical_scale"] as? String) ?? tp.verticalScale
        out.kerning = (attrs["kerning"] as? String) ?? tp.kerning
        return out
    }

    /// Set each selected element's width profile, THROUGH CONTAINERS, with the
    /// points computed PER LEAF by `pointsFor`, so a profile scales by the
    /// stroke it is drawn on. Mirrors Rust `set_selection_width_profile`
    /// (2026-10-11): one list from the first selection's width gave a group's
    /// lines the default 1 pt and two lines of different widths one taper.
    public func setSelectionWidthProfile(_ pointsFor: (Element) -> [StrokeWidthPoint]) {
        var doc = model.document
        if doc.selection.isEmpty { return }
        for es in doc.selection {
            let elem = doc.getElement(es.path)
            let newElem = elem.mapPaintable { withWidthPoints($0, widthPoints: pointsFor($0)) }
            doc = doc.replaceElement(es.path, with: newElem)
        }
        model.editDocument(doc)
    }

    /// Duplicate the selected elements, offset by (dx, dy).
    ///
    /// **The selection this leaves behind is in DOCUMENT ORDER, and it names
    /// the COPIES** — transcripts/LAYER_STRUCTURE.md §19, RULED 2026-07-28 by
    /// JYH (*"yes document order"*). Mirrors Rust `Controller::copy_selection`.
    ///
    /// The walk runs BACK-TO-FRONT and that is load-bearing: inserting after
    /// [0,1] shifts [0,3], so a forward walk would read its own insertions as
    /// sources. What was wrong was letting the RESULT inherit the walk's order
    /// as a byproduct — nobody chose descending, and §10 (D6) made selection
    /// order part of the document precisely because a copied fragment's z-order
    /// is part of the artwork. Duplicate, then Copy, and the clipboard listed
    /// the elements backwards.
    ///
    /// **The same shift that forces the descending walk also invalidates the
    /// copy paths it has already recorded**, which is a separate defect found
    /// while gating §19 and repaired here. Duplicating [0,1] and [0,3]: the walk
    /// copies d first and records [0,4], then copies b, and THAT insertion
    /// pushes everything above [0,1] up one slot — so the recorded [0,4] stops
    /// naming d's copy and starts naming **d itself, the source**. The result
    /// was not merely mis-ordered; a Copy afterwards put a source element on the
    /// clipboard. `shiftedPath(_:forInsertionAt:)` keeps the recorded paths
    /// honest as the document moves underneath them, and the sort is then a sort
    /// of the right paths rather than a tidy list of the wrong ones.
    public func copySelection(dx: Double, dy: Double) {
        var doc = model.document
        // Copy paths only: copying always selects the new element AS A WHOLE,
        // so the `kind` is `.all` for every entry and the running state is a
        // plain path list that stays rewritable as the document shifts.
        var copyPaths: [ElementPath] = []
        // Sort paths in reverse so insertions don't shift the sources not yet read.
        let sortedSels = doc.selection.sorted { $0.path.lexicographicallyPrecedes($1.path) }.reversed()
        for es in sortedSels {
            let elem = doc.getElement(es.path)
            // A copy must not inherit the source's stable id (no two
            // elements may share an identity); it is born id-less.
            let copied = elem.moveControlPoints(es.kind, dx: dx, dy: dy).clearingIds()
            doc = doc.insertElementAfter(es.path, element: copied)
            var copyPath = es.path
            copyPath[copyPath.count - 1] += 1
            // This insertion moves every copy path already recorded that sits
            // at or after it under the same parent.
            copyPaths = copyPaths.map { shiftedPath($0, forInsertionAt: copyPath) }
            copyPaths.append(copyPath)
        }
        // §19: document order, not the walk's order.
        copyPaths.sort { $0.lexicographicallyPrecedes($1) }
        model.editDocument(doc.replacing(selection: copyPaths.map(ElementSelection.all)))
    }
}

/// Rewrite `path` for an element having been inserted at `insertedAt`.
///
/// A path held across a structural insertion goes stale: inserting a sibling
/// ahead of it pushes it up one slot, and nothing in the path itself says so.
/// ``Controller/copySelection(dx:dy:)`` is where that bit us (§19) — it records
/// a copy path and then inserts BELOW it, so the recorded path silently came to
/// name the source instead of the copy.
///
/// Only the slot the insertion happened in can move: `insertedAt` splits into a
/// parent prefix and a sibling index, and a path is affected only when it shares
/// that prefix AND sits at or after that index. Paths in other subtrees, paths
/// shorter than the prefix, and the prefix itself are untouched. Nothing below
/// the affected component changes — the subtree moved intact.
///
/// Mirrors Rust `shift_path_for_insertion`.
func shiftedPath(_ path: ElementPath, forInsertionAt insertedAt: ElementPath) -> ElementPath {
    guard !insertedAt.isEmpty else { return path }
    let depth = insertedAt.count - 1
    guard path.count > depth,
          Array(path[..<depth]) == Array(insertedAt[..<depth]),
          path[depth] >= insertedAt[depth]
    else { return path }
    var out = path
    out[depth] += 1
    return out
}

/// Resolve the current selection to the stable `common.id`s of the selected
/// elements, in document order (OP_LOG.md §9 / Fork 4: the `targets` of a
/// journaled op). Id-less selected elements are silently dropped (`id` is
/// optional; a recorded source must carry an id — a documented prerequisite,
/// not a bug). Sorting by path makes the order deterministic and cross-language
/// stable even though Swift's `Selection` is a `Set`. One definition reused by
/// the production `OpApply` path and the `#if DEBUG` harness so both populate
/// `targets` identically. Mirrors Rust `controller::selection_to_ids`.
public func selectionToIds(_ doc: Document) -> [String] {
    doc.selection
        .sorted { $0.path.lexicographicallyPrecedes($1.path) }
        .compactMap { doc.tryGetElement($0.path)?.id }
}

// MARK: - Fill / Stroke summary

public enum FillSummary: Equatable {
    case noSelection
    case uniform(Fill?)
    case mixed
}

public enum StrokeSummary: Equatable {
    case noSelection
    case uniform(Stroke?)
    case mixed
}

/// Summarize the fill of all selected elements.
public func selectionFillSummary(_ doc: Document) -> FillSummary {
    let sel = doc.selection
    guard !sel.isEmpty else { return .noSelection }
    // A selected CONTAINER summarises the paint of its members, at any depth —
    // the read twin of `mapPaintable`. These used to SKIP containers, so a
    // selected group reported `.noSelection` while Rust's twin reported
    // `Uniform(None)`: two different wrong answers to the same question.
    // A group whose members agree now reads back as their common value; one
    // whose members disagree is `.mixed`, the same answer those members give
    // when selected without the group around them.
    var first = true
    var value: Fill? = nil
    var isMixed = false
    for es in sel {
        doc.getElement(es.path).forEachPaintable { leaf in
            if isMixed { return }
            let v = leaf.fill
            if first {
                value = v
                first = false
            } else if v != value {
                isMixed = true
            }
        }
        if isMixed { return .mixed }
    }
    // `first` still true means the selection reached no paintable leaf at all
    // (an empty container). That is NOT "nothing selected" — the `sel.isEmpty`
    // guard above owns that — and Rust returns `Uniform(None)` here, so this
    // must too or the ports disagree on an empty group.
    return .uniform(value)
}

/// `sel` with `path` added, preserving §16.4 — a selection never holds an
/// element and its own descendant. Returns nil when there is nothing to do.
///
/// Both halves are derived from rulings already taken, not invented here:
///
///   * ALREADY COVERED by a selected ancestor → nothing to add. Selecting a
///     group selects its members "as if" (JYH, council 2026-07-29), so the
///     member is already in play. Subtracting one member from a selected group
///     is a different feature — partial group selection — which §16.3's "a group
///     counts as ONE" does not permit.
///   * COVERS existing entries → those are SUBSUMED and the ancestor stands.
///     "The outermost wins", the rule `moveSelection` already applies.
///
/// Shared by both extend seams so they cannot drift. `doc.toggle_selection` is
/// what shift-click runs, and it was the reachable producer: shift-click a
/// group, then shift-click a member inside it. Twin: Rust
/// `Controller::selection_with_path_added`.
public func selectionWithPathAdded(_ sel: Selection, _ path: ElementPath) -> Selection? {
    // A STRICT ancestor: an exact repeat is not caught here — callers own that.
    if sel.contains(where: { $0.path.count < path.count
                             && Array(path.prefix($0.path.count)) == $0.path }) {
        return nil
    }
    var out = sel.filter { es in
        !(es.path.count > path.count && Array(es.path.prefix(path.count)) == path)
    }
    out.append(ElementSelection.all(path))
    return out
}

/// True when `path` is a selected path OR sits underneath one.
///
/// The Layers panel's row marker. RULED 2026-07-29 — JYH: *"when we select a
/// group on the canvas, it should be as if the children are selected too."*
/// "AS IF" is the design: the container's shorthand is expanded HERE, at the
/// point of use, rather than by writing descendants into `doc.selection`. The
/// stored selection stays minimal, so no operation can see a group and its own
/// child as peers — the shape that produced all eight container defects.
///
/// Compared ELEMENT-WISE, never as a string prefix: `[0,1]` must not match
/// `[0,10]`. Twin: Rust `path_is_selected_or_under`.
public func pathIsSelectedOrUnder<S: Sequence>(_ selected: S, _ path: ElementPath) -> Bool
where S.Element == ElementPath {
    selected.contains { s in
        path.count >= s.count && Array(path.prefix(s.count)) == s
    }
}

/// The stroke the Stroke panel should DISPLAY for the current selection.
///
/// Found by JYH at council 2026-07-29: selecting a group showed 1 pt while both
/// members carried 5. `strokePanelLiveOverrides` read `doc.selection.first` and
/// then that element's OWN stroke — nil for a container — and fell through to a
/// hard-coded 1.0. BOTH ports did it identically, so no cross-language gate saw
/// it. The eighth consumer of the container-blind premise.
///
/// ONLY THE CONTAINER CASE CHANGES. A single leaf and a uniform multi-selection
/// resolve to the value they always did. A MIXED selection still falls back to
/// the first element's stroke — the pre-existing lie, deliberately left alone:
/// showing the tab default instead would be a DIFFERENT lie, not progress, and
/// the honest answer is `<mixed>`, scoped in transcripts/MIXED_SELECTION.md.
///
/// Twin: Rust `selection_stroke_for_panel`.
public func selectionStrokeForPanel(_ doc: Document) -> Stroke? {
    if case .uniform(let s?) = selectionStrokeSummary(doc) { return s }
    // MIXED (or no stroke): fall back to the FIRST PAINTABLE LEAF, not the
    // first selection ENTRY. Reading the entry directly gives nil for a
    // container and drops to a hard-coded 1.0, so a mixed GROUP answered 1 pt
    // while its two members selected DIRECTLY answered with the first member's
    // weight — the same document and the same mixedness giving two different
    // numbers. THE SPELLINGS MUST AGREE: a group is a mixed selection of one
    // (MIXED_SELECTION.md §4).
    //
    // Both answers are still lies until `<mixed>` exists. This makes them the
    // SAME lie, which is the most that can be done without the widget vocabulary.
    guard let first = doc.selection.first else { return nil }
    var found: Stroke? = nil
    doc.getElement(first.path).forEachPaintable { leaf in
        if found == nil { found = leaf.stroke }
    }
    return found
}

/// Summarize the stroke of all selected elements.
public func selectionStrokeSummary(_ doc: Document) -> StrokeSummary {
    let sel = doc.selection
    guard !sel.isEmpty else { return .noSelection }
    // A selected CONTAINER summarises the paint of its members, at any depth —
    // the read twin of `mapPaintable`. These used to SKIP containers, so a
    // selected group reported `.noSelection` while Rust's twin reported
    // `Uniform(None)`: two different wrong answers to the same question.
    // A group whose members agree now reads back as their common value; one
    // whose members disagree is `.mixed`, the same answer those members give
    // when selected without the group around them.
    var first = true
    var value: Stroke? = nil
    var isMixed = false
    for es in sel {
        doc.getElement(es.path).forEachPaintable { leaf in
            if isMixed { return }
            let v = leaf.stroke
            if first {
                value = v
                first = false
            } else if v != value {
                isMixed = true
            }
        }
        if isMixed { return .mixed }
    }
    // `first` still true means the selection reached no paintable leaf at all
    // (an empty container). That is NOT "nothing selected" — the `sel.isEmpty`
    // guard above owns that — and Rust returns `Uniform(None)` here, so this
    // must too or the ports disagree on an empty group.
    return .uniform(value)
}

/// Find the first id-bearing element named `id`, searching `doc.symbols`
/// (sorted-by-id for determinism, matching every order-dependent symbols site)
/// then `doc.layers` in pre-order. A pure lookup — no entropy — used by
/// ``Controller/detach(_:)`` to resolve an instance's target across both the
/// off-canvas master store and the canvas tree (SYMBOLS.md §7). Returns an
/// owned copy so callers can mutate it independently. Mirrors Rust
/// `find_element_by_id`.
private func findElementById(_ doc: Document, _ id: String) -> Element? {
    func walk(_ elem: Element) -> Element? {
        if elem.id == id { return elem }
        // Recurse into Group / Layer children only, mirroring the reference's
        // `Element::children` (None for every leaf and Live kind).
        switch elem {
        case .group(let g):
            for child in g.children {
                if let found = walk(child) { return found }
            }
        case .layer(let l):
            for child in l.children {
                if let found = walk(child) { return found }
            }
        default:
            break
        }
        return nil
    }
    // Symbols first, in sorted-by-id order (the §2 deterministic-order rule).
    let sortedMasters = doc.symbols.sorted { ($0.id ?? "") < ($1.id ?? "") }
    for master in sortedMasters {
        if let found = walk(master) { return found }
    }
    // Then the layer tree.
    for layer in doc.layers {
        if let found = walk(.layer(layer)) { return found }
    }
    return nil
}
