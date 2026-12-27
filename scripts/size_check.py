#!/usr/bin/env python3
"""Binary & app bundle size measurement, isolation verification, and PR report generator for CrossSwift.

Subcommands:
  measure   Build one CrossSwift target platform (web, linux, windows, android, harmony)
            across configured Foundation / NativeAPI pruning profiles via `crossxcodebuild`,
            collect executable + staged bundle + gzip + top-files metrics, verify isolation
            and size-reduction assertions, and write a JSON report.
  report    Merge one or more platform measurement JSONs (optionally comparing head
            against base), render a Markdown PR comment + full summary, and optionally
            fail on assertion errors.
"""

from __future__ import annotations

import argparse
import gzip
import json
import os
import platform as py_platform
import re
import shutil
import subprocess
import sys
import tempfile
import time
import zipfile
from dataclasses import dataclass
from pathlib import Path
from typing import Any


# ---------------------------------------------------------------------------
# Profiles & Targets
# ---------------------------------------------------------------------------

@dataclass(frozen=True)
class ProfileSpec:
    name: str
    label: str
    project: str
    scheme: str
    configuration: str = "Release"
    extra_env: tuple[tuple[str, str], ...] = ()
    extra_args: tuple[str, ...] = ()
    expect_smaller_binary_than: tuple[str, ...] = ()
    expect_smaller_bundle_than: tuple[str, ...] = ()
    forbid_linked_libs: tuple[str, ...] = ()
    forbid_bundle_files: tuple[str, ...] = ()


WEB_PROFILES: dict[str, ProfileSpec] = {
    "auto": ProfileSpec(
        name="auto",
        label="Auto (Zero-Foundation)",
        project="Examples/XcodeDemo/XcodeDemo.xcodeproj",
        scheme="XcodeDemo",
        expect_smaller_binary_than=("foundation_full",),
    ),
    "foundation_essentials": ProfileSpec(
        name="foundation_essentials",
        label="Foundation: essentials",
        project="Examples/XcodeDemo/XcodeDemo.xcodeproj",
        scheme="XcodeDemo",
        extra_env=(("CROSS_SWIFTUI_FOUNDATION", "essentials"),),
        expect_smaller_binary_than=("foundation_full",),
    ),
    "foundation_full": ProfileSpec(
        name="foundation_full",
        label="Foundation: full (Baseline)",
        project="Examples/XcodeDemo/XcodeDemo.xcodeproj",
        scheme="XcodeDemo",
        extra_env=(("CROSS_SWIFTUI_FOUNDATION", "full"),),
    ),
}

LINUX_PROFILES: dict[str, ProfileSpec] = {
    "auto": ProfileSpec(
        name="auto",
        label="XcodeDemo · Auto (Pruned)",
        project="Examples/XcodeDemo/XcodeDemo.xcodeproj",
        scheme="XcodeDemo",
        expect_smaller_binary_than=("foundation_full_unpruned",),
        forbid_linked_libs=("libFoundationInternationalization", "lib_FoundationICU"),
    ),
    "foundation_none": ProfileSpec(
        name="foundation_none",
        label="XcodeDemo · Foundation: none (Pruned)",
        project="Examples/XcodeDemo/XcodeDemo.xcodeproj",
        scheme="XcodeDemo",
        extra_env=(("CROSS_SWIFTUI_FOUNDATION", "none"),),
        expect_smaller_binary_than=("foundation_full_unpruned",),
        forbid_linked_libs=("libFoundationInternationalization", "lib_FoundationICU"),
    ),
    "foundation_full_pruned": ProfileSpec(
        name="foundation_full_pruned",
        label="XcodeDemo · Foundation: full (Auto-pruned NativeAPI)",
        project="Examples/XcodeDemo/XcodeDemo.xcodeproj",
        scheme="XcodeDemo",
        extra_env=(("CROSS_SWIFTUI_FOUNDATION", "full"),),
    ),
    "foundation_full_unpruned": ProfileSpec(
        name="foundation_full_unpruned",
        label="XcodeDemo · Foundation: full (Unpruned NativeAPI)",
        project="Examples/XcodeDemo/XcodeDemo.xcodeproj",
        scheme="XcodeDemo",
        extra_env=(
            ("CROSS_SWIFTUI_FOUNDATION", "full"),
            ("NATIVEAPI_EXCLUDE_MODULES", "_none_"),
        ),
    ),
    "desktop_gallery": ProfileSpec(
        name="desktop_gallery",
        label="DesktopUIGallery · Auto",
        project="Examples/DesktopUIGallery/DesktopUIGallery.xcodeproj",
        scheme="DesktopUIGallery",
    ),
}

