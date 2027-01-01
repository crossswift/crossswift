#!/usr/bin/env python3
"""Build CrossSwift WebAssembly examples and publish them to Cloudflare R2.

Subcommands:
  list      Print the catalog of WebAssembly-capable examples (text or JSON).
  build     Build one or more examples via `crossxcodebuild` (Release, Wasm, zstd)
            into a staging directory and write per-example metadata JSON files.
  assemble  Merge staged example bundles and entry JSONs into a deployable site
            root with `manifest.json` and a root `index.html`.
  upload    Sync the assembled site directory to Cloudflare R2 via the Cloudflare
            v4 REST API (content-type + cache-control aware, ETag deduplication,
            atomic manifest upload, optional stale object pruning).
"""

from __future__ import annotations

import argparse
import concurrent.futures
import hashlib
import html
import json
import mimetypes
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import asdict, dataclass
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

DEFAULT_BUCKET = "crossswift-examples"
DEFAULT_BASE_URL = "https://examples.crossswift.dev"
DEFAULT_WEBSITE_URL = "https://crossswift.dev"
DEFAULT_GITHUB_REPO = "crossswift/crossswift"


@dataclass(frozen=True)
class ExampleSpec:
    slug: str
    name: str
    scheme: str
    category: str  # showcase | gallery | app | minimal
    viewport: str  # desktop | mobile | compact
    source_path: str  # relative path in repo (for GitHub link)
    project_path: str | None  # .xcodeproj path, or None for SwiftPM-only sources
    title_en: str
    title_zh: str
    description_en: str
    description_zh: str
    highlights_en: tuple[str, ...]
    highlights_zh: tuple[str, ...]
    needs_nativeapi: bool = False


EXAMPLES: tuple[ExampleSpec, ...] = (
    ExampleSpec(
        slug="xcode-demo",
        name="XcodeDemo",
        scheme="XcodeDemo",
        category="showcase",
        viewport="desktop",
        source_path="Examples/XcodeDemo",
        project_path="Examples/XcodeDemo/XcodeDemo.xcodeproj",
        title_en="XcodeDemo",
        title_zh="XcodeDemo",
        description_en="Full SwiftUI Xcode project with asset catalogs, localization (.xcstrings), FluentIcons, and interactive task state.",
        description_zh="完整的 SwiftUI Xcode 工程示例，包含资源目录、.xcstrings 多语言、FluentIcons 与交互式任务状态。",
        highlights_en=("Assets & .xcstrings", "SwiftPM packages", "Interactive state"),
        highlights_zh=("资源与多语言", "SwiftPM 依赖", "交互状态管理"),
    ),
    ExampleSpec(
        slug="window-scenes",
        name="WindowScenes",
        scheme="WindowScenes",
        category="showcase",
        viewport="desktop",
        source_path="Examples/WindowScenes",
        project_path="Examples/WindowScenes/WindowScenes.xcodeproj",
        title_en="Window Scenes",
        title_zh="多窗口场景",
        description_en="Multi-window desktop SwiftUI in the browser with floating WindowGroup, Window, Settings, openWindow, and dismissWindow.",
        description_zh="浏览器中的多窗口桌面 SwiftUI，支持浮动 WindowGroup、Window、Settings 以及 openWindow / dismissWindow。",
        highlights_en=("Multi-window host", "WindowGroup & Settings", "Independent state"),
        highlights_zh=("多窗口宿主", "WindowGroup 与设置", "独立窗口状态"),
        needs_nativeapi=True,
    ),
    ExampleSpec(
        slug="desktop-ui-gallery",
        name="DesktopUIGallery",
        scheme="DesktopUIGallery",
        category="gallery",
        viewport="desktop",
        source_path="Examples/DesktopUIGallery",
        project_path="Examples/DesktopUIGallery/DesktopUIGallery.xcodeproj",
        title_en="Desktop UI Gallery",
        title_zh="桌面端 UI 组件馆",
        description_en="Comprehensive catalog of desktop SwiftUI controls, navigation, layout containers, vector graphics, and interactive states.",
        description_zh="全面的桌面端 SwiftUI 控件展示，涵盖基础控件、导航、布局容器、矢量绘图与复杂交互。",
        highlights_en=("Controls & forms", "Navigation & layout", "Vector graphics"),
        highlights_zh=("控件与表单", "导航与布局", "矢量图形"),
    ),
    ExampleSpec(
        slug="mobile-ui-gallery",
        name="MobileUIGallery",
        scheme="MobileUIGallery",
        category="gallery",
        viewport="mobile",
        source_path="Examples/MobileUIGallery",
        project_path="Examples/MobileUIGallery/MobileUIGallery.xcodeproj",
        title_en="Mobile UI Gallery",
        title_zh="移动端 UI 组件馆",
        description_en="Mobile-first SwiftUI gallery featuring TabView navigation, multi-step flows, sheets, motion, and live theme switching.",
        description_zh="面向移动端的 SwiftUI 组件馆，包含 TabView 导航、多步业务流、Sheet 弹层、动效与实时主题切换。",
        highlights_en=("TabView & sheets", "Validated flows", "Live theming"),
        highlights_zh=("TabView 与弹层", "表单校验流", "实时主题"),
    ),
    ExampleSpec(
        slug="kanban-board",
        name="KanbanBoard",
        scheme="KanbanBoard",
        category="app",
        viewport="desktop",
        source_path="Examples/KanbanBoard",
        project_path="Examples/KanbanBoard/KanbanBoard.xcodeproj",
        title_en="Kanban Board",
        title_zh="看板应用",
        description_en="Zero-Foundation productivity board with task columns, priority badges, inline creation, and status transitions.",
        description_zh="零 Foundation 依赖的轻量级看板应用，支持多列任务流转、优先级标签与快速创建。",
        highlights_en=("Zero-Foundation build", "Multi-column layout", "Task management"),
        highlights_zh=("零 Foundation 裁剪", "多列布局", "任务流转"),
    ),
    ExampleSpec(
        slug="metrics-dashboard",
        name="MetricsDashboard",
        scheme="MetricsDashboard",
        category="app",
        viewport="desktop",
        source_path="Examples/MetricsDashboard",
        project_path="Examples/MetricsDashboard/MetricsDashboard.xcodeproj",
        title_en="Metrics Dashboard",
        title_zh="监控仪表盘",
        description_en="Real-time observability dashboard with service health tables, time range filters, latency charts, and dark mode.",
        description_zh="服务健康度与指标监控面板，包含状态列表、时间区间切换、图表可视化与深浅色切换。",
        highlights_en=("Data visualization", "Dark mode toggle", "Responsive cards"),
        highlights_zh=("数据可视化", "深色模式切换", "响应式卡片"),
    ),
    ExampleSpec(
        slug="notes-app",
        name="NotesApp",
        scheme="NotesApp",
        category="app",
        viewport="desktop",
        source_path="Examples/NotesApp",
        project_path="Examples/NotesApp/NotesApp.xcodeproj",
        title_en="Notes App",
        title_zh="笔记应用",
        description_en="Three-pane notes workspace with folder filtering, pinned notes, live search, and rich editing controls.",
        description_zh="经典三栏式笔记工作台，支持文件夹筛选、置顶笔记、实时搜索与编辑操作。",
        highlights_en=("Split workspace", "Search & folders", "Pin & edit"),
        highlights_zh=("分栏布局", "搜索与目录", "置顶与编辑"),
    ),
    ExampleSpec(
        slug="menu-bar-demo",
        name="MenuBarDemo",
        scheme="MenuBarDemo",
        category="app",
        viewport="compact",
        source_path="Examples/MenuBarDemo",
        project_path="Examples/MenuBarDemo/MenuBarDemo.xcodeproj",
        title_en="Focus Timer",
        title_zh="专注计时器",
        description_en="Compact Pomodoro focus timer built with MenuBarExtra, circular progress rings, async task ticks, and presets.",
        description_zh="基于 MenuBarExtra 架构的紧凑型番茄钟应用，包含环形进度条、异步计时器与预设切换。",
        highlights_en=("Circular progress", "Async task timer", "Compact layout"),
        highlights_zh=("环形进度绘制", "异步定时任务", "紧凑面板"),
    ),
    ExampleSpec(
        slug="counter",
        name="CounterExample",
        scheme="CounterExample",
        category="minimal",
        viewport="compact",
        source_path="Examples/Counter",
        project_path=None,
        title_en="Counter",
        title_zh="计数器",
        description_en="Minimal SwiftPM SwiftUI starter showing @State updates, button actions, and the smallest possible Wasm bundle.",
        description_zh="最精简的 SwiftPM SwiftUI 入门示例，展示 @State 状态更新与极致的 Wasm 产物体积。",
        highlights_en=("Minimal footprint", "SwiftPM starter", "@State reactivity"),
        highlights_zh=("极致精简体积", "SwiftPM 模板", "@State 响应式"),
    ),
)

