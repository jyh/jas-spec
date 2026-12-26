//! VIEWPORT S1: the view, its two primitives, the six view actions and the
//! view a document opens with (VIEWPORT-interaction-spec.md S1 and section 9).
//!
//! The actions run from the workspace bundle's own effect lists through
//! `run_effects`, so these tests need no web shell. The shared corpus file
//! `test_fixtures/actions/view_state.json` runs only with the `web` feature;
//! `the_shared_view_state_cases_hold` runs the same file here.

use crate::document::artboard::Artboard;
use crate::document::document::Document;
use crate::document::model::Model;
use crate::geometry::element::{
    Color, CommonProps, Element, Fill, LayerElem, RectElem, Stroke, StrokeAlign, Transform, Visibility,
};
use crate::geometry::svg::svg_to_document;
use crate::geometry::test_json::document_to_test_json;
use crate::interpreter::effects::{run_effects, ViewportPrefOverride};
use crate::interpreter::state_store::StateStore;
use serde_json::{json, Value};

/// (zoom level, offset x, offset y).
pub(crate) type Triple = (f64, f64, f64);

pub(crate) fn view_of(m: &Model) -> Triple {
    (m.zoom_level, m.view_offset_x, m.view_offset_y)
}

pub(crate) fn read_fixture(path: &str) -> String {
    let full = format!("{}/../test_fixtures/{path}", env!("CARGO_MANIFEST_DIR"));
    std::fs::read_to_string(&full).unwrap_or_else(|e| panic!("{full}: {e}"))
}

/// A model holding the SVG fixture `svg`, at `view`, in a `vp` viewport.
pub(crate) fn seeded(svg: &str, view: Triple, vp: (f64, f64)) -> Model {
    let mut m = Model::new(svg_to_document(&read_fixture(&format!("svg/{svg}"))), None);
    at(&mut m, view, vp);
    m
}

fn at(m: &mut Model, view: Triple, vp: (f64, f64)) {
    (m.zoom_level, m.view_offset_x, m.view_offset_y) = view;
    (m.viewport_w, m.viewport_h) = vp;
}

/// Sets this thread's preference overrides (dotted keys) until dropped.
pub(crate) struct Prefs;

impl Prefs {
    pub(crate) fn set(overrides: Value) -> Self {
        crate::interpreter::preferences::load_overrides_json(&overrides.to_string());
        Prefs
    }
}

impl Drop for Prefs {
    fn drop(&mut self) {
        crate::interpreter::preferences::load_overrides_json("{}");
    }
}

fn run_action_selected(m: &mut Model, action: &str, params: Value, artboards: &[String]) {
    let ws = crate::interpreter::workspace::Workspace::load().expect("the bundle");
    let effects = ws.actions()[action]["effects"].as_array().cloned()
        .unwrap_or_else(|| panic!("{action} has effects"));
    let ctx = json!({
        "param": params,
        "preferences": crate::interpreter::preferences::current(),
        "active_document":
            crate::interpreter::document_views::active_document_view(m, &[], artboards, None),
    });
    let mut store = StateStore::new();
    let report = run_effects(&effects, &ctx, &mut store, Some(m), Some(ws.actions()), None, Some(action));
    assert!(report.all_handled(), "{action}: {report:?}");
}

/// Run a workspace action on `m` with no artboard selected in the panel.
fn run_action(m: &mut Model, action: &str, params: Value) {
    run_action_selected(m, action, params, &[]);
}

const V: Triple = (2.5, -140.0, -65.0);
const W: Triple = (3.0, 500.0, 400.0);