WINDOWS_PROFILES: dict[str, ProfileSpec] = {
    "auto": ProfileSpec(
        name="auto",
        label="XcodeDemo · Auto (Zero-Foundation + Pruned)",
        project="Examples/XcodeDemo/XcodeDemo.xcodeproj",
        scheme="XcodeDemo",
        expect_smaller_bundle_than=("foundation_full_unpruned",),
        forbid_bundle_files=("FoundationInternationalization.dll", "_FoundationICU.dll"),
    ),
    "foundation_essentials": ProfileSpec(
        name="foundation_essentials",
        label="XcodeDemo · Foundation: essentials",
        project="Examples/XcodeDemo/XcodeDemo.xcodeproj",
        scheme="XcodeDemo",
        extra_env=(("CROSS_SWIFTUI_FOUNDATION", "essentials"),),
        expect_smaller_bundle_than=("foundation_full_unpruned",),
        forbid_bundle_files=("FoundationInternationalization.dll", "_FoundationICU.dll"),
    ),
    "foundation_full_unpruned": ProfileSpec(
        name="foundation_full_unpruned",
        label="XcodeDemo · Foundation: full (Unpruned NativeAPI)",
        project="Examples/XcodeDemo/XcodeDemo.xcodeproj",
        scheme="XcodeDemo",
        extra_env=(
            ("CROSS_SWIFTUI_FOUNDATION", "full"),
            ("NATIVEAPI_EXCLUDE_MODULES", "_none_"),
        ),
    ),
}

ANDROID_PROFILES: dict[str, ProfileSpec] = {
    "xcode_demo": ProfileSpec(
        name="xcode_demo",
        label="XcodeDemo (SwiftUI · arm64-v8a)",
        project="Examples/XcodeDemo/XcodeDemo.xcodeproj",
        scheme="XcodeDemo",
        extra_args=("ANDROID_ABIS=arm64-v8a",),
    ),
    "swift_compose_gallery": ProfileSpec(
        name="swift_compose_gallery",
        label="SwiftComposeGallery (SwiftCompose · arm64-v8a)",
        project="Examples/SwiftComposeGallery/SwiftComposeGallery.xcodeproj",
        scheme="SwiftComposeGallery",
        extra_args=("ANDROID_ABIS=arm64-v8a",),
    ),
}

HARMONY_PROFILES: dict[str, ProfileSpec] = {
    "xcode_demo": ProfileSpec(
        name="xcode_demo",
        label="XcodeDemo (SwiftUI · ARM64)",
        project="Examples/XcodeDemo/XcodeDemo.xcodeproj",
        scheme="XcodeDemo",
    ),
    "swift_arkui_gallery": ProfileSpec(
        name="swift_arkui_gallery",
        label="SwiftArkUIGallery (SwiftArkUI · ARM64)",
        project="Examples/SwiftArkUIGallery/SwiftArkUIGallery.xcodeproj",
        scheme="SwiftArkUIGallery",
    ),
}


@dataclass(frozen=True)
class PlatformSpec:
    id: str
    display_name: str
    destination: str | None
    primary_label: str
    profiles: dict[str, ProfileSpec]
    summary_profile: str


PLATFORMS: dict[str, PlatformSpec] = {
    "web": PlatformSpec(
        id="web",
        display_name="WebAssembly (Wasm)",
        destination="generic/platform=Wasm",
        primary_label=".wasm",
        profiles=WEB_PROFILES,
        summary_profile="auto",
    ),
    "linux": PlatformSpec(
        id="linux",
        display_name="Linux (GTK4)",
        destination=None,
        primary_label="ELF Binary",
        profiles=LINUX_PROFILES,
        summary_profile="auto",
    ),
    "windows": PlatformSpec(
        id="windows",
        display_name="Windows (x64)",
        destination=None,
        primary_label="PE Executable",
        profiles=WINDOWS_PROFILES,
        summary_profile="auto",
    ),
    "android": PlatformSpec(
        id="android",
        display_name="Android (arm64-v8a)",
        destination="generic/platform=Android",
        primary_label="APK",
        profiles=ANDROID_PROFILES,
        summary_profile="xcode_demo",
    ),
    "harmony": PlatformSpec(
        id="harmony",
        display_name="HarmonyOS (ARM64)",
        destination="generic/platform=HarmonyOS",
        primary_label="Runtime .o",
        profiles=HARMONY_PROFILES,
        summary_profile="xcode_demo",
    ),
}


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

def log(msg: str) -> None:
    print(f"[crossswift-size] {msg}", flush=True)


def run_cmd(
    cmd: list[str],
    *,
    cwd: Path | None = None,
    env: dict[str, str] | None = None,
    capture: bool = False,
    check: bool = True,
) -> subprocess.CompletedProcess[str]:
    log(f"$ {' '.join(str(c) for c in cmd)}")
    return subprocess.run(
        [str(c) for c in cmd],
        cwd=str(cwd) if cwd else None,
        env=env,
        text=True,
        capture_output=capture,
        check=check,
    )


def gzip_size(path: Path) -> int:
    return len(gzip.compress(path.read_bytes(), compresslevel=9, mtime=0))


def format_bytes(num: int | float | None) -> str:
    if num is None:
        return "—"
    sign = "-" if num < 0 else ""
    v = abs(float(num))
    if v < 1024:
        return f"{sign}{int(round(v))} B"
    if v < 1024 * 1024:
        return f"{sign}{v / 1024:.1f} KB"
    return f"{sign}{v / (1024 * 1024):.2f} MB"


