//! The view of the canvas (VIEWPORT-interaction-spec.md S1): the arithmetic
//! behind the `doc.zoom.*` and `doc.pan.*` effects and the opening view.
//!
//! A document point (dx, dy) is drawn at screen point
//! (dx * zoom + offset_x, dy * zoom + offset_y).
//!
//! The view is not document content: nothing here writes the document, the
//! selection or the undo history. The shared corpus compares the three numbers
//! exactly, so every formula keeps the spec's order of operations.

use crate::document::document::Document;
use crate::document::id_index::{IdIndex, IndexResolver};
use crate::document::model::Model;
use crate::geometry::element::{aabb_through, resolved_bounds_with, Bounds, Element};
use crate::geometry::live::{ElementResolver, LiveVariant};

/// The three numbers of a view.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct View {
    pub zoom: f64,
    pub offset_x: f64,
    pub offset_y: f64,
}

impl View {
    /// This view with the document point under screen point (ax, ay) held
    /// there while the level becomes `zoom`.
    fn holding(self, ax: f64, ay: f64, zoom: f64) -> View {
        let doc_ax = (ax - self.offset_x) / self.zoom;
        let doc_ay = (ay - self.offset_y) / self.zoom;
        View { zoom, offset_x: ax - doc_ax * zoom, offset_y: ay - doc_ay * zoom }
    }

    /// ZOOM-APPLY (S1.2). The offsets come from the level actually applied, so
    /// the view does not jump at a clamp.
    pub fn zoomed(self, ax: f64, ay: f64, factor: f64) -> View {
        self.holding(ax, ay, clamp_zoom(self.zoom * factor))
    }
}

pub(crate) fn viewport_pref(key: &str, default: f64) -> f64 {
    crate::interpreter::effects::read_pref_number(&serde_json::Value::Null, key, default)
}

/// `level` held inside [min_zoom, max_zoom].
fn clamp_zoom(level: f64) -> f64 {
    level.max(viewport_pref("min_zoom", 0.1)).min(viewport_pref("max_zoom", 64.0))
}

fn union(boxes: impl Iterator<Item = Bounds>) -> Option<Bounds> {
    boxes
        .map(|(x, y, w, h)| (x, y, x + w, y + h))
        .reduce(|a, b| (a.0.min(b.0), a.1.min(b.1), a.2.max(b.2), a.3.max(b.3)))
        .map(|(x0, y0, x1, y1)| (x0, y0, x1 - x0, y1 - y0))
}

/// The box `elem` counts with in `fit_in_window`: strokes counted as painted
/// (DECISION B17), hidden elements too (B18), an element's own transform not
/// applied (B19). A group's or layer's transform is applied to what it holds,
/// which B19 leaves undecided. `None` when it occupies nothing.
fn painted_box(elem: &Element, resolver: &dyn ElementResolver) -> Option<Bounds> {
    let own = match elem {
        Element::Live(LiveVariant::Transformed(t)) => {
            aabb_through(painted_box(&t.child, resolver)?, &t.matrix)
        }
        _ => match elem.children() {
            Some(children) => union(children.iter().filter_map(|c| painted_box(c, resolver)))?,
            None => resolved_bounds_with(elem, resolver, Element::bounds)?,
        },
    };
    Some(match elem.transform() {
        Some(t) if elem.is_group_or_layer() => aabb_through(own, t),
        _ => own,
    })
}

fn document_painted_box(doc: &Document, index: &IdIndex) -> Option<Bounds> {
    let resolver = IndexResolver(index);
    union(doc.layers.iter().filter_map(|l| painted_box(l, &resolver)))
}

impl Model {
    pub fn view(&self) -> View {
        View { zoom: self.zoom_level, offset_x: self.view_offset_x, offset_y: self.view_offset_y }
    }

    pub fn set_view(&mut self, v: View) {
        self.zoom_level = v.zoom;
        self.view_offset_x = v.offset_x;
        self.view_offset_y = v.offset_y;
    }

    /// Both sides of the canvas have reported a size.
    pub fn viewport_measured(&self) -> bool {
        self.viewport_w > 0.0 && self.viewport_h > 0.0
    }