EXAMPLES_BY_SLUG: dict[str, ExampleSpec] = {spec.slug: spec for spec in EXAMPLES}

HASHED_WASM_RE = re.compile(r"\.[0-9a-f]{8,}\.wasm(?:\.(?:zst|gz))?$", re.IGNORECASE)

SYNTHETIC_PBXPROJ_TEMPLATE = """// !$*UTF8*$!
{{
\tarchiveVersion = 1;
\tclasses = {{
\t}};
\tobjectVersion = 77;
\tobjects = {{

/* Begin PBXFileReference section */
\t\tAA10000000000000000020 /* {name}.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = {name}.app; sourceTree = BUILT_PRODUCTS_DIR; }};
/* End PBXFileReference section */

/* Begin PBXFileSystemSynchronizedRootGroup section */
\t\tAA10000000000000000030 /* {name} */ = {{
\t\t\tisa = PBXFileSystemSynchronizedRootGroup;
\t\t\tpath = {name};
\t\t\tsourceTree = "<group>";
\t\t}};
/* End PBXFileSystemSynchronizedRootGroup section */

/* Begin PBXFrameworksBuildPhase section */
\t\tAA10000000000000000040 /* Frameworks */ = {{
\t\t\tisa = PBXFrameworksBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
/* End PBXFrameworksBuildPhase section */

/* Begin PBXGroup section */
\t\tAA10000000000000000050 = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\tAA10000000000000000030 /* {name} */,
\t\t\t\tAA10000000000000000051 /* Products */,
\t\t\t);
\t\t\tsourceTree = "<group>";
\t\t}};
\t\tAA10000000000000000051 /* Products */ = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\tAA10000000000000000020 /* {name}.app */,
\t\t\t);
\t\t\tname = Products;
\t\t\tsourceTree = "<group>";
\t\t}};
/* End PBXGroup section */

/* Begin PBXNativeTarget section */
\t\tAA10000000000000000060 /* {name} */ = {{
\t\t\tisa = PBXNativeTarget;
\t\t\tbuildConfigurationList = AA10000000000000000071 /* Build configuration list for PBXNativeTarget "{name}" */;
\t\t\tbuildPhases = (
\t\t\t\tAA10000000000000000041 /* Sources */,
\t\t\t\tAA10000000000000000040 /* Frameworks */,
\t\t\t\tAA10000000000000000042 /* Resources */,
\t\t\t);
\t\t\tbuildRules = (
\t\t\t);
\t\t\tdependencies = (
\t\t\t);
\t\t\tfileSystemSynchronizedGroups = (
\t\t\t\tAA10000000000000000030 /* {name} */,
\t\t\t);
\t\t\tname = {name};
\t\t\tproductName = {name};
\t\t\tproductReference = AA10000000000000000020 /* {name}.app */;
\t\t\tproductType = "com.apple.product-type.application";
\t\t}};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
\t\tAA10000000000000000080 /* Project object */ = {{
\t\t\tisa = PBXProject;
\t\t\tattributes = {{
\t\t\t\tBuildIndependentTargetsInParallel = 1;
\t\t\t\tLastSwiftUpdateCheck = 1600;
\t\t\t\tLastUpgradeCheck = 1600;
\t\t\t}};
\t\t\tbuildConfigurationList = AA10000000000000000070 /* Build configuration list for PBXProject "{name}" */;
\t\t\tdevelopmentRegion = en;
\t\t\thasScannedForEncodings = 0;
\t\t\tknownRegions = (
\t\t\t\ten,
\t\t\t\tBase,
\t\t\t);
\t\t\tmainGroup = AA10000000000000000050;
\t\t\tminimizedProjectReferenceProxies = 1;
\t\t\tpreferredProjectObjectVersion = 77;
\t\t\tproductRefGroup = AA10000000000000000051 /* Products */;
\t\t\tprojectDirPath = "";
\t\t\tprojectRoot = "";
\t\t\ttargets = (
\t\t\t\tAA10000000000000000060 /* {name} */,
\t\t\t);
\t\t}};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
\t\tAA10000000000000000042 /* Resources */ = {{
\t\t\tisa = PBXResourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
/* End PBXResourcesBuildPhase section */

/* Begin PBXSourcesBuildPhase section */
\t\tAA10000000000000000041 /* Sources */ = {{
\t\t\tisa = PBXSourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
/* End PBXSourcesBuildPhase section */

/* Begin XCBuildConfiguration section */
\t\tAA10000000000000000090 /* Debug */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
\t\t\t\tMACOSX_DEPLOYMENT_TARGET = 14.0;
\t\t\t\tSDKROOT = macosx;
\t\t\t\tSWIFT_VERSION = 5.0;
\t\t\t}};
\t\t\tname = Debug;
\t\t}};
\t\tAA10000000000000000091 /* Release */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
\t\t\t\tMACOSX_DEPLOYMENT_TARGET = 14.0;
\t\t\t\tSDKROOT = macosx;
\t\t\t\tSWIFT_COMPILATION_MODE = wholemodule;
\t\t\t\tSWIFT_VERSION = 5.0;
\t\t\t}};
\t\t\tname = Release;
\t\t}};
\t\tAA10000000000000000092 /* Debug */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
\t\t\t\tGENERATE_INFOPLIST_FILE = YES;
\t\t\t\tINFOPLIST_KEY_CFBundleDisplayName = "{display_name}";
\t\t\t\tMARKETING_VERSION = 1.0.0;
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = dev.crossswift.examples.{bundle_id};
\t\t\t\tPRODUCT_NAME = "$(TARGET_NAME)";
\t\t\t\tSWIFT_VERSION = 5.0;
\t\t\t}};
\t\t\tname = Debug;
\t\t}};
\t\tAA10000000000000000093 /* Release */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
\t\t\t\tGENERATE_INFOPLIST_FILE = YES;
\t\t\t\tINFOPLIST_KEY_CFBundleDisplayName = "{display_name}";
\t\t\t\tMARKETING_VERSION = 1.0.0;
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = dev.crossswift.examples.{bundle_id};
\t\t\t\tPRODUCT_NAME = "$(TARGET_NAME)";
\t\t\t\tSWIFT_VERSION = 5.0;
\t\t\t}};
\t\t\tname = Release;
\t\t}};
/* End XCBuildConfiguration section */

/* Begin XCConfigurationList section */
\t\tAA10000000000000000070 /* Build configuration list for PBXProject "{name}" */ = {{
\t\t\tisa = XCConfigurationList;
\t\t\tbuildConfigurations = (
\t\t\t\tAA10000000000000000090 /* Debug */,
\t\t\t\tAA10000000000000000091 /* Release */,
\t\t\t);
\t\t\tdefaultConfigurationIsVisible = 0;
\t\t\tdefaultConfigurationName = Release;
\t\t}};
\t\tAA10000000000000000071 /* Build configuration list for PBXNativeTarget "{name}" */ = {{
\t\t\tisa = XCConfigurationList;
\t\t\tbuildConfigurations = (
\t\t\t\tAA10000000000000000092 /* Debug */,
\t\t\t\tAA10000000000000000093 /* Release */,
\t\t\t);
\t\t\tdefaultConfigurationIsVisible = 0;
\t\t\tdefaultConfigurationName = Release;
\t\t}};
/* End XCConfigurationList section */
\t}};
\trootObject = AA10000000000000000080 /* Project object */;
}}
"""