def format_delta(
    base_val: int | None,
    head_val: int | None,
    *,
    warn_pct: float = 5.0,
    warn_bytes: int = 50 * 1024,
) -> tuple[str, str]:
    if head_val is None:
        return "—", "➖"
    if base_val is None:
        return "new", "🆕"
    diff = head_val - base_val
    pct = (diff / base_val * 100.0) if base_val > 0 else (100.0 if diff > 0 else 0.0)
    sign = "+" if diff > 0 else ""
    text = f"{sign}{format_bytes(diff)} ({sign}{pct:.2f}%)"
    if diff == 0:
        return "0 B (0.00%)", "✅"
    if diff > 0 and (pct >= warn_pct or diff >= warn_bytes):
        return f"**{text}**", "⚠️"
    if diff < 0 and (abs(pct) >= 1.0 or abs(diff) >= 10 * 1024):
        return text, "📉"
    return text, "✅"


def format_savings(ref_val: int | None, cur_val: int | None) -> str:
    if not ref_val or cur_val is None:
        return "—"
    diff = cur_val - ref_val
    pct = diff / ref_val * 100.0
    sign = "+" if diff > 0 else ""
    return f"{sign}{format_bytes(diff)} ({sign}{pct:.1f}%)"


def strip_copy(platform_id: str, binary_path: Path) -> Path:
    stripped = binary_path.with_name(binary_path.stem + ".stripped" + binary_path.suffix)
    shutil.copy2(binary_path, stripped)
    if platform_id == "windows" or platform_id == "android":
        return stripped
    if platform_id == "web":
        strip_bin = shutil.which("wasm-strip") or shutil.which("llvm-strip")
        if strip_bin:
            args = [strip_bin, str(stripped)] if Path(strip_bin).name.startswith("wasm-strip") else [strip_bin, "--strip-all", str(stripped)]
            run_cmd(args, capture=True, check=False)
        return stripped
    if platform_id == "harmony":
        strip_bin = shutil.which("llvm-strip") or shutil.which("strip")
        if strip_bin:
            run_cmd([strip_bin, "--strip-debug", str(stripped)], capture=True, check=False)
        return stripped
    strip_bin = shutil.which("llvm-strip") or shutil.which("strip")
    if strip_bin:
        run_cmd([strip_bin, "--strip-all", str(stripped)], capture=True, check=False)
    return stripped


def scan_directory_bundle(bundle_dir: Path) -> dict[str, Any]:
    files: list[dict[str, Any]] = []
    total_raw = 0
    for p in sorted(bundle_dir.rglob("*")):
        if not p.is_file():
            continue
        if p.name.endswith(".stripped") or ".stripped." in p.name:
            continue
        sz = p.stat().st_size
        total_raw += sz
        files.append({
            "rel_path": p.relative_to(bundle_dir).as_posix(),
            "name": p.name,
            "bytes": sz,
        })
    files.sort(key=lambda f: f["bytes"], reverse=True)
    return {
        "total_bytes": total_raw,
        "file_count": len(files),
        "all_file_names": sorted({f["name"] for f in files}),
        "top_files": files[:15],
    }


def inspect_apk(apk_path: Path) -> dict[str, Any]:
    entries: list[dict[str, Any]] = []
    so_uncompressed = 0
    so_compressed = 0
    dex_bytes = 0
    primary_so_bytes = 0
    primary_so_name = ""

    with zipfile.ZipFile(apk_path, "r") as zf:
        for info in zf.infolist():
            if info.is_dir():
                continue
            entries.append({
                "rel_path": info.filename,
                "name": Path(info.filename).name,
                "bytes": info.file_size,
                "compressed_bytes": info.compress_size,
            })
            if info.filename.endswith(".so"):
                so_uncompressed += info.file_size
                so_compressed += info.compress_size
                if info.file_size > primary_so_bytes and not Path(info.filename).name.startswith(("libswift", "libc++", "libFoundation")):
                    primary_so_bytes = info.file_size
                    primary_so_name = Path(info.filename).name
            elif info.filename.endswith(".dex"):
                dex_bytes += info.file_size

    entries.sort(key=lambda e: e["bytes"], reverse=True)
    return {
        "total_bytes": apk_path.stat().st_size,
        "file_count": len(entries),
        "native_so_uncompressed_bytes": so_uncompressed,
        "native_so_compressed_bytes": so_compressed,
        "dex_bytes": dex_bytes,
        "primary_so_name": primary_so_name,
        "primary_so_bytes": primary_so_bytes,
        "top_files": entries[:15],
    }


def inspect_ldd_libs(binary_path: Path) -> tuple[list[str], str]:
    ldd = shutil.which("ldd")
    if not ldd:
        return [], "unavailable"
    res = run_cmd([ldd, str(binary_path)], capture=True, check=False)
    if res.returncode != 0:
        return [], "unavailable"
    libs: list[str] = []
    for line in res.stdout.splitlines():
        line = line.strip()
        if not line:
            continue
        lib_name = line.split()[0]
        if lib_name:
            libs.append(lib_name)
    return libs, "ldd"


# ---------------------------------------------------------------------------
# Measurement
# ---------------------------------------------------------------------------

