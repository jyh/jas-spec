//! BOOLEAN S1–S5: tests written from each S-document's §9 events, BEFORE the
//! implementation they test (spec_inputs/BOOLEAN-S*-interaction-spec.md).
//!
//! Units are the fixtures' own numbers (the S-documents state every region in
//! the SVG's units). The document's ×0.75 import scale moves no claim made
//! here, so the elements are built directly and the import is not exercised.
//!
//! Geometry is compared by REGION, never by vertex list (S1 §T, TR2): two
//! regions are equal when the area of their symmetric difference is within ε.

use super::*;
use crate::algorithms::boolean::{
    boolean_exclude, boolean_intersect, boolean_subtract, boolean_union, PolygonSet,
};
use crate::algorithms::polygon_metrics::polygon_set_area;
use crate::geometry::element::*;
use crate::geometry::live::{CompoundOperation, CompoundShape, LiveElement, LiveVariant};
use std::rc::Rc;

// ---------------------------------------------------------------------------
// Builders
// ---------------------------------------------------------------------------

fn red() -> Option<Color> { Some(Color::rgb(1.0, 0.0, 0.0)) }
fn blue() -> Option<Color> { Some(Color::rgb(0.0, 0.0, 1.0)) }
fn green() -> Option<Color> { Some(Color::rgb(0.0, 1.0, 0.0)) }
fn yellow() -> Option<Color> { Some(Color::rgb(1.0, 1.0, 0.0)) }
fn white() -> Option<Color> { Some(Color::WHITE) }

fn rect(x0: f64, y0: f64, x1: f64, y1: f64, fill: Option<Color>) -> Element {
    Element::Rect(RectElem {
        x: x0, y: y0, width: x1 - x0, height: y1 - y0, rx: 0.0, ry: 0.0,
        fill: fill.map(Fill::new), stroke: None, common: CommonProps::default(),
        fill_gradient: None, stroke_gradient: None,
    })
}

/// A white, unstroked rect spanning x0..x1 and y 0..100 (the F-fixtures).
fn bar(x0: f64, x1: f64) -> Element { rect(x0, 0.0, x1, 100.0, white()) }

fn square_cmds(x0: f64, y0: f64, x1: f64, y1: f64) -> Vec<PathCommand> {
    vec![
        PathCommand::MoveTo { x: x0, y: y0 },
        PathCommand::LineTo { x: x1, y: y0 },
        PathCommand::LineTo { x: x1, y: y1 },
        PathCommand::LineTo { x: x0, y: y1 },
        PathCommand::ClosePath,
    ]
}

fn path(d: Vec<PathCommand>, rule: FillRule, fill: Option<Color>) -> Element {
    Element::Path(PathElem {
        d, fill: fill.map(Fill::new), stroke: None, width_points: vec![],
        common: CommonProps::default(), fill_gradient: None, stroke_gradient: None,
        fill_rule: rule, stroke_brush: None, stroke_brush_overrides: None,
    })
}

fn group(children: Vec<Element>) -> Element {
    Element::Group(GroupElem {
        children: children.into_iter().map(Rc::new).collect(),
        isolated_blending: false, knockout_group: false, common: CommonProps::default(),
    })
}

fn compound(op: CompoundOperation, operands: Vec<Element>, fill: Option<Color>) -> Element {
    Element::Live(LiveVariant::CompoundShape(CompoundShape {
        operation: op,
        operands: operands.into_iter().map(Rc::new).collect(),
        fill: fill.map(Fill::new),
        stroke: None,
        common: CommonProps::default(),
    }))
}

fn with_id(mut e: Element, id: &str) -> Element { e.common_mut().id = Some(id.into()); e }
fn with_name(mut e: Element, n: &str) -> Element { e.common_mut().name = Some(n.into()); e }
fn with_opacity(mut e: Element, o: f64) -> Element { e.common_mut().opacity = o; e }
fn with_transform(mut e: Element, t: Transform) -> Element { e.common_mut().transform = Some(t); e }
fn stroked(e: Element, c: Color, w: f64) -> Element { with_stroke(&e, Some(Stroke::new(c, w))) }
fn unfilled(e: Element) -> Element { with_fill(&e, None) }

fn layer_of(children: Vec<Element>) -> Element {
    Element::Layer(LayerElem {
        children: children.into_iter().map(Rc::new).collect(),
        isolated_blending: false, knockout_group: false, common: CommonProps::default(),
    })
}

fn model_with(children: Vec<Element>, selected: &[usize]) -> Model {
    let doc = Document {
        layers: vec![layer_of(children)],
        selected_layer: 0,
        selection: selected.iter().map(|&i| ElementSelection::all(vec![0, i])).collect(),
        ..Document::default()
    };
    Model::new(doc, None)
}

/// The marquee of every event: all top-level elements selected.
fn all_selected(children: Vec<Element>) -> Model {
    let n = children.len();
    model_with(children, &(0..n).collect::<Vec<_>>())
}

/// A deterministic id source: "mint0001", "mint0002", …
fn minter() -> impl FnMut() -> String {
    let mut n = 0u32;
    move || { n += 1; format!("mint{n:04}") }
}

fn run_with(m: &mut Model, op: &str, opts: &BooleanOptions) {
    let mut mint = minter();
    Controller::apply_destructive_boolean_minting(m, op, opts, &mut mint);
}

fn run(m: &mut Model, op: &str) { run_with(m, op, &BooleanOptions::default()) }

fn expand(m: &mut Model) {
    let mut mint = minter();
    Controller::expand_compound_shape_minting(m, &mut mint);
}

fn kids(m: &Model) -> Vec<Rc<Element>> { m.document().layers[0].children().unwrap().to_vec() }

fn sel(m: &Model) -> Vec<Vec<usize>> {
    let mut p: Vec<Vec<usize>> = m.document().selection.iter().map(|es| es.path.clone()).collect();
    p.sort();
    p
}

fn top(n: usize) -> Vec<Vec<usize>> { (0..n).map(|i| vec![0, i]).collect() }

// ---------------------------------------------------------------------------
// Region reading (S1 §T)
// ---------------------------------------------------------------------------

fn rps(x0: f64, y0: f64, x1: f64, y1: f64) -> PolygonSet {
    vec![vec![(x0, y0), (x1, y0), (x1, y1), (x0, y1)]]
}

fn bar_ps(x0: f64, x1: f64) -> PolygonSet { rps(x0, 0.0, x1, 100.0) }

fn union_all(sets: &[PolygonSet]) -> PolygonSet {
    let mut acc = sets[0].clone();
    for s in &sets[1..] { acc = boolean_union(&acc, s); }
    acc
}

/// A product's points, read under its own fill rule, after its own transform.
fn region(e: &Element) -> PolygonSet {
    let local: PolygonSet = match e {
        Element::Polygon(p) => vec![p.points.clone()],
        Element::Path(p) => {
            assert_eq!(p.fill_rule, FillRule::EvenOdd, "a product path is even-odd");
            flatten_path_to_rings(&p.d)
        }
        Element::Rect(r) => rps(r.x, r.y, r.x + r.width, r.y + r.height),
        other => panic!("not a product kind: {other:?}"),
    };
    match e.transform() {
        Some(t) => local.iter().map(|r| r.iter().map(|&(x, y)| t.apply_point(x, y)).collect()).collect(),
        None => local,
    }
}

/// The local points' bounding box (x0, y0, x1, y1), before any transform.
fn local_bbox(e: &Element) -> (f64, f64, f64, f64) {
    let pts: Vec<(f64, f64)> = match e {
        Element::Polygon(p) => p.points.clone(),
        Element::Path(p) => flatten_path_to_rings(&p.d).concat(),
        other => panic!("not a product kind: {other:?}"),
    };
    let x0 = pts.iter().map(|p| p.0).fold(f64::INFINITY, f64::min);
    let y0 = pts.iter().map(|p| p.1).fold(f64::INFINITY, f64::min);
    let x1 = pts.iter().map(|p| p.0).fold(f64::NEG_INFINITY, f64::max);
    let y1 = pts.iter().map(|p| p.1).fold(f64::NEG_INFINITY, f64::max);
    (x0, y0, x1, y1)
}

fn same_region(a: &PolygonSet, b: &PolygonSet, eps: f64) -> bool {
    polygon_set_area(&boolean_exclude(a, b)) <= eps
}

#[track_caller]
fn assert_region(e: &Element, want: &PolygonSet) {
    let got = region(e);
    assert!(same_region(&got, want, 1e-6), "region {got:?}\n  is not {want:?}");
}

fn kind(e: &Element) -> &'static str {
    match e {
        Element::Polygon(_) => "polygon",
        Element::Path(_) => "path",
        Element::Rect(_) => "rect",
        Element::Group(_) => "group",
        Element::Live(LiveVariant::CompoundShape(_)) => "compound",
        _ => "other",
    }
}

fn ring_count(e: &Element) -> usize {
    match e {
        Element::Polygon(_) => 1,
        Element::Path(p) => p.d.iter().filter(|c| matches!(c, PathCommand::MoveTo { .. })).count(),
        _ => 0,
    }
}

fn fill_hex(e: &Element) -> Option<String> { e.fill().map(|f| f.color.to_hex()) }
fn id(e: &Element) -> Option<&str> { e.common().id.as_deref() }

// ===========================================================================
// S1 — the nine destructive operations on leaf operands
// ===========================================================================

/// S-1: A [0,100]² red behind B [50,150]² blue.
fn s1() -> Vec<Element> {
    vec![rect(0.0, 0.0, 100.0, 100.0, red()), rect(50.0, 50.0, 150.0, 150.0, blue())]
}
fn s1_a() -> PolygonSet { rps(0.0, 0.0, 100.0, 100.0) }
fn s1_b() -> PolygonSet { rps(50.0, 50.0, 150.0, 150.0) }

#[test]
fn s1_e1_union_is_one_fresh_polygon_in_the_frontmost_paint() {
    let mut m = all_selected(s1());
    run(&mut m, "union");
    let k = kids(&m);
    assert_eq!(k.len(), 1);
    assert_eq!(kind(&k[0]), "polygon");
    assert_region(&k[0], &boolean_union(&s1_a(), &s1_b()));
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("0000ff"));
    assert_eq!(id(&k[0]), None, "no operand carried an id, so none is minted");
    assert_eq!(sel(&m), top(1));
}

#[test]
fn s1_e2_subtract_front_consumes_the_front_and_keeps_the_back() {
    let mut m = all_selected(s1());
    run(&mut m, "subtract_front");
    let k = kids(&m);
    assert_eq!(k.len(), 1);
    assert_eq!(kind(&k[0]), "polygon");
    assert_region(&k[0], &boolean_subtract(&s1_a(), &s1_b()));
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("ff0000"));
    assert_eq!(sel(&m), top(1));
}

#[test]
fn s1_e3_intersection() {
    let mut m = all_selected(s1());
    run(&mut m, "intersection");
    let k = kids(&m);
    assert_eq!(k.len(), 1);
    assert_eq!(kind(&k[0]), "polygon");
    assert_region(&k[0], &rps(50.0, 50.0, 100.0, 100.0));
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("0000ff"));
}

#[test]
fn s1_e4_exclude_is_one_even_odd_path() {
    let mut m = all_selected(s1());
    run(&mut m, "exclude");
    let k = kids(&m);
    assert_eq!(k.len(), 1);
    assert_eq!(kind(&k[0]), "path");
    assert!(ring_count(&k[0]) >= 2);
    assert_region(&k[0], &boolean_exclude(&s1_a(), &s1_b()));
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("0000ff"));
    assert_eq!(sel(&m), top(1));
}

#[test]
fn s1_e5_divide_is_three_fragments_in_the_incremental_split_order() {
    let mut m = all_selected(s1());
    run(&mut m, "divide");
    let k = kids(&m);
    assert_eq!(k.len(), 3);
    for e in &k { assert_eq!(kind(e), "polygon"); }
    assert_region(&k[0], &rps(50.0, 50.0, 100.0, 100.0));
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("0000ff"));
    assert_region(&k[1], &boolean_subtract(&s1_a(), &s1_b()));
    assert_eq!(fill_hex(&k[1]).as_deref(), Some("ff0000"));
    assert_region(&k[2], &boolean_subtract(&s1_b(), &s1_a()));
    assert_eq!(fill_hex(&k[2]).as_deref(), Some("0000ff"));
    // A designates one fragment: it keeps A's identity (no id). B designates
    // two: each is minted, distinct (the cardinality law).
    assert_eq!(id(&k[1]), None);
    assert!(id(&k[0]).is_some() && id(&k[2]).is_some());
    assert_ne!(id(&k[0]), id(&k[2]));
    assert_eq!(sel(&m), top(3));
}

