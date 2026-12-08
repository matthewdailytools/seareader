#!/bin/bash
set -euo pipefail

project="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$project/../.." && pwd)"
if [[ -z "${SEAREADER_SCRATCH:-}" ]]; then
    exec "$root/scripts/with-scratch.sh" "$project/build-ios.sh" "$@"
fi
work="$(mktemp -d "${TMPDIR:-/tmp}/seareader-ios-device.XXXXXXXX")"
trap 'rm -rf -- "$work"' EXIT

mkdir -p "$work/native/ios"
for directory in Sources Shared ShareExtension Tests UITests; do
    cp -R "$project/$directory" "$work/native/ios/"
done
cp "$project/project.yml" "$work/native/ios/"
ln -s "$root/native/macos" "$work/native/macos"
ln -s "$root/native/SeaReader.Native" "$work/native/SeaReader.Native"
(
    cd "$work/native/ios"
    xcodegen generate
    xcodebuild -project SeaReader.xcodeproj -scheme SeaReader -configuration Release \
        -destination 'generic/platform=iOS' -derivedDataPath "$work/build" \
        ARCHS=arm64 CODE_SIGNING_ALLOWED=NO -quiet build
)

app="$work/build/Build/Products/Release-iphoneos/SeaReader.app"
python3 -B - "$app" "$work" "$root" <<'PY'
import hashlib
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
from zipfile import ZIP_DEFLATED, ZipFile

app, work, root = map(Path, sys.argv[1:])
extension, = (app / "PlugIns").glob("*.appex")
metadata = []
for bundle, package_type in ((app, "APPL"), (extension, "XPC!")):
    with (bundle / "Info.plist").open("rb") as plist:
        info = plistlib.load(plist)
    binary = bundle / info["CFBundleExecutable"]
    arch = subprocess.check_output(["xcrun", "lipo", "-archs", binary], text=True).split()
    build = subprocess.check_output(["xcrun", "vtool", "-show-build", binary], text=True)
    if arch != ["arm64"] or not re.search(r"^\s*platform\s+IOS$", build, re.MULTILINE):
        raise RuntimeError(f"Expected an arm64 iOS device executable for {bundle.name}")
    minimum = re.search(r"^\s*minos\s+(\S+)$", build, re.MULTILINE)
    if (minimum is None or minimum[1] != info["MinimumOSVersion"]
            or info["CFBundlePackageType"] != package_type):
        raise RuntimeError(f"Mismatched executable metadata for {bundle.name}")
    if set(info["UIDeviceFamily"]) != {1, 2} or info["CFBundleSupportedPlatforms"] != ["iPhoneOS"]:
        raise RuntimeError(f"Expected both iPhone and iPad device support in {bundle.name}")
    if (bundle / "embedded.mobileprovision").exists() or (bundle / "_CodeSignature").exists():
        raise RuntimeError(f"Unexpected provisioning or bundle signature in {bundle.name}")
    metadata.append(info)
    print(f"{info['CFBundleIdentifier']} arm64 iOS {minimum[1]}")

application, share = metadata
version = application["CFBundleShortVersionString"]
for key in ("CFBundleShortVersionString", "CFBundleVersion", "MinimumOSVersion"):
    if application[key] != share[key]:
        raise RuntimeError(f"App and share extension disagree on {key}")
if not share["CFBundleIdentifier"].startswith(application["CFBundleIdentifier"] + "."):
    raise RuntimeError("Share extension identifier is outside the application identifier")
share_extension = share["NSExtension"]
if share_extension["NSExtensionPointIdentifier"] != "com.apple.share-services":
    raise RuntimeError("Missing system share extension")
document_types = {
    identifier for document in application["CFBundleDocumentTypes"]
    for identifier in document["LSItemContentTypes"]
}
activation = share_extension["NSExtensionAttributes"]["NSExtensionActivationRule"]
share_types = set(re.findall(r'UTI-CONFORMS-TO\s+"([^"]+)"', activation))
if not document_types or not (document_types | {"public.file-url", "public.json"}) <= share_types:
    raise RuntimeError("Share activation rule does not cover the app's system document types")

for locale in ("zh-Hans", "en", "ja"):
    for bundle in (app, extension):
        strings = plistlib.loads((bundle / f"{locale}.lproj/Localizable.strings").read_bytes())
        if not isinstance(strings, dict) or not strings:
            raise RuntimeError(f"Missing {locale} localizations in {bundle.name}")
    localized_info = plistlib.loads((extension / f"{locale}.lproj/InfoPlist.strings").read_bytes())
    if not localized_info.get("CFBundleDisplayName"):
        raise RuntimeError(f"Missing {locale} system share display name")
print(f"Verified {len(document_types)} document types and three locales on both iPhone and iPad.")

files = sorted(path for path in app.rglob("*") if path.is_file())
packages = (
    (root / "release/ios" / f"SeaReader-iOS-{version}-unsigned.app.zip", ""),
    (root / "release/ios/SeaReader-unsigned.ipa", "Payload/"),
)
expected = {str(path.relative_to(app)): hashlib.sha256(path.read_bytes()).digest() for path in files}
staged = []
try:
    for output, prefix in packages:
        archive = work / output.name
        bundle_prefix = prefix + app.name + "/"
        with ZipFile(archive, "w", ZIP_DEFLATED) as bundle:
            for path in files:
                bundle.write(path, bundle_prefix + str(path.relative_to(app)))
        with ZipFile(archive) as bundle:
            if bundle.testzip() is not None:
                raise RuntimeError(f"Failed ZIP integrity check for {output.name}")
            actual = {
                name.removeprefix(bundle_prefix): hashlib.sha256(bundle.read(name)).digest()
                for name in bundle.namelist()
            }
            if actual != expected:
                raise RuntimeError(f"Packaged payload differs from the build in {output.name}")
        output.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.NamedTemporaryFile(dir=output.parent, prefix=".seareader-", delete=False) as pending:
            pending_path = Path(pending.name)
            staged.append((pending_path, output))
            with archive.open("rb") as source:
                shutil.copyfileobj(source, pending)

    for pending, output in staged:
        pending.replace(output)
        print(f"{hashlib.sha256(output.read_bytes()).hexdigest()}  {output.relative_to(root)}")
finally:
    for pending, _ in staged:
        if pending.exists():
            os.unlink(pending)
print(f"Verified {len(files)} matching files in both unsigned archives, version {version} ({application['CFBundleVersion']}).")
PY