def log(msg: str) -> None:
    print(f"[publish-examples] {msg}", flush=True)


def run_cmd(
    cmd: list[str],
    *,
    cwd: Path | None = None,
    env: dict[str, str] | None = None,
    capture: bool = False,
) -> subprocess.CompletedProcess[str]:
    log(f"$ {' '.join(cmd)}")
    return subprocess.run(
        cmd,
        cwd=str(cwd) if cwd else None,
        env=env,
        text=True,
        capture_output=capture,
        check=True,
    )


def format_bytes(num: int) -> str:
    if num <= 0:
        return "0 B"
    units = ("B", "KB", "MB", "GB")
    value = float(num)
    idx = 0
    while value >= 1024 and idx < len(units) - 1:
        value /= 1024.0
        idx += 1
    return f"{value:.1f} {units[idx]}" if idx > 0 else f"{int(value)} B"


def resolve_selected_examples(names: list[str] | None) -> list[ExampleSpec]:
    if not names:
        return list(EXAMPLES)
    selected: list[ExampleSpec] = []
    seen: set[str] = set()
    for raw in names:
        for item in raw.split(","):
            token = item.strip()
            if not token:
                continue
            spec = EXAMPLES_BY_SLUG.get(token)
            if spec is None:
                # Allow matching by scheme/name case-insensitively as well.
                for candidate in EXAMPLES:
                    if (
                        candidate.name.lower() == token.lower()
                        or candidate.scheme.lower() == token.lower()
                        or candidate.title_en.lower() == token.lower()
                    ):
                        spec = candidate
                        break
            if spec is None:
                valid = ", ".join(s.slug for s in EXAMPLES)
                raise SystemExit(f"Unknown example '{token}'. Valid examples: {valid}")
            if spec.slug not in seen:
                seen.add(spec.slug)
                selected.append(spec)
    return selected