#[test]
fn s1_e6_trim_keeps_both_with_their_visible_parts() {
    let mut m = all_selected(s1());
    run(&mut m, "trim");
    let k = kids(&m);
    assert_eq!(k.len(), 2);
    assert_eq!(kind(&k[0]), "polygon");
    assert_eq!(kind(&k[1]), "polygon");
    assert_region(&k[0], &boolean_subtract(&s1_a(), &s1_b()));
    assert_region(&k[1], &s1_b());
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("ff0000"));
    assert_eq!(fill_hex(&k[1]).as_deref(), Some("0000ff"));
    assert_eq!(sel(&m), top(2));
}

#[test]
fn s1_e7_crop_uses_the_front_as_a_mask() {
    let mut m = all_selected(s1());
    run(&mut m, "crop");
    let k = kids(&m);
    assert_eq!(k.len(), 1);
    assert_region(&k[0], &rps(50.0, 50.0, 100.0, 100.0));
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("ff0000"));
}

#[test]
fn s1_e8_subtract_back_consumes_the_back() {
    let mut m = all_selected(s1());
    run(&mut m, "subtract_back");
    let k = kids(&m);
    assert_eq!(k.len(), 1);
    assert_region(&k[0], &boolean_subtract(&s1_b(), &s1_a()));
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("0000ff"));
}

#[test]
fn s1_e9_merge_joins_touching_matching_fills() {
    // S-2: A [0,80]² red, B [40,120]² red, C [100,150]×[0,60] blue.
    let mut m = all_selected(vec![
        rect(0.0, 0.0, 80.0, 80.0, red()),
        rect(40.0, 40.0, 120.0, 120.0, red()),
        rect(100.0, 0.0, 150.0, 60.0, blue()),
    ]);
    run(&mut m, "merge");
    let k = kids(&m);
    assert_eq!(k.len(), 2);
    assert_eq!(kind(&k[0]), "polygon");
    let ab = boolean_union(&rps(0.0, 0.0, 80.0, 80.0), &rps(40.0, 40.0, 120.0, 120.0));
    assert_region(&k[0], &boolean_subtract(&ab, &rps(100.0, 0.0, 150.0, 60.0)));
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("ff0000"));
    assert_region(&k[1], &rps(100.0, 0.0, 150.0, 60.0));
    assert_eq!(fill_hex(&k[1]).as_deref(), Some("0000ff"));
    assert_eq!(sel(&m), top(2));
}

#[test]
fn s1_e10_union_of_disjoint_operands_is_one_two_ring_path() {
    let mut m = all_selected(vec![rect(0.0, 0.0, 50.0, 50.0, white()), rect(200.0, 0.0, 250.0, 50.0, white())]);
    run(&mut m, "union");
    let k = kids(&m);
    assert_eq!(k.len(), 1);
    assert_eq!(kind(&k[0]), "path");
    assert_eq!(ring_count(&k[0]), 2);
}

#[test]
fn s1_e11_empty_intersection_leaves_nothing_and_selects_nothing() {
    let mut m = all_selected(vec![rect(0.0, 0.0, 50.0, 50.0, white()), rect(200.0, 0.0, 250.0, 50.0, white())]);
    run(&mut m, "intersection");
    assert!(kids(&m).is_empty());
    assert!(sel(&m).is_empty());
}

#[test]
fn s1_e12_e13_nested() {
    let fixture = || vec![rect(0.0, 0.0, 200.0, 200.0, white()), rect(50.0, 50.0, 150.0, 150.0, white())];
    let mut m = all_selected(fixture());
    run(&mut m, "union");
    assert_eq!(kind(&kids(&m)[0]), "polygon");
    assert_region(&kids(&m)[0], &rps(0.0, 0.0, 200.0, 200.0));
    let mut m = all_selected(fixture());
    run(&mut m, "intersection");
    assert_region(&kids(&m)[0], &rps(50.0, 50.0, 150.0, 150.0));
}

#[test]
fn s1_e14_mixed_kinds_union_within_precision() {
    let ellipse = Element::Ellipse(EllipseElem {
        cx: 100.0, cy: 50.0, rx: 50.0, ry: 50.0, fill: white().map(Fill::new), stroke: None,
        common: CommonProps::default(), fill_gradient: None, stroke_gradient: None,
    });
    let tri = Element::Polygon(PolygonElem {
        points: vec![(50.0, 0.0), (150.0, 0.0), (100.0, 100.0)], fill: white().map(Fill::new),
        stroke: None, common: CommonProps::default(), fill_gradient: None, stroke_gradient: None,
    });
    let sq = path(square_cmds(40.0, 40.0, 140.0, 140.0), FillRule::NonZero, blue());
    let mut m = all_selected(vec![rect(0.0, 0.0, 100.0, 100.0, white()), ellipse, tri, sq]);
    run(&mut m, "union");
    let k = kids(&m);
    assert_eq!(k.len(), 1);
    assert_eq!(kind(&k[0]), "polygon", "a fresh union result with one ring is a polygon");
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("0000ff"), "the path's paint (the frontmost)");
    // Its region covers the rect and the square; the ellipse's far point
    // (150, 50) lies on its boundary within Precision.
    let area = polygon_set_area(&region(&k[0]));
    assert!(area > 10000.0 + 6000.0, "area {area}");
}

#[test]
fn s1_e15_edge_touching_union_is_one_ring() {
    let mut m = all_selected(vec![bar(0.0, 100.0), bar(100.0, 200.0)]);
    run(&mut m, "union");
    let k = kids(&m);
    assert_eq!(k.len(), 1);
    assert_eq!(kind(&k[0]), "polygon");
    assert_region(&k[0], &bar_ps(0.0, 200.0));
}

#[test]
fn s1_e16_exclude_two_overlap_is_one_path_of_two_rings() {
    let mut m = all_selected(vec![bar(0.0, 100.0), bar(50.0, 150.0)]);
    run(&mut m, "exclude");
    let k = kids(&m);
    assert_eq!(k.len(), 1);
    assert_eq!(kind(&k[0]), "path");
    assert_eq!(ring_count(&k[0]), 2);
    assert_region(&k[0], &[bar_ps(0.0, 50.0), bar_ps(100.0, 150.0)].concat());
}

#[test]
fn s1_e17_e18_two_overlap_divide_and_trim() {
    let mut m = all_selected(vec![bar(0.0, 100.0), bar(50.0, 150.0)]);
    run(&mut m, "divide");
    let k = kids(&m);
    assert_eq!(k.len(), 3);
    assert_region(&k[0], &bar_ps(50.0, 100.0));
    assert_region(&k[1], &bar_ps(0.0, 50.0));
    assert_region(&k[2], &bar_ps(100.0, 150.0));
    let mut m = all_selected(vec![bar(0.0, 100.0), bar(50.0, 150.0)]);
    run(&mut m, "trim");
    let k = kids(&m);
    assert_eq!(k.len(), 2);
    assert_region(&k[0], &bar_ps(0.0, 50.0));
    assert_region(&k[1], &bar_ps(50.0, 150.0));
}

#[test]
fn s1_e19_three_overlap_divide_is_four_fragments() {
    let mut m = all_selected(vec![bar(0.0, 100.0), bar(50.0, 150.0), bar(100.0, 200.0)]);
    run(&mut m, "divide");
    let k = kids(&m);
    assert_eq!(k.len(), 4, "the first and third meet only on a line: no triple overlap");
    assert_region(&k[0], &bar_ps(50.0, 100.0));
    assert_region(&k[1], &bar_ps(0.0, 50.0));
    assert_region(&k[2], &bar_ps(100.0, 150.0));
    assert_region(&k[3], &bar_ps(150.0, 200.0));
    for e in &k { assert_eq!(kind(e), "polygon"); }
    assert_eq!(id(&k[0]), None);
    assert_eq!(id(&k[1]), None);
    assert!(id(&k[2]).is_some() && id(&k[3]).is_some());
}

#[test]
fn s1_e20_trim_deletes_a_fully_covered_survivor() {
    let mut m = all_selected(vec![rect(25.0, 25.0, 225.0, 225.0, white()), rect(0.0, 0.0, 250.0, 250.0, white())]);
    run(&mut m, "trim");
    let k = kids(&m);
    assert_eq!(k.len(), 1);
    assert_region(&k[0], &rps(0.0, 0.0, 250.0, 250.0));
    assert_eq!(sel(&m), top(1));
}

#[test]
fn s1_e21_to_e24_merge_needs_exactly_matching_solid_fills() {
    let painted = vec![rect(0.0, 0.0, 100.0, 100.0, blue()), rect(50.0, 0.0, 150.0, 100.0, red())];
    let nofill = vec![rect(0.0, 0.0, 100.0, 100.0, None), rect(50.0, 0.0, 150.0, 100.0, None)];
    let near = vec![
        rect(0.0, 0.0, 100.0, 100.0, red()),
        rect(50.0, 0.0, 150.0, 100.0, Some(Color::rgb(1.0, 0.0, 1.0 / 255.0))),
    ];
    for (name, fixture) in [("painted", painted), ("nofill", nofill), ("near", near)] {
        let mut m = all_selected(fixture);
        run(&mut m, "merge");
        let k = kids(&m);
        assert_eq!(k.len(), 2, "{name}: no join");
        assert_region(&k[0], &bar_ps(0.0, 50.0));
        assert_region(&k[1], &bar_ps(50.0, 150.0));
    }
    // A gradient never matches, not even itself; the survivor keeps it.
    let grad = Box::new(Gradient::seed(Some(Color::rgb(1.0, 0.0, 0.0))));
    let with_grad = |e: Element| with_fill_gradient(&e, Some(grad.clone()));
    let mut m = all_selected(vec![with_grad(bar(0.0, 100.0)), with_grad(bar(50.0, 150.0))]);
    run(&mut m, "merge");
    let k = kids(&m);
    assert_eq!(k.len(), 2);
    assert_eq!(k[0].fill_gradient(), Some(grad.as_ref()), "the survivor keeps its gradient");
}

#[test]
fn s1_fills_merge_equal_compares_canonical_solid_colour() {
    let f = |c: Color| Some(Fill::new(c));
    assert!(fills_merge_equal(&f(Color::rgb(1.0, 0.0, 0.0)), &f(Color::rgb(1.0, 0.0, 0.0))));
    assert!(!fills_merge_equal(&f(Color::rgb(1.0, 0.0, 0.0)), &f(Color::rgb(1.0, 0.0, 1.0 / 255.0))));
    assert!(!fills_merge_equal(&None, &None), "no fill never matches");
    assert!(!fills_merge_equal(&f(Color::rgb(1.0, 0.0, 0.0)), &None));
}

#[test]
fn s1_e25_e30_three_overlap_crop() {
    let mut m = all_selected(vec![
        rect(0.0, 0.0, 100.0, 100.0, blue()),
        rect(50.0, 0.0, 150.0, 100.0, green()),
        rect(100.0, 0.0, 200.0, 100.0, red()),
    ]);
    run(&mut m, "crop");
    let k = kids(&m);
    assert_eq!(k.len(), 1, "A ∩ C has zero area: A is deleted");
    assert_region(&k[0], &bar_ps(100.0, 150.0));
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("00ff00"));
    assert_eq!(sel(&m), top(1));
}

#[test]
fn s1_e29_three_overlap_subtract_front() {
    let mut m = all_selected(vec![
        rect(0.0, 0.0, 100.0, 100.0, blue()),
        rect(50.0, 0.0, 150.0, 100.0, green()),
        rect(100.0, 0.0, 200.0, 100.0, red()),
    ]);
    run(&mut m, "subtract_front");
    let k = kids(&m);
    assert_eq!(k.len(), 2);
    assert_eq!(kind(&k[0]), "polygon", "a survivor is regenerated even when its region is unchanged");
    assert_region(&k[0], &bar_ps(0.0, 100.0));
    assert_region(&k[1], &bar_ps(50.0, 100.0));
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("0000ff"));
    assert_eq!(fill_hex(&k[1]).as_deref(), Some("00ff00"));
}

#[test]
fn s1_e26_e27_e28_painted_results_take_the_front_paint() {
    for (op, want_kind) in [("union", "polygon"), ("intersection", "polygon"), ("exclude", "path")] {
        let mut m = all_selected(vec![rect(0.0, 0.0, 100.0, 100.0, blue()), rect(50.0, 0.0, 150.0, 100.0, red())]);
        run(&mut m, op);
        let k = kids(&m);
        assert_eq!(k.len(), 1, "{op}");
        assert_eq!(kind(&k[0]), want_kind, "{op}");
        assert_eq!(fill_hex(&k[0]).as_deref(), Some("ff0000"), "{op}");
    }
}

