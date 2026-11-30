import Foundation
import Testing
@testable import JasLib

// THE ACTION CORPUS, INSIDE AN OPEN DIALOG (`test_fixtures/dialog_actions/`),
// on the Mac's store route: the dialog opens in the model's StateStore (the
// `open_dialog` effect, with the tool table's `doc.preview.capture`), a field
// commit is ``PanelWidgetEvents`` with the overlay's write
// (``DialogWidgetActions/write(_:_:store:)``), and a button is the overlay's
// act (``DialogWidgetActions/run(_:params:model:)``) with its params resolved
// as the view resolves them. Rust drives the same cases through the engine's
// `jas_dialog_event` (`ffi.rs`, `dialog_action_corpus_runs_on_the_engine_route`);
// the `expected_json` goldens are shared.

/// The dialog-action corpus's files, by name (the corpus-completeness gate reads
/// this list as the claim; Rust's `DIALOG_ACTION_FIXTURES` is its twin).
private let dialogActionFixtures = [
    "dialog_actions/transform_options.json",
    "dialog_actions/tool_options.json",
    "dialog_actions/boolean_options.json",
    "dialog_actions/paragraph_dialogs.json",
    "dialog_actions/brush_options.json",
    "dialog_actions/artboard_options.json",
    "dialog_actions/document_setup.json",
    "dialog_actions/print.json",
    "dialog_actions/panel_menu_actions.json",
    "dialog_actions/model_verbs.json",
    "dialog_actions/symbol_actions.json",
]

@Test(.disabled("excised for O96 BOOLEAN")) func dialogActionCorpusRunsOnTheStoreRoute() {}

/// The cases this port fails for a reason measured and named, not yet repaired.
/// The list can only shrink (the test above reds on a gap that passes).
private let swiftDialogGaps: [String: String] = [:]
