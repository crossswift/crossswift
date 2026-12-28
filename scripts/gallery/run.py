"""Build or capture the same unmodified DesktopUIGallery through DazzBuild."""

import argparse
import base64
import json
import os
import re
import shlex
import shutil
import subprocess
from pathlib import Path
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[2]
TOOLS = ROOT / "scripts/gallery"
GALLERY = ROOT / "Examples/DesktopUIGallery"
PAGES = re.findall(
    r"^  case (\w+)$",
    (GALLERY / "DesktopUIGallery/GalleryRootView.swift").read_text(),
    re.MULTILINE,
)
PRODUCT = "../derived/Build/Products/Release/DesktopUIGallery/DesktopUIGallery"


def remote(args, command, log, sync=None):
    flags = ["--sync", "--dir", str(sync)] if sync else []
    cmd = [
        "dazzbuild",
        "host",
        "exec",
        args.host,
        "--cwd",
        args.remote,
        *flags,
        "-T",
        "--timeout",
        "2400",
        "--non-interactive",
        "--json",
        "--",
        command,
    ]
    process = subprocess.run(cmd, capture_output=True, text=True, check=False)
    if log:
        log.write_text(process.stdout + process.stderr)
    if process.returncode:
        raise RuntimeError(process.stderr or process.stdout[-3000:])
    result = json.loads(process.stdout)
    if result["exit_code"] != 0 or result.get("timed_out"):
        raise RuntimeError(result["stderr"] or result["stdout"][-3000:])
    return result["stdout"]


def collect_frames(args, out, states):
    """Fetch small batches without another process startup per artifact."""
    names = [state + suffix for state in states for suffix in (".png", ".json")]
    if any(not re.fullmatch(r"[A-Za-z0-9_-]+\.(png|json)", name) for name in names):
        raise ValueError("Invalid capture filename")
    for start in range(0, len(names), 6):
        batch = names[start : start + 6]
        if args.platform == "windows":
            inputs = ",".join(f"'{name}'" for name in batch)
            command = (
                f'powershell -NoProfile -Command "foreach ($file in @({inputs})) {{'
                "[Convert]::ToBase64String([IO.File]::ReadAllBytes((Resolve-Path $file)))"
                '}"'
            )
        else:
            command = (
                "set -e; for file in "
                + " ".join(batch)
                + '; do base64 -w0 "$file"; echo; done'
            )
        rows = remote(args, command, None).strip().splitlines()
        if len(rows) != len(batch):
            raise ValueError(f"Incomplete capture batch: {batch}")
        for name, encoded in zip(batch, rows):
            data = base64.b64decode(encoded, validate=True)
            if name.endswith(".png"):
                if not data.startswith(b"\x89PNG\r\n\x1a\n") or not data.endswith(
                    b"IEND\xaeB`\x82"
                ):
                    raise ValueError(f"Invalid screenshot for {name}")
            else:
                json.loads(data)
            (out / name).write_bytes(data)


def stage(folder):
    # The normal checkout skips nested Git repositories. Stage both projects
    # together, omitting the Swift package's platform-specific core links.
    for project, paths in {
        ROOT: [
            "Sources",
            "Tests",
            "Package.swift",
            "Examples/DesktopUIGallery",
            "Examples/Counter",
            "Examples/SwiftComposeGallery/Sources",
            "Examples/SwiftArkUIGallery/Sources",
        ],
        ROOT.parent / "nativeapi": [
            "core/include",
            "core/src",
            "core/CMakeLists.txt",
            "core/LICENSE",
            "bindings/swift/Sources",
            "bindings/swift/Tests",
            "bindings/swift/Package.swift",
            "bindings/swift/scripts",
        ],
    }.items():
        for name in paths:
            src = project / name
            dst = folder / ("crossswift" if project == ROOT else "nativeapi") / name
            dst.parent.mkdir(exist_ok=True, parents=True)
            if src.is_dir():
                shutil.copytree(
                    src,
                    dst,
                    symlinks=True,
                    ignore=shutil.ignore_patterns(
                        "xcuserdata",
                        "project.xcworkspace",
                        ".build",
                        "core",
                        ".DS_Store",
                    ),
                )
            else:
                shutil.copy2(src, dst)
    for script in ("build-gallery.sh", "build-gallery.ps1"):
        shutil.copy2(TOOLS / script, folder)