#[test]
fn s1_e32_union_takes_the_front_stroke() {
    let mut m = all_selected(vec![
        stroked(bar(0.0, 100.0), Color::BLACK, 5.0),
        stroked(bar(50.0, 150.0), Color::rgb(1.0, 0.0, 0.0), 2.0),
    ]);
    run(&mut m, "union");
    let k = kids(&m);
    let s = k[0].stroke().expect("the front's stroke");
    assert!((s.width - 2.0).abs() < 1e-9);
    assert_eq!(s.color.to_hex(), "ff0000");
}

#[test]
fn s1_e33_merge_cluster_is_one_polygon_with_the_front_member_paint() {
    let mut m = all_selected(vec![
        rect(0.0, 0.0, 100.0, 100.0, red()),
        stroked(rect(40.0, 0.0, 140.0, 100.0, red()), Color::BLACK, 3.0),
        stroked(rect(80.0, 0.0, 180.0, 100.0, red()), Color::WHITE, 6.0),
    ]);
    run(&mut m, "merge");
    let k = kids(&m);
    assert_eq!(k.len(), 1);
    assert_eq!(kind(&k[0]), "polygon");
    assert_region(&k[0], &bar_ps(0.0, 180.0));
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("ff0000"));
    let s = k[0].stroke().unwrap();
    assert!((s.width - 6.0).abs() < 1e-9);
    assert_eq!(s.color.to_hex(), "ffffff");
}

#[test]
fn s1_e34_union_takes_the_front_opacity() {
    let mut m = all_selected(vec![with_opacity(bar(0.0, 100.0), 0.3), with_opacity(bar(50.0, 150.0), 0.8)]);
    run(&mut m, "union");
    assert!((kids(&m)[0].opacity() - 0.8).abs() < 1e-9);
}

#[test]
fn s1_e36_one_undo_step_and_redo_restores_the_same_ids() {
    let before = vec![with_id(bar(0.0, 100.0), "a"), with_id(bar(50.0, 150.0), "b")];
    let mut m = all_selected(before.clone());
    run(&mut m, "union");
    let after = kids(&m);
    assert_eq!(after.len(), 1);
    let minted = id(&after[0]).map(str::to_string);
    assert!(minted.is_some());
    m.undo();
    let k = kids(&m);
    assert_eq!(k.len(), 2);
    assert_eq!(*k[0], before[0]);
    assert_eq!(*k[1], before[1]);
    assert_eq!(sel(&m), top(2), "undo restores the selection");
    m.redo();
    let k = kids(&m);
    assert_eq!(k.len(), 1);
    assert_eq!(id(&k[0]).map(str::to_string), minted, "redo returns the same fresh id");
    assert_eq!(sel(&m), top(1));
}

#[test]
fn s1_e37_operands_with_different_parents_change_nothing() {
    // O-2, chosen: nothing happens.
    let doc = Document {
        layers: vec![layer_of(vec![bar(0.0, 100.0), group(vec![bar(50.0, 150.0)])])],
        selected_layer: 0,
        selection: vec![ElementSelection::all(vec![0, 0]), ElementSelection::all(vec![0, 1, 0])],
        ..Document::default()
    };
    let mut m = Model::new(doc, None);
    let before = kids(&m);
    run(&mut m, "union");
    assert_eq!(kids(&m), before);
    assert_eq!(m.document().selection.len(), 2);
    assert!(!m.can_undo(), "no undo step is added");
}

#[test]
fn s1_e38_exclude_is_odd_coverage() {
    let mut m = all_selected(vec![bar(0.0, 100.0), bar(25.0, 125.0), bar(50.0, 150.0)]);
    run(&mut m, "exclude");
    let k = kids(&m);
    assert_eq!(k.len(), 1);
    assert_eq!(kind(&k[0]), "path");
    assert_eq!(ring_count(&k[0]), 3);
    assert_region(&k[0], &[bar_ps(0.0, 25.0), bar_ps(50.0, 100.0), bar_ps(125.0, 150.0)].concat());
}

#[test]
fn s1_e39_divide_groups_disconnected_pieces_by_covering_set() {
    let mut m = all_selected(vec![
        with_id(rect(0.0, 40.0, 120.0, 80.0, white()), "a"),
        rect(40.0, 0.0, 80.0, 120.0, white()),
    ]);
    run(&mut m, "divide");
    let k = kids(&m);
    assert_eq!(k.len(), 3);
    assert_eq!(kind(&k[0]), "polygon");
    assert_region(&k[0], &rps(40.0, 40.0, 80.0, 80.0));
    assert_eq!(kind(&k[1]), "path");
    assert_eq!(ring_count(&k[1]), 2);
    assert_region(&k[1], &[rps(0.0, 40.0, 40.0, 80.0), rps(80.0, 40.0, 120.0, 80.0)].concat());
    assert_eq!(id(&k[1]), Some("a"), "A designates one fragment and keeps its id");
    assert_eq!(kind(&k[2]), "path");
    assert_eq!(ring_count(&k[2]), 2);
    assert_region(&k[2], &[rps(40.0, 0.0, 80.0, 40.0), rps(40.0, 80.0, 80.0, 120.0)].concat());
    assert!(id(&k[0]).is_some() && id(&k[2]).is_some() && id(&k[0]) != id(&k[2]));
}

#[test]
fn s1_e40_merge_joins_a_single_corner_contact() {
    let mut m = all_selected(vec![rect(0.0, 0.0, 50.0, 50.0, red()), rect(50.0, 50.0, 100.0, 100.0, red())]);
    run(&mut m, "merge");
    let k = kids(&m);
    assert_eq!(k.len(), 1);
    assert_eq!(kind(&k[0]), "path");
    assert_eq!(ring_count(&k[0]), 2);
    assert_region(&k[0], &[rps(0.0, 0.0, 50.0, 50.0), rps(50.0, 50.0, 100.0, 100.0)].concat());
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("ff0000"));
}

#[test]
fn s1_e41_a_nonzero_path_operand_is_read_under_its_own_rule() {
    let mut d = square_cmds(0.0, 0.0, 100.0, 100.0);
    d.extend(square_cmds(25.0, 25.0, 75.0, 75.0));
    let mut m = all_selected(vec![path(d, FillRule::NonZero, white()), rect(150.0, 0.0, 200.0, 50.0, white())]);
    run(&mut m, "union");
    let k = kids(&m);
    assert_eq!(k.len(), 1);
    assert_eq!(kind(&k[0]), "path");
    assert_eq!(ring_count(&k[0]), 2);
    assert_region(&k[0], &[rps(0.0, 0.0, 100.0, 100.0), rps(150.0, 0.0, 200.0, 50.0)].concat());
}

#[test]
fn s1_e42_a_path_survivor_stays_a_path() {
    let a = with_id(path(square_cmds(0.0, 0.0, 100.0, 100.0), FillRule::NonZero, white()), "a");
    let mut m = all_selected(vec![a, bar(50.0, 150.0)]);
    run(&mut m, "subtract_front");
    let k = kids(&m);
    assert_eq!(k.len(), 1);
    assert_eq!(kind(&k[0]), "path");
    assert_region(&k[0], &bar_ps(0.0, 50.0));
    assert_eq!(id(&k[0]), Some("a"));
}

#[test]
fn s1_e43_name_carries_only_when_every_asserting_operand_agrees() {
    let mut m = all_selected(vec![with_name(bar(0.0, 100.0), "hull"), bar(50.0, 150.0)]);
    run(&mut m, "union");
    assert_eq!(kids(&m)[0].common().name.as_deref(), Some("hull"));
    let mut m = all_selected(vec![with_name(bar(0.0, 100.0), "hull"), with_name(bar(50.0, 150.0), "keel")]);
    run(&mut m, "union");
    assert_eq!(kids(&m)[0].common().name, None);
}

#[test]
fn s1_e44_a_bystander_is_untouched_and_not_selected() {
    let d = rect(300.0, 0.0, 350.0, 50.0, white());
    let mut m = model_with(vec![bar(0.0, 100.0), bar(50.0, 150.0), d.clone()], &[0, 1]);
    run(&mut m, "union");
    let k = kids(&m);
    assert_eq!(k.len(), 2);
    assert_eq!(*k[1], d);
    assert_eq!(sel(&m), top(1));
}

fn f2i() -> Vec<Element> { vec![with_id(bar(0.0, 100.0), "a"), with_id(bar(50.0, 150.0), "b")] }

#[test]
fn s1_e45_to_e53_ids() {
    let not_operand = |e: &Element| { let i = id(e); i.is_some() && i != Some("a") && i != Some("b") };
    // E45 union, E47 intersection, E48 exclude: fresh.
    for op in ["union", "intersection", "exclude"] {
        let mut m = all_selected(f2i());
        run(&mut m, op);
        assert!(not_operand(&kids(&m)[0]), "{op}: fresh id");
    }
    // E46 subtract_front, E51 crop: A keeps a.
    for op in ["subtract_front", "crop"] {
        let mut m = all_selected(f2i());
        run(&mut m, op);
        assert_eq!(id(&kids(&m)[0]), Some("a"), "{op}");
    }
    // E52 subtract_back: B keeps b, x 100–150.
    let mut m = all_selected(f2i());
    run(&mut m, "subtract_back");
    assert_eq!(id(&kids(&m)[0]), Some("b"));
    assert_region(&kids(&m)[0], &bar_ps(100.0, 150.0));
    // E49 divide.
    let mut m = all_selected(f2i());
    run(&mut m, "divide");
    let k = kids(&m);
    assert!(not_operand(&k[0]));
    assert_eq!(id(&k[1]), Some("a"));
    assert!(not_operand(&k[2]));
    // E50 trim.
    let mut m = all_selected(f2i());
    run(&mut m, "trim");
    let k = kids(&m);
    assert_eq!((id(&k[0]), id(&k[1])), (Some("a"), Some("b")));
    // E53 merge: both white, touching: one fresh polygon x 0–150.
    let mut m = all_selected(f2i());
    run(&mut m, "merge");
    let k = kids(&m);
    assert_eq!(k.len(), 1);
    assert_eq!(kind(&k[0]), "polygon");
    assert_region(&k[0], &bar_ps(0.0, 150.0));
    assert!(not_operand(&k[0]));
}

#[test]
fn s1_e54_e55_ids_on_three_operands() {
    let f3i = || vec![with_id(bar(0.0, 100.0), "a"), with_id(bar(50.0, 150.0), "b"), with_id(bar(100.0, 200.0), "c")];
    let mut m = all_selected(f3i());
    run(&mut m, "divide");
    let k = kids(&m);
    assert_eq!(k.len(), 4);
    assert_eq!(id(&k[0]), Some("b"));
    assert_eq!(id(&k[1]), Some("a"));
    for e in &k[2..] {
        assert!(id(e).is_some() && !["a", "b", "c"].contains(&id(e).unwrap()));
    }
    let mut m = all_selected(vec![with_id(bar(0.0, 100.0), "a"), with_id(bar(25.0, 125.0), "b"), with_id(bar(50.0, 150.0), "c")]);
    run(&mut m, "trim");
    let k = kids(&m);
    assert_eq!(k.len(), 3);
    assert_eq!(id(&k[0]), Some("a"));
    assert_region(&k[0], &bar_ps(0.0, 25.0));
    assert_eq!(id(&k[1]), Some("b"));
    assert_region(&k[1], &bar_ps(25.0, 50.0));
    assert_eq!(id(&k[2]), Some("c"));
    assert_region(&k[2], &bar_ps(50.0, 150.0));
}

#[test]
fn s1_minted_ids_avoid_every_live_id() {
    // The minter's first draw collides with a bystander's id.
    let mut m = model_with(vec![with_id(bar(0.0, 100.0), "a"), with_id(bar(50.0, 150.0), "b"),
                                with_id(bar(300.0, 400.0), "mint0001")], &[0, 1]);
    run(&mut m, "union");
    let k = kids(&m);
    assert_eq!(id(&k[0]), Some("mint0002"));
}

#[test]
fn s1_an_unknown_operation_is_a_no_op() {
    let mut m = all_selected(s1());
    run(&mut m, "frobnicate");
    assert_eq!(kids(&m).len(), 2);
    assert!(!m.can_undo());
}

#[test]
fn s1_fewer_than_two_operands_is_a_no_op() {
    let mut m = model_with(s1(), &[0]);
    run(&mut m, "union");
    assert_eq!(kids(&m).len(), 2);
    assert!(!m.can_undo());
}

// ===========================================================================
// S2 — the options
// ===========================================================================