def build_crossxcodebuild(repo_dir: Path, platform_id: str) -> Path:
    """Build crossxcodebuild once per checkout and return its executable path."""
    cmd = ["swift", "build", "--product", "crossxcodebuild"]
    if platform_id == "windows":
        cmd = [
            "swift", "build", "--build-system", "native",
            "-Xcxx", "-D_ALLOW_COMPILER_AND_STL_VERSION_MISMATCH",
            "--product", "crossxcodebuild",
        ]
    run_cmd(cmd, cwd=repo_dir)
    bin_cmd = ["swift", "build", "--show-bin-path"]
    if platform_id == "windows":
        bin_cmd = ["swift", "build", "--build-system", "native", "--show-bin-path"]
    bin_dir = Path(run_cmd(bin_cmd, cwd=repo_dir, capture=True).stdout.strip())
    exe_name = "crossxcodebuild.exe" if os.name == "nt" else "crossxcodebuild"
    exe = bin_dir / exe_name
    if not exe.is_file():
        raise FileNotFoundError(f"Built crossxcodebuild not found at {exe}")
    return exe


def locate_primary_artifact(plat: PlatformSpec, profile: ProfileSpec, product_dir: Path) -> Path:
    if plat.id == "web":
        candidates = [product_dir / "app" / f"{profile.scheme}.wasm", *product_dir.rglob("*.wasm")]
    elif plat.id == "linux":
        candidates = [product_dir / profile.scheme]
    elif plat.id == "windows":
        candidates = [product_dir / f"{profile.scheme}.exe"]
    elif plat.id == "android":
        candidates = [product_dir / f"{profile.scheme}.apk", *product_dir.rglob("*.apk")]
    elif plat.id == "harmony":
        candidates = [product_dir / "runtime" / f"{profile.scheme}.o", *product_dir.rglob("*.o")]
    else:
        candidates = []

    for c in candidates:
        if c.is_file():
            return c
    raise FileNotFoundError(f"Could not find primary artifact for {plat.id}/{profile.name} in {product_dir}")


def measure_profile(
    repo_dir: Path,
    crossxcodebuild_exe: Path,
    plat: PlatformSpec,
    profile: ProfileSpec,
    work_dir: Path,
) -> dict[str, Any]:
    t0 = time.monotonic()
    derived = work_dir / f"{plat.id}_{profile.name}"
    if derived.exists():
        shutil.rmtree(derived)

    env = os.environ.copy()
    # Clear ambient size/filter overrides so every profile is deterministic.
    for k in (
        "CROSS_SWIFTUI_FOUNDATION",
        "CROSS_SWIFTUI_DESKTOP_FOUNDATION",
        "NATIVEAPI_INCLUDE_MODULES",
        "NATIVEAPI_EXCLUDE_MODULES",
        "NATIVEAPI_WASI_WEB",
    ):
        env.pop(k, None)
    for k, v in profile.extra_env:
        env[k] = v

    cmd = [
        str(crossxcodebuild_exe),
        "-project", profile.project,
        "-scheme", profile.scheme,
        "-configuration", profile.configuration,
    ]
    if plat.destination:
        cmd.extend(["-destination", plat.destination])
    cmd.extend(["-derivedDataPath", str(derived)])
    cmd.extend(profile.extra_args)
    cmd.extend(["clean", "build"])

    run_cmd(cmd, cwd=repo_dir, env=env)

    product_dir = derived / "Build" / "Products" / profile.configuration / profile.scheme
    if not product_dir.exists():
        raise FileNotFoundError(f"Expected product directory not found: {product_dir}")

    primary_file = locate_primary_artifact(plat, profile, product_dir)
    raw_bytes = primary_file.stat().st_size
    stripped_file = strip_copy(plat.id, primary_file)
    stripped_bytes = stripped_file.stat().st_size
    gz_bytes = raw_bytes if plat.id == "android" else gzip_size(stripped_file)
    if stripped_file != primary_file and stripped_file.exists():
        stripped_file.unlink()

    if plat.id == "android":
        bundle_info = inspect_apk(primary_file)
    else:
        bundle_info = scan_directory_bundle(product_dir)

    assertions: list[dict[str, Any]] = []
    linked_libs: list[str] = []
    if profile.forbid_linked_libs and plat.id == "linux":
        linked_libs, ldd_tool = inspect_ldd_libs(primary_file)
        if ldd_tool != "unavailable":
            leaked = [
                lib for lib in linked_libs
                if any(forb in lib for forb in profile.forbid_linked_libs)
            ]
            assertions.append({
                "name": f"{plat.id}/{profile.name}: Foundation/ICU isolation (ldd)",
                "passed": len(leaked) == 0,
                "detail": (
                    f"Verified via ldd: none of {', '.join(profile.forbid_linked_libs)} linked."
                    if not leaked
                    else f"Unexpected linked libraries: {', '.join(leaked)}"
                ),
            })

    if profile.forbid_bundle_files and plat.id == "windows":
        staged_lower = {name.lower(): name for name in bundle_info.get("all_file_names", [])}
        leaked_files = [
            staged_lower[f.lower()]
            for f in profile.forbid_bundle_files
            if f.lower() in staged_lower
        ]
        assertions.append({
            "name": f"{plat.id}/{profile.name}: Foundation/ICU DLL isolation",
            "passed": len(leaked_files) == 0,
            "detail": (
                f"Verified staged bundle: none of {', '.join(profile.forbid_bundle_files)} staged."
                if not leaked_files
                else f"Unexpected staged DLLs: {', '.join(leaked_files)}"
            ),
        })

    elapsed = round(time.monotonic() - t0, 1)
    return {
        "profile": profile.name,
        "label": profile.label,
        "scheme": profile.scheme,
        "configuration": profile.configuration,
        "env_overrides": dict(profile.extra_env),
        "primary": {
            "file": primary_file.name,
            "label": plat.primary_label,
            "raw_bytes": raw_bytes,
            "stripped_bytes": stripped_bytes,
            "gzip_bytes": gz_bytes,
        },
        "bundle": {
            "total_bytes": bundle_info["total_bytes"],
            "file_count": bundle_info["file_count"],
            "top_files": bundle_info["top_files"],
            **({
                "native_so_uncompressed_bytes": bundle_info["native_so_uncompressed_bytes"],
                "native_so_compressed_bytes": bundle_info["native_so_compressed_bytes"],
                "dex_bytes": bundle_info["dex_bytes"],
                "primary_so_name": bundle_info["primary_so_name"],
                "primary_so_bytes": bundle_info["primary_so_bytes"],
            } if plat.id == "android" else {}),
        },
        "linked_lib_count": len(linked_libs),
        "assertions": assertions,
        "duration_sec": elapsed,
    }


