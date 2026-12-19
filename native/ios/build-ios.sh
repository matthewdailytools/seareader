#!/bin/bash
set -euo pipefail

project="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$project/../.." && pwd)"
if [[ "${1:-}" != --in-package-scratch ]]; then
    exec "$root/scripts/with-scratch.sh" --publish-in "$root/release/ios" \
        "$project/build-ios.sh" --in-package-scratch "$@"
fi
work="$SEAREADER_SCRATCH"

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
    python3 -B - <<'PYTHON'
import json
from pathlib import Path
import plistlib
import subprocess

application_id = "com.matthewdailytools.seareader"
expected_group = f"group.{application_id}"
for target, bundle_id in (("SeaReader", application_id), ("SeaReaderShare", f"{application_id}.share")):
    rows = json.loads(subprocess.check_output([
        "xcodebuild", "-project", "SeaReader.xcodeproj", "-target", target,
        "-configuration", "Release", "-sdk", "iphoneos", "-showBuildSettings", "-json",
    ]))
    settings, = (row["buildSettings"] for row in rows if row["target"] == target)
    if settings["PRODUCT_BUNDLE_IDENTIFIER"] != bundle_id:
        raise SystemExit(f"{target} must use bundle ID {bundle_id}")
    entitlements = settings.get("CODE_SIGN_ENTITLEMENTS")
    if not entitlements:
        raise SystemExit(f"{target} has no Release device signing entitlements")
    with (Path(settings["SRCROOT"]) / entitlements).open("rb") as source:
        groups = plistlib.load(source).get("com.apple.security.application-groups", [])
    if expected_group not in groups:
        raise SystemExit(f"{target} must declare App Group {expected_group} in {entitlements}")
print(f"Verified {expected_group} on both Release device targets.")
PYTHON
    xcodebuild -project SeaReader.xcodeproj -scheme SeaReader -configuration Release \
        -destination 'generic/platform=iOS' -derivedDataPath "$work/build" \
        ARCHS=arm64 CODE_SIGNING_ALLOWED=NO -quiet build
)

app="$work/build/Build/Products/Release-iphoneos/SeaReader.app"
python3 -B - "$app" "$work" "$root" <<'PY'
import hashlib
from pathlib import Path
import plistlib
import re
import subprocess
import sys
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
    if locale != "zh-Hans":
        account_resource = app / f"{locale}.lproj/MobileCloud.strings"
        account_strings = plistlib.loads(account_resource.read_bytes()) if account_resource.is_file() else {}
        for name in ("使用 WorkOS 登录或注册", "立即同步", "尝试次数过多，请稍后重试。",
                     "云服务暂时不可用。", "云服务请求超时，请重试。"):
            if not account_strings.get(name, "").strip():
                raise RuntimeError(f"Missing {locale} cloud account label: {name}")
print(f"Verified {len(document_types)} document types and three locales on both iPhone and iPad.")

files = sorted(path for path in app.rglob("*") if path.is_file())
packages = (
    (root / "release/ios" / f"SeaReader-iOS-{version}-unsigned.app.zip", ""),
    (root / "release/ios/SeaReader-unsigned.ipa", "Payload/"),
)
expected = {str(path.relative_to(app)): hashlib.sha256(path.read_bytes()).digest() for path in files}
staged = []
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
    archive.chmod(0o600)
    staged.append((archive, output))

for archive, output in staged:
    archive.replace(output)
    print(f"{hashlib.sha256(output.read_bytes()).hexdigest()}  {output.relative_to(root)}")
print(f"Verified {len(files)} matching files in both unsigned archives, version {version} ({application['CFBundleVersion']}).")
PY