#[test]
fn s2_d1_the_options_default_to_the_state_defaults() {
    let o = BooleanOptions::default();
    assert!((o.precision - 0.0283).abs() < 1e-12);
    assert!(!o.remove_redundant_points);
    assert!(!o.divide_remove_unpainted);
    assert!(!o.apply_simplify_after_op);
    assert!((o.simplify_precision - 0.5).abs() < 1e-12);
}

fn ft_ids() -> Vec<Element> {
    vec![with_id(bar(0.0, 100.0), "a"), with_id(bar(25.0, 125.0), "b"), with_id(bar(50.0, 150.0), "c")]
}

#[test]
fn s2_r1_r2_repeat_runs_on_the_current_selection_and_undoes_one_step_at_a_time() {
    let mut m = all_selected(ft_ids());
    run(&mut m, "subtract_front");
    let k = kids(&m);
    assert_eq!(k.len(), 2);
    assert_region(&k[0], &bar_ps(0.0, 50.0));
    assert_region(&k[1], &bar_ps(25.0, 50.0));
    assert_eq!(sel(&m), top(2));
    let after_first = kids(&m);
    // Repeat = the same action on the current selection.
    run(&mut m, "subtract_front");
    let k = kids(&m);
    assert_eq!(k.len(), 1);
    assert_eq!(id(&k[0]), Some("a"));
    assert_region(&k[0], &bar_ps(0.0, 25.0));
    assert_eq!(sel(&m), top(1));
    m.undo();
    assert_eq!(kids(&m), after_first);
    assert_eq!(sel(&m), top(2));
    m.undo();
    assert_eq!(kids(&m).len(), 3);
    assert_eq!(sel(&m), top(3));
}

#[test]
fn s2_r3_crop_then_repeat() {
    let mut m = all_selected(ft_ids());
    run(&mut m, "crop");
    let k = kids(&m);
    assert_eq!(k.len(), 2);
    assert_region(&k[0], &bar_ps(50.0, 100.0));
    assert_region(&k[1], &bar_ps(50.0, 125.0));
    run(&mut m, "crop");
    let k = kids(&m);
    assert_eq!(k.len(), 1);
    assert_eq!(id(&k[0]), Some("a"));
    assert_region(&k[0], &bar_ps(50.0, 100.0));
}

fn remove_unpainted() -> BooleanOptions {
    BooleanOptions { divide_remove_unpainted: true, ..BooleanOptions::default() }
}

#[test]
fn s2_p1_p2_p3_divide_remove_unpainted() {
    // P1: neither painted.
    let mut m = all_selected(vec![unfilled(bar(0.0, 100.0)), unfilled(bar(50.0, 150.0))]);
    run_with(&mut m, "divide", &remove_unpainted());
    assert!(kids(&m).is_empty());
    assert!(sel(&m).is_empty());
    // P2: A unpainted, B red.
    let mut m = all_selected(vec![unfilled(bar(0.0, 100.0)), rect(50.0, 0.0, 150.0, 100.0, red())]);
    run_with(&mut m, "divide", &remove_unpainted());
    let k = kids(&m);
    assert_eq!(k.len(), 2);
    assert_region(&k[0], &bar_ps(50.0, 100.0));
    assert_region(&k[1], &bar_ps(100.0, 150.0));
    assert_eq!(sel(&m), top(2));
    // P3: A stroked only, B unpainted.
    let mut m = all_selected(vec![stroked(unfilled(bar(0.0, 100.0)), Color::BLACK, 2.0), unfilled(bar(50.0, 150.0))]);
    run_with(&mut m, "divide", &remove_unpainted());
    let k = kids(&m);
    assert_eq!(k.len(), 1);
    assert_region(&k[0], &bar_ps(0.0, 50.0));
    // Off (the default): all kept.
    let mut m = all_selected(vec![unfilled(bar(0.0, 100.0)), unfilled(bar(50.0, 150.0))]);
    run(&mut m, "divide");
    assert_eq!(kids(&m).len(), 3);
}

#[test]
fn s2_p4_remove_redundant_points_leaves_a_rectangle_its_four_corners() {
    let mut m = all_selected(vec![bar(0.0, 100.0), bar(50.0, 150.0)]);
    run_with(&mut m, "union", &BooleanOptions { remove_redundant_points: true, ..BooleanOptions::default() });
    let k = kids(&m);
    let Element::Polygon(p) = k[0].as_ref() else { panic!("polygon") };
    assert_eq!(p.points.len(), 4, "{:?}", p.points);
    assert_region(&k[0], &bar_ps(0.0, 150.0));
}

#[test]
fn s2_collapse_collinear_points_drops_vertices_on_their_neighbours_segment() {
    let ring = vec![(0.0, 0.0), (5.0, 0.0), (10.0, 0.0), (10.0, 10.0), (0.0, 10.0), (0.0, 5.0)];
    let out = collapse_collinear_points(ring, 1e-6);
    assert_eq!(out.len(), 4, "{out:?}");
    for p in [(0.0, 0.0), (10.0, 0.0), (10.0, 10.0), (0.0, 10.0)] {
        assert!(out.contains(&p), "{p:?} kept");
    }
    // A vertex off the line by more than the tolerance stays.
    let out = collapse_collinear_points(vec![(0.0, 0.0), (5.0, 0.1), (10.0, 0.0), (5.0, 10.0)], 0.01);
    assert_eq!(out.len(), 4);
}

#[test]
fn s2_b20_a_stored_precision_out_of_range_uses_the_nearest_bound() {
    let ellipse = |cx: f64| Element::Ellipse(EllipseElem {
        cx, cy: 50.0, rx: 50.0, ry: 50.0, fill: white().map(Fill::new), stroke: None,
        common: CommonProps::default(), fill_gradient: None, stroke_gradient: None,
    });
    for p in [0.0, -1.0, 1e9] {
        let mut m = all_selected(vec![ellipse(50.0), ellipse(100.0)]);
        run_with(&mut m, "union", &BooleanOptions { precision: p, ..BooleanOptions::default() });
        assert_eq!(kids(&m).len(), 1, "precision {p}");
    }
}

// ===========================================================================
// S3 — the compound shape
// ===========================================================================

#[test]
fn s3_y1_y2_alt_click_makes_a_compound_with_that_operation() {
    for op in [CompoundOperation::Union, CompoundOperation::SubtractFront,
               CompoundOperation::Intersection, CompoundOperation::Exclude] {
        let a = with_id(rect(0.0, 0.0, 100.0, 100.0, red()), "a");
        let b = with_opacity(with_id(rect(50.0, 0.0, 150.0, 100.0, blue()), "b"), 0.7);
        let mut m = all_selected(vec![a.clone(), b.clone()]);
        Controller::make_compound_shape_with_op(&mut m, op);
        let k = kids(&m);
        assert_eq!(k.len(), 1);
        let Element::Live(LiveVariant::CompoundShape(cs)) = k[0].as_ref() else { panic!("compound") };
        assert_eq!(cs.operation, op);
        assert_eq!(cs.operands.len(), 2);
        assert_eq!(*cs.operands[0], a, "operands keep every field");
        assert_eq!(*cs.operands[1], b);
        assert_eq!(cs.fill.map(|f| f.color.to_hex()).as_deref(), Some("0000ff"), "the frontmost's paint");
        assert!((cs.common.opacity - 0.7).abs() < 1e-9);
        let cid = cs.common.id.as_deref();
        assert!(cid.is_some() && cid != Some("a") && cid != Some("b"), "a fresh id");
        assert_eq!(sel(&m), top(1));
        assert!(m.can_undo());
        m.undo();
        assert_eq!(kids(&m).len(), 2);
    }
}

#[test]
fn s3_y4_make_compound_shape_is_a_union() {
    let mut m = all_selected(vec![bar(0.0, 100.0), bar(50.0, 150.0)]);
    Controller::make_compound_shape(&mut m);
    let k = kids(&m);
    let Element::Live(LiveVariant::CompoundShape(cs)) = k[0].as_ref() else { panic!("compound") };
    assert_eq!(cs.operation, CompoundOperation::Union);
}

#[test]
fn s3_make_stands_in_the_backmost_slot() {
    // S3 DRAFT 5 §2 (A27): with an element between the operands, the
    // compound stands where the BACKMOST operand stood, the element in front.
    // (Before DRAFT 5: the frontmost's slot, after r.)
    let r = rect(300.0, 0.0, 350.0, 50.0, white());
    let mut m = model_with(vec![bar(0.0, 100.0), r.clone(), bar(50.0, 150.0)], &[0, 2]);
    Controller::make_compound_shape(&mut m);
    let k = kids(&m);
    assert_eq!(k.len(), 2);
    assert_eq!(kind(&k[0]), "compound");
    assert_eq!(*k[1], r);
    assert_eq!(sel(&m), vec![vec![0, 0]]);
}

#[test]
fn s3_y9_make_from_different_parents_changes_nothing() {
    let doc = Document {
        layers: vec![layer_of(vec![bar(0.0, 100.0), group(vec![bar(50.0, 150.0)])])],
        selected_layer: 0,
        selection: vec![ElementSelection::all(vec![0, 0]), ElementSelection::all(vec![0, 1, 0])],
        ..Document::default()
    };
    let mut m = Model::new(doc, None);
    let before = kids(&m);
    Controller::make_compound_shape_with_op(&mut m, CompoundOperation::Union);
    assert_eq!(kids(&m), before);
    assert!(!m.can_undo());
}

/// K: R [0,40]² red; a compound (op) over P [50,98]×[20,68] and Q
/// [74,122]×[20,68], both blue, wrapper green.
fn k_fixture(op: CompoundOperation) -> Vec<Element> {
    vec![
        rect(0.0, 0.0, 40.0, 40.0, red()),
        compound(op, vec![rect(50.0, 20.0, 98.0, 68.0, blue()), rect(74.0, 20.0, 122.0, 68.0, blue())], green()),
    ]
}

fn k_model(op: CompoundOperation) -> Model { model_with(k_fixture(op), &[1]) }

#[test]
fn s3_x1_expand_union() {
    let mut m = k_model(CompoundOperation::Union);
    let r = kids(&m)[0].clone();
    expand(&mut m);
    let k = kids(&m);
    assert_eq!(k.len(), 2);
    assert_eq!(k[0], r);
    assert_eq!(kind(&k[1]), "polygon");
    assert_region(&k[1], &rps(50.0, 20.0, 122.0, 68.0));
    assert_eq!(fill_hex(&k[1]).as_deref(), Some("00ff00"));
    assert!(k[1].stroke().is_none());
    assert_eq!(id(&k[1]), None, "one piece keeps the compound's identity (none)");
    assert_eq!(sel(&m), vec![vec![0, 1]]);
}

#[test]
fn s3_x2_x3_x5_expand_one_piece() {
    let mut m = k_model(CompoundOperation::SubtractFront);
    expand(&mut m);
    assert_region(&kids(&m)[1], &rps(50.0, 20.0, 74.0, 68.0));
    let mut m = k_model(CompoundOperation::Intersection);
    expand(&mut m);
    assert_region(&kids(&m)[1], &rps(74.0, 20.0, 98.0, 68.0));
    // K-bare: no wrapper paint.
    let mut f = k_fixture(CompoundOperation::Union);
    f[1] = with_stroke(&with_fill(&f[1], None), None);
    let mut m = model_with(f, &[1]);
    expand(&mut m);
    let k = kids(&m);
    assert!(k[1].fill().is_none() && k[1].stroke().is_none());
    assert_region(&k[1], &rps(50.0, 20.0, 122.0, 68.0));
}

#[test]
fn s3_x4_x14_expand_exclude_is_two_minted_pieces() {
    let mut f = k_fixture(CompoundOperation::Exclude);
    f[1] = with_id(f[1].clone(), "cs");
    let mut m = model_with(f, &[1]);
    expand(&mut m);
    let k = kids(&m);
    assert_eq!(k.len(), 3);
    assert_eq!(kind(&k[1]), "polygon");
    assert_eq!(kind(&k[2]), "polygon");
    let both = [region(&k[1]), region(&k[2])].concat();
    assert!(same_region(&both, &[rps(50.0, 20.0, 74.0, 68.0), rps(98.0, 20.0, 122.0, 68.0)].concat(), 1e-6));
    for e in &k[1..] {
        assert_eq!(fill_hex(e).as_deref(), Some("00ff00"));
        assert!(id(e).is_some() && id(e) != Some("cs"));
    }
    assert_ne!(id(&k[1]), id(&k[2]));
    assert_eq!(sel(&m), vec![vec![0, 1], vec![0, 2]]);
}