/// Section 9, A01 to A23. Every number is compared exactly.
#[test]
fn the_specs_action_events_hold() {
    let xy = |x: f64, y: f64| json!({"anchor_x": x, "anchor_y": y});
    let none = || json!({});
    type Case = (&'static str, Triple, (f64, f64), &'static str, Vec<(&'static str, Value)>, Triple);
    let r = "two_rects.svg";
    let a = "two_artboards.svg";
    let cases: Vec<Case> = vec![
        ("A01", (0.5, 37.0, -12.0), (1000.0, 700.0), r, vec![("zoom_in", xy(123.0, 456.0))],
         (0.6, 19.799999999999997, -105.60000000000002)),
        ("A02", V, (900.0, 640.0), r, vec![("zoom_out", xy(900.0, 700.0))],
         (2.0833333333333335, 33.33333333333326, 62.5)),
        ("A03", V, (900.0, 640.0), r, vec![("zoom_in", xy(0.0, 0.0))], (3.0, -168.0, -78.0)),
        ("A04", V, (900.0, 640.0), r, vec![("zoom_in", json!({"anchor_x": 300.0}))], (3.0, -228.0, -142.0)),
        ("A05", V, (900.0, 640.0), r, vec![("zoom_in", xy(-50.0, 200.0))], (3.0, -258.0, -118.0)),
        ("A06", (0.11, 10.0, 20.0), (800.0, 600.0), r, vec![("zoom_out", xy(400.0, 300.0))],
         (0.1, 45.45454545454544, 45.45454545454544)),
        ("A07", V, (900.0, 640.0), r,
         vec![("zoom_in", xy(300.0, 200.0)), ("zoom_out", xy(300.0, 200.0))], (2.5, -140.0, -65.0)),
        ("A08", (0.25, 40.0, 60.0), (1024.0, 768.0), r, vec![("zoom_to_actual_size", none())],
         (1.0, -1376.0, -912.0)),
        ("A09", (1.0, 33.0, 44.0), (1024.0, 768.0), r, vec![("zoom_to_actual_size", none())],
         (1.0, 33.0, 44.0)),
        ("A10", (4.0, -260.0, -170.0), (900.0, 0.0), r, vec![("zoom_to_actual_size", none())],
         (1.0, -260.0, -170.0)),
        ("A11", V, (900.0, 0.0), r, vec![("zoom_in", none())], (3.0, -258.0, -65.0)),
        ("A12", W, (600.0, 800.0), r, vec![("fit_in_window", none())], (3.888888888888889, 20.0, 260.0)),
        ("A13", W, (50.0, 50.0), r, vec![("fit_in_window", none())], (0.1, 17.8, 21.4)),
        ("A14", W, (30.0, 30.0), r, vec![("fit_in_window", none())], W),
        ("A21", V, (40.0, 40.0), r, vec![("fit_in_window", none())], V),
        ("A22", V, (41.0, 41.0), r, vec![("fit_in_window", none())], (0.1, 13.3, 16.9)),
        ("A23", V, (30.0, 640.0), r, vec![("fit_in_window", none())], V),
        ("A15", W, (0.0, 0.0), r, vec![("fit_in_window", none())], W),
        ("A16", W, (600.0, 800.0), a, vec![("fit_active_artboard", none())], (7.777777777777778, 20.0, 120.0)),
        ("A17", W, (600.0, 800.0), a, vec![("fit_all_artboards", none())], (2.2222222222222223, 20.0, 320.0)),
        ("A18", W, (800.0, 600.0), r, vec![("fit_active_artboard", none())], W),
        ("A19", W, (800.0, 600.0), r, vec![("fit_all_artboards", none())], W),
        ("A20", W, (800.0, 600.0), a, vec![("fit_active_artboard", none()), ("zoom_in", none())],
         (9.333333333333332, 64.00000000000006, -35.99999999999994)),
    ];
    assert_eq!(cases.len(), 23);
    for (name, seed, vp, svg, actions, want) in cases {
        let mut m = seeded(svg, seed, vp);
        let before = document_to_test_json(m.document());
        for (action, params) in actions {
            run_action(&mut m, action, params);
        }
        assert_eq!(view_of(&m), want, "{name}");
        assert_eq!(document_to_test_json(m.document()), before, "{name}: the document");
        assert!(!m.can_undo() && !m.is_modified(), "{name}: the history");
    }
}

/// `test_fixtures/actions/view_state.json`, exactly, document golden included.
#[test]
fn the_shared_view_state_cases_hold() {
    let cases: Value = serde_json::from_str(&read_fixture("actions/view_state.json")).unwrap();
    let cases = cases.as_array().unwrap();
    assert_eq!(cases.len(), 13);
    for tc in cases {
        let name = tc["name"].as_str().unwrap();
        let v = |k: &str| tc["view"][k].as_f64().unwrap();
        let mut m = seeded(
            tc["setup_svg"].as_str().unwrap(),
            (v("zoom_level"), v("view_offset_x"), v("view_offset_y")),
            (v("viewport_w"), v("viewport_h")),
        );
        for step in tc["actions"].as_array().unwrap() {
            run_action(&mut m, step["action"].as_str().unwrap(), step["params"].clone());
        }
        let e = |k: &str| tc["expected_view"][k].as_f64().unwrap();
        assert_eq!(view_of(&m), (e("zoom_level"), e("view_offset_x"), e("view_offset_y")), "{name}");
        let golden = read_fixture(&format!("actions/{}", tc["expected_json"].as_str().unwrap()));
        assert_eq!(document_to_test_json(m.document()), golden.trim(), "{name}");
    }
}

/// S1.3 B2: the yaml's declared default, -1, is the same as no anchor.
#[test]
fn the_declared_default_anchor_is_an_absent_one() {
    for action in ["zoom_in", "zoom_out"] {
        let mut absent = seeded("two_rects.svg", V, (900.0, 640.0));
        let mut declared = absent.clone();
        run_action(&mut absent, action, json!({}));
        run_action(&mut declared, action, json!({"anchor_x": -1, "anchor_y": -1}));
        assert_eq!(view_of(&absent), view_of(&declared), "{action}");
        assert_ne!(view_of(&absent), V, "{action} did something");
    }
}

/// The step, the limits and the padding are READ: move each and the view follows.
#[test]
fn the_actions_follow_the_preferences() {
    let _p = Prefs::set(json!({
        "viewport.zoom_step": 2.0, "viewport.max_zoom": 6.0, "viewport.min_zoom": 2.0,
        "viewport.fit_padding_px": 0,
    }));
    let mut m = seeded("two_rects.svg", V, (900.0, 640.0));
    run_action(&mut m, "zoom_in", json!({"anchor_x": 0, "anchor_y": 0}));
    assert_eq!(view_of(&m), (5.0, -280.0, -130.0));
    run_action(&mut m, "zoom_in", json!({"anchor_x": 0, "anchor_y": 0}));
    assert_eq!(m.zoom_level, 6.0);
    run_action(&mut m, "zoom_to_actual_size", json!({}));
    assert_eq!(m.zoom_level, 2.0, "clamp(1.0)");
    let mut m = seeded("two_rects.svg", V, (720.0, 720.0));
    run_action(&mut m, "fit_in_window", json!({}));
    assert_eq!(view_of(&m), (5.0, 0.0, 180.0), "720 / 144, with no padding");
}

/// S1.3: the current artboard is the topmost panel-selected one, not the first.
#[test]
fn fit_active_artboard_takes_the_panel_selected_artboard() {
    let mut m = seeded("two_artboards.svg", W, (600.0, 800.0));
    let third = m.document().artboards[2].id.clone();
    run_action_selected(&mut m, "fit_active_artboard", json!({}), &[third]);
    let mut want = m.clone();
    at(&mut want, W, (600.0, 800.0));
    want.fit_rect((180.0, 0.0, 72.0, 72.0), 20.0);
    assert_eq!(view_of(&m), view_of(&want));
    assert_ne!(m.view_offset_x, 20.0, "20 is the first artboard's");
}

// ── The elements' box ──────────────────────────────────────────────

fn rect(x: f64, y: f64, width: f64, height: f64, stroke: Option<Stroke>, t: Option<Transform>) -> Element {
    Element::Rect(RectElem {
        x, y, width, height, rx: 0.0, ry: 0.0,
        fill: Some(Fill::new(Color::BLACK)), stroke,
        common: CommonProps { transform: t, ..Default::default() },
        fill_gradient: None, stroke_gradient: None,
    })
}

fn model_of(children: Vec<Element>, layer_transform: Option<Transform>) -> Model {
    let layer = Element::Layer(LayerElem {
        children: children.into_iter().map(std::rc::Rc::new).collect(),
        isolated_blending: false, knockout_group: false,
        common: CommonProps { name: Some("L".into()), transform: layer_transform, ..Default::default() },
    });
    let mut m = Model::new(Document { layers: vec![layer], ..Document::default() }, None);
    at(&mut m, W, (800.0, 600.0));
    m
}

fn assert_fits(mut m: Model, box_: (f64, f64, f64, f64), why: &str) {
    let mut want = m.clone();
    run_action(&mut m, "fit_in_window", json!({}));
    want.fit_rect(box_, 20.0);
    assert_eq!(view_of(&m), view_of(&want), "{why}");
    assert_ne!(view_of(&m), W, "{why}: the control, the fit moved the view");
}

#[test]
fn the_elements_box_is_the_painted_one() {
    let four = Some(Stroke::new(Color::BLACK, 4.0));
    assert_fits(model_of(vec![rect(10.0, 20.0, 100.0, 50.0, four, None)], None),
                (8.0, 18.0, 104.0, 54.0), "B17: half the stroke on every side");
    let t = Some(Transform::translate(100.0, 50.0));
    assert_fits(model_of(vec![rect(0.0, 0.0, 10.0, 10.0, None, t)], None),
                (0.0, 0.0, 10.0, 10.0), "B19: before the element's own transform");
    assert_fits(model_of(vec![rect(1.0, 2.0, 10.0, 10.0, None, t)], Some(Transform::scale(2.0, 2.0))),
                (2.0, 4.0, 20.0, 20.0), "through its layer's transform, which B19 does not decide");
}

/// The view after `fit_in_window` on `children`, from V in a 900 x 640 viewport.
fn fitted_from_v(children: Vec<Element>) -> Triple {
    let mut m = model_of(children, None);
    at(&mut m, V, (900.0, 640.0));
    run_action(&mut m, "fit_in_window", json!({}));
    view_of(&m)
}

fn stroked_12(align: StrokeAlign) -> Element {
    let stroke = Stroke { align, ..Stroke::new(Color::BLACK, 12.0) };
    rect(36.0, 36.0, 144.0, 72.0, Some(stroke), None)
}

/// cases_change.json, spec_change_f1 (B17).
#[test]
fn a_stroke_aligned_inside_adds_nothing_to_the_elements_box() {
    assert_eq!(fitted_from_v(vec![stroked_12(StrokeAlign::Inside)]), (5.972222222222222, -195.0, -110.0));
}

/// cases_change.json, spec_change_f2 (B17).
#[test]
fn a_stroke_aligned_outside_adds_its_whole_width_to_the_elements_box() {
    assert_eq!(fitted_from_v(vec![stroked_12(StrokeAlign::Outside)]),
               (5.119047619047619, -102.85714285714278, -48.571428571428555));
}

/// cases_change.json, spec_change_f3 (B18).
#[test]
fn a_hidden_element_counts_in_the_elements_box() {
    let mut hidden = rect(360.0, 288.0, 72.0, 72.0, None, None);
    hidden.common_mut().visibility = Visibility::Invisible;
    assert_eq!(fitted_from_v(vec![rect(36.0, 36.0, 144.0, 72.0, None, None), hidden]),
               (1.8518518518518519, 16.666666666666686, -46.666666666666686));
}

/// cases_change.json, spec_change_f4 (B19).
#[test]
fn an_elements_own_transform_is_not_applied_in_the_elements_box() {
    let t = Transform { a: 2.0, b: 0.0, c: 0.0, d: 2.0, e: 80.0, f: 40.0 };
    assert_eq!(fitted_from_v(vec![rect(0.0, 0.0, 72.0, 36.0, None, Some(t))]),
               (11.944444444444445, 20.0, 105.0));
}

#[test]
fn an_empty_or_flat_document_goes_to_100_percent_with_its_origin_centred() {
    let docs = [
        ("no elements", model_of(vec![], None)),
        ("zero width", model_of(vec![rect(5.0, 5.0, 0.0, 50.0, None, None)], None)),
        ("zero height", model_of(vec![rect(5.0, 5.0, 50.0, 0.0, None, None)], None)),
    ];
    for (name, mut m) in docs {
        let mut unmeasured = m.clone();
        run_action(&mut m, "fit_in_window", json!({}));
        assert_eq!(view_of(&m), (1.0, 400.0, 300.0), "{name}");
        unmeasured.viewport_h = 0.0;
        run_action(&mut unmeasured, "fit_in_window", json!({}));
        assert_eq!(view_of(&unmeasured), W, "{name}: B5");
    }
}

#[test]
fn a_rectangle_without_area_or_a_half_measured_viewport_fits_nothing() {
    let mut m = seeded("two_rects.svg", W, (800.0, 600.0));
    m.fit_rect((0.0, 0.0, 0.0, 10.0), 0.0);
    m.fit_rect((0.0, 0.0, 10.0, -1.0), 0.0);
    assert_eq!(view_of(&m), W);
    m.viewport_w = 0.0;
    m.fit_rect((0.0, 0.0, 10.0, 10.0), 0.0);
    assert_eq!(view_of(&m), W);
}

/// S1.5: a view action neither spends an undo step nor drops the redo tail.
#[test]
fn a_view_change_leaves_undo_and_redo_as_they_were() {
    let mut m = seeded("two_artboards.svg", (1.0, 0.0, 0.0), (800.0, 600.0));
    let first = document_to_test_json(m.document());
    let mut edited = m.document().clone();
    edited.artboards[0].x = 33.0;
    m.edit_document(edited);
    let second = document_to_test_json(m.document());
    m.undo();
    for action in ["zoom_in", "zoom_out", "zoom_to_actual_size", "fit_in_window",
                   "fit_active_artboard", "fit_all_artboards"] {
        run_action(&mut m, action, json!({}));
        assert!(m.can_redo() && !m.can_undo(), "{action}");
    }
    let view = view_of(&m);
    m.redo();
    assert_eq!(document_to_test_json(m.document()), second);
    m.undo();
    assert_eq!(document_to_test_json(m.document()), first);
    assert_eq!(view_of(&m), view, "the view itself is not undoable");
}

// ── S1.4: the view a document opens with ───────────────────────────

fn opened(artboards: Vec<Artboard>, vp: (f64, f64), selection: &[String]) -> Model {
    let mut m = Model::new(Document { artboards, ..Document::default() }, None);
    at(&mut m, W, vp);
    m.center_view_on_current_artboard(selection);
    m
}

fn letter(id: &str, x: f64, y: f64) -> Artboard {
    Artboard { x, y, ..Artboard::default_with_id(id.into()) }
}

#[test]
fn a_document_opens_at_100_percent_with_its_artboard_centred() {
    let m = opened(vec![letter("a", 0.0, 0.0)], (888.0, 900.0), &[]);
    assert_eq!(view_of(&m), (1.0, 138.0, 54.0));
    let m = opened(vec![letter("a", 100.0, 50.0)], (888.0, 900.0), &[]);
    assert_eq!(view_of(&m), (1.0, 38.0, 4.0), "an artboard off the origin");
    let m = opened(vec![letter("a", 0.0, 0.0)], (612.0, 792.0), &[]);
    assert_eq!(view_of(&m), (1.0, 0.0, 0.0), "B12: fits is tested with no margin");
    let two = vec![letter("a", 0.0, 0.0), letter("b", 1000.0, 0.0)];
    let m = opened(two, (888.0, 900.0), &["b".to_string()]);
    assert_eq!(view_of(&m), (1.0, -862.0, 54.0), "the panel-selected artboard");
}

#[test]
fn a_larger_artboard_opens_as_fit_active_artboard() {
    // Too wide only, too tall only, both.
    for vp in [(611.0, 900.0), (900.0, 791.0), (500.0, 400.0)] {
        let m = opened(vec![letter("a", 7.0, 9.0)], vp, &[]);
        let mut want = m.clone();
        at(&mut want, W, vp);
        run_action(&mut want, "fit_active_artboard", json!({}));
        assert_eq!(view_of(&m), view_of(&want), "{vp:?}");
        assert!(m.zoom_level < 1.2, "{vp:?}");
    }
}

#[test]
fn the_opening_fit_follows_the_padding_and_the_limits() {
    let open = || view_of(&opened(vec![letter("a", 0.0, 0.0)], (306.0, 396.0), &[]));
    let _pad = ViewportPrefOverride::set("fit_padding_px", 0.0);
    assert_eq!(open(), (0.5, 0.0, 0.0));
    {
        let _max = ViewportPrefOverride::set("max_zoom", 0.25);
        assert_eq!(open(), (0.25, 76.5, 99.0));
    }
    let _min = ViewportPrefOverride::set("min_zoom", 0.75);
    assert_eq!(open(), (0.75, -76.5, -99.0));
}

#[test]
fn opening_waits_for_a_measured_viewport_and_needs_an_artboard() {
    for vp in [(0.0, 0.0), (900.0, 0.0), (0.0, 900.0)] {
        assert_eq!(view_of(&opened(vec![letter("a", 0.0, 0.0)], vp, &[])), W, "{vp:?}");
    }
    assert_eq!(view_of(&opened(vec![], (888.0, 900.0), &[])), W,
               "B20: no artboard, nothing changes");
    assert_eq!(view_of(&opened(vec![letter("a", 0.0, 0.0)], (30.0, 30.0), &[])), W,
               "B21: no room inside the margins, nothing changes");
}

/// cases_change.json, spec_change_o1 (B20).
#[test]
fn opening_a_document_with_no_artboard_changes_nothing() {
    let mut m = seeded("two_rects.svg", V, (900.0, 640.0));
    assert!(m.document().artboards.is_empty());
    m.center_view_on_current_artboard(&[]);
    assert_eq!(view_of(&m), V);
}

/// cases_change.json, spec_change_o2 (B21).
#[test]
fn opening_where_the_fit_has_no_room_changes_nothing() {
    let mut m = seeded("two_artboards.svg", V, (30.0, 30.0));
    let first = &m.document().artboards[0];
    assert_eq!((first.x, first.y, first.width, first.height), (0.0, 0.0, 72.0, 72.0));
    m.center_view_on_current_artboard(&[]);
    assert_eq!(view_of(&m), V);
}
