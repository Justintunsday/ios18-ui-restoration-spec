#!/usr/bin/env python3
"""
Clean-Room Objective-C Header & Symbol Structural Diff Tool (Windows / Cross-Platform)

Compares two user-supplied local directories of Objective-C interface headers (.h)
and/or symbol lists (.txt, .sym) — for example, iOS 18.5 vs iOS 26.6.2 framework
metadata exported locally from legally obtained unencrypted sources — and produces
sanitized, Clean-Room structural delta reports mapped to this repository's spec IDs
(MS-01..MS-12, PB-01..PB-06).

Compliance notice (docs/05-legal-and-compliance.md):
- Operates strictly on local text headers/symbol lists supplied by the user.
- Never reads or outputs binary blobs, disassembly, or raw full-file header dumps.
- Output reports contain structural statistics and selector/property delta summaries only.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from dataclasses import dataclass, field
from datetime import datetime, timezone
from pathlib import Path
from typing import Dict, Iterable, List, Optional, Sequence, Set, Tuple

# Default target frameworks tracked by this project (docs/02-subsystem-map.md & docs/06-code-level-targets.md)
DEFAULT_TARGET_FRAMEWORKS: Tuple[str, ...] = (
    "SpringBoard",
    "SpringBoardHome",
    "SpringBoardFoundation",
    "SpringBoardUI",
    "CoreMaterial",
    "MaterialKit",
    "SpotlightUI",
    "SpotlightUIInternal",
    "CoverSheet",
    "PosterBoard",
    "PosterBoardServices",
    "PosterKit",
    "PaperBoardUI",
    "ChronoServices",
)

# Heuristic mapping from class-name prefixes/substrings to Spec IDs (MS-01..MS-12, PB-01..PB-06)
SPEC_ID_RULES: Tuple[Tuple[str, Tuple[str, ...]], ...] = (
    ("MS-01", ("SBIconView", "SBIconImage", "SBIconListView", "SBIconListGrid", "SBIconBadge", "SBHIconImageAppearance")),
    ("MS-02", ("SBDock",)),
    ("MS-03", ("SBFolder", "SBFloatyFolder")),
    ("MS-04", ("SBHWidget", "CHSWidget", "SBWidget")),
    ("MS-05", ("SBIconListPageControl", "SBHSearchAffordance", "SBHPageManagement")),
    ("MS-06", ("SBHRootFolderVisual", "SBHIconEditing", "SBHHomeScreenCustom", "SBHCustomiz")),
    ("MS-07", ("ContextMenu", "SBIconViewContext", "SBHWidgetConfigurationInteraction")),
    ("MS-08", ("SBHLibrary",)),
    ("MS-09", ("SBToday", "SBHToday")),
    ("MS-10", ("SPUI", "SBSearchBackdrop", "Spotlight")),
    ("MS-11", ("SBHAddWidget", "SBHWidgetSearch")),
    ("MS-12", ("ZoomAnimator", "ZoomSettings", "SBHScaleZoom")),
    ("PB-01", ("CSProminentTime", "PRPosterTitleStyle", "PRTimeFont", "AdaptiveTime")),
    ("PB-02", ("Parallax", "DepthEffect", "SpatialScene", "PRPosterRendering")),
    ("PB-03", ("CSQuickActions", "CSNotificationAdjunct", "CSProminentLayout", "CSCoverSheet")),
    ("PB-04", ("PBFPosterGallery", "PBFPosterSwitcher", "PBFPosterSnapshot")),
    ("PB-05", ("PREditor",)),
    ("PB-06", ("CSCoverSheetTransition", "PBUIWallpaper", "SBFWallpaper", "SBFHomeScreenWallpaper")),
    ("L1-MAT", ("MTMaterial", "MTCoreMaterial", "UIGlassEffect")),
)

ALLOWED_EXTENSIONS = {".h", ".txt", ".sym"}
DISALLOWED_BINARY_EXTENSIONS = {
    ".ipsw", ".dmg", ".aea", ".img4", ".im4p", ".dylib", ".macho", ".car", ".metallib", ".exe", ".dll", ".so"
}

RE_INTERFACE = re.compile(
    r"^\s*@interface\s+(?P<name>[A-Za-z_][A-Za-z0-9_]*)"
    r"(?:\s*\(\s*(?P<category>[A-Za-z0-9_]*)\s*\))?"
    r"(?:\s*:\s*(?P<super>[A-Za-z_][A-Za-z0-9_]*))?"
    r"(?:\s*<(?P<protos>[^>]+)>)?",
    re.MULTILINE,
)
RE_PROTOCOL = re.compile(
    r"^\s*@protocol\s+(?P<name>[A-Za-z_][A-Za-z0-9_]*)"
    r"(?:\s*<(?P<protos>[^>]+)>)?\s*(?!;)",
    re.MULTILINE,
)
RE_PROPERTY = re.compile(
    r"@property\s*(?:\((?P<attrs>[^)]*)\))?\s*(?P<decl>[^;]+);",
    re.DOTALL,
)
RE_METHOD = re.compile(
    r"^(?P<kind>[+-])\s*\((?P<ret>[^)]+)\)\s*(?P<body>[^;{]+);",
    re.MULTILINE | re.DOTALL,
)
RE_SYM_LINE = re.compile(
    r"(?P<kind>[+-])\[(?P<cls>[A-Za-z_][A-Za-z0-9_]*)(?:\([^)]*\))?\s+(?P<sel>[A-Za-z0-9_:]+)\]"
)


@dataclass
class ClassRecord:
    name: str
    framework: str = "Unknown"
    superclass: Optional[str] = None
    protocols: Set[str] = field(default_factory=set)
    categories: Set[str] = field(default_factory=set)
    properties: Dict[str, str] = field(default_factory=dict)  # prop_name -> normalized decl
    methods: Dict[str, str] = field(default_factory=dict)     # "+/-selector" -> normalized signature
    ivar_count: int = 0

    def merge_from(self, other: "ClassRecord") -> None:
        if self.framework == "Unknown" and other.framework != "Unknown":
            self.framework = other.framework
        if not self.superclass and other.superclass:
            self.superclass = other.superclass
        self.protocols.update(other.protocols)
        self.categories.update(other.categories)
        self.properties.update(other.properties)
        self.methods.update(other.methods)
        self.ivar_count = max(self.ivar_count, other.ivar_count)


@dataclass
class ProtocolRecord:
    name: str
    framework: str = "Unknown"
    inherited: Set[str] = field(default_factory=set)
    properties: Dict[str, str] = field(default_factory=dict)
    methods: Dict[str, str] = field(default_factory=dict)


@dataclass
class SnapshotModel:
    label: str
    classes: Dict[str, ClassRecord] = field(default_factory=dict)
    protocols: Dict[str, ProtocolRecord] = field(default_factory=dict)
    files_parsed: int = 0
    frameworks_seen: Set[str] = field(default_factory=set)


def _strip_comments(text: str) -> str:
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.DOTALL)
    text = re.sub(r"//[^\n]*", "", text)
    return text


def _normalize_ws(text: str) -> str:
    return re.sub(r"\s+", " ", text).strip()


def _extract_selector(method_body: str) -> str:
    body = _normalize_ws(method_body)
    # Remove trailing attributes like __attribute__((...)) or NS_AVAILABLE...
    body = re.sub(r"__attribute__\s*\(\(.*?\)\)", "", body).strip()
    if ":" not in body:
        # Unary selector: first identifier token
        m = re.match(r"([A-Za-z_][A-Za-z0-9_]*)", body)
        return m.group(1) if m else body
    # Parameterized selector: collect all `part:` tokens before `(`
    parts = re.findall(r"([A-Za-z_][A-Za-z0-9_]*)\s*:\s*\(", body)
    if parts:
        return "".join(f"{p}:" for p in parts)
    return body


def _extract_property_name(decl: str) -> Optional[str]:
    clean = _normalize_ws(decl)
    # Strip trailing macros or attributes
    clean = re.sub(r"__attribute__\s*\(\(.*?\)\)", "", clean).strip()
    clean = re.sub(r"\b(?:NS_AVAILABLE|API_AVAILABLE|DEPRECATED|UNAVAILABLE)[^;]*$", "", clean).strip()
    # Handle block property e.g. `void (^completion)(BOOL)`
    block_m = re.search(r"\(\s*\^\s*([A-Za-z_][A-Za-z0-9_]*)\s*\)", clean)
    if block_m:
        return block_m.group(1)
    # Standard property: trailing identifier
    m = re.search(r"([A-Za-z_][A-Za-z0-9_]*)\s*(?:\[[^\]]*\])?$", clean)
    return m.group(1) if m else None


def infer_framework_from_path(path: Path, root: Path) -> str:
    try:
        rel = path.relative_to(root)
    except ValueError:
        rel = path
    for part in rel.parts[:-1]:
        cleaned = part
        for suffix in (".framework", ".app", ".appex", ".bundle"):
            if cleaned.endswith(suffix):
                cleaned = cleaned[: -len(suffix)]
        if cleaned and cleaned.lower() not in {"headers", "privateheaders", "include", "src"}:
            return cleaned
    return "Unknown"


def match_spec_ids(symbol_name: str) -> List[str]:
    matched: List[str] = []
    for spec_id, prefixes in SPEC_ID_RULES:
        for token in prefixes:
            if token in symbol_name:
                matched.append(spec_id)
                break
    return matched


def _count_ivars_in_block(block_body: str) -> int:
    # Look for the first `{ ... }` ivar block before any @property or +/- method
    m = re.search(r"^\s*\{(?P<ivars>[^}]*)\}", block_body, flags=re.DOTALL)
    if not m:
        return 0
    ivars_raw = m.group("ivars")
    # Count semicolon-terminated declarations inside ivar block
    return sum(1 for stmt in ivars_raw.split(";") if stmt.strip() and not stmt.strip().startswith("@"))


def parse_header_text(text: str, framework: str, snapshot: SnapshotModel) -> None:
    cleaned = _strip_comments(text)
    # Split into @interface ... @end and @protocol ... @end blocks
    block_pattern = re.compile(
        r"(?P<header>^\s*@(?:interface|protocol)\b[^\n]*\n?)(?P<body>.*?)(?=^\s*@end\b)",
        flags=re.MULTILINE | re.DOTALL,
    )
    for match in block_pattern.finditer(cleaned):
        header_line = match.group("header")
        body = match.group("body")
        if "{" in header_line:
            header_line, brace_rest = header_line.split("{", 1)
            body = "{" + brace_rest + body

        iface_m = RE_INTERFACE.search(header_line)
        if iface_m:
            cls_name = iface_m.group("name")
            category = iface_m.group("category")
            supercls = iface_m.group("super")
            protos_raw = iface_m.group("protos") or ""
            protos = {p.strip() for p in protos_raw.split(",") if p.strip()}

            rec = ClassRecord(
                name=cls_name,
                framework=framework,
                superclass=supercls,
                protocols=protos,
                categories={category} if category else set(),
                ivar_count=_count_ivars_in_block(body) if not category else 0,
            )

            # Strip ivar block before parsing properties/methods
            body_no_ivars = re.sub(r"^\s*\{[^}]*\}", "", body, count=1, flags=re.DOTALL)

            for pm in RE_PROPERTY.finditer(body_no_ivars):
                decl = _normalize_ws(pm.group("decl"))
                attrs = _normalize_ws(pm.group("attrs") or "")
                prop_name = _extract_property_name(decl)
                if prop_name:
                    rec.properties[prop_name] = f"({attrs}) {decl}" if attrs else decl

            for mm in RE_METHOD.finditer(body_no_ivars):
                kind = mm.group("kind")
                ret = _normalize_ws(mm.group("ret"))
                m_body = _normalize_ws(mm.group("body"))
                sel = _extract_selector(m_body)
                key = f"{kind}{sel}"
                rec.methods[key] = f"{kind}({ret}){m_body}"

            if cls_name in snapshot.classes:
                snapshot.classes[cls_name].merge_from(rec)
            else:
                snapshot.classes[cls_name] = rec
            continue

        proto_m = RE_PROTOCOL.search(header_line)
        if proto_m:
            proto_name = proto_m.group("name")
            inherited_raw = proto_m.group("protos") or ""
            inherited = {p.strip() for p in inherited_raw.split(",") if p.strip()}
            prec = snapshot.protocols.setdefault(
                proto_name, ProtocolRecord(name=proto_name, framework=framework)
            )
            if prec.framework == "Unknown" and framework != "Unknown":
                prec.framework = framework
            prec.inherited.update(inherited)

            for pm in RE_PROPERTY.finditer(body):
                decl = _normalize_ws(pm.group("decl"))
                attrs = _normalize_ws(pm.group("attrs") or "")
                prop_name = _extract_property_name(decl)
                if prop_name:
                    prec.properties[prop_name] = f"({attrs}) {decl}" if attrs else decl

            for mm in RE_METHOD.finditer(body):
                kind = mm.group("kind")
                ret = _normalize_ws(mm.group("ret"))
                m_body = _normalize_ws(mm.group("body"))
                sel = _extract_selector(m_body)
                prec.methods[f"{kind}{sel}"] = f"{kind}({ret}){m_body}"


def parse_symbol_list_text(text: str, framework: str, snapshot: SnapshotModel) -> None:
    for line in text.splitlines():
        for m in RE_SYM_LINE.finditer(line):
            kind = m.group("kind")
            cls_name = m.group("cls")
            sel = m.group("sel")
            rec = snapshot.classes.setdefault(cls_name, ClassRecord(name=cls_name, framework=framework))
            if rec.framework == "Unknown" and framework != "Unknown":
                rec.framework = framework
            key = f"{kind}{sel}"
            rec.methods.setdefault(key, f"{kind}[{cls_name} {sel}]")


def load_snapshot(root_dir: Path, label: str, framework_filter: Optional[Set[str]] = None) -> SnapshotModel:
    if not root_dir.exists() or not root_dir.is_dir():
        raise FileNotFoundError(f"Input directory does not exist: {root_dir}")

    snapshot = SnapshotModel(label=label)
    for path in sorted(root_dir.rglob("*")):
        if not path.is_file():
            continue
        ext = path.suffix.lower()
        if ext in DISALLOWED_BINARY_EXTENSIONS:
            raise ValueError(
                f"Compliance guard: binary/proprietary asset detected at {path}. "
                "Only text headers (.h) and symbol lists (.txt/.sym) are accepted."
            )
        if ext not in ALLOWED_EXTENSIONS:
            continue

        fw = infer_framework_from_path(path, root_dir)
        if framework_filter and fw != "Unknown" and fw not in framework_filter:
            continue

        text = path.read_text(encoding="utf-8", errors="replace")
        if ext == ".h":
            parse_header_text(text, fw, snapshot)
        else:
            parse_symbol_list_text(text, fw, snapshot)

        snapshot.files_parsed += 1
        snapshot.frameworks_seen.add(fw)

    return snapshot


def compute_diff(source: SnapshotModel, target: SnapshotModel) -> Dict[str, object]:
    src_classes = set(source.classes.keys())
    tgt_classes = set(target.classes.keys())

    added_classes = sorted(tgt_classes - src_classes)
    removed_classes = sorted(src_classes - tgt_classes)
    common_classes = sorted(src_classes & tgt_classes)

    modified_classes: List[Dict[str, object]] = []
    unchanged_count = 0

    for cls_name in common_classes:
        s = source.classes[cls_name]
        t = target.classes[cls_name]

        super_changed = (s.superclass != t.superclass) and (s.superclass is not None or t.superclass is not None)
        protos_added = sorted(t.protocols - s.protocols)
        protos_removed = sorted(s.protocols - t.protocols)

        s_methods = set(s.methods.keys())
        t_methods = set(t.methods.keys())
        methods_added = sorted(t_methods - s_methods)
        methods_removed = sorted(s_methods - t_methods)
        methods_sig_changed = sorted(
            k for k in (s_methods & t_methods) if s.methods[k] != t.methods[k]
        )

        s_props = set(s.properties.keys())
        t_props = set(t.properties.keys())
        props_added = sorted(t_props - s_props)
        props_removed = sorted(s_props - t_props)
        props_changed = sorted(
            k for k in (s_props & t_props) if s.properties[k] != t.properties[k]
        )

        ivar_delta = t.ivar_count - s.ivar_count

        if any([
            super_changed,
            protos_added,
            protos_removed,
            methods_added,
            methods_removed,
            methods_sig_changed,
            props_added,
            props_removed,
            props_changed,
            ivar_delta != 0,
        ]):
            modified_classes.append({
                "name": cls_name,
                "framework": t.framework if t.framework != "Unknown" else s.framework,
                "spec_ids": match_spec_ids(cls_name),
                "superclass_source": s.superclass,
                "superclass_target": t.superclass,
                "superclass_changed": super_changed,
                "protocols_added": protos_added,
                "protocols_removed": protos_removed,
                "methods_added": methods_added,
                "methods_removed": methods_removed,
                "methods_signature_changed": methods_sig_changed,
                "properties_added": props_added,
                "properties_removed": props_removed,
                "properties_changed": props_changed,
                "ivar_count_source": s.ivar_count,
                "ivar_count_target": t.ivar_count,
                "ivar_delta": ivar_delta,
            })
        else:
            unchanged_count += 1

    src_protos = set(source.protocols.keys())
    tgt_protos = set(target.protocols.keys())

    # Build spec-ID rollup
    spec_rollup: Dict[str, Dict[str, List[str]]] = {}
    for cls in added_classes:
        for sid in match_spec_ids(cls):
            spec_rollup.setdefault(sid, {"added": [], "removed": [], "modified": []})["added"].append(cls)
    for cls in removed_classes:
        for sid in match_spec_ids(cls):
            spec_rollup.setdefault(sid, {"added": [], "removed": [], "modified": []})["removed"].append(cls)
    for mod in modified_classes:
        for sid in mod["spec_ids"]:  # type: ignore[union-attr]
            spec_rollup.setdefault(sid, {"added": [], "removed": [], "modified": []})["modified"].append(
                str(mod["name"])
            )

    return {
        "generated_at_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "clean_room_notice": "Structural metadata diff summary only; no raw header bodies or disassembly included.",
        "source": {
            "label": source.label,
            "files_parsed": source.files_parsed,
            "frameworks": sorted(source.frameworks_seen),
            "class_count": len(source.classes),
            "protocol_count": len(source.protocols),
        },
        "target": {
            "label": target.label,
            "files_parsed": target.files_parsed,
            "frameworks": sorted(target.frameworks_seen),
            "class_count": len(target.classes),
            "protocol_count": len(target.protocols),
        },
        "summary": {
            "classes_added": len(added_classes),
            "classes_removed": len(removed_classes),
            "classes_modified": len(modified_classes),
            "classes_unchanged": unchanged_count,
            "protocols_added": len(tgt_protos - src_protos),
            "protocols_removed": len(src_protos - tgt_protos),
        },
        "added_classes": [
            {
                "name": c,
                "framework": target.classes[c].framework,
                "superclass": target.classes[c].superclass,
                "method_count": len(target.classes[c].methods),
                "property_count": len(target.classes[c].properties),
                "spec_ids": match_spec_ids(c),
            }
            for c in added_classes
        ],
        "removed_classes": [
            {
                "name": c,
                "framework": source.classes[c].framework,
                "superclass": source.classes[c].superclass,
                "method_count": len(source.classes[c].methods),
                "property_count": len(source.classes[c].properties),
                "spec_ids": match_spec_ids(c),
            }
            for c in removed_classes
        ],
        "modified_classes": modified_classes,
        "protocols_added": sorted(tgt_protos - src_protos),
        "protocols_removed": sorted(src_protos - tgt_protos),
        "spec_id_rollup": dict(sorted(spec_rollup.items())),
    }


def render_markdown(diff: Dict[str, object], max_selectors: int = 12) -> str:
    src = diff["source"]
    tgt = diff["target"]
    summary = diff["summary"]
    lines: List[str] = [
        f"# Clean-Room Objective-C Structural Diff Report ({src['label']} -> {tgt['label']})",  # type: ignore[index]
        "",
        f"> Generated UTC: `{diff['generated_at_utc']}`  ",
        f"> Compliance Notice: {diff['clean_room_notice']}",
        "",
        "## 1. Overview",
        "",
        "| Metric | Source | Target |",
        "| :--- | ---: | ---: |",
        f"| Label | `{src['label']}` | `{tgt['label']}` |",  # type: ignore[index]
        f"| Files Parsed | {src['files_parsed']} | {tgt['files_parsed']} |",  # type: ignore[index]
        f"| Classes | {src['class_count']} | {tgt['class_count']} |",  # type: ignore[index]
        f"| Protocols | {src['protocol_count']} | {tgt['protocol_count']} |",  # type: ignore[index]
        "",
        "### Structural Delta Totals",
        "",
        f"- **Classes Added**: {summary['classes_added']}",  # type: ignore[index]
        f"- **Classes Removed**: {summary['classes_removed']}",  # type: ignore[index]
        f"- **Classes Modified**: {summary['classes_modified']}",  # type: ignore[index]
        f"- **Classes Unchanged**: {summary['classes_unchanged']}",  # type: ignore[index]
        f"- **Protocols Added / Removed**: +{summary['protocols_added']} / -{summary['protocols_removed']}",  # type: ignore[index]
        "",
    ]

    spec_rollup: Dict[str, Dict[str, List[str]]] = diff["spec_id_rollup"]  # type: ignore[assignment]
    if spec_rollup:
        lines.extend([
            "## 2. Spec ID Rollup (`MS-01`..`MS-12`, `PB-01`..`PB-06`, `L1-MAT`)",
            "",
            "| Spec ID | Added Classes | Removed Classes | Modified Classes |",
            "| :--- | :--- | :--- | :--- |",
        ])
        for sid, buckets in spec_rollup.items():
            a = ", ".join(f"`{x}`" for x in buckets["added"]) or "-"
            r = ", ".join(f"`{x}`" for x in buckets["removed"]) or "-"
            m = ", ".join(f"`{x}`" for x in buckets["modified"]) or "-"
            lines.append(f"| `{sid}` | {a} | {r} | {m} |")
        lines.append("")

    added_classes: List[Dict[str, object]] = diff["added_classes"]  # type: ignore[assignment]
    if added_classes:
        lines.extend([
            "## 3. Added Classes",
            "",
            "| Class | Framework | Superclass | Methods | Properties | Spec IDs |",
            "| :--- | :--- | :--- | ---: | ---: | :--- |",
        ])
        for item in added_classes:
            sids = ", ".join(f"`{s}`" for s in item["spec_ids"]) or "-"  # type: ignore[union-attr]
            lines.append(
                f"| `{item['name']}` | `{item['framework']}` | `{item['superclass'] or '-'}` "
                f"| {item['method_count']} | {item['property_count']} | {sids} |"
            )
        lines.append("")

    removed_classes: List[Dict[str, object]] = diff["removed_classes"]  # type: ignore[assignment]
    if removed_classes:
        lines.extend([
            "## 4. Removed Classes",
            "",
            "| Class | Framework | Superclass | Methods | Properties | Spec IDs |",
            "| :--- | :--- | :--- | ---: | ---: | :--- |",
        ])
        for item in removed_classes:
            sids = ", ".join(f"`{s}`" for s in item["spec_ids"]) or "-"  # type: ignore[union-attr]
            lines.append(
                f"| `{item['name']}` | `{item['framework']}` | `{item['superclass'] or '-'}` "
                f"| {item['method_count']} | {item['property_count']} | {sids} |"
            )
        lines.append("")

    modified_classes: List[Dict[str, object]] = diff["modified_classes"]  # type: ignore[assignment]
    if modified_classes:
        lines.extend(["## 5. Modified Classes", ""])
        for mod in modified_classes:
            sids = ", ".join(f"`{s}`" for s in mod["spec_ids"]) or "Unmapped"  # type: ignore[union-attr]
            lines.append(f"### `{mod['name']}` (`{mod['framework']}` | {sids})")
            lines.append("")
            if mod["superclass_changed"]:
                lines.append(
                    f"- **Superclass**: `{mod['superclass_source']}` -> `{mod['superclass_target']}`"
                )
            if mod["ivar_delta"] != 0:
                lines.append(
                    f"- **Ivar Count**: {mod['ivar_count_source']} -> {mod['ivar_count_target']} "
                    f"({mod['ivar_delta']:+d})"
                )
            if mod["protocols_added"] or mod["protocols_removed"]:
                lines.append(
                    f"- **Protocols**: +{len(mod['protocols_added'])} / -{len(mod['protocols_removed'])}"  # type: ignore[arg-type]
                )

            def _fmt_list(label: str, items: Sequence[str]) -> None:
                if not items:
                    return
                shown = items[:max_selectors]
                suffix = f" ... (+{len(items) - max_selectors} more)" if len(items) > max_selectors else ""
                formatted = ", ".join(f"`{x}`" for x in shown)
                lines.append(f"- **{label} ({len(items)})**: {formatted}{suffix}")

            _fmt_list("Properties Added", mod["properties_added"])  # type: ignore[arg-type]
            _fmt_list("Properties Removed", mod["properties_removed"])  # type: ignore[arg-type]
            _fmt_list("Properties Type/Attr Changed", mod["properties_changed"])  # type: ignore[arg-type]
            _fmt_list("Selectors Added", mod["methods_added"])  # type: ignore[arg-type]
            _fmt_list("Selectors Removed", mod["methods_removed"])  # type: ignore[arg-type]
            _fmt_list("Selectors Signature Changed", mod["methods_signature_changed"])  # type: ignore[arg-type]
            lines.append("")

    return "\n".join(lines).rstrip() + "\n"


def build_arg_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Clean-Room Objective-C header & symbol structural diff tool (iOS 18.5 vs iOS 26.6.2)."
    )
    parser.add_argument("--source", required=True, type=Path, help="Local directory of baseline (iOS 18.5) .h/.txt/.sym files.")
    parser.add_argument("--target", required=True, type=Path, help="Local directory of target (iOS 26.6.2) .h/.txt/.sym files.")
    parser.add_argument("--source-label", default="iOS 18.5 (22F76)", help="Display label for source snapshot.")
    parser.add_argument("--target-label", default="iOS 26.6.2 (23G90)", help="Display label for target snapshot.")
    parser.add_argument(
        "--frameworks",
        nargs="*",
        default=None,
        help="Optional list of framework directory names to include (defaults to all discovered).",
    )
    parser.add_argument("--out-md", type=Path, default=None, help="Output path for Clean-Room Markdown report.")
    parser.add_argument("--out-json", type=Path, default=None, help="Output path for machine-readable JSON summary.")
    parser.add_argument("--max-selectors", type=int, default=12, help="Max selectors listed per class in Markdown.")
    return parser


def main(argv: Optional[Sequence[str]] = None) -> int:
    args = build_arg_parser().parse_args(argv)
    fw_filter: Optional[Set[str]] = set(args.frameworks) if args.frameworks else None

    source = load_snapshot(args.source, args.source_label, fw_filter)
    target = load_snapshot(args.target, args.target_label, fw_filter)
    diff = compute_diff(source, target)
    md = render_markdown(diff, max_selectors=args.max_selectors)

    if args.out_md:
        args.out_md.parent.mkdir(parents=True, exist_ok=True)
        args.out_md.write_text(md, encoding="utf-8")
    else:
        print(md)

    if args.out_json:
        args.out_json.parent.mkdir(parents=True, exist_ok=True)
        args.out_json.write_text(json.dumps(diff, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    return 0


if __name__ == "__main__":
    sys.exit(main())