#[test]
fn s3_x6_a_nested_compound_is_part_of_the_region() {
    let inner = compound(CompoundOperation::Intersection,
        vec![rect(50.0, 20.0, 98.0, 68.0, blue()), rect(74.0, 20.0, 122.0, 68.0, blue())], green());
    let outer = compound(CompoundOperation::Union, vec![inner, rect(90.0, 40.0, 130.0, 80.0, blue())], green());
    let mut m = model_with(vec![rect(0.0, 0.0, 40.0, 40.0, red()), outer], &[1]);
    expand(&mut m);
    let k = kids(&m);
    assert_eq!(k.len(), 2);
    assert_region(&k[1], &boolean_union(&rps(74.0, 20.0, 98.0, 68.0), &rps(90.0, 40.0, 130.0, 80.0)));
}

#[test]
fn s3_x7_two_compounds_expand_each_in_its_slot() {
    let mut f = k_fixture(CompoundOperation::Union);
    f.push(compound(CompoundOperation::Union,
        vec![rect(140.0, 20.0, 160.0, 40.0, blue()), rect(150.0, 20.0, 170.0, 40.0, blue())], blue()));
    let mut m = model_with(f, &[0, 1, 2]);
    expand(&mut m);
    let k = kids(&m);
    assert_eq!(k.len(), 3);
    assert_eq!(kind(&k[0]), "rect");
    assert_eq!(fill_hex(&k[1]).as_deref(), Some("00ff00"));
    assert_eq!(fill_hex(&k[2]).as_deref(), Some("0000ff"));
    assert_eq!(sel(&m), vec![vec![0, 1], vec![0, 2]], "the rect leaves the selection");
}

#[test]
fn s3_x8_an_empty_compound_is_deleted() {
    let f = vec![
        rect(0.0, 0.0, 40.0, 40.0, red()),
        compound(CompoundOperation::Intersection,
            vec![rect(50.0, 20.0, 70.0, 68.0, blue()), rect(100.0, 20.0, 122.0, 68.0, blue())], green()),
    ];
    let mut m = model_with(f, &[1]);
    expand(&mut m);
    assert_eq!(kids(&m).len(), 1);
    assert!(sel(&m).is_empty());
}

/// KR: R moved to [40,60]×[30,50] so that it overlaps P.
fn kr() -> Vec<Element> {
    let mut f = k_fixture(CompoundOperation::Union);
    f[0] = with_id(rect(40.0, 30.0, 60.0, 50.0, red()), "r");
    f
}

#[test]
fn s3_x9_a_compound_is_an_operand_of_a_plain_union() {
    let mut m = all_selected(kr());
    run(&mut m, "union");
    let k = kids(&m);
    assert_eq!(k.len(), 1);
    assert_eq!(kind(&k[0]), "polygon");
    assert_region(&k[0], &boolean_union(&rps(40.0, 30.0, 60.0, 50.0), &rps(50.0, 20.0, 122.0, 68.0)));
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("00ff00"));
}

#[test]
fn s3_x10_divide_with_a_compound() {
    let mut m = all_selected(kr());
    run(&mut m, "divide");
    let k = kids(&m);
    assert_eq!(k.len(), 3);
    let r = rps(40.0, 30.0, 60.0, 50.0);
    let c = rps(50.0, 20.0, 122.0, 68.0);
    assert_region(&k[0], &boolean_intersect(&r, &c));
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("00ff00"));
    assert_region(&k[1], &boolean_subtract(&r, &c));
    assert_eq!(fill_hex(&k[1]).as_deref(), Some("ff0000"));
    assert_eq!(id(&k[1]), Some("r"));
    assert_region(&k[2], &boolean_subtract(&c, &r));
    assert!(id(&k[0]).is_some() && id(&k[2]).is_some());
}

#[test]
fn s3_x11_one_piece_keeps_the_compound_id_and_the_operands_end() {
    let f = vec![
        rect(0.0, 0.0, 40.0, 40.0, red()),
        with_id(compound(CompoundOperation::Union, vec![
            with_id(rect(50.0, 20.0, 98.0, 68.0, blue()), "p"),
            with_id(rect(74.0, 20.0, 122.0, 68.0, blue()), "q")], green()), "cs"),
    ];
    let mut m = model_with(f, &[1]);
    expand(&mut m);
    assert_eq!(id(&kids(&m)[1]), Some("cs"));
    let ids = m.document().element_ids();
    assert!(!ids.contains("p") && !ids.contains("q"));
}

#[test]
fn s3_x12_x13_subtract_front_compound_pieces() {
    let f = vec![
        rect(0.0, 0.0, 40.0, 40.0, red()),
        compound(CompoundOperation::SubtractFront, vec![
            rect(50.0, 20.0, 98.0, 68.0, blue()), rect(60.0, 70.0, 80.0, 100.0, blue()),
            rect(74.0, 20.0, 122.0, 68.0, blue())], green()),
    ];
    let mut m = model_with(f, &[1]);
    expand(&mut m);
    let k = kids(&m);
    assert_eq!(k.len(), 3);
    let both = [region(&k[1]), region(&k[2])].concat();
    assert!(same_region(&both, &[rps(50.0, 20.0, 74.0, 68.0), rps(60.0, 70.0, 80.0, 100.0)].concat(), 1e-6));
    assert!(id(&k[1]).is_some() && id(&k[2]).is_some());

    let f = vec![
        rect(0.0, 0.0, 40.0, 40.0, red()),
        compound(CompoundOperation::SubtractFront, vec![
            rect(50.0, 20.0, 122.0, 68.0, blue()), rect(80.0, 10.0, 90.0, 78.0, blue())], green()),
    ];
    let mut m = model_with(f, &[1]);
    expand(&mut m);
    let k = kids(&m);
    assert_eq!(k.len(), 3);
    for e in &k[1..] { assert_eq!(kind(e), "polygon"); }
    let both = [region(&k[1]), region(&k[2])].concat();
    assert!(same_region(&both, &[rps(50.0, 20.0, 80.0, 68.0), rps(90.0, 20.0, 122.0, 68.0)].concat(), 1e-6));
}

#[test]
fn s3_expand_is_one_undo_step() {
    let mut m = k_model(CompoundOperation::Exclude);
    let before = kids(&m);
    expand(&mut m);
    m.undo();
    assert_eq!(kids(&m), before);
    assert_eq!(sel(&m), vec![vec![0, 1]]);
}

#[test]
fn s3_y5_release_restores_the_operands_in_the_compound_slot() {
    let mut m = k_model(CompoundOperation::Union);
    Controller::release_compound_shape(&mut m);
    let k = kids(&m);
    assert_eq!(k.len(), 3);
    assert_eq!(kind(&k[0]), "rect");
    assert_region(&k[1], &rps(50.0, 20.0, 98.0, 68.0));
    assert_region(&k[2], &rps(74.0, 20.0, 122.0, 68.0));
    assert_eq!(fill_hex(&k[1]).as_deref(), Some("0000ff"));
    assert_eq!(fill_hex(&k[2]).as_deref(), Some("0000ff"));
    assert_eq!(sel(&m), vec![vec![0, 1], vec![0, 2]]);
}

#[test]
fn s3_y6_release_keeps_each_operands_own_opacity() {
    let f = vec![
        rect(0.0, 0.0, 40.0, 40.0, red()),
        with_opacity(compound(CompoundOperation::Union, vec![
            with_opacity(rect(50.0, 20.0, 98.0, 68.0, blue()), 0.8),
            rect(74.0, 20.0, 122.0, 68.0, blue())], green()), 0.5),
    ];
    let mut m = model_with(f, &[1]);
    Controller::release_compound_shape(&mut m);
    let k = kids(&m);
    assert!((k[1].opacity() - 0.8).abs() < 1e-9);
    assert!((k[2].opacity() - 1.0).abs() < 1e-9);
}

#[test]
fn s3_release_and_expand_with_no_compound_change_nothing() {
    let mut m = all_selected(s1());
    Controller::release_compound_shape(&mut m);
    Controller::expand_compound_shape(&mut m);
    assert_eq!(kids(&m).len(), 2);
    assert!(!m.can_undo());
}

#[test]
fn s3_the_live_element_evaluates_expands_and_releases() {
    let cs = CompoundShape {
        operation: CompoundOperation::SubtractFront,
        operands: vec![Rc::new(rect(0.0, 0.0, 100.0, 100.0, None)), Rc::new(rect(30.0, 30.0, 70.0, 70.0, None))],
        fill: blue().map(Fill::new),
        stroke: None,
        common: CommonProps { id: Some("cs".into()), name: Some("hull".into()), ..CommonProps::default() },
    };
    let ps = cs.evaluate(0.0283);
    assert!(same_region(&ps, &boolean_subtract(&rps(0.0, 0.0, 100.0, 100.0), &rps(30.0, 30.0, 70.0, 70.0)), 1e-6));
    // One piece with a hole: one even-odd Path keeping the compound's id.
    let out = cs.expand(0.0283);
    assert_eq!(out.len(), 1);
    assert_eq!(kind(&out[0]), "path");
    assert_eq!(ring_count(&out[0]), 2);
    assert_eq!(id(&out[0]), Some("cs"));
    assert_eq!(out[0].common().name.as_deref(), Some("hull"));
    // Release: the operands verbatim.
    let rel = cs.release();
    assert_eq!(rel, cs.operands);
    // Exclude of two separated operands: two pieces, neither wears the id.
    let split = CompoundShape { operation: CompoundOperation::Union,
        operands: vec![Rc::new(rect(0.0, 0.0, 10.0, 10.0, None)), Rc::new(rect(20.0, 0.0, 30.0, 10.0, None))],
        ..cs.clone() };
    let out = split.expand(0.0283);
    assert_eq!(out.len(), 2);
    for e in &out {
        assert_eq!(id(e), None);
        assert_eq!(e.common().name.as_deref(), Some("hull"));
    }
    // Empty.
    let empty = CompoundShape { operands: vec![], ..cs };
    assert!(empty.evaluate(0.0283).is_empty());
    assert!(empty.expand(0.0283).is_empty());
}

// ===========================================================================
// S4 — a group as an operand
// ===========================================================================

fn g() -> Element {
    group(vec![rect(0.0, 0.0, 100.0, 100.0, red()), rect(50.0, 0.0, 150.0, 100.0, blue())])
}
fn c() -> Element { rect(100.0, 0.0, 200.0, 100.0, green()) }

#[test]
fn s4_c1_c2_the_frontmost_group_paints_with_its_first_paintable_leaf() {
    let mut m = all_selected(vec![g(), c()]);
    run(&mut m, "union");
    let k = kids(&m);
    assert_eq!(k.len(), 1);
    assert_eq!(kind(&k[0]), "polygon");
    assert_region(&k[0], &bar_ps(0.0, 200.0));
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("00ff00"));
    let mut m = all_selected(vec![c(), g()]);
    run(&mut m, "union");
    let k = kids(&m);
    assert_region(&k[0], &bar_ps(0.0, 200.0));
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("ff0000"));
}

#[test]
fn s4_c3_c4_opacity_composes_down_to_the_paint_source_leaf() {
    let gg = with_opacity(group(vec![
        with_opacity(rect(0.0, 0.0, 100.0, 100.0, red()), 0.8),
        with_opacity(rect(50.0, 0.0, 150.0, 100.0, blue()), 0.6)]), 0.5);
    let mut m = all_selected(vec![c(), gg]);
    run(&mut m, "union");
    assert!((kids(&m)[0].opacity() - 0.4).abs() < 1e-9);

    let h = with_opacity(group(vec![
        with_opacity(rect(0.0, 0.0, 100.0, 100.0, red()), 0.8),
        rect(50.0, 0.0, 150.0, 100.0, blue())]), 0.5);
    let gp = with_opacity(group(vec![h, rect(150.0, 0.0, 250.0, 100.0, yellow())]), 0.5);
    let mut m = all_selected(vec![c(), gp]);
    run(&mut m, "union");
    let k = kids(&m);
    assert_region(&k[0], &bar_ps(0.0, 250.0));
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("ff0000"));
    assert!((k[0].opacity() - 0.2).abs() < 1e-9);
}

#[test]
fn s4_resolved_opacity_and_operand_leaves() {
    let gg = with_opacity(group(vec![
        with_opacity(group(vec![with_opacity(rect(0.0, 0.0, 1.0, 1.0, red()), 0.8)]), 0.5),
        rect(2.0, 0.0, 3.0, 1.0, blue())]), 0.5);
    assert!((resolved_opacity(&gg) - 0.2).abs() < 1e-12);
    assert_eq!(operand_leaves(&Rc::new(gg)).len(), 2);
    let empty = with_opacity(group(vec![]), 0.5);
    assert!((resolved_opacity(&empty) - 0.5).abs() < 1e-12, "an empty group composes with nothing");
    assert!(operand_leaves(&Rc::new(empty)).is_empty());
    let leaf = with_opacity(rect(0.0, 0.0, 1.0, 1.0, red()), 0.3);
    assert!((resolved_opacity(&leaf) - 0.3).abs() < 1e-12);
}

