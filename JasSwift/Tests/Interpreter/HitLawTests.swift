import Testing
import Foundation
@testable import JasLib

// The hit test hits painted geometry (transcripts/SELECTION_TOOL.md § Hit
// test: painted geometry). The rows are the shared corpus
// test_fixtures/algorithms/painted_hit.json, whose expectations the
// reference writes by hand (workspace_interpreter/tests/test_hit_law.py).

@Test(.disabled("excised for O96 BOOLEAN")) func theSharedPaintedHitCorpus() {}

@Test(.disabled("excised for O96 BOOLEAN")) func aCompoundShapeHitsItsEvaluatedArea() {}