def evaluate_cross_profile_assertions(
    plat: PlatformSpec,
    profile_results: dict[str, dict[str, Any]],
) -> list[dict[str, Any]]:
    checks: list[dict[str, Any]] = []
    for pname, data in profile_results.items():
        spec = plat.profiles.get(pname)
        if not spec:
            continue
        cur_bin = data["primary"]["stripped_bytes"]
        cur_bundle = data["bundle"]["total_bytes"]

        for ref_name in spec.expect_smaller_binary_than:
            if ref_name not in profile_results:
                continue
            ref_bin = profile_results[ref_name]["primary"]["stripped_bytes"]
            checks.append({
                "name": f"{plat.id}/{pname} < {ref_name} ({plat.primary_label})",
                "passed": cur_bin < ref_bin,
                "detail": f"{format_bytes(cur_bin)} vs {format_bytes(ref_bin)} [{format_savings(ref_bin, cur_bin)}]",
            })

        for ref_name in spec.expect_smaller_bundle_than:
            if ref_name not in profile_results:
                continue
            ref_bundle = profile_results[ref_name]["bundle"]["total_bytes"]
            checks.append({
                "name": f"{plat.id}/{pname} < {ref_name} (Staged Bundle)",
                "passed": cur_bundle < ref_bundle,
                "detail": f"{format_bytes(cur_bundle)} vs {format_bytes(ref_bundle)} [{format_savings(ref_bundle, cur_bundle)}]",
            })
    return checks


def cmd_measure(args: argparse.Namespace) -> int:
    repo_dir = Path(args.repo_dir).resolve()
    if not (repo_dir / "Package.swift").exists():
        raise SystemExit(f"Invalid CrossSwift directory: {repo_dir} (Package.swift not found)")

    plat = PLATFORMS[args.platform]
    profile_names = (
        [p.strip() for p in args.profiles.split(",") if p.strip()]
        if args.profiles
        else list(plat.profiles.keys())
    )
    for p in profile_names:
        if p not in plat.profiles:
            raise SystemExit(f"Unknown profile '{p}' for {plat.id}. Valid: {', '.join(plat.profiles)}")

    work_dir = Path(args.work_dir).resolve() if args.work_dir else Path(tempfile.mkdtemp(prefix=f"crossswift_size_{plat.id}_"))
    try:
        crossxcodebuild_exe = build_crossxcodebuild(repo_dir, plat.id)
        profile_results: dict[str, dict[str, Any]] = {}
        all_assertions: list[dict[str, Any]] = []

        for pname in profile_names:
            log(f"=== Measuring {plat.display_name} [{pname}] ===")
            res = measure_profile(repo_dir, crossxcodebuild_exe, plat, plat.profiles[pname], work_dir)
            profile_results[pname] = res
            all_assertions.extend(res["assertions"])

        all_assertions.extend(evaluate_cross_profile_assertions(plat, profile_results))

        git_sha = ""
        try:
            git_sha = subprocess.check_output(["git", "-C", str(repo_dir), "rev-parse", "--short", "HEAD"], text=True).strip()
        except Exception:
            pass

        payload = {
            "schema_version": 1,
            "repo": "crossswift",
            "git_sha": git_sha,
            "ref_label": args.ref_label or "",
            "host_os": py_platform.system(),
            "platform": {
                "id": plat.id,
                "display_name": plat.display_name,
                "primary_label": plat.primary_label,
                "summary_profile": plat.summary_profile,
            },
            "profiles": profile_results,
            "assertions": all_assertions,
        }

        out_path = Path(args.output)
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out_path.write_text(json.dumps(payload, indent=2), encoding="utf-8")
        log(f"Wrote measurement report to {out_path}")

        failed = [a for a in all_assertions if not a.get("passed", False)]
        if failed:
            log(f"ASSERTION FAILURES ({len(failed)}):")
            for f in failed:
                log(f"  FAIL: {f['name']} — {f['detail']}")
            if args.fail_on_assertion_error:
                return 1
        else:
            log(f"All {len(all_assertions)} assertions passed.")
        return 0
    finally:
        if not args.keep_work and not args.work_dir and work_dir.exists():
            shutil.rmtree(work_dir, ignore_errors=True)