#[test]
fn s4_c5_c6_a_groups_own_name_never_rides() {
    let mut m = all_selected(vec![c(), with_name(g(), "hull")]);
    run(&mut m, "union");
    assert_eq!(kids(&m)[0].common().name, None);
    let named = with_name(group(vec![
        with_name(rect(0.0, 0.0, 100.0, 100.0, red()), "keel"),
        rect(50.0, 0.0, 150.0, 100.0, blue())]), "hull");
    let mut m = all_selected(vec![c(), named]);
    run(&mut m, "union");
    assert_eq!(kids(&m)[0].common().name.as_deref(), Some("keel"));
}

#[test]
fn s4_c7_divide_with_a_group() {
    let mut m = all_selected(vec![with_id(c(), "c"), g()]);
    run(&mut m, "divide");
    let k = kids(&m);
    assert_eq!(k.len(), 3);
    assert_region(&k[0], &bar_ps(100.0, 150.0));
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("ff0000"));
    assert_region(&k[1], &bar_ps(150.0, 200.0));
    assert_eq!(fill_hex(&k[1]).as_deref(), Some("00ff00"));
    assert_eq!(id(&k[1]), Some("c"));
    assert_region(&k[2], &bar_ps(0.0, 100.0));
    assert_eq!(fill_hex(&k[2]).as_deref(), Some("ff0000"));
    assert!(id(&k[0]).is_some() && id(&k[2]).is_some() && id(&k[0]) != id(&k[2]));
}

#[test]
fn s4_c8_c9_c10() {
    let mut m = all_selected(vec![c(), g()]);
    run(&mut m, "intersection");
    let k = kids(&m);
    assert_region(&k[0], &bar_ps(100.0, 150.0));
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("ff0000"));

    let gi = with_id(group(vec![with_id(rect(0.0, 0.0, 100.0, 100.0, red()), "a"),
                                with_id(rect(50.0, 0.0, 150.0, 100.0, blue()), "b")]), "g");
    let mut m = all_selected(vec![with_id(c(), "c"), gi]);
    run(&mut m, "union");
    let k = kids(&m);
    let i = id(&k[0]);
    assert!(i.is_some() && !["g", "a", "b", "c"].contains(&i.unwrap()));

    let mut m = all_selected(vec![g(), unfilled(c())]);
    run(&mut m, "union");
    let k = kids(&m);
    assert!(k[0].fill().is_none() && k[0].stroke().is_none());
}

#[test]
fn s4_a_single_leaf_group_behaves_as_its_leaf() {
    for op in ["union", "intersection", "exclude", "subtract_front", "subtract_back", "crop", "trim", "merge", "divide"] {
        let bare = vec![rect(0.0, 0.0, 100.0, 100.0, red()), rect(50.0, 0.0, 150.0, 100.0, red())];
        let wrapped = vec![group(vec![bare[0].clone()]), group(vec![bare[1].clone()])];
        let mut a = all_selected(bare);
        let mut b = all_selected(wrapped);
        run(&mut a, op);
        run(&mut b, op);
        assert_eq!(kids(&a), kids(&b), "{op}");
        assert_eq!(sel(&a), sel(&b), "{op}");
    }
}

// ===========================================================================
// S5 — operands with a transform
// ===========================================================================

fn tr(dx: f64) -> Transform { Transform::translate(dx, 0.0) }

#[test]
fn s5_t1_the_operands_transform_is_part_of_its_region() {
    let mut m = all_selected(vec![with_transform(bar(0.0, 100.0), tr(50.0)), bar(100.0, 200.0)]);
    run(&mut m, "union");
    let k = kids(&m);
    assert_eq!(k.len(), 1);
    assert_eq!(kind(&k[0]), "polygon");
    assert!(k[0].transform().is_none(), "the transforms differ: none is carried");
    assert_region(&k[0], &bar_ps(50.0, 200.0));
}

#[test]
fn s5_t2_a_unanimous_transform_is_carried_and_points_are_local_to_it() {
    let mut m = all_selected(vec![with_transform(bar(0.0, 100.0), tr(50.0)), with_transform(bar(50.0, 150.0), tr(50.0))]);
    run(&mut m, "union");
    let k = kids(&m);
    assert_eq!(k[0].transform(), Some(&tr(50.0)));
    assert_region(&k[0], &bar_ps(50.0, 200.0));
    let (x0, _, x1, _) = local_bbox(&k[0]);
    assert!((x0 - 0.0).abs() < 1e-9 && (x1 - 150.0).abs() < 1e-9);
}

#[test]
fn s5_t3_t4_a_survivor_keeps_its_own_transform() {
    let mut m = all_selected(vec![with_id(bar(0.0, 100.0), "a"), with_transform(bar(0.0, 100.0), tr(50.0))]);
    run(&mut m, "subtract_front");
    let k = kids(&m);
    assert_eq!(k.len(), 1);
    assert!(k[0].transform().is_none());
    assert_region(&k[0], &bar_ps(0.0, 50.0));
    assert_eq!(id(&k[0]), Some("a"));

    let mut m = all_selected(vec![with_id(with_transform(bar(0.0, 100.0), tr(50.0)), "a"), bar(100.0, 200.0)]);
    run(&mut m, "subtract_front");
    let k = kids(&m);
    assert_eq!(k[0].transform(), Some(&tr(50.0)));
    assert_region(&k[0], &bar_ps(50.0, 100.0));
    let (x0, _, x1, _) = local_bbox(&k[0]);
    assert!((x0 - 0.0).abs() < 1e-9 && (x1 - 50.0).abs() < 1e-9);
}

#[test]
fn s5_t5_a_scale_is_part_of_the_region() {
    let a = with_transform(rect(0.0, 0.0, 50.0, 50.0, white()), Transform::scale(2.0, 2.0));
    let mut m = all_selected(vec![a, bar(50.0, 150.0)]);
    run(&mut m, "intersection");
    let k = kids(&m);
    assert_eq!(k.len(), 1);
    assert!(k[0].transform().is_none());
    assert_region(&k[0], &bar_ps(50.0, 100.0));
}

#[test]
fn s5_t6_divide_fragments_copy_their_designated_transform() {
    let mut m = all_selected(vec![with_id(with_transform(bar(0.0, 100.0), tr(50.0)), "a"), bar(100.0, 200.0)]);
    run(&mut m, "divide");
    let k = kids(&m);
    assert_eq!(k.len(), 3);
    assert!(k[0].transform().is_none());
    assert_region(&k[0], &bar_ps(100.0, 150.0));
    assert_eq!(k[1].transform(), Some(&tr(50.0)));
    assert_region(&k[1], &bar_ps(50.0, 100.0));
    assert_eq!(id(&k[1]), Some("a"));
    assert_region(&k[2], &bar_ps(150.0, 200.0));
    assert!(id(&k[0]).is_some() && id(&k[2]).is_some());
}

#[test]
fn s5_a_compound_reads_its_operands_transforms() {
    let cs = CompoundShape {
        operation: CompoundOperation::Union,
        operands: vec![Rc::new(with_transform(bar(0.0, 100.0), tr(50.0))), Rc::new(bar(100.0, 200.0))],
        fill: None, stroke: None, common: CommonProps::default(),
    };
    assert!(same_region(&cs.evaluate(0.0283), &bar_ps(50.0, 200.0), 1e-6));
}

// ===========================================================================
// Second pass: the rules S1 DRAFT 5, S3 DRAFT 4 and S4 DRAFT 2 changed
// ===========================================================================

/// The bystander D [300,350]×[0,50], not selected.
fn d() -> Element { with_id(rect(300.0, 0.0, 350.0, 50.0, white()), "d") }

/// E17's three fragments, back to front: x 50–100, 0–50, 100–150.
#[track_caller]
fn assert_e17(k: &[Rc<Element>]) {
    for e in k { assert_eq!(kind(e), "polygon"); }
    assert_region(&k[0], &bar_ps(50.0, 100.0));
    assert_region(&k[1], &bar_ps(0.0, 50.0));
    assert_region(&k[2], &bar_ps(100.0, 150.0));
}

#[test]
fn s1_e56_divide_with_a_bystander_in_front() {
    let mut m = model_with(vec![bar(0.0, 100.0), bar(50.0, 150.0), d()], &[0, 1]);
    run(&mut m, "divide");
    let k = kids(&m);
    assert_eq!(k.len(), 4);
    assert_e17(&k[..3]);
    assert_eq!(*k[3], d(), "D unchanged, in front of the fragments");
    assert_eq!(sel(&m), top(3), "exactly the fragments selected");
}

#[test]
fn s1_e57_divide_with_a_bystander_between_lands_at_the_backmost_slot() {
    let mut m = model_with(vec![bar(0.0, 100.0), d(), bar(50.0, 150.0)], &[0, 2]);
    run(&mut m, "divide");
    let k = kids(&m);
    assert_eq!(k.len(), 4);
    assert_e17(&k[..3]);
    assert_eq!(*k[3], d(), "D keeps its order and stands in front of the fragments");
    assert_eq!(sel(&m), top(3), "exactly the fragments selected");
}

#[test]
fn s1_always_mint_a_split_operand_mints_even_when_no_operand_carried_an_id() {
    // ALWAYS-MINT (S1 §4): B designates two fragments in E17, so each is
    // minted although no operand carried an id; A designates one and keeps
    // its lack of one. MINT-WHERE-CARRIED: E26's result carries no id.
    let mut m = all_selected(vec![bar(0.0, 100.0), bar(50.0, 150.0)]);
    run(&mut m, "divide");
    let k = kids(&m);
    assert!(id(&k[0]).is_some() && id(&k[2]).is_some() && id(&k[0]) != id(&k[2]));
    assert_eq!(id(&k[1]), None);
    let mut m = all_selected(vec![bar(0.0, 100.0), bar(50.0, 150.0)]);
    run(&mut m, "union");
    assert_eq!(id(&kids(&m)[0]), None);
}

#[test]
fn s3_make_takes_every_selected_element_a_line_and_an_open_path_included() {
    let line = Element::Line(LineElem {
        x1: 0.0, y1: 120.0, x2: 100.0, y2: 120.0,
        stroke: Some(Stroke::new(Color::BLACK, 1.0)), width_points: vec![],
        common: CommonProps::default(), stroke_gradient: None,
    });
    let open = path(vec![
        PathCommand::MoveTo { x: 0.0, y: 150.0 },
        PathCommand::LineTo { x: 50.0, y: 150.0 },
        PathCommand::LineTo { x: 50.0, y: 200.0 },
    ], FillRule::NonZero, None);
    let a = bar(0.0, 100.0);
    let mut m = all_selected(vec![a.clone(), line.clone(), open.clone()]);
    Controller::make_compound_shape(&mut m);
    let k = kids(&m);
    assert_eq!(k.len(), 1);
    let Element::Live(LiveVariant::CompoundShape(cs)) = k[0].as_ref() else { panic!("compound") };
    assert_eq!(cs.operands.len(), 3, "every selected element is an operand");
    assert_eq!(*cs.operands[0], a);
    assert_eq!(*cs.operands[1], line);
    assert_eq!(*cs.operands[2], open);
    assert_eq!(sel(&m), top(1));

    // Two selected elements, one a line: still a compound of two.
    let line2 = match line { Element::Line(mut l) => { l.y1 = 50.0; l.y2 = 50.0; Element::Line(l) } _ => unreachable!() };
    let mut m = all_selected(vec![bar(0.0, 100.0), line2]);
    Controller::make_compound_shape(&mut m);
    let k = kids(&m);
    assert_eq!(k.len(), 1);
    assert_eq!(kind(&k[0]), "compound");
}

#[test]
fn s3_expand_reads_each_operands_transform() {
    let f = vec![
        rect(0.0, 0.0, 40.0, 40.0, red()),
        compound(CompoundOperation::Union, vec![
            with_transform(rect(0.0, 20.0, 48.0, 68.0, blue()), tr(50.0)),
            rect(74.0, 20.0, 122.0, 68.0, blue())], green()),
    ];
    let mut m = model_with(f, &[1]);
    expand(&mut m);
    let k = kids(&m);
    assert_eq!(k.len(), 2);
    assert_eq!(kind(&k[1]), "polygon");
    assert_region(&k[1], &rps(50.0, 20.0, 122.0, 68.0));
}