def ensure_crossxcodebuild(repo_dir: Path, explicit_bin: str | None) -> Path:
    if explicit_bin:
        candidate = Path(explicit_bin).resolve()
        if not candidate.is_file():
            raise SystemExit(f"crossxcodebuild binary not found: {candidate}")
        return candidate

    run_cmd(["swift", "build", "--product", "crossxcodebuild"], cwd=repo_dir)
    bin_dir = run_cmd(
        ["swift", "build", "--show-bin-path"],
        cwd=repo_dir,
        capture=True,
    ).stdout.strip()
    binary = Path(bin_dir) / "crossxcodebuild"
    if not binary.is_file():
        raise SystemExit(f"Expected crossxcodebuild binary at {binary}")
    return binary


def synthesize_xcode_project(spec: ExampleSpec, repo_dir: Path, scratch_root: Path) -> Path:
    src_dir = repo_dir / spec.source_path
    if not src_dir.is_dir():
        raise SystemExit(f"Source directory missing for {spec.slug}: {src_dir}")

    wrapper_root = scratch_root / f"synthetic-{spec.slug}"
    if wrapper_root.exists():
        shutil.rmtree(wrapper_root)
    sources_dest = wrapper_root / spec.name
    sources_dest.mkdir(parents=True, exist_ok=True)

    for swift_file in sorted(src_dir.glob("*.swift")):
        shutil.copy2(swift_file, sources_dest / swift_file.name)

    xcodeproj = wrapper_root / f"{spec.name}.xcodeproj"
    xcodeproj.mkdir(parents=True, exist_ok=True)
    pbxproj = SYNTHETIC_PBXPROJ_TEMPLATE.format(
        name=spec.name,
        display_name=spec.title_en,
        bundle_id=re.sub(r"[^a-z0-9]", "", spec.slug.lower()),
    )
    (xcodeproj / "project.pbxproj").write_text(pbxproj, encoding="utf-8")
    return xcodeproj


def inspect_staged_bundle(
    spec: ExampleSpec,
    bundle_dir: Path,
    compression: str,
    build_seconds: float,
    github_repo: str,
) -> dict[str, Any]:
    index_html = bundle_dir / "index.html"
    if not index_html.is_file():
        raise SystemExit(f"Staged bundle for {spec.slug} is missing index.html at {bundle_dir}")

    app_dir = bundle_dir / "app"
    wasm_candidates = sorted(
        [
            p
            for p in app_dir.glob("*")
            if p.is_file()
            and (p.name.endswith(".wasm") or p.name.endswith(".wasm.zst") or p.name.endswith(".wasm.gz"))
        ],
        key=lambda p: p.stat().st_size,
        reverse=True,
    )
    if not wasm_candidates:
        raise SystemExit(f"Staged bundle for {spec.slug} has no .wasm artifact in {app_dir}")

    primary_wasm = wasm_candidates[0]
    wasm_rel = primary_wasm.relative_to(bundle_dir).as_posix()
    wasm_size = primary_wasm.stat().st_size

    total_bytes = 0
    file_count = 0
    for path in bundle_dir.rglob("*"):
        if path.is_file():
            total_bytes += path.stat().st_size
            file_count += 1

    has_window_host = (app_dir / "window-host.js").is_file()
    window_mode = "desktop" if has_window_host else "single"

    return {
        "slug": spec.slug,
        "name": spec.name,
        "scheme": spec.scheme,
        "category": spec.category,
        "viewport": spec.viewport,
        "windowMode": window_mode,
        "entryPath": f"{spec.slug}/index.html",
        "sourcePath": spec.source_path,
        "githubUrl": f"https://github.com/{github_repo}/tree/main/{spec.source_path}",
        "title": {"en": spec.title_en, "zh": spec.title_zh},
        "description": {"en": spec.description_en, "zh": spec.description_zh},
        "highlights": {
            "en": list(spec.highlights_en),
            "zh": list(spec.highlights_zh),
        },
        "wasmFile": wasm_rel,
        "wasmSize": wasm_size,
        "bundleSize": total_bytes,
        "fileCount": file_count,
        "compression": compression,
        "buildDurationSeconds": round(build_seconds, 1),
    }


def cmd_list(args: argparse.Namespace) -> None:
    specs = resolve_selected_examples(args.example)
    if args.json:
        payload = [
            {
                "slug": s.slug,
                "name": s.name,
                "scheme": s.scheme,
                "category": s.category,
                "viewport": s.viewport,
                "source_path": s.source_path,
                "project_path": s.project_path,
                "needs_nativeapi": s.needs_nativeapi,
            }
            for s in specs
        ]
        print(json.dumps(payload, separators=(",", ":")))
        return

    for s in specs:
        kind = s.project_path or f"{s.source_path} (SwiftPM)"
        native = " [nativeapi]" if s.needs_nativeapi else ""
        print(f"{s.slug:20s} {s.name:18s} {s.category:9s} {kind}{native}")


