//! VIEWPORT S2 to S4: the Zoom and Hand tools' handler tables run as written
//! (VIEWPORT-interaction-spec.md S2, S3, S4.4 and section 9), through the
//! `CanvasTool` seam and without the web shell.
//!
//! The shared gesture runner compiles only with the `web` feature;
//! `the_shared_view_gestures_hold` runs its two view cases here.

use crate::document::model::Model;
use crate::document::viewport_test::{read_fixture, seeded, view_of, Prefs, Triple};
use crate::geometry::test_json::document_to_test_json;
use crate::tools::tool::{CanvasTool, KeyMods};
use crate::tools::yaml_tool::YamlTool;
use serde_json::{json, Value};

fn tool(id: &str) -> YamlTool {
    let ws = crate::interpreter::workspace::Workspace::load().expect("the bundle");
    YamlTool::from_workspace_tool(&ws.data()["tools"][id]).expect("the tool's spec")
}

/// One event; the flag is the event's own Alt.
#[derive(Clone, Copy)]
enum Ev {
    Press(f64, f64, bool),
    Move(f64, f64, bool),
    Release(f64, f64, bool),
    Escape,
}
use Ev::{Escape, Move, Press, Release};

fn send(t: &mut YamlTool, m: &mut Model, ev: Ev) {
    match ev {
        Press(x, y, alt) => t.on_press(m, x, y, false, alt),
        Move(x, y, alt) => t.on_move(m, x, y, false, alt, true),
        Release(x, y, alt) => t.on_release(m, x, y, false, alt),
        Escape => {
            t.on_key_event(m, "Escape", KeyMods::default());
        }
    }
}

const V: Triple = (2.5, -140.0, -65.0);
const VP: (f64, f64) = (900.0, 640.0);
const ONE: Triple = (1.0, 0.0, 0.0);
const ONE_VP: (f64, f64) = (800.0, 600.0);