/// A group G1 of one rect a [50,150]×[0,100] red, in front of c [0,200]
/// green: G1 designates exactly one DIVIDE fragment (x 50–150).
fn divide_single(a: Element, gid: Option<&str>) -> Model {
    let mut g1 = group(vec![a]);
    if let Some(i) = gid { g1 = with_id(g1, i); }
    all_selected(vec![with_id(rect(0.0, 0.0, 200.0, 100.0, green()), "c"), g1])
}

#[test]
fn s4_a_group_designating_one_fragment_is_mint_where_carried() {
    // A member carries an id: the fragment is minted, never the member's.
    let a = with_name(with_id(rect(50.0, 0.0, 150.0, 100.0, red()), "a"), "keel");
    let mut m = divide_single(a, None);
    run(&mut m, "divide");
    let k = kids(&m);
    assert_eq!(k.len(), 2);
    assert_region(&k[0], &bar_ps(50.0, 150.0));
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("ff0000"));
    let i = id(&k[0]);
    assert!(i.is_some() && i != Some("a") && i != Some("c"), "minted: {i:?}");
    assert_eq!(k[0].common().name.as_deref(), Some("keel"), "fields from the paint-source leaf");
    assert_eq!(id(&k[1]), Some("c"), "c designates one fragment and keeps its id");
    assert_eq!(ring_count(&k[1]), 2);

    // Only the group carries an id: minted, never the group's.
    let mut m = divide_single(rect(50.0, 0.0, 150.0, 100.0, red()), Some("g"));
    run(&mut m, "divide");
    let i = id(&kids(&m)[0]).map(str::to_owned);
    assert!(i.is_some() && i.as_deref() != Some("g") && i.as_deref() != Some("c"));

    // Nothing in the group carries an id: no id key (c's does not count).
    let mut m = divide_single(rect(50.0, 0.0, 150.0, 100.0, red()), None);
    run(&mut m, "divide");
    assert_eq!(id(&kids(&m)[0]), None);
}

#[test]
fn s4_a_surviving_group_takes_the_fields_its_members_vote_for() {
    let cutter = || rect(100.0, 0.0, 200.0, 100.0, green());
    // Members with different names: no name (the paint-source leaf's would be "keel").
    let gs = group(vec![
        with_name(rect(0.0, 0.0, 100.0, 100.0, red()), "keel"),
        with_name(rect(50.0, 0.0, 150.0, 100.0, blue()), "hull")]);
    let mut m = all_selected(vec![gs, cutter()]);
    run(&mut m, "subtract_front");
    let k = kids(&m);
    assert_eq!(k.len(), 1);
    assert_region(&k[0], &bar_ps(0.0, 100.0));
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("ff0000"), "paint stays the paint-source leaf's");
    assert_eq!(k[0].common().name, None);

    // Only the second member asserts a name: it is carried.
    let gs = with_name(group(vec![
        rect(0.0, 0.0, 100.0, 100.0, red()),
        with_name(rect(50.0, 0.0, 150.0, 100.0, blue()), "hull")]), "outer");
    let mut m = all_selected(vec![gs, cutter()]);
    run(&mut m, "trim");
    let k = kids(&m);
    assert_eq!(k.len(), 2);
    assert_eq!(k[0].common().name.as_deref(), Some("hull"));

    // Members disagree on lock: the default (unlocked); opacity still composes.
    let mut locked = rect(50.0, 0.0, 150.0, 100.0, blue());
    locked.common_mut().locked = true;
    let gs = with_opacity(group(vec![with_opacity(rect(0.0, 0.0, 100.0, 100.0, red()), 0.8), locked]), 0.5);
    let mut m = all_selected(vec![gs, cutter()]);
    run(&mut m, "crop");
    let k = kids(&m);
    assert_eq!(k.len(), 1);
    assert_region(&k[0], &bar_ps(100.0, 150.0));
    assert!(!k[0].common().locked);
    assert!((k[0].opacity() - 0.4).abs() < 1e-9);
}

// ===========================================================================
// Third pass: S1 DRAFT 6 §5 (every product of non-contiguous operands stands
// where the BACKMOST operand stood) and S4 DRAFT 3 §4 (a group is one operand)
// ===========================================================================

/// F2pb's D: [300,350]×[0,50] green, not selected.
fn dg() -> Element { with_id(rect(300.0, 0.0, 350.0, 50.0, green()), "d") }

/// F2pb, back to front: A x 0–100 blue, D, B x 50–150 red. A and B carry
/// ids a and b so that "keeps" and "fresh" can be read.
fn f2pb() -> Model {
    model_with(vec![
        with_id(rect(0.0, 0.0, 100.0, 100.0, blue()), "a"),
        dg(),
        with_id(rect(50.0, 0.0, 150.0, 100.0, red()), "b"),
    ], &[0, 2])
}

/// F3pb: F2pb, then C [75,125]×[25,75] yellow in front of B.
fn f3pb() -> Model {
    model_with(vec![
        with_id(rect(0.0, 0.0, 100.0, 100.0, blue()), "a"),
        dg(),
        with_id(rect(50.0, 0.0, 150.0, 100.0, red()), "b"),
        with_id(rect(75.0, 25.0, 125.0, 75.0, yellow()), "c"),
    ], &[0, 2, 3])
}

fn fresh_id(e: &Element) -> bool {
    matches!(id(e), Some(i) if !["a", "b", "c", "d"].contains(&i))
}

#[test]
fn s1_e58_union_non_contiguous_lands_where_a_stood() {
    let mut m = f2pb();
    run(&mut m, "union");
    let k = kids(&m);
    assert_eq!(k.len(), 2);
    assert_eq!(kind(&k[0]), "polygon");
    assert_region(&k[0], &bar_ps(0.0, 150.0));
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("ff0000"));
    assert!(fresh_id(&k[0]));
    assert_eq!(*k[1], dg(), "D unchanged, in front of the result");
    assert_eq!(sel(&m), top(1));
}

#[test]
fn s1_e59_intersection_non_contiguous_lands_where_a_stood() {
    let mut m = f2pb();
    run(&mut m, "intersection");
    let k = kids(&m);
    assert_eq!(k.len(), 2);
    assert_eq!(kind(&k[0]), "polygon");
    assert_region(&k[0], &bar_ps(50.0, 100.0));
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("ff0000"));
    assert!(fresh_id(&k[0]));
    assert_eq!(*k[1], dg());
    assert_eq!(sel(&m), top(1));
}

#[test]
fn s1_e60_exclude_non_contiguous_lands_where_a_stood() {
    let mut m = f2pb();
    run(&mut m, "exclude");
    let k = kids(&m);
    assert_eq!(k.len(), 2);
    assert_eq!(kind(&k[0]), "path");
    assert_eq!(ring_count(&k[0]), 2);
    assert_region(&k[0], &union_all(&[bar_ps(0.0, 50.0), bar_ps(100.0, 150.0)]));
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("ff0000"));
    assert!(fresh_id(&k[0]));
    assert_eq!(*k[1], dg());
    assert_eq!(sel(&m), top(1));
}

#[test]
fn s1_e61_subtract_back_non_contiguous_lands_where_a_stood() {
    let mut m = f2pb();
    run(&mut m, "subtract_back");
    let k = kids(&m);
    assert_eq!(k.len(), 2);
    assert_eq!(kind(&k[0]), "polygon");
    assert_region(&k[0], &bar_ps(100.0, 150.0));
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("ff0000"));
    assert_eq!(id(&k[0]), Some("b"));
    assert_eq!(*k[1], dg());
    assert_eq!(sel(&m), top(1));
}

#[track_caller]
fn assert_e62(m: &Model) {
    let k = kids(m);
    assert_eq!(k.len(), 3);
    assert_eq!(kind(&k[0]), "polygon");
    assert_region(&k[0], &bar_ps(0.0, 50.0));
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("0000ff"));
    assert_eq!(id(&k[0]), Some("a"));
    assert_eq!(kind(&k[1]), "polygon");
    assert_region(&k[1], &bar_ps(50.0, 150.0));
    assert_eq!(fill_hex(&k[1]).as_deref(), Some("ff0000"));
    assert_eq!(id(&k[1]), Some("b"));
    assert_eq!(*k[2], dg(), "D unchanged, in front of the survivors");
    assert_eq!(sel(m), top(2));
}

#[test]
fn s1_e62_trim_non_contiguous_survivors_stand_together_where_a_stood() {
    let mut m = f2pb();
    run(&mut m, "trim");
    assert_e62(&m);
}

#[test]
fn s1_e63_merge_non_contiguous_nothing_joins_survivors_where_a_stood() {
    let mut m = f2pb();
    run(&mut m, "merge");
    assert_e62(&m);
}

/// B [50,150]×[0,100] with C's square [75,125]×[25,75] cut out.
fn b_minus_c() -> PolygonSet { boolean_subtract(&bar_ps(50.0, 150.0), &rps(75.0, 25.0, 125.0, 75.0)) }

#[test]
fn s1_e64_subtract_front_non_contiguous() {
    let mut m = f3pb();
    run(&mut m, "subtract_front");
    let k = kids(&m);
    assert_eq!(k.len(), 3);
    assert_eq!(kind(&k[0]), "polygon");
    assert_region(&k[0], &boolean_subtract(&bar_ps(0.0, 100.0), &rps(75.0, 25.0, 125.0, 75.0)));
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("0000ff"));
    assert_eq!(id(&k[0]), Some("a"));
    assert_eq!(kind(&k[1]), "path");
    assert_eq!(ring_count(&k[1]), 2);
    assert_region(&k[1], &b_minus_c());
    assert_eq!(fill_hex(&k[1]).as_deref(), Some("ff0000"));
    assert_eq!(id(&k[1]), Some("b"));
    assert_eq!(*k[2], dg());
    assert_eq!(sel(&m), top(2));
}

#[test]
fn s1_e65_crop_non_contiguous() {
    let mut m = f3pb();
    run(&mut m, "crop");
    let k = kids(&m);
    assert_eq!(k.len(), 3);
    assert_eq!(kind(&k[0]), "polygon");
    assert_region(&k[0], &rps(75.0, 25.0, 100.0, 75.0));
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("0000ff"));
    assert_eq!(id(&k[0]), Some("a"));
    assert_eq!(kind(&k[1]), "polygon");
    assert_region(&k[1], &rps(75.0, 25.0, 125.0, 75.0));
    assert_eq!(fill_hex(&k[1]).as_deref(), Some("ff0000"));
    assert_eq!(id(&k[1]), Some("b"));
    assert_eq!(*k[2], dg());
    assert_eq!(sel(&m), top(2));
}

#[test]
fn s1_e66_trim_non_contiguous_three_survivors() {
    let mut m = f3pb();
    run(&mut m, "trim");
    let k = kids(&m);
    assert_eq!(k.len(), 4);
    assert_eq!(kind(&k[0]), "polygon");
    assert_region(&k[0], &bar_ps(0.0, 50.0));
    assert_eq!(id(&k[0]), Some("a"));
    assert_eq!(kind(&k[1]), "path");
    assert_eq!(ring_count(&k[1]), 2);
    assert_region(&k[1], &b_minus_c());
    assert_eq!(id(&k[1]), Some("b"));
    assert_eq!(kind(&k[2]), "polygon");
    assert_region(&k[2], &rps(75.0, 25.0, 125.0, 75.0));
    assert_eq!(fill_hex(&k[2]).as_deref(), Some("ffff00"));
    assert_eq!(id(&k[2]), Some("c"));
    assert_eq!(*k[3], dg());
    assert_eq!(sel(&m), top(3));
}

#[test]
fn s4_section4_a_non_contiguous_group_operand_lands_with_the_others_where_the_backmost_stood() {
    // c [100,200] green, D, then G (a red, b blue) frontmost. TRIM: c's
    // visible part (x 150–200) and G's survivor stand together at c's slot,
    // back to front, and D stands in front of them.
    let g = group(vec![rect(0.0, 0.0, 100.0, 100.0, red()), rect(50.0, 0.0, 150.0, 100.0, blue())]);
    let mut m = model_with(vec![rect(100.0, 0.0, 200.0, 100.0, green()), dg(), g], &[0, 2]);
    run(&mut m, "trim");
    let k = kids(&m);
    assert_eq!(k.len(), 3);
    assert_region(&k[0], &bar_ps(150.0, 200.0));
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("00ff00"));
    assert_region(&k[1], &bar_ps(0.0, 150.0));
    assert_eq!(fill_hex(&k[1]).as_deref(), Some("ff0000"));
    assert_eq!(*k[2], dg());
    assert_eq!(sel(&m), top(2));

    // A group's UNION result likewise lands at the backmost operand's slot.
    let g = group(vec![rect(0.0, 0.0, 100.0, 100.0, red()), rect(50.0, 0.0, 150.0, 100.0, blue())]);
    let mut m = model_with(vec![rect(100.0, 0.0, 200.0, 100.0, green()), dg(), g], &[0, 2]);
    run(&mut m, "union");
    let k = kids(&m);
    assert_eq!(k.len(), 2);
    assert_region(&k[0], &bar_ps(0.0, 200.0));
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("ff0000"));
    assert_eq!(*k[1], dg());
    assert_eq!(sel(&m), top(1));
}