def cmd_build(args: argparse.Namespace) -> None:
    repo_dir = Path(args.repo_dir).resolve()
    out_dir = Path(args.output_dir).resolve()
    site_dir = out_dir / "site"
    entries_dir = out_dir / "entries"
    derived_root = Path(args.derived_data_dir).resolve() if args.derived_data_dir else (out_dir / "derived")

    site_dir.mkdir(parents=True, exist_ok=True)
    entries_dir.mkdir(parents=True, exist_ok=True)
    derived_root.mkdir(parents=True, exist_ok=True)

    specs = resolve_selected_examples(args.example)
    crossxcodebuild = ensure_crossxcodebuild(repo_dir, args.crossxcodebuild)

    env = os.environ.copy()
    if args.nativeapi_path:
        env["NATIVEAPI_SWIFT_PATH"] = str(Path(args.nativeapi_path).resolve())

    with tempfile.TemporaryDirectory(prefix="crossswift-examples-") as tmp_str:
        tmp_root = Path(tmp_str)
        for spec in specs:
            log(f"Building {spec.name} ({spec.slug})...")
            started = time.monotonic()

            if spec.project_path:
                project_url = (repo_dir / spec.project_path).resolve()
            else:
                project_url = synthesize_xcode_project(spec, repo_dir, tmp_root)

            derived_dir = derived_root / spec.slug
            cmd = [
                str(crossxcodebuild),
                "-project",
                str(project_url),
                "-scheme",
                spec.scheme,
                "-configuration",
                args.configuration,
                "-destination",
                "generic/platform=Wasm",
                "-derivedDataPath",
                str(derived_dir),
                "--compress",
                args.compress,
            ]
            if args.nativeapi_path and spec.needs_nativeapi:
                cmd += ["--nativeapi-path", str(Path(args.nativeapi_path).resolve())]
            cmd.append("build")

            run_cmd(cmd, cwd=repo_dir, env=env)
            elapsed = time.monotonic() - started

            product_dir = derived_dir / "Build" / "Products" / args.configuration / spec.name
            if not product_dir.is_dir():
                raise SystemExit(f"Expected staged product directory at {product_dir}")

            target_dir = site_dir / spec.slug
            if target_dir.exists():
                shutil.rmtree(target_dir)
            shutil.copytree(product_dir, target_dir)

            entry = inspect_staged_bundle(
                spec=spec,
                bundle_dir=target_dir,
                compression=args.compress,
                build_seconds=elapsed,
                github_repo=args.github_repo,
            )
            entry_path = entries_dir / f"{spec.slug}.json"
            entry_path.write_text(json.dumps(entry, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
            log(
                f"Staged {spec.slug}: {entry['wasmFile']} ({format_bytes(entry['wasmSize'])}), "
                f"total {format_bytes(entry['bundleSize'])} ({entry['fileCount']} files) in {elapsed:.1f}s"
            )


def git_info(repo_dir: Path) -> tuple[str, str]:
    sha = os.environ.get("GITHUB_SHA", "").strip()
    ref = os.environ.get("GITHUB_REF_NAME", "").strip()
    if not sha:
        try:
            sha = subprocess.check_output(
                ["git", "rev-parse", "HEAD"], cwd=str(repo_dir), text=True
            ).strip()
        except Exception:
            sha = "unknown"
    if not ref:
        try:
            ref = subprocess.check_output(
                ["git", "rev-parse", "--abbrev-ref", "HEAD"], cwd=str(repo_dir), text=True
            ).strip()
        except Exception:
            ref = "main"
    return sha, ref


def render_root_index_html(
    manifest: dict[str, Any],
    website_url: str,
) -> str:
    examples_page = f"{website_url.rstrip('/')}/examples"
    items_html = []
    for item in manifest["examples"]:
        slug = html.escape(item["slug"])
        title = html.escape(item["title"]["en"])
        desc = html.escape(item["description"]["en"])
        size = html.escape(format_bytes(int(item["wasmSize"])))
        items_html.append(
            f'      <li><a href="./{slug}/index.html"><strong>{title}</strong> '
            f'<span class="meta">({size})</span></a><p>{desc}</p></li>'
        )
    items_block = "\n".join(items_html)
    short_sha = html.escape(manifest["commit"]["shortSha"])
    return f"""<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>CrossSwift WebAssembly Examples</title>
  <meta http-equiv="refresh" content="0; url={html.escape(examples_page)}">
  <link rel="canonical" href="{html.escape(examples_page)}">
  <style>
    :root {{ color-scheme: light dark; font: 15px/1.6 system-ui, -apple-system, sans-serif; }}
    body {{ max-width: 720px; margin: 48px auto; padding: 0 20px; }}
    h1 {{ font-size: 1.5rem; margin-bottom: 0.25rem; }}
    .sub {{ opacity: 0.7; margin-top: 0; }}
    ul {{ list-style: none; padding: 0; display: grid; gap: 12px; }}
    li {{ border: 1px solid color-mix(in oklab, currentColor 15%, transparent); border-radius: 10px; padding: 12px 16px; }}
    li p {{ margin: 4px 0 0; opacity: 0.75; font-size: 0.9rem; }}
    .meta {{ opacity: 0.65; font-size: 0.85rem; font-weight: 400; }}
    a {{ color: inherit; text-decoration: none; }}
    a:hover strong {{ text-decoration: underline; }}
  </style>
</head>
<body>
  <h1>CrossSwift WebAssembly Examples</h1>
  <p class="sub">Redirecting to <a href="{html.escape(examples_page)}"><u>{html.escape(examples_page)}</u></a> (commit <code>{short_sha}</code>)…</p>
  <ul>
{items_block}
  </ul>
</body>
</html>
"""


def cmd_assemble(args: argparse.Namespace) -> None:
    repo_dir = Path(args.repo_dir).resolve()
    input_dir = Path(args.input_dir).resolve()
    output_dir = Path(args.output_dir).resolve()

    if output_dir.exists():
        shutil.rmtree(output_dir)
    output_dir.mkdir(parents=True, exist_ok=True)

    # Support either `<input_dir>/entries/*.json` + `<input_dir>/site/<slug>/`
    # or nested artifact directories downloaded via actions/download-artifact.
    entries_by_slug: dict[str, dict[str, Any]] = {}
    for entry_file in sorted(input_dir.rglob("entries/*.json")):
        data = json.loads(entry_file.read_text(encoding="utf-8"))
        slug = data["slug"]
        entries_by_slug[slug] = data

    if not entries_by_slug:
        raise SystemExit(f"No example entry JSON files found under {input_dir}")

    # Copy each example's static bundle into `<output_dir>/<slug>/`.
    for slug in entries_by_slug:
        matches = [p for p in input_dir.rglob(f"site/{slug}") if p.is_dir()]
        if not matches:
            raise SystemExit(f"Missing staged site directory for '{slug}' under {input_dir}")
        shutil.copytree(matches[0], output_dir / slug)

    # For partial rebuilds, optionally merge previously published entries from the
    # remote manifest so rebuilding a single example doesn't drop others from manifest.json.
    if args.merge_remote_manifest:
        try:
            req = urllib.request.Request(
                args.merge_remote_manifest,
                headers={"Accept": "application/json", "User-Agent": "crossswift-publish-examples"},
            )
            with urllib.request.urlopen(req, timeout=30) as resp:
                remote_manifest = json.loads(resp.read().decode("utf-8"))
            for item in remote_manifest.get("examples") or []:
                slug = item.get("slug")
                if slug and slug not in entries_by_slug and slug in EXAMPLES_BY_SLUG:
                    entries_by_slug[slug] = item
            log(f"Merged remote manifest from {args.merge_remote_manifest}")
        except Exception as exc:
            log(f"Warning: could not fetch remote manifest ({exc}); continuing with local entries only")

    # Order examples according to the canonical catalog order.
    order_index = {spec.slug: idx for idx, spec in enumerate(EXAMPLES)}
    ordered_entries = sorted(
        entries_by_slug.values(),
        key=lambda item: (order_index.get(item["slug"], 999), item["slug"]),
    )

    sha, ref = git_info(repo_dir)
    short_sha = sha[:7] if len(sha) >= 7 else sha
    base_url = args.base_url.rstrip("/")

    manifest = {
        "version": 1,
        "generatedAt": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "baseUrl": base_url,
        "commit": {
            "sha": sha,
            "shortSha": short_sha,
            "ref": ref,
            "url": f"https://github.com/{args.github_repo}/commit/{sha}" if sha != "unknown" else f"https://github.com/{args.github_repo}",
        },
        "examples": ordered_entries,
    }

    (output_dir / "manifest.json").write_text(
        json.dumps(manifest, indent=2, ensure_ascii=False) + "\n",
        encoding="utf-8",
    )
    (output_dir / "index.html").write_text(
        render_root_index_html(manifest, args.website_url),
        encoding="utf-8",
    )

    log(f"Assembled {len(ordered_entries)} examples into {output_dir}")

    if args.summary_out:
        lines = [
            f"### CrossSwift WebAssembly Examples (`{short_sha}`)",
            "",
            "| Example | Category | Mode | Wasm (compressed) | Total Bundle | Live URL |",
            "| --- | --- | --- | ---: | ---: | --- |",
        ]
        for item in ordered_entries:
            live_url = f"{base_url}/{item['entryPath']}"
            lines.append(
                f"| **{item['title']['en']}** (`{item['slug']}`) | {item['category']} | {item['windowMode']} | "
                f"{format_bytes(item['wasmSize'])} | {format_bytes(item['bundleSize'])} | [{item['entryPath']}]({live_url}) |"
            )
        lines.append("")
        lines.append(f"Showcase: {args.website_url.rstrip('/')}/examples · Manifest: `{base_url}/manifest.json`")
        Path(args.summary_out).write_text("\n".join(lines) + "\n", encoding="utf-8")


# ---------------------------------------------------------------------------
# Cloudflare R2 REST API uploader (stdlib only)
# ---------------------------------------------------------------------------

EXTRA_MIME_TYPES = {
    ".wasm": "application/wasm",
    ".zst": "application/zstd",
    ".gz": "application/gzip",
    ".js": "text/javascript; charset=utf-8",
    ".mjs": "text/javascript; charset=utf-8",
    ".css": "text/css; charset=utf-8",
    ".html": "text/html; charset=utf-8",
    ".json": "application/json; charset=utf-8",
    ".svg": "image/svg+xml",
    ".png": "image/png",
    ".jpg": "image/jpeg",
    ".jpeg": "image/jpeg",
    ".webp": "image/webp",
    ".ico": "image/x-icon",
    ".woff2": "font/woff2",
    ".txt": "text/plain; charset=utf-8",
    ".ts": "text/plain; charset=utf-8",
    ".plist": "application/xml; charset=utf-8",
    ".license": "text/plain; charset=utf-8",
    ".map": "application/json; charset=utf-8",
}


def content_type_for(key: str) -> str:
    lower = key.lower()
    if lower.endswith(".wasm.zst"):
        return "application/zstd"
    if lower.endswith(".wasm.gz"):
        return "application/gzip"
    basename = Path(lower).name
    if basename.startswith("license"):
        return "text/plain; charset=utf-8"
    ext = Path(lower).suffix
    if ext in EXTRA_MIME_TYPES:
        return EXTRA_MIME_TYPES[ext]
    guessed, _ = mimetypes.guess_type(lower)
    return guessed or "application/octet-stream"


def cache_control_for(key: str) -> str:
    if HASHED_WASM_RE.search(key):
        return "public, max-age=31536000, immutable"
    if key == "manifest.json" or key == "index.html" or key.endswith("/index.html"):
        return "public, max-age=60, stale-while-revalidate=300"
    if "/wasi-shim/" in key or key.endswith("/fzstd.mjs") or key.endswith("/fzstd.LICENSE"):
        return "public, max-age=86400, stale-while-revalidate=604800"
    return "public, max-age=300, stale-while-revalidate=600"


def r2_api_request(
    *,
    method: str,
    url: str,
    token: str,
    data: bytes | None = None,
    headers: dict[str, str] | None = None,
    retries: int = 3,
) -> bytes:
    req_headers = {"Authorization": f"Bearer {token}"}
    if headers:
        req_headers.update(headers)

    for attempt in range(1, retries + 1):
        req = urllib.request.Request(url, data=data, headers=req_headers, method=method)
        try:
            with urllib.request.urlopen(req, timeout=120) as resp:
                return resp.read()
        except urllib.error.HTTPError as exc:
            body = exc.read().decode("utf-8", errors="replace")
            if exc.code in (429, 500, 502, 503, 504) and attempt < retries:
                time.sleep(1.5 * attempt)
                continue
            raise RuntimeError(f"R2 {method} {url} failed (HTTP {exc.code}): {body}") from exc
        except urllib.error.URLError as exc:
            if attempt < retries:
                time.sleep(1.5 * attempt)
                continue
            raise RuntimeError(f"R2 {method} {url} network error: {exc}") from exc
    raise RuntimeError(f"R2 {method} {url} exhausted retries")


def r2_list_objects(account_id: str, bucket: str, token: str) -> dict[str, str]:
    """Return {key: etag} for all objects currently in the bucket."""
    objects: dict[str, str] = {}
    cursor: str | None = None
    base = f"https://api.cloudflare.com/client/v4/accounts/{account_id}/r2/buckets/{bucket}/objects"

    while True:
        params = {"per_page": "1000"}
        if cursor:
            params["cursor"] = cursor
        url = f"{base}?{urllib.parse.urlencode(params)}"
        payload = json.loads(r2_api_request(method="GET", url=url, token=token).decode("utf-8"))
        if not payload.get("success", False):
            raise RuntimeError(f"R2 list failed: {payload}")
        for obj in payload.get("result") or []:
            key = obj.get("key")
            etag = (obj.get("etag") or "").strip('"')
            if key:
                objects[key] = etag
        info = payload.get("result_info") or {}
        if info.get("is_truncated") and info.get("cursor"):
            cursor = info["cursor"]
        else:
            break
    return objects


def r2_put_object(
    account_id: str,
    bucket: str,
    token: str,
    key: str,
    file_path: Path,
) -> int:
    encoded_key = urllib.parse.quote(key, safe="/")
    url = f"https://api.cloudflare.com/client/v4/accounts/{account_id}/r2/buckets/{bucket}/objects/{encoded_key}"
    data = file_path.read_bytes()
    r2_api_request(
        method="PUT",
        url=url,
        token=token,
        data=data,
        headers={
            "Content-Type": content_type_for(key),
            "Cache-Control": cache_control_for(key),
        },
    )
    return len(data)


def r2_delete_object(account_id: str, bucket: str, token: str, key: str) -> None:
    encoded_key = urllib.parse.quote(key, safe="/")
    url = f"https://api.cloudflare.com/client/v4/accounts/{account_id}/r2/buckets/{bucket}/objects/{encoded_key}"
    r2_api_request(method="DELETE", url=url, token=token)


def file_md5(path: Path) -> str:
    h = hashlib.md5()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def cmd_upload(args: argparse.Namespace) -> None:
    source_dir = Path(args.source_dir).resolve()
    if not source_dir.is_dir():
        raise SystemExit(f"Upload source directory does not exist: {source_dir}")

    account_id = (args.account_id or os.environ.get("CLOUDFLARE_ACCOUNT_ID", "")).strip()
    token = (args.api_token or os.environ.get("CLOUDFLARE_API_TOKEN", "")).strip()
    if not args.dry_run and (not account_id or not token):
        raise SystemExit("CLOUDFLARE_ACCOUNT_ID and CLOUDFLARE_API_TOKEN are required for R2 upload.")

    local_files: dict[str, Path] = {}
    for path in sorted(source_dir.rglob("*")):
        if path.is_file():
            key = path.relative_to(source_dir).as_posix()
            local_files[key] = path

    if not local_files:
        raise SystemExit(f"No files found in {source_dir}")

    existing: dict[str, str] = {}
    if not args.dry_run:
        existing = r2_list_objects(account_id, args.bucket, token)
        log(f"Found {len(existing)} existing objects in r2://{args.bucket}")

    # Upload order:
    # 1. Immutable/asset files (everything except HTML and manifest.json)
    # 2. index.html files
    # 3. manifest.json LAST (atomic cutover)
    phase1: list[tuple[str, Path]] = []
    phase2: list[tuple[str, Path]] = []
    phase3: list[tuple[str, Path]] = []
    skipped = 0

    for key, path in local_files.items():
        if not args.force and key in existing and existing[key] == file_md5(path):
            skipped += 1
            continue
        if key == "manifest.json":
            phase3.append((key, path))
        elif key == "index.html" or key.endswith("/index.html"):
            phase2.append((key, path))
        else:
            phase1.append((key, path))

    total_to_upload = len(phase1) + len(phase2) + len(phase3)
    log(
        f"Sync plan for r2://{args.bucket}: {total_to_upload} to upload, "
        f"{skipped} unchanged, {len(local_files)} total local files"
    )

    uploaded_bytes = 0
    for phase_name, batch in (("assets", phase1), ("html", phase2), ("manifest", phase3)):
        if not batch:
            continue
        if args.dry_run:
            for key, path in batch:
                log(
                    f"[dry-run:{phase_name}] PUT {key} ({format_bytes(path.stat().st_size)}, "
                    f"{content_type_for(key)}, {cache_control_for(key)})"
                )
            continue

        with concurrent.futures.ThreadPoolExecutor(max_workers=args.concurrency) as pool:
            futures = {
                pool.submit(r2_put_object, account_id, args.bucket, token, key, path): key
                for key, path in batch
            }
            for future in concurrent.futures.as_completed(futures):
                key = futures[future]
                size = future.result()
                uploaded_bytes += size
                log(f"PUT {key} ({format_bytes(size)})")

    if args.prune:
        stale_keys = sorted(k for k in existing if k not in local_files)
        if stale_keys:
            log(f"Pruning {len(stale_keys)} stale object(s) from r2://{args.bucket}...")
            if args.dry_run:
                for key in stale_keys:
                    log(f"[dry-run:prune] DELETE {key}")
            else:
                with concurrent.futures.ThreadPoolExecutor(max_workers=args.concurrency) as pool:
                    futures = {
                        pool.submit(r2_delete_object, account_id, args.bucket, token, key): key
                        for key in stale_keys
                    }
                    for future in concurrent.futures.as_completed(futures):
                        key = futures[future]
                        future.result()
                        log(f"DELETE {key}")

    if not args.dry_run:
        log(f"Upload complete: {total_to_upload} file(s), {format_bytes(uploaded_bytes)} transferred.")


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)

    p_list = sub.add_parser("list", help="List WebAssembly examples")
    p_list.add_argument("--example", action="append", help="Filter by slug/name (repeatable or comma-separated)")
    p_list.add_argument("--json", action="store_true", help="Emit compact JSON array for GitHub Actions matrix")
    p_list.set_defaults(func=cmd_list)

    p_build = sub.add_parser("build", help="Build WebAssembly example bundles via crossxcodebuild")
    p_build.add_argument("--repo-dir", default=".", help="Path to CrossSwift repository root")
    p_build.add_argument("--output-dir", required=True, help="Staging output directory (creates site/ and entries/)")
    p_build.add_argument("--derived-data-dir", help="Optional derivedDataPath root")
    p_build.add_argument("--crossxcodebuild", help="Optional prebuilt crossxcodebuild executable path")
    p_build.add_argument("--nativeapi-path", help="Optional path to nativeapi/bindings/swift")
    p_build.add_argument("--example", action="append", help="Example slug/name to build (repeatable or comma-separated; omit for all)")
    p_build.add_argument("--configuration", default="Release", choices=("Debug", "Release"))
    p_build.add_argument("--compress", default="zstd", choices=("none", "gzip", "zstd"))
    p_build.add_argument("--github-repo", default=DEFAULT_GITHUB_REPO)
    p_build.set_defaults(func=cmd_build)

    p_assemble = sub.add_parser("assemble", help="Combine built example artifacts into a deployable site directory")
    p_assemble.add_argument("--repo-dir", default=".", help="Path to CrossSwift repository root")
    p_assemble.add_argument("--input-dir", required=True, help="Directory containing build outputs or downloaded artifacts")
    p_assemble.add_argument("--output-dir", required=True, help="Final deployable site directory")
    p_assemble.add_argument("--base-url", default=DEFAULT_BASE_URL)
    p_assemble.add_argument("--website-url", default=DEFAULT_WEBSITE_URL)
    p_assemble.add_argument("--github-repo", default=DEFAULT_GITHUB_REPO)
    p_assemble.add_argument("--summary-out", help="Optional Markdown summary output path (e.g. for GITHUB_STEP_SUMMARY)")
    p_assemble.add_argument(
        "--merge-remote-manifest",
        help="Optional URL of existing live manifest.json to preserve untouched entries during partial rebuilds",
    )
    p_assemble.set_defaults(func=cmd_assemble)

    p_upload = sub.add_parser("upload", help="Upload assembled site directory to Cloudflare R2")
    p_upload.add_argument("--source-dir", required=True, help="Assembled site directory to upload")
    p_upload.add_argument("--bucket", default=DEFAULT_BUCKET)
    p_upload.add_argument("--account-id", help="Cloudflare Account ID (default: CLOUDFLARE_ACCOUNT_ID)")
    p_upload.add_argument("--api-token", help="Cloudflare API Token (default: CLOUDFLARE_API_TOKEN)")
    p_upload.add_argument("--concurrency", type=int, default=8)
    p_upload.add_argument("--prune", action="store_true", help="Delete remote objects not present in source-dir")
    p_upload.add_argument("--force", action="store_true", help="Upload even when remote ETag matches local MD5")
    p_upload.add_argument("--dry-run", action="store_true", help="Print planned uploads/deletes without calling R2")
    p_upload.set_defaults(func=cmd_upload)

    return parser


def main(argv: list[str] | None = None) -> None:
    parser = build_parser()
    args = parser.parse_args(argv)
    args.func(args)


if __name__ == "__main__":
    main()