type Case = (&'static str, Triple, (f64, f64), Vec<Ev>, Triple);

fn run(tool_id: &str, seed: Triple, vp: (f64, f64), events: &[Ev], name: &str) -> Triple {
    let mut m = seeded("rect_basic.svg", seed, vp);
    let before = document_to_test_json(m.document());
    let mut t = tool(tool_id);
    t.activate(&mut m);
    for ev in events {
        send(&mut t, &mut m, *ev);
    }
    assert_eq!(document_to_test_json(m.document()), before, "{name}: the document");
    assert!(!m.can_undo() && !m.is_modified(), "{name}: the history");
    assert_eq!(t.tool_state("mode"), &json!("idle"), "{name}: the gesture ended");
    view_of(&m)
}

fn exactly(tool_id: &str, cases: Vec<Case>) {
    for (name, seed, vp, events, want) in cases {
        assert_eq!(run(tool_id, seed, vp, &events, name), want, "{name}");
    }
}

/// Section 10's tolerance, for the events whose level is an exponential.
fn assert_close(got: Triple, want: Triple, name: &str) {
    for (g, w) in [(got.0, want.0), (got.1, want.1), (got.2, want.2)] {
        assert!((g - w).abs() <= 1e-9 * w.abs().max(1.0), "{name}: {got:?}, not {want:?}");
    }
}

// ── S2: the Zoom tool ──────────────────────────────────────────────

#[test]
fn the_specs_zoom_clicks_hold() {
    let out = (2.0833333333333335, -66.66666666666669, -20.833333333333343);
    exactly("zoom", vec![
        ("Z01", V, VP, vec![Press(300.0, 200.0, false), Release(300.0, 200.0, false)], (3.0, -228.0, -118.0)),
        ("Z02", V, VP, vec![Press(300.0, 200.0, true), Release(300.0, 200.0, true)], out),
        ("Z03", V, VP, vec![Press(300.0, 200.0, false), Release(303.0, 198.0, false)],
         (3.0, -228.5999999999999, -117.60000000000002)),
        ("Z04", V, VP, vec![Press(300.0, 200.0, true), Release(300.0, 200.0, false)], out),
        ("Z05", V, VP, vec![Press(300.0, 200.0, false), Release(300.0, 200.0, true)], (3.0, -228.0, -118.0)),
        ("Z06", V, VP, vec![Press(300.0, 200.0, false), Move(304.0, 196.0, false), Release(304.0, 196.0, false)],
         (3.0, -228.79999999999995, -117.20000000000005)),
        ("Z17", V, VP, vec![Press(2.0, 200.0, false), Release(-2.0, 200.0, false)], (3.0, -258.0, -118.0)),
    ]);
}

#[test]
fn the_specs_scrubby_drags_hold() {
    let right = (5.006490528476348, -581.1423330118373, -330.68799601849287);
    let left = (1.2483794714981906, 80.28521301631844, 67.67177602119179);
    let p = Press(300.0, 200.0, false);
    let pa = Press(300.0, 200.0, true);
    let cases: Vec<Case> = vec![
        ("Z07", V, VP, vec![p, Move(400.0, 200.0, false), Release(400.0, 200.0, false)], right),
        ("Z08", V, VP, vec![p, Move(200.0, 200.0, false), Release(200.0, 200.0, false)], left),
        ("Z10", V, VP, vec![p, Move(400.0, 200.0, true), Release(400.0, 200.0, true)], left),
        ("Z11", V, VP, vec![pa, Move(400.0, 200.0, false), Release(400.0, 200.0, false)], left),
        ("Z18", V, VP, vec![pa, Move(400.0, 200.0, true), Release(400.0, 200.0, true)], right),
        ("Z12", V, VP, vec![p, Move(350.0, 200.0, false), Move(400.0, 200.0, true), Release(400.0, 200.0, true)], left),
        ("Z14", V, VP, vec![p, Move(310.0, 200.0, false), Move(302.0, 200.0, false), Release(302.0, 200.0, false)],
         (2.679781272139045, -171.64150389647187, -84.05681484673875)),
        ("Z15", V, VP, vec![p, Move(400.0, 200.0, false), Release(450.0, 200.0, false)], right),
        ("Z16", ONE, ONE_VP,
         vec![Press(40.0, 40.0, false), Move(44.0, 40.0, false), Move(45.0, 40.0, false), Release(45.0, 40.0, false)],
         (1.0353320766090548, -1.41328306436219, -1.41328306436219)),
    ];
    for (name, seed, vp, events, want) in cases {
        assert_close(run("zoom", seed, vp, &events, name), want, name);
    }
    // No exponential reaches these two: a factor of 1, and the clamp.
    exactly("zoom", vec![
        ("Z09", V, VP, vec![p, Move(300.0, 300.0, false), Release(300.0, 300.0, false)], V),
        ("Z13", (32.0, -140.0, -65.0), VP,
         vec![p, Move(500.0, 200.0, false), Move(450.0, 200.0, false), Release(450.0, 200.0, false)],
         (64.0, -580.0, -330.0)),
    ]);
}

/// The gain and the limits are read, not repeated.
#[test]
fn a_scrubby_drag_follows_the_preferences() {
    let events = [Press(0.0, 0.0, false), Move(100.0, 0.0, false), Release(100.0, 0.0, false)];
    let _p = Prefs::set(json!({"viewport.scrubby_zoom_gain": 100, "viewport.max_zoom": 2.0}));
    assert_eq!(run("zoom", ONE, ONE_VP, &events, "max").0, 2.0);
    let _p = Prefs::set(json!({"viewport.scrubby_zoom_gain": 100}));
    assert_close(run("zoom", ONE, ONE_VP, &events, "gain"), (std::f64::consts::E, 0.0, 0.0), "gain");
}

#[test]
fn the_specs_cancels_hold() {
    exactly("zoom", vec![
        ("K01", V, VP, vec![Press(300.0, 200.0, false), Move(400.0, 200.0, false), Escape,
                            Move(420.0, 200.0, false), Release(420.0, 200.0, false)], V),
        ("K03", V, VP, vec![Press(300.0, 200.0, false), Escape, Release(300.0, 200.0, false)], V),
    ]);
    exactly("hand", vec![
        ("K02", V, VP, vec![Press(10.0, 10.0, false), Move(40.0, 25.0, false), Escape,
                            Move(60.0, 60.0, false), Release(60.0, 60.0, false)], V),
    ]);
}

#[test]
fn the_specs_marquees_hold() {
    let _p = Prefs::set(json!({"viewport.scrubby_zoom": false}));
    let drag = |x0: f64, y0: f64, x1: f64, y1: f64, alt: bool| {
        vec![Press(x0, y0, false), Move(x1, y1, alt), Release(x1, y1, alt)]
    };
    let big = (10.666666666666666, -1000.6666666666665, -704.0);
    exactly("zoom", vec![
        ("M01", ONE, ONE_VP, drag(100.0, 100.0, 300.0, 150.0, false), (4.0, -400.0, -200.0)),
        ("M02", V, VP, drag(100.0, 100.0, 300.0, 250.0, false), big),
        ("M03", V, VP, drag(300.0, 250.0, 100.0, 100.0, false), big),
        ("M04", V, VP, drag(100.0, 100.0, 105.0, 150.0, false), V),
        ("M05", V, VP, drag(100.0, 100.0, 100.0, 200.0, false), V),
        ("M06", (4.0, -140.0, -65.0), VP, drag(100.0, 100.0, 112.0, 112.0, false), (64.0, -3486.0, -2416.0)),
        ("M07", V, VP, drag(100.0, 100.0, 105.0, 150.0, true), V),
        ("M08", V, VP, drag(100.0, 100.0, 110.0, 110.0, false), (64.0, -5822.0, -4032.0)),
        ("M09", V, VP, drag(100.0, 100.0, 150.0, 105.0, false), V),
        ("M10", V, VP, drag(100.0, 100.0, 106.0, 106.0, false), V),
        ("M11", V, VP, drag(100.0, 100.0, 102.0, 102.0, false), (3.0, -188.39999999999998, -98.39999999999998)),
        ("M12", V, VP, drag(100.0, 100.0, 109.0, 109.0, false), V),
        ("unmeasured", V, (900.0, 0.0), drag(100.0, 100.0, 300.0, 250.0, false), V),
        ("escape", V, VP, vec![Press(100.0, 100.0, false), Move(300.0, 250.0, false), Escape,
                               Release(300.0, 250.0, false)], V),
    ]);
}

/// S2.1 and S2.2: leaving mid-drag ends it, and no release writes `alt_held`.
#[test]
fn the_zoom_tools_state_follows_the_events() {
    let mut m = seeded("rect_basic.svg", V, VP);
    let mut t = tool("zoom");
    t.activate(&mut m);
    t.on_release(&mut m, 300.0, 200.0, false, false);
    assert_eq!(view_of(&m), V, "a release while idle does nothing");
    send(&mut t, &mut m, Press(300.0, 200.0, true));
    send(&mut t, &mut m, Release(300.0, 200.0, false));
    assert_eq!(t.tool_state("alt_held"), &json!(true));
    send(&mut t, &mut m, Press(300.0, 200.0, false));
    send(&mut t, &mut m, Move(400.0, 200.0, false));
    assert_eq!(t.tool_state("moved"), &json!(true));
    t.deactivate(&mut m);
    assert_eq!((t.tool_state("mode"), t.tool_state("moved")), (&json!("idle"), &json!(false)));
}

// ── S3: the Hand tool ──────────────────────────────────────────────

#[test]
fn the_specs_hand_drags_hold() {
    let p = Press(10.0, 10.0, false);
    exactly("hand", vec![
        ("H01", V, VP, vec![p, Move(40.0, 25.0, false), Release(40.0, 25.0, false)], (2.5, -110.0, -50.0)),
        ("H02", ONE, ONE_VP, vec![p, Move(12.0, 11.0, false), Release(12.0, 11.0, false)], (1.0, 2.0, 1.0)),
        ("H03", ONE, ONE_VP, vec![p, Move(40.0, 25.0, false), Release(50.0, 35.0, false)], (1.0, 30.0, 15.0)),
        ("H04", ONE, ONE_VP, vec![p, Release(40.0, 25.0, false)], ONE),
        ("H05", ONE, ONE_VP, vec![p, Move(40.0, 25.0, false), Move(5.0, 90.0, false), Release(5.0, 90.0, false)],
         (1.0, -5.0, 80.0)),
        ("H07", V, VP, vec![p, Release(10.0, 10.0, false)], V),
        ("H08", ONE, ONE_VP, vec![p, Move(-500.0, -400.0, false), Release(-500.0, -400.0, false)],
         (1.0, -510.0, -410.0)),
    ]);
    // H06: Alt and Shift on every event change nothing.
    let mut m = seeded("rect_basic.svg", ONE, ONE_VP);
    let mut t = tool("hand");
    t.activate(&mut m);
    t.on_press(&mut m, 10.0, 10.0, true, true);
    t.on_move(&mut m, 40.0, 25.0, true, true, true);
    t.on_release(&mut m, 40.0, 25.0, true, true);
    assert_eq!(view_of(&m), (1.0, 30.0, 15.0), "H06");
}

/// The two shared gesture cases, from their own files, compared exactly. They
/// name no `view`, so they start at (1, 0, 0) in 800 x 600.
#[test]
fn the_shared_view_gestures_hold() {
    for file in ["zoom_click_zooms_in", "hand_drag_pans"] {
        let cases: Value = serde_json::from_str(&read_fixture(&format!("gestures/{file}.json"))).unwrap();
        for tc in cases.as_array().unwrap() {
            assert!(tc.get("view").is_none(), "{file}: this test seeds the default view");
            let mut m = seeded(tc["setup_svg"].as_str().unwrap(), ONE, ONE_VP);
            let mut t = tool(tc["tool"].as_str().unwrap());
            t.activate(&mut m);
            for ev in tc["events"].as_array().unwrap() {
                let (x, y) = (ev["x"].as_f64().unwrap(), ev["y"].as_f64().unwrap());
                send(&mut t, &mut m, match ev["kind"].as_str().unwrap() {
                    "press" => Press(x, y, false),
                    "move" => Move(x, y, false),
                    "release" => Release(x, y, false),
                    other => panic!("{file}: {other}"),
                });
            }
            let e = |k: &str| tc["expected_view"][k].as_f64().unwrap();
            assert_eq!(view_of(&m), (e("zoom_level"), e("view_offset_x"), e("view_offset_y")), "{file}");
            let golden = read_fixture(&format!("gestures/{}", tc["expected_json"].as_str().unwrap()));
            assert_eq!(document_to_test_json(m.document()), golden.trim(), "{file}");
        }
    }
}

// ── S4.4: the cursors ──────────────────────────────────────────────

fn cursor(t: &YamlTool) -> String {
    t.cursor_css_override().expect("a cursor")
}

#[test]
fn the_zoom_cursor_follows_alt_and_the_marquee() {
    let mut m = seeded("rect_basic.svg", V, VP);
    let mut t = tool("zoom");
    t.activate(&mut m);
    assert_eq!(cursor(&t), "zoom-in");
    // U1: the key alone, with the mouse still.
    t.on_key_event(&mut m, "Alt", KeyMods { alt: true, ..Default::default() });
    assert_eq!(cursor(&t), "zoom-out");
    t.on_key_up(&mut m, "Alt");
    assert_eq!(cursor(&t), "zoom-in");

    send(&mut t, &mut m, Press(100.0, 100.0, false));
    send(&mut t, &mut m, Move(200.0, 100.0, false));
    assert_eq!(cursor(&t), "zoom-in", "a scrubby drag is as idle");
    send(&mut t, &mut m, Move(200.0, 100.0, true));
    assert_eq!(cursor(&t), "zoom-out", "by Alt");
    send(&mut t, &mut m, Escape);
    send(&mut t, &mut m, Move(200.0, 100.0, false));

    let _p = Prefs::set(json!({"viewport.scrubby_zoom": false}));
    send(&mut t, &mut m, Press(100.0, 100.0, false));
    send(&mut t, &mut m, Move(104.0, 100.0, false));
    assert_eq!(cursor(&t), "zoom-in", "4 px is not a drag");
    send(&mut t, &mut m, Move(105.0, 100.0, false));
    assert_eq!(cursor(&t), "crosshair");
    send(&mut t, &mut m, Release(105.0, 100.0, false));
    assert_eq!(cursor(&t), "zoom-in");
}

#[test]
fn the_hand_closes_from_press_to_release() {
    let mut m = seeded("rect_basic.svg", V, VP);
    let mut t = tool("hand");
    t.activate(&mut m);
    assert_eq!(cursor(&t), "grab");
    send(&mut t, &mut m, Press(10.0, 10.0, false));
    assert_eq!(cursor(&t), "grabbing", "before any move");
    send(&mut t, &mut m, Move(40.0, 25.0, false));
    assert_eq!(cursor(&t), "grabbing");
    send(&mut t, &mut m, Release(40.0, 25.0, false));
    assert_eq!(cursor(&t), "grab");
    send(&mut t, &mut m, Press(10.0, 10.0, false));
    send(&mut t, &mut m, Escape);
    assert_eq!(cursor(&t), "grab", "Escape ends the drag");
}