    /// `zoom_in` / `zoom_out`: ZOOM-APPLY at the anchor. A coordinate that is
    /// missing or negative is absent, each axis on its own (B1, B2). An absent
    /// one is the viewport's centre on that axis, or, while that side is
    /// unmeasured, the origin's own position, which leaves that offset as it
    /// is (B3).
    pub fn zoom_at(&mut self, anchor_x: Option<f64>, anchor_y: Option<f64>, factor: f64) {
        let anchor = |given: Option<f64>, side: f64, origin: f64| match given {
            Some(a) if a >= 0.0 => a,
            _ if side > 0.0 => side / 2.0,
            _ => origin,
        };
        let ax = anchor(anchor_x, self.viewport_w, self.view_offset_x);
        let ay = anchor(anchor_y, self.viewport_h, self.view_offset_y);
        self.set_view(self.view().zoomed(ax, ay, factor));
    }

    /// `zoom_to_actual_size`: set the level, holding the point under the
    /// viewport's centre. Unmeasured, there is no centre: the offsets stay.
    pub fn zoom_to_level(&mut self, level: f64) {
        let zoom = clamp_zoom(level);
        if self.viewport_measured() {
            let (cx, cy) = (self.viewport_w / 2.0, self.viewport_h / 2.0);
            self.set_view(self.view().holding(cx, cy, zoom));
        } else {
            self.zoom_level = zoom;
        }
    }

    /// FIT-RECT (S1.2): `rect` is (x, y, w, h) in document units, `margin` is
    /// in pixels. Nothing changes for a rectangle without area, an unmeasured
    /// viewport (B5), or no room inside the margins on either axis (B4).
    pub fn fit_rect(&mut self, rect: Bounds, margin: f64) {
        let (x, y, w, h) = rect;
        let (vw, vh) = (self.viewport_w, self.viewport_h);
        let (room_w, room_h) = (vw - 2.0 * margin, vh - 2.0 * margin);
        let fits = w > 0.0 && h > 0.0 && room_w > 0.0 && room_h > 0.0;
        if !fits || !self.viewport_measured() {
            return;
        }
        let zoom = clamp_zoom((room_w / w).min(room_h / h));
        self.set_view(View {
            zoom,
            offset_x: vw / 2.0 - (x + w / 2.0) * zoom,
            offset_y: vh / 2.0 - (y + h / 2.0) * zoom,
        });
    }

    /// The end of a marquee drag (S2.6): fit the rectangle between two screen
    /// points, exactly. Under 10 px on either side it does nothing (B9).
    pub fn fit_marquee(&mut self, press: (f64, f64), release: (f64, f64)) {
        const MIN_SIDE_PX: f64 = 10.0;
        let (w, h) = ((release.0 - press.0).abs(), (release.1 - press.1).abs());
        if w < MIN_SIDE_PX || h < MIN_SIDE_PX {
            return;
        }
        let v = self.view();
        let x0 = (press.0.min(release.0) - v.offset_x) / v.zoom;
        let y0 = (press.1.min(release.1) - v.offset_y) / v.zoom;
        self.fit_rect((x0, y0, w / v.zoom, h / v.zoom), 0.0);
    }

    /// `fit_in_window`: fit the elements' painted box. A document with no
    /// elements, or whose box is flat (B16), goes to 100% with its origin at
    /// the viewport's centre.
    pub fn fit_elements(&mut self, margin: f64) {
        match document_painted_box(self.document(), self.id_index()) {
            Some(b) if b.2 > 0.0 && b.3 > 0.0 => self.fit_rect(b, margin),
            _ if self.viewport_measured() => self.set_view(View {
                zoom: 1.0,
                offset_x: self.viewport_w / 2.0,
                offset_y: self.viewport_h / 2.0,
            }),
            _ => {}
        }
    }

    /// `fit_all_artboards`: fit the smallest rectangle holding every artboard.
    /// With no artboard nothing changes (A6).
    pub fn fit_all_artboards(&mut self, margin: f64) {
        let boxes = self.document().artboards.iter().map(|a| (a.x, a.y, a.width, a.height));
        if let Some(b) = union(boxes) {
            self.fit_rect(b, margin);
        }
    }
}