# ---------------------------------------------------------------------------
# Report Generation
# ---------------------------------------------------------------------------

def load_measurements(paths: list[str]) -> dict[str, dict[str, Any]]:
    by_plat: dict[str, dict[str, Any]] = {}
    for raw in paths:
        p = Path(raw)
        files = sorted(p.rglob("*.json")) if p.is_dir() else ([p] if p.exists() else [])
        for f in files:
            try:
                data = json.loads(f.read_text(encoding="utf-8"))
            except Exception as exc:
                log(f"Skipping unreadable JSON {f}: {exc}")
                continue
            if isinstance(data, dict) and "platform" in data and "profiles" in data:
                by_plat[data["platform"]["id"]] = data
    return by_plat


def ordered_platform_ids(keys: set[str]) -> list[str]:
    order = list(PLATFORMS.keys())
    return sorted(keys, key=lambda k: order.index(k) if k in order else 999)


def render_markdown_report(
    head_map: dict[str, dict[str, Any]],
    base_map: dict[str, dict[str, Any]],
    *,
    marker: str = "<!-- crossswift-size-report -->",
    title: str = "Binary & Bundle Size Report (CrossSwift)",
    warn_pct: float = 5.0,
    warn_kb: int = 50,
    head_ref: str = "",
    base_ref: str = "",
    max_comment_chars: int | None = None,
) -> tuple[str, dict[str, Any]]:
    warn_bytes = warn_kb * 1024
    plat_ids = ordered_platform_ids(set(head_map.keys()))

    warnings_list: list[str] = []
    all_assertions: list[dict[str, Any]] = []
    for pid in plat_ids:
        all_assertions.extend(head_map[pid].get("assertions", []))
    failed_assertions = [a for a in all_assertions if not a.get("passed", False)]

    for pid in plat_ids:
        h = head_map[pid]
        b = base_map.get(pid)
        p_disp = h["platform"]["display_name"]
        for pname, h_prof in h["profiles"].items():
            b_prof = b["profiles"].get(pname) if b else None
            if not b_prof:
                continue
            h_sz = h_prof["primary"]["stripped_bytes"]
            b_sz = b_prof["primary"]["stripped_bytes"]
            diff = h_sz - b_sz
            pct = (diff / b_sz * 100.0) if b_sz > 0 else 0.0
            if diff > 0 and (pct >= warn_pct or diff >= warn_bytes):
                warnings_list.append(f"{p_disp} `{pname}`: +{format_bytes(diff)} (+{pct:.2f}%)")

    lines: list[str] = [marker, f"## 📦 {title}", ""]
    meta_parts: list[str] = []
    if base_ref and head_ref:
        meta_parts.append(f"Comparing `{head_ref}` against `{base_ref}`")
    elif head_ref:
        meta_parts.append(f"Snapshot for `{head_ref}` (no base comparison)")
    meta_parts.append(f"Warning threshold: `> +{warn_pct:.1f}%` or `> +{warn_kb} KB` (non-blocking)")
    lines.append(" · ".join(meta_parts))
    lines.append("")

    if failed_assertions:
        lines.append(
            f"> ❌ **{len(failed_assertions)}/{len(all_assertions)} isolation/size assertions FAILED** — see details below."
        )
    elif all_assertions:
        lines.append(f"> ✅ All **{len(all_assertions)}** Foundation isolation & size-reduction assertions passed.")

    if warnings_list:
        lines.append(
            f"> ⚠️ **{len(warnings_list)}** target(s) exceeded size warning threshold (non-blocking): "
            + "; ".join(warnings_list[:5])
            + (" …" if len(warnings_list) > 5 else "")
        )
    elif base_map:
        lines.append("> 🟢 No binary size regressions above warning threshold.")
    lines.append("")

    # 1. Default Summary Table
    lines.append("### Default Release Build Summary")
    lines.append("")
    if base_map:
        lines.append(
            "| Platform | Artifact | Primary (Base → PR) | Δ Primary | Gzip (PR / Δ) | Staged Bundle (PR / Δ) | Status |"
        )
        lines.append("| :--- | :--- | ---: | ---: | ---: | ---: | :---: |")
    else:
        lines.append(
            "| Platform | Artifact | Primary Raw | Primary Stripped | Gzip | Staged Bundle |"
        )
        lines.append("| :--- | :--- | ---: | ---: | ---: | ---: |")

    for pid in plat_ids:
        h = head_map[pid]
        b = base_map.get(pid)
        sum_key = h["platform"].get("summary_profile", "auto")
        h_prof = h["profiles"].get(sum_key) or next(iter(h["profiles"].values()))
        b_prof = b["profiles"].get(sum_key) if b else None

        p_disp = h["platform"]["display_name"]
        art = f"`{h_prof['primary']['file']}`"
        h_raw = h_prof["primary"]["raw_bytes"]
        h_strip = h_prof["primary"]["stripped_bytes"]
        h_gz = h_prof["primary"]["gzip_bytes"]
        h_bun = h_prof["bundle"]["total_bytes"]

        if base_map:
            b_strip = b_prof["primary"]["stripped_bytes"] if b_prof else None
            b_gz = b_prof["primary"]["gzip_bytes"] if b_prof else None
            b_bun = b_prof["bundle"]["total_bytes"] if b_prof else None
            d_strip, icon = format_delta(b_strip, h_strip, warn_pct=warn_pct, warn_bytes=warn_bytes)
            d_gz, _ = format_delta(b_gz, h_gz, warn_pct=warn_pct, warn_bytes=warn_bytes)
            d_bun, _ = format_delta(b_bun, h_bun, warn_pct=warn_pct, warn_bytes=warn_bytes)
            b_strip_s = format_bytes(b_strip) if b_strip is not None else "—"
            lines.append(
                f"| **{p_disp}** | {art} | {b_strip_s} → **{format_bytes(h_strip)}** "
                f"| {d_strip} | {format_bytes(h_gz)} ({d_gz}) "
                f"| {format_bytes(h_bun)} ({d_bun}) | {icon} |"
            )
        else:
            lines.append(
                f"| **{p_disp}** | {art} | {format_bytes(h_raw)} | **{format_bytes(h_strip)}** "
                f"| {format_bytes(h_gz)} | {format_bytes(h_bun)} |"
            )
    lines.append("")

    # 2. Collapsible Matrix: Foundation Modes & Pruning Comparisons
    lines.append("<details>")
    lines.append("<summary><strong>📊 Foundation Mode & NativeAPI Pruning Matrix (All Platforms)</strong></summary>")
    lines.append("")
    for pid in plat_ids:
        h = head_map[pid]
        b = base_map.get(pid)
        lines.append(f"#### {h['platform']['display_name']}")
        lines.append("")
        # Pick reference profile for "vs Full" savings column if present
        ref_key = next(
            (k for k in ("foundation_full_unpruned", "foundation_full") if k in h["profiles"]),
            None,
        )
        ref_bin = h["profiles"][ref_key]["primary"]["stripped_bytes"] if ref_key else None
        ref_bun = h["profiles"][ref_key]["bundle"]["total_bytes"] if ref_key else None

        if base_map:
            lines.append("| Profile | Artifact | Primary Stripped | Gzip | Staged Bundle | vs Full | Δ vs Base |")
            lines.append("| :--- | :--- | ---: | ---: | ---: | ---: | ---: |")
        else:
            lines.append("| Profile | Artifact | Primary Stripped | Gzip | Staged Bundle | vs Full |")
            lines.append("| :--- | :--- | ---: | ---: | ---: | ---: |")

        for pname, pdata in h["profiles"].items():
            l_strip = pdata["primary"]["stripped_bytes"]
            l_gz = pdata["primary"]["gzip_bytes"]
            l_bun = pdata["bundle"]["total_bytes"]
            if ref_key is None:
                vs_full = "—"
            elif pname == ref_key:
                vs_full = "baseline"
            elif pid == "windows":
                vs_full = format_savings(ref_bun, l_bun) + " (bundle)"
            else:
                vs_full = format_savings(ref_bin, l_strip)

            if base_map:
                b_prof = b["profiles"].get(pname) if b else None
                b_strip = b_prof["primary"]["stripped_bytes"] if b_prof else None
                d_str, icon = format_delta(b_strip, l_strip, warn_pct=warn_pct, warn_bytes=warn_bytes)
                lines.append(
                    f"| `{pname}` ({pdata['label']}) | `{pdata['primary']['file']}` | **{format_bytes(l_strip)}** "
                    f"| {format_bytes(l_gz)} | {format_bytes(l_bun)} | {vs_full} | {icon} {d_str} |"
                )
            else:
                lines.append(
                    f"| `{pname}` ({pdata['label']}) | `{pdata['primary']['file']}` | **{format_bytes(l_strip)}** "
                    f"| {format_bytes(l_gz)} | {format_bytes(l_bun)} | {vs_full} |"
                )
        lines.append("")
    lines.append("</details>")
    lines.append("")

    # 3. Collapsible Bundle Contents Breakdown (Top Files per Platform)
    lines.append("<details>")
    lines.append("<summary><strong>🧩 Staged App Bundle & APK Breakdown (Top Files)</strong></summary>")
    lines.append("")
    for pid in plat_ids:
        h = head_map[pid]
        sum_key = h["platform"].get("summary_profile", "auto")
        prof = h["profiles"].get(sum_key) or next(iter(h["profiles"].values()))
        bun = prof["bundle"]
        top_files = bun.get("top_files", [])
        if not top_files:
            continue
        lines.append(
            f"#### {h['platform']['display_name']} · `{sum_key}` "
            f"({bun['file_count']} files, total {format_bytes(bun['total_bytes'])})"
        )
        if pid == "android":
            lines.append(
                f"Native `.so` payload: **{format_bytes(bun.get('native_so_uncompressed_bytes'))}** uncompressed "
                f"({format_bytes(bun.get('native_so_compressed_bytes'))} compressed) · "
                f"DEX: {format_bytes(bun.get('dex_bytes'))}"
            )
        lines.append("")
        lines.append("| # | File | Size | Share |")
        lines.append("| ---: | :--- | ---: | ---: |")
        denom = bun["total_bytes"] or 1
        for idx, item in enumerate(top_files[:10], start=1):
            share = item["bytes"] / denom * 100.0
            lines.append(f"| {idx} | `{item['rel_path']}` | {format_bytes(item['bytes'])} | {share:.1f}% |")
        lines.append("")
    lines.append("</details>")
    lines.append("")

    # 4. Collapsible Assertions
    if all_assertions:
        lines.append("<details>")
        lines.append(
            f"<summary><strong>🛡️ Foundation Isolation & Size Verification Assertions "
            f"({len(all_assertions) - len(failed_assertions)}/{len(all_assertions)} passed)</strong></summary>"
        )
        lines.append("")
        lines.append("| Status | Check | Details |")
        lines.append("| :---: | :--- | :--- |")
        for a in all_assertions:
            st = "✅" if a.get("passed") else "❌"
            lines.append(f"| {st} | `{a['name']}` | {a['detail']} |")
        lines.append("")
        lines.append("</details>")
        lines.append("")

    md = "\n".join(lines)
    if max_comment_chars and len(md) > max_comment_chars:
        suffix = (
            "\n\n---\n> ℹ️ *Report truncated to fit GitHub PR comment size limit. "
            "See the workflow Job Summary or uploaded `crossswift-size-report` artifact for the complete breakdown.*\n"
        )
        cut = max_comment_chars - len(suffix)
        md = md[:cut].rsplit("\n", 1)[0] + suffix

    summary = {
        "platforms": plat_ids,
        "warnings_count": len(warnings_list),
        "warnings": warnings_list,
        "assertions_total": len(all_assertions),
        "assertions_failed": len(failed_assertions),
        "failed_assertions": failed_assertions,
    }
    return md, summary


