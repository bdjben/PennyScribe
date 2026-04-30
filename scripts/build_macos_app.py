#!/usr/bin/env python3
import argparse
import hashlib
import os
import plistlib
import shutil
import subprocess
from pathlib import Path

PRODUCT = "PennyScribe"
BUNDLE_ID = "studio.bdjben.pennyscribe"
VERSION = "0.2.1"
DMG_NAME = "PennyScribe-macOS.dmg"
ROOT = Path(__file__).resolve().parents[1]
DIST = ROOT / "dist"
BUILD = ROOT / ".build" / "arm64-apple-macosx" / "release"
ICON = ROOT / "assets" / "PennyScribe.icns"


def run(cmd, **kwargs):
    print("+", " ".join(str(c) for c in cmd))
    subprocess.run(cmd, check=True, **kwargs)


def write_plist(path: Path, data: dict):
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("wb") as f:
        plistlib.dump(data, f)


def build_app(sign_identity: str):
    run(["swift", "build", "-c", "release", "--arch", "arm64"], cwd=ROOT)

    app = DIST / f"{PRODUCT}.app"
    if app.exists():
        shutil.rmtree(app)
    (app / "Contents" / "MacOS").mkdir(parents=True)
    (app / "Contents" / "Resources").mkdir(parents=True)

    shutil.copy2(BUILD / PRODUCT, app / "Contents" / "MacOS" / PRODUCT)
    shutil.copy2(ICON, app / "Contents" / "Resources" / "PennyScribe.icns")

    write_plist(app / "Contents" / "Info.plist", {
        "CFBundleDevelopmentRegion": "en",
        "CFBundleExecutable": PRODUCT,
        "CFBundleIdentifier": BUNDLE_ID,
        "CFBundleInfoDictionaryVersion": "6.0",
        "CFBundleName": PRODUCT,
        "CFBundleDisplayName": PRODUCT,
        "CFBundleIconFile": "PennyScribe.icns",
        "CFBundlePackageType": "APPL",
        "CFBundleShortVersionString": VERSION,
        "CFBundleVersion": VERSION,
        "LSMinimumSystemVersion": "14.0",
        "LSApplicationCategoryType": "public.app-category.productivity",
        "NSHighResolutionCapable": True,
        "NSMicrophoneUsageDescription": "PennyScribe records your microphone so it can include your side of a meeting in the transcript.",
        "NSScreenCaptureUsageDescription": "PennyScribe records Mac system audio, such as audio from Zoom, using ScreenCaptureKit.",
        "NSAppleEventsUsageDescription": "PennyScribe does not automate other apps, but macOS may display this string for system integrations."
    })

    entitlements = DIST / "PennyScribe.entitlements"
    write_plist(entitlements, {
        "com.apple.security.device.audio-input": True,
        "com.apple.security.cs.disable-library-validation": True,
    })

    if sign_identity:
        run([
            "codesign", "--force", "--deep", "--options", "runtime",
            "--entitlements", str(entitlements), "--sign", sign_identity,
            "--timestamp", str(app)
        ])
    else:
        run(["codesign", "--force", "--deep", "--sign", "-", "--timestamp=none", str(app)])

    run(["codesign", "--verify", "--deep", "--strict", "--verbose=4", str(app)])
    return app


def build_dmg(app: Path, sign_identity: str):
    staging = DIST / "dmg-staging"
    dmg = DIST / DMG_NAME
    if staging.exists():
        shutil.rmtree(staging)
    if dmg.exists():
        dmg.unlink()
    staging.mkdir(parents=True)
    shutil.copytree(app, staging / app.name, symlinks=True)
    (staging / "Applications").symlink_to("/Applications")
    (staging / "README.txt").write_text(
        "Drag PennyScribe.app onto Applications.\n\n"
        "First launch may require right-clicking PennyScribe.app and choosing Open.\n"
        "Grant Microphone and Screen & System Audio Recording permissions when macOS asks.\n",
        encoding="utf-8",
    )
    run(["hdiutil", "create", "-volname", PRODUCT, "-srcfolder", str(staging), "-ov", "-format", "UDZO", "-o", str(dmg)])
    if sign_identity:
        run(["codesign", "--force", "--sign", sign_identity, "--timestamp", str(dmg)])
    run(["hdiutil", "verify", str(dmg)])
    checksum = hashlib.sha256(dmg.read_bytes()).hexdigest()
    (DIST / f"{DMG_NAME}.sha256").write_text(f"{checksum}  {DMG_NAME}\n", encoding="utf-8")
    print(f"DMG: {dmg}")
    print(f"SHA256: {checksum}")
    return dmg


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--sign-identity", default=os.environ.get("MEETINGSCRIBE_SIGN_IDENTITY", ""))
    parser.add_argument("--skip-sign", action="store_true")
    args = parser.parse_args()

    DIST.mkdir(exist_ok=True)
    sign_identity = "" if args.skip_sign else args.sign_identity
    app = build_app(sign_identity)
    build_dmg(app, sign_identity)


if __name__ == "__main__":
    main()
