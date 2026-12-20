#!/bin/bash
# Run from the repository root after building both native scanner slices.
set -euo pipefail
builder=${1:-dmgbuild}
scanner_dir=${2:-}

# A failed rebuild must never leave yesterday's installer at the upload path.
if [[ -f .build/Emulsion.dmg ]]; then
    mv .build/Emulsion.dmg .build/Emulsion.previous.dmg
fi
if [[ -z "$scanner_dir" ]]; then
    echo 'Set SCANNER_DIR to the built scanner directory.' >&2
    exit 1
fi
"${3:-make}" universal SCANNER_DIR="$scanner_dir"

verify_app() {
    local app=$1 contents="$1/Contents" executable resource
    codesign --verify --deep --strict --all-architectures "$app"
    # Signing an incremental build can also sign unrelated files left in the bundle.
    local resources=(Info.plist MacOS/Emulsion Helpers/scanimage _CodeSignature/CodeResources
        Resources/Emulsion.icns Resources/Licenses/{Emulsion-MIT,Scanner,SANE-GPL-2.0,libusb-LGPL-2.1}.txt)
    for resource in "${resources[@]}"; do
        test -f "$contents/$resource" && test -s "$contents/$resource" && test ! -L "$contents/$resource" || return 1
    done
    if [[ $(find "$contents" ! -type d | wc -l) -ne ${#resources[@]} ]]; then
        echo 'Unexpected files in Emulsion.app. Rebuild in a clean directory.' >&2
        exit 1
    fi
    cmp <(plutil -extract NSHumanReadableCopyright raw Info.plist && printf '\n' && cat LICENSE) "$contents/Resources/Licenses/Emulsion-MIT.txt"
    test "$(plutil -extract EmulsionBundledScanner raw "$contents/Info.plist")" = true
    test "$(plutil -extract LSRequiresNativeExecution raw "$contents/Info.plist")" = true
    for executable in "$contents/MacOS/Emulsion" "$contents/Helpers/scanimage"; do
        test -x "$executable"
        xcrun lipo "$executable" -verify_arch arm64
        xcrun lipo "$executable" -verify_arch x86_64
        xcrun otool -arch all -L "$executable" | awk '
            /^[[:space:]]/ && $1 !~ /^\/(System\/Library|usr\/lib)\// {
                print "Unexpected runtime dependency: " $1 > "/dev/stderr"
                exit 1
            }'
    done
    env -i PATH=/usr/bin:/bin LC_ALL=C /usr/bin/arch "-$(uname -m)" "$contents/Helpers/scanimage" -V
}

verify_app .build/universal/Emulsion.app
stage=$(mktemp -d "$PWD/.build/installer.XXXXXXXX")
mounted=false
cleanup() {
    if "$mounted"; then
        hdiutil detach "$stage/volume" -quiet || return 1
    fi
    rm -rf "$stage"
}
trap cleanup EXIT
image="$stage/Emulsion.dmg"
"$builder" -s config/dmg.json Emulsion "$image"
hdiutil verify -quiet "$image"
mkdir "$stage/volume"
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$stage/volume" "$image"
mounted=true
test "$(readlink "$stage/volume/Applications")" = /Applications
test -s "$stage/volume/.DS_Store"
test -s "$stage/volume/.background.tiff"
verify_app "$stage/volume/Emulsion.app"
hdiutil detach -quiet "$stage/volume"
mounted=false
mv "$image" .build/Emulsion.dmg
shasum -a 256 .build/Emulsion.dmg
