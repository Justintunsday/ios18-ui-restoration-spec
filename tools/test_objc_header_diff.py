#!/usr/bin/env python3
"""
Unit tests for tools/objc_header_diff.py using 100% synthetic Clean-Room fixtures.
No Apple binaries or proprietary headers are used anywhere in this test suite.
"""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

import objc_header_diff as diff_tool


SYNTH_18_5_ICON_H = """
// Synthetic Clean-Room fixture for testing parser only
@interface SBIconView : UIView <NSCopying> {
    long long _appearanceMode;
    double _cornerRadius;
}
@property (nonatomic, assign) long long appearanceMode;
@property (nonatomic, assign) double continuousCornerRadius;
- (void)applyClassicMaterialRecipe:(long long)recipe;
- (void)layoutIconLabelWithMetrics:(struct CGRect)rect
                        allowLarge:(BOOL)large;
+ (double)defaultIconDimension;
@end
"""

SYNTH_26_6_2_ICON_H = """
// Synthetic Clean-Room fixture for testing parser only
@interface SBIconView : UIView <NSCopying, UIGlassConforming> {
    long long _appearanceMode;
    double _cornerRadius;
    id _glassBackdrop;
}
@property (nonatomic, assign) long long appearanceMode;
@property (nonatomic, assign) double concentricCornerRadius;
@property (nonatomic, strong) id glassBackdropView;
- (void)applyLiquidGlassAppearance:(long long)mode;
- (void)layoutIconLabelWithMetrics:(struct CGRect)rect
                        allowLarge:(BOOL)large
                         concentric:(BOOL)concentric;
+ (double)defaultIconDimension;
@end

@interface SBDockGlassContainerView : UIView
- (void)updateSpecularHighlight:(double)intensity;
@end
"""

SYNTH_18_5_POSTER_SYM = """
-[CSProminentTimeView setFixedClockHeight:]
-[PBUIPosterViewController applyStaticDepthMask:]
+[PRPosterTitleStyleConfiguration defaultStyle]
"""

SYNTH_26_6_2_POSTER_SYM = """
-[CSProminentTimeView setAdaptiveClockHeight:animated:]
-[PBUIPosterViewController applySpatialSceneTiltParallax:]
-[PBUIPosterViewController applyStaticDepthMask:]
+[PRPosterTitleStyleConfiguration defaultStyle]
"""


class TestObjcHeaderDiff(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.root = Path(self._tmp.name)
        self.src_dir = self.root / "src_18_5"
        self.tgt_dir = self.root / "tgt_26_6_2"

        (self.src_dir / "SpringBoardHome.framework").mkdir(parents=True)
        (self.tgt_dir / "SpringBoardHome.framework").mkdir(parents=True)
        (self.src_dir / "PaperBoardUI.framework").mkdir(parents=True)
        (self.tgt_dir / "PaperBoardUI.framework").mkdir(parents=True)

        (self.src_dir / "SpringBoardHome.framework" / "SBIconView.h").write_text(
            SYNTH_18_5_ICON_H, encoding="utf-8"
        )
        (self.tgt_dir / "SpringBoardHome.framework" / "SBIconView.h").write_text(
            SYNTH_26_6_2_ICON_H, encoding="utf-8"
        )
        (self.src_dir / "PaperBoardUI.framework" / "symbols.sym").write_text(
            SYNTH_18_5_POSTER_SYM, encoding="utf-8"
        )
        (self.tgt_dir / "PaperBoardUI.framework" / "symbols.sym").write_text(
            SYNTH_26_6_2_POSTER_SYM, encoding="utf-8"
        )

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def test_header_and_symbol_diff(self) -> None:
        src = diff_tool.load_snapshot(self.src_dir, "iOS 18.5 (Synthetic)")
        tgt = diff_tool.load_snapshot(self.tgt_dir, "iOS 26.6.2 (Synthetic)")
        result = diff_tool.compute_diff(src, tgt)

        summary = result["summary"]
        self.assertEqual(summary["classes_added"], 1)
        self.assertEqual(summary["classes_removed"], 0)
        self.assertEqual(summary["classes_modified"], 3)
        self.assertEqual(summary["classes_unchanged"], 1)

        added_names = [c["name"] for c in result["added_classes"]]
        self.assertEqual(added_names, ["SBDockGlassContainerView"])
        self.assertIn("MS-02", result["added_classes"][0]["spec_ids"])

        mod_by_name = {m["name"]: m for m in result["modified_classes"]}
        self.assertIn("SBIconView", mod_by_name)
        icon_mod = mod_by_name["SBIconView"]
        self.assertEqual(icon_mod["ivar_delta"], 1)
        self.assertIn("UIGlassConforming", icon_mod["protocols_added"])
        self.assertIn("concentricCornerRadius", icon_mod["properties_added"])
        self.assertIn("continuousCornerRadius", icon_mod["properties_removed"])
        self.assertIn("-applyLiquidGlassAppearance:", icon_mod["methods_added"])
        self.assertIn("-applyClassicMaterialRecipe:", icon_mod["methods_removed"])
        self.assertIn("-layoutIconLabelWithMetrics:allowLarge:concentric:", icon_mod["methods_added"])
        self.assertIn("MS-01", icon_mod["spec_ids"])

        self.assertIn("CSProminentTimeView", mod_by_name)
        self.assertIn("-setAdaptiveClockHeight:animated:", mod_by_name["CSProminentTimeView"]["methods_added"])
        self.assertIn("PB-01", mod_by_name["CSProminentTimeView"]["spec_ids"])

        self.assertIn("PBUIPosterViewController", mod_by_name)
        self.assertIn("-applySpatialSceneTiltParallax:", mod_by_name["PBUIPosterViewController"]["methods_added"])

    def test_cli_outputs_markdown_and_json(self) -> None:
        out_md = self.root / "out" / "report.md"
        out_json = self.root / "out" / "report.json"

        exit_code = diff_tool.main([
            "--source", str(self.src_dir),
            "--target", str(self.tgt_dir),
            "--out-md", str(out_md),
            "--out-json", str(out_json),
        ])
        self.assertEqual(exit_code, 0)
        self.assertTrue(out_md.exists())
        self.assertTrue(out_json.exists())

        md_text = out_md.read_text(encoding="utf-8")
        self.assertIn("Clean-Room Objective-C Structural Diff Report", md_text)
        self.assertIn("`MS-01`", md_text)
        self.assertIn("`MS-02`", md_text)
        self.assertIn("`PB-01`", md_text)

        parsed_json = json.loads(out_json.read_text(encoding="utf-8"))
        self.assertEqual(parsed_json["summary"]["classes_added"], 1)

    def test_compliance_guard_rejects_binaries(self) -> None:
        bad_file = self.src_dir / "SpringBoardHome.framework" / "fake.dylib"
        bad_file.write_bytes(b"not-a-real-binary")
        with self.assertRaises(ValueError):
            diff_tool.load_snapshot(self.src_dir, "BadSource")


if __name__ == "__main__":
    unittest.main()