def stage_probe(folder, include_driver):
    for script in (
        "windows.ps1",
        "linux.py",
        "linux_ui.py",
        "gtk_geometry.py",
        "actions.json",
    ):
        shutil.copy2(TOOLS / script, folder)
    if include_driver:
        shutil.copy2(
            ROOT.parent
            / "nativeapi/.agents/skills/gui-test/scripts/windows/winput.ps1",
            folder,
        )


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("platform", choices=["macos", "windows", "linux"])
    parser.add_argument(
        "--active",
        action="store_true",
        help="Capture a separate active macOS window on an idle desktop",
    )
    parser.add_argument("--linux-scale", choices=(1, 2), type=int, default=1)
    parser.add_argument(
        "--extended",
        action="store_true",
        help="Check enabled buttons, switches, checkboxes and picker selections",
    )
    parser.add_argument(
        "--resize",
        action="store_true",
        help="Capture 900×640 and the restored initial size without input",
    )
    parser.add_argument(
        "--pointer-states",
        action="store_true",
        help="Test Automatic or checkbox hover/hold/release on an idle desktop. Moves the real Mac or Windows pointer.",
    )
    parser.add_argument(
        "--pointer-dark",
        action="store_true",
        help="Run the pointer-state check in the dark appearance",
    )
    parser.add_argument("--host")
    parser.add_argument(
        "--xvfb-bin", help="Linux directory containing xvfb-run and Xvfb"
    )
    parser.add_argument(
        "--remote", help="Dedicated absolute DazzBuild staging directory"
    )
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--build", action="store_true")
    parser.add_argument("--pages", choices=PAGES, nargs="+", default=PAGES)
    parser.add_argument(
        "--actions",
        action="store_true",
        help="Run the remote interaction checks. Windows uses the physical mouse on an idle interactive desktop.",
    )
    parser.add_argument(
        "--dark-actions",
        action="store_true",
        help="Run actions after switching to dark. Combine with --extended for the whole sequence.",
    )
    parser.add_argument(
        "--inactive",
        choices=("light", "dark"),
        help="Capture a remote Gallery after verified focus loss. Dark uses a guarded click first.",
    )
    parser.add_argument(
        "--pointer-checked",
        action="store_true",
        help="Press an initially selected checkbox before releasing it to off.",
    )
    parser.add_argument(
        "--pointer-switch",
        action="store_true",
        help="Press the initially off switch instead of a checkbox.",
    )
    args = parser.parse_args()
    if args.pointer_switch and (
        not args.pointer_states or args.pages != ["toggles"] or args.pointer_checked
    ):
        parser.error(
            "--pointer-switch requires --pointer-states --pages toggles without --pointer-checked"
        )
    if args.pointer_checked and (not args.pointer_states or args.pages != ["toggles"]):
        parser.error("--pointer-checked requires --pointer-states --pages toggles")
    if args.inactive and (
        args.platform == "macos"
        or args.active
        or args.actions
        or args.extended
        or args.dark_actions
        or args.resize
        or args.pointer_states
    ):
        parser.error("--inactive requires a separate remote run")
    if args.extended or args.dark_actions:
        args.actions = True
    if args.pointer_dark and not args.pointer_states:
        parser.error("--pointer-dark requires --pointer-states")
    if args.pointer_states:
        if args.pages not in (["buttons"], ["toggles"]) or args.resize or args.actions:
            parser.error(
                "--pointer-states requires --pages buttons or --pages toggles and a separate run"
            )
        if args.platform == "macos" and not args.active:
            parser.error("--pointer-states on macOS requires --active")
    if args.resize and args.actions:
        parser.error("--resize is a separate run from --actions and --extended")
    actions = json.loads((TOOLS / "actions.json").read_text())
    if args.active and args.platform != "macos":
        parser.error("--active applies to macOS only")
    out = args.out.resolve() / ("macos-active" if args.active else args.platform)
    out.mkdir(parents=True, exist_ok=True)
    if args.platform == "macos":
        app = ROOT / ".build/gallery-bin/DesktopUIGallery.app"
        if args.build:
            subprocess.run(
                [
                    "xcodebuild",
                    "-project",
                    GALLERY / "DesktopUIGallery.xcodeproj",
                    "-scheme",
                    "DesktopUIGallery",
                    "-configuration",
                    "Debug",
                    "-derivedDataPath",
                    ROOT / ".build/parity/mac",
                    f"CONFIGURATION_BUILD_DIR={app.parent}",
                    "CODE_SIGNING_ALLOWED=NO",
                    "build",
                ],
                check=True,
            )
        subprocess.run(["swiftc", TOOLS / "mac.swift", "-o", out / "probe"], check=True)
        environment = dict(
            os.environ,
            GALLERY_ACTIVE=str(int(args.active)),
            GALLERY_POINTER_CHECKED=str(int(args.pointer_checked)),
            GALLERY_POINTER_SWITCH=str(int(args.pointer_switch)),
            GALLERY_RESIZE=str(int(args.resize)),
            GALLERY_DARK_ACTIONS=str(int(args.dark_actions)),
        )
        environment.pop("GALLERY_POINTER_DRIVER", None)
        environment["GALLERY_POINTER_DARK"] = str(int(args.pointer_dark))
        if args.pointer_states:
            environment["GALLERY_POINTER_DRIVER"] = str(
                ROOT.parent / "nativeapi/.agents/skills/gui-test/scripts/macos/input"
            )
        for page in args.pages:
            subprocess.run(
                [
                    out / "probe",
                    app,
                    out,
                    page,
                    TOOLS / "actions.json",
                    str(int(args.extended)),
                ],
                check=True,
                timeout=45,
                env=environment,
            )
        return
    if not args.host or not args.remote:
        parser.error("--host and --remote are required on remote targets")
    windows = args.platform == "windows"
    doctor = subprocess.run(
        ["dazzbuild", "-H", args.host, "test", "doctor", "--non-interactive", "--json"],
        capture_output=True,
        text=True,
        check=False,
    )
    (out / "doctor.json").write_text(doctor.stdout + doctor.stderr)
    if not doctor.stdout or doctor.returncode not in (0, 7):
        raise RuntimeError(doctor.stderr or doctor.stdout)
    if args.build:
        with TemporaryDirectory(dir=out) as temp:
            folder = Path(temp)
            stage(folder)
            command = (
                r"powershell -NoProfile -File .\build-gallery.ps1"
                if windows
                else "bash ./build-gallery.sh"
            )
            remote(args, command, out / "build.json", folder)
    args.remote += r"\probe" if windows else f"/probe-{args.linux_scale}x"
    if len(args.pages) == 1:
        args.remote += "-" + args.pages[0]
    if args.inactive:
        args.remote += "-inactive-" + args.inactive
    if args.dark_actions:
        args.remote += "-dark-actions"
    if args.resize:
        args.remote += "-resize"
    if args.pointer_states:
        args.remote += "-pointer-dark" if args.pointer_dark else "-pointer"
    if args.pointer_checked:
        args.remote += "-checked"
    if args.pointer_switch:
        args.remote += "-switch"
    if windows:
        command = (
            r'powershell -NoProfile -Command ".\windows.ps1 -Program ./'
            + PRODUCT.replace("/", "\\")
            + ".exe "
            + (f"-Inactive {args.inactive} " if args.inactive else "")
            + ("-Actions " if args.actions else "")
            + ("-DarkActions " if args.dark_actions else "")
            + ("-Extended " if args.extended else "")
            + ("-Resize " if args.resize else "")
            + ("-PointerStates " if args.pointer_states else "")
            + ("-PointerDark " if args.pointer_dark else "")
            + ("-PointerChecked " if args.pointer_checked else "")
            + ("-PointerSwitch " if args.pointer_switch else "")
            + "-Pages "
            + ",".join(args.pages)
            + '"'
        )
    else:
        prefix = (
            "PATH=" + shlex.quote(args.xvfb_bin) + ":$PATH " if args.xvfb_bin else ""
        )
        command = (
            prefix
            + f"GALLERY_POINTER_SWITCH={int(args.pointer_switch)} "
            + f"GALLERY_POINTER_CHECKED={int(args.pointer_checked)} "
            + f"GALLERY_INACTIVE={args.inactive or ''} "
            + f"GALLERY_DARK_ACTIONS={int(args.dark_actions)} GTK_A11Y=atspi GALLERY_POINTER_DARK={int(args.pointer_dark)} "
            + f"GALLERY_POINTER_STATES={int(args.pointer_states)} GALLERY_RESIZE={int(args.resize)} GALLERY_EXTENDED={int(args.extended)} GALLERY_SCALE={args.linux_scale} GALLERY_TEST_ACTIONS="
            + str(int(args.actions))
            + f" xvfb-run -a -s '-screen 0 {1600 * args.linux_scale}x{1000 * args.linux_scale}x24' dbus-run-session -- python3 linux.py "
            + PRODUCT
            + " "
            + " ".join(args.pages)
        )
    with TemporaryDirectory(dir=out) as temp:
        folder = Path(temp)
        stage_probe(
            folder,
            windows
            and (args.actions or args.pointer_states or args.inactive == "dark"),
        )
        remote(args, command, out / "capture.json", folder)
    states = [page + "-" + (args.inactive or "light") for page in args.pages]
    if args.pointer_states:
        if args.pointer_dark:
            states.append(args.pages[0] + "-dark")
        stem = args.pages[0] + ("-dark-" if args.pointer_dark else "-")
        if args.pointer_checked:
            stem += "checked-"
        if args.pointer_switch:
            stem += "switch-"
        states.extend(stem + name for name in ("hover", "pressed", "released"))
    if args.resize:
        states.extend(
            page + state for page in args.pages for state in ("-compact", "-expanded")
        )
    if args.actions:
        for page in args.pages:
            states.append(page + "-dark")
            if page in ("toggles", "pickers") and not args.extended:
                continue
            if page in actions and not args.dark_actions:
                states.append(page + "-restored")
            steps = actions.get(page, [])
            for i in range(len(steps if args.extended else steps[:3])):
                stem = page + "-dark" if args.dark_actions else page
                states.append(f"{stem}-action-{i + 1}")
    collect_frames(args, out, states)
    manifest = out / "activation.json"
    activation = json.loads(manifest.read_text()) if manifest.is_file() else {}
    activation.update({name: not bool(args.inactive) for name in states})
    manifest.write_text(json.dumps(activation, indent=2))


if __name__ == "__main__":
    main()