def cmd_report(args: argparse.Namespace) -> int:
    head_map = load_measurements(args.head)
    if not head_map:
        raise SystemExit(f"No valid head measurement JSON files found in: {args.head}")
    base_map = load_measurements(args.base) if args.base else {}

    md_full, summary = render_markdown_report(
        head_map,
        base_map,
        marker=args.marker,
        title=args.title,
        warn_pct=args.warn_pct,
        warn_kb=args.warn_kb,
        head_ref=args.head_ref or "",
        base_ref=args.base_ref or "",
    )

    if args.markdown_out:
        p = Path(args.markdown_out)
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(md_full, encoding="utf-8")
        log(f"Wrote full Markdown report to {p} ({len(md_full)} chars)")

    if args.comment_out:
        md_comment, _ = render_markdown_report(
            head_map,
            base_map,
            marker=args.marker,
            title=args.title,
            warn_pct=args.warn_pct,
            warn_kb=args.warn_kb,
            head_ref=args.head_ref or "",
            base_ref=args.base_ref or "",
            max_comment_chars=60000,
        )
        p = Path(args.comment_out)
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(md_comment, encoding="utf-8")
        log(f"Wrote PR comment Markdown to {p} ({len(md_comment)} chars)")

    if args.summary_json:
        p = Path(args.summary_json)
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(json.dumps(summary, indent=2), encoding="utf-8")

    if not args.markdown_out and not args.comment_out:
        print(md_full)

    if summary["assertions_failed"] > 0 and args.fail_on_assertion_error:
        log(f"Failing due to {summary['assertions_failed']} failed assertion(s).")
        return 1
    return 0


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------