#[test]
fn s1_draft6_contiguous_placement_is_unchanged() {
    // Contiguous operands with bystanders on both sides: products at their
    // operands' slots, exactly as before DRAFT 6.
    let mut m = model_with(vec![dg(), bar(0.0, 100.0), bar(50.0, 150.0), d()], &[1, 2]);
    run(&mut m, "trim");
    let k = kids(&m);
    assert_eq!(k.len(), 4);
    assert_eq!(*k[0], dg());
    assert_region(&k[1], &bar_ps(0.0, 50.0));
    assert_region(&k[2], &bar_ps(50.0, 150.0));
    assert_eq!(*k[3], d());
    assert_eq!(sel(&m), vec![vec![0, 1], vec![0, 2]]);
}

// ===========================================================================
// Fourth pass: S1 DRAFT 7 (E67–E70: two bystanders; a DIVIDE operand's own
// part at the end of the whole sequence), S3 DRAFT 5 (Y11–Y13: a new compound
// stands where the BACKMOST operand stood), S4 DRAFT 4 (C11–C13)
// ===========================================================================

fn magenta() -> Option<Color> { Some(Color::rgb(1.0, 0.0, 1.0)) }

/// F3pbb's W: [300,350]×[60,110] magenta, not selected.
fn wm() -> Element { with_id(rect(300.0, 60.0, 350.0, 110.0, magenta()), "w") }

/// F3pbb, back to front: A blue, D, B red, W, C yellow; D and W not
/// selected. `ids` puts a, b, c on the operands.
fn f3pbb(ids: bool) -> Model {
    let tag = |e: Element, i: &str| if ids { with_id(e, i) } else { e };
    model_with(vec![
        tag(rect(0.0, 0.0, 100.0, 100.0, blue()), "a"),
        dg(),
        tag(rect(50.0, 0.0, 150.0, 100.0, red()), "b"),
        wm(),
        tag(rect(75.0, 25.0, 125.0, 75.0, yellow()), "c"),
    ], &[0, 2, 4])
}

#[test]
fn s1_e67_union_with_two_bystanders() {
    let mut m = f3pbb(false);
    run(&mut m, "union");
    let k = kids(&m);
    assert_eq!(k.len(), 3);
    assert_eq!(kind(&k[0]), "polygon");
    assert_region(&k[0], &bar_ps(0.0, 150.0));
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("ffff00"), "C is frontmost");
    assert_eq!(id(&k[0]), None, "MINT-WHERE-CARRIED: no operand carried an id");
    assert_eq!(*k[1], dg());
    assert_eq!(*k[2], wm());
    assert_eq!(sel(&m), top(1));
}

#[test]
fn s1_e68_trim_with_two_bystanders() {
    let mut m = f3pbb(true);
    run(&mut m, "trim");
    let k = kids(&m);
    assert_eq!(k.len(), 5);
    assert_eq!(kind(&k[0]), "polygon");
    assert_region(&k[0], &bar_ps(0.0, 50.0));
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("0000ff"));
    assert_eq!(id(&k[0]), Some("a"));
    assert_eq!(kind(&k[1]), "path");
    assert_eq!(ring_count(&k[1]), 2);
    assert_region(&k[1], &b_minus_c());
    assert_eq!(fill_hex(&k[1]).as_deref(), Some("ff0000"));
    assert_eq!(id(&k[1]), Some("b"));
    assert_eq!(kind(&k[2]), "polygon");
    assert_region(&k[2], &rps(75.0, 25.0, 125.0, 75.0));
    assert_eq!(fill_hex(&k[2]).as_deref(), Some("ffff00"));
    assert_eq!(id(&k[2]), Some("c"));
    assert_eq!(*k[3], dg());
    assert_eq!(*k[4], wm());
    assert_eq!(sel(&m), top(3));
}

/// Checks a DIVIDE fragment: Polygon, region, fill, and whether it was
/// minted (Some) or kept its operand's lack of an id (None).
#[track_caller]
fn assert_frag(e: &Element, want: &PolygonSet, hex: &str, minted: bool) {
    assert_eq!(kind(e), "polygon");
    assert_region(e, want);
    assert_eq!(fill_hex(e).as_deref(), Some(hex));
    assert_eq!(id(e).is_some(), minted, "id: {:?}", id(e));
}

#[test]
fn s1_e69_divide_own_part_goes_after_a_piece_left_unsplit() {
    let mut m = all_selected(vec![
        rect(0.0, 0.0, 100.0, 100.0, blue()),
        rect(50.0, 0.0, 150.0, 100.0, red()),
        rect(25.0, 50.0, 75.0, 150.0, yellow()),
    ]);
    run(&mut m, "divide");
    let k = kids(&m);
    assert_eq!(k.len(), 6);
    assert_frag(&k[0], &rps(50.0, 50.0, 75.0, 100.0), "ffff00", true);
    assert_frag(&k[1], &union_all(&[rps(50.0, 0.0, 100.0, 50.0), rps(75.0, 50.0, 100.0, 100.0)]), "ff0000", true);
    assert_frag(&k[2], &rps(25.0, 50.0, 50.0, 100.0), "ffff00", true);
    assert_frag(&k[3], &union_all(&[rps(0.0, 0.0, 25.0, 100.0), rps(25.0, 0.0, 50.0, 50.0)]), "0000ff", false);
    assert_frag(&k[4], &bar_ps(100.0, 150.0), "ff0000", true);
    assert_frag(&k[5], &rps(25.0, 100.0, 75.0, 150.0), "ffff00", true);
    let ids: Vec<&str> = k.iter().filter_map(|e| id(e)).collect();
    let mut uniq = ids.clone();
    uniq.sort();
    uniq.dedup();
    assert_eq!(uniq.len(), ids.len(), "minted ids are distinct");
    assert_eq!(sel(&m), top(6));
}

#[test]
fn s1_e70_divide_own_part_at_the_end_when_c_lies_left() {
    let mut m = all_selected(vec![
        rect(0.0, 0.0, 100.0, 100.0, blue()),
        rect(50.0, 0.0, 150.0, 100.0, red()),
        rect(0.0, 50.0, 25.0, 150.0, yellow()),
    ]);
    run(&mut m, "divide");
    let k = kids(&m);
    assert_eq!(k.len(), 5);
    assert_frag(&k[0], &bar_ps(50.0, 100.0), "ff0000", true);
    assert_frag(&k[1], &rps(0.0, 50.0, 25.0, 100.0), "ffff00", true);
    assert_frag(&k[2], &union_all(&[rps(0.0, 0.0, 50.0, 50.0), rps(25.0, 50.0, 50.0, 100.0)]), "0000ff", false);
    assert_frag(&k[3], &bar_ps(100.0, 150.0), "ff0000", true);
    assert_frag(&k[4], &rps(0.0, 100.0, 25.0, 150.0), "ffff00", true);
    assert_eq!(sel(&m), top(5));
}

/// F2pb without ids on A and B (Y11, Y12).
fn f2pb_bare() -> Model {
    model_with(vec![rect(0.0, 0.0, 100.0, 100.0, blue()), dg(), rect(50.0, 0.0, 150.0, 100.0, red())], &[0, 2])
}

#[track_caller]
fn assert_y11(m: &Model) {
    let k = kids(m);
    assert_eq!(k.len(), 2);
    let Element::Live(LiveVariant::CompoundShape(cs)) = k[0].as_ref() else { panic!("compound where A stood") };
    assert_eq!(cs.operation, CompoundOperation::Union);
    assert_eq!(cs.operands.len(), 2);
    assert_eq!(*cs.operands[0], rect(0.0, 0.0, 100.0, 100.0, blue()));
    assert_eq!(*cs.operands[1], rect(50.0, 0.0, 150.0, 100.0, red()));
    assert_eq!(id(&k[0]), None, "fresh, no id: no operand carried one");
    assert_eq!(cs.fill.map(|f| f.color.to_hex()).as_deref(), Some("ff0000"), "the frontmost operand's paint");
    assert_eq!(*k[1], dg(), "D unchanged, in front of the compound");
    assert_eq!(sel(m), top(1));
}

#[test]
fn s3_y11_make_non_contiguous_stands_where_the_backmost_stood() {
    let mut m = f2pb_bare();
    Controller::make_compound_shape(&mut m);
    assert_y11(&m);
}

#[test]
fn s3_y12_alt_click_union_non_contiguous_as_y11() {
    let mut m = f2pb_bare();
    Controller::make_compound_shape_with_op(&mut m, CompoundOperation::Union);
    assert_y11(&m);
}

#[test]
fn s3_y13_make_over_f3pb() {
    let mut m = f3pb();
    Controller::make_compound_shape(&mut m);
    let k = kids(&m);
    assert_eq!(k.len(), 2);
    let Element::Live(LiveVariant::CompoundShape(cs)) = k[0].as_ref() else { panic!("compound where A stood") };
    assert_eq!(cs.operands.len(), 3);
    assert_eq!(id(&cs.operands[0]), Some("a"));
    assert_eq!(id(&cs.operands[1]), Some("b"));
    assert_eq!(id(&cs.operands[2]), Some("c"));
    assert_eq!(*cs.operands[2], with_id(rect(75.0, 25.0, 125.0, 75.0, yellow()), "c"), "every field kept");
    assert!(fresh_id(&k[0]), "fresh: minted where an operand carried an id");
    assert_eq!(*k[1], dg());
    assert_eq!(sel(&m), top(1));
}

#[test]
fn s3_make_contiguous_placement_is_unchanged() {
    // Contiguous operands with bystanders on both sides: the compound stands
    // in the operands' run, as before DRAFT 5.
    let mut m = model_with(vec![dg(), bar(0.0, 100.0), bar(50.0, 150.0), d()], &[1, 2]);
    Controller::make_compound_shape(&mut m);
    let k = kids(&m);
    assert_eq!(k.len(), 3);
    assert_eq!(*k[0], dg());
    assert_eq!(kind(&k[1]), "compound");
    assert_eq!(*k[2], d());
    assert_eq!(sel(&m), vec![vec![0, 1]]);
}

/// Gb, back to front: A blue, X green (not selected), G′ = group of b red.
fn gb() -> Model {
    model_with(vec![
        rect(0.0, 0.0, 100.0, 100.0, blue()),
        rect(300.0, 0.0, 350.0, 50.0, green()),
        group(vec![rect(50.0, 0.0, 150.0, 100.0, red())]),
    ], &[0, 2])
}

fn gb_x() -> Element { rect(300.0, 0.0, 350.0, 50.0, green()) }

#[test]
fn s4_c11_union_group_frontmost_non_contiguous() {
    let mut m = gb();
    run(&mut m, "union");
    let k = kids(&m);
    assert_eq!(k.len(), 2);
    assert_eq!(kind(&k[0]), "polygon");
    assert_region(&k[0], &bar_ps(0.0, 150.0));
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("ff0000"));
    assert_eq!(id(&k[0]), None);
    assert_eq!(*k[1], gb_x());
    assert_eq!(sel(&m), top(1));
}

#[test]
fn s4_c12_subtract_back_group_survivor_non_contiguous() {
    let mut m = gb();
    run(&mut m, "subtract_back");
    let k = kids(&m);
    assert_eq!(k.len(), 2);
    assert_eq!(kind(&k[0]), "polygon");
    assert_region(&k[0], &bar_ps(100.0, 150.0));
    assert_eq!(fill_hex(&k[0]).as_deref(), Some("ff0000"));
    assert_eq!(*k[1], gb_x());
    assert_eq!(sel(&m), top(1));
}

#[test]
fn s4_c13_divide_group_non_contiguous() {
    let mut m = gb();
    run(&mut m, "divide");
    let k = kids(&m);
    assert_eq!(k.len(), 4);
    assert_frag(&k[0], &bar_ps(50.0, 100.0), "ff0000", true);
    assert_frag(&k[1], &bar_ps(0.0, 50.0), "0000ff", false);
    assert_frag(&k[2], &bar_ps(100.0, 150.0), "ff0000", true);
    assert_eq!(*k[3], gb_x());
    assert_eq!(sel(&m), top(3));
}