def build_parser() -> argparse.ArgumentParser:
    repo_default = str(Path(__file__).resolve().parent.parent)
    parser = argparse.ArgumentParser(description="CrossSwift binary & bundle size check tool")
    sub = parser.add_subparsers(dest="command", required=True)

    m = sub.add_parser("measure", help="Build and measure one CrossSwift platform across profiles")
    m.add_argument("--repo-dir", default=repo_default)
    m.add_argument("--platform", required=True, choices=sorted(PLATFORMS.keys()))
    m.add_argument("--profiles", default="", help="Optional comma-separated profile override")
    m.add_argument("--output", required=True)
    m.add_argument("--ref-label", default="")
    m.add_argument("--work-dir", default="")
    m.add_argument("--keep-work", action="store_true")
    m.add_argument("--fail-on-assertion-error", action="store_true")
    m.set_defaults(func=cmd_measure)

    r = sub.add_parser("report", help="Merge measurement JSONs and generate Markdown diff report")
    r.add_argument("--head", nargs="+", required=True)
    r.add_argument("--base", nargs="*", default=[])
    r.add_argument("--markdown-out", default="")
    r.add_argument("--comment-out", default="")
    r.add_argument("--summary-json", default="")
    r.add_argument("--marker", default="<!-- crossswift-size-report -->")
    r.add_argument("--title", default="Binary & Bundle Size Report (CrossSwift)")
    r.add_argument("--head-ref", default="")
    r.add_argument("--base-ref", default="")
    r.add_argument("--warn-pct", type=float, default=5.0)
    r.add_argument("--warn-kb", type=int, default=50)
    r.add_argument("--fail-on-assertion-error", action="store_true")
    r.set_defaults(func=cmd_report)

    return parser


def main() -> int:
    parser = build_parser()
    args = parser.parse_args()
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())
