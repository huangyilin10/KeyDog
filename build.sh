#!/bin/bash
set -euo pipefail

project=$(cd -- "$(dirname -- "$0")" && pwd -P)
app_path=${KEYDOG_APP_PATH:-"$project/KeyDog.app"}
case "$app_path" in
    /*.app) ;;
    *.app) app_path="$PWD/$app_path" ;;
    *) echo "KEYDOG_APP_PATH 需要指向 .app 路径。" >&2; exit 2 ;;
esac
app_name=$(basename "$app_path")
destination=$(dirname "$app_path")
mkdir -p "$destination"

plist="/usr/libexec/PlistBuddy"
minimum_version=$("$plist" -c 'Print :LSMinimumSystemVersion' "$project/Info.plist")
export MACOSX_DEPLOYMENT_TARGET="$minimum_version"
sdk=$(xcrun --sdk macosx --show-sdk-path)
read -r -a architectures <<< "${KEYDOG_ARCHS:-arm64 x86_64}"
if [[ ${#architectures[@]} -eq 0 ]]; then
    echo "KEYDOG_ARCHS 至少需要一个架构。" >&2
    exit 2
fi

build_tmp=$(mktemp -d "${TMPDIR:-/tmp}/keydog.XXXXXX")
publish_tmp=
install_pending=
install_complete=
cleanup() {
    if [[ -z "$install_complete" &&
          ( -n "$install_pending" || -n "$publish_tmp" && -e "$publish_tmp/Previous.app" ) ]]; then
        if [[ -e "$app_path" ]]; then mv "$app_path" "$publish_tmp/Unverified.app"; fi
        if [[ -e "$publish_tmp/Previous.app" ]]; then
            mv "$publish_tmp/Previous.app" "$app_path"
        fi
    fi
    rm -rf "$build_tmp"
    if [[ -n "$publish_tmp" ]]; then rm -rf "$publish_tmp"; fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

verify_bundle() {
    # Check the bits in a clean copy so Finder metadata in a synced folder
    # cannot cause a valid outgoing copy to be rejected.
    local verify_dir
    verify_dir=$(mktemp -d "$build_tmp/verify.XXXXXX")
    cp -RX "$1" "$verify_dir/KeyDog.app" &&
        /usr/bin/codesign --verify --deep --strict "$verify_dir/KeyDog.app"
}

staged_app="$build_tmp/KeyDog.app"
contents="$staged_app/Contents"
resources="$contents/Resources"
mkdir -p "$build_tmp/Sources" "$contents/MacOS" "$resources"
cp -X "$project"/Sources/*.swift "$build_tmp/Sources/"
install -m 644 "$project/Info.plist" "$contents/Info.plist"

binaries=()
for architecture in "${architectures[@]}"; do
    case "$architecture" in
        arm64|x86_64) ;;
        *) echo "不支持的构建架构 $architecture" >&2; exit 2 ;;
    esac
    binary="$build_tmp/KeyDog-$architecture"
    xcrun swiftc -O -whole-module-optimization -sdk "$sdk" -target "$architecture-apple-macosx$minimum_version" \
        -module-cache-path "${KEYDOG_SWIFT_MODULE_CACHE:-$build_tmp/modules}/$architecture" \
        "$build_tmp"/Sources/*.swift -o "$binary"
    binaries+=("$binary")
done
if [[ ${#binaries[@]} -eq 1 ]]; then
    install -m 755 "${binaries[0]}" "$contents/MacOS/KeyDog"
else
    xcrun lipo "${binaries[@]}" -create -output "$contents/MacOS/KeyDog"
    chmod 755 "$contents/MacOS/KeyDog"
fi
xcrun lipo "$contents/MacOS/KeyDog" -verify_arch "${architectures[@]}"

if [[ "${KEYDOG_REGENERATE_RIG:-0}" == 1 ]]; then
    python3 -B "$project/Tools/export-typing.py" "$resources"
else
    rig_assets=${KEYDOG_TYPING_ASSETS:-"$project/Resources/Rig"}
    for layer in idle torso head props deck a-00 p-00; do
        if [[ ! -r "$rig_assets/$layer.png" ]]; then
            echo "缺少角色素材 $rig_assets/$layer.png" >&2
            exit 1
        fi
    done
    install -m 644 "$rig_assets"/*.png "$resources/"
fi
install -m 644 "$project/Resources/AppIcon.icns" "$resources/"
paper_assets="$project/Resources/Paper"
if [[ -f "$paper_assets/paper-play.json" ]]; then
    install -m 644 "$paper_assets/paper-play.json" "$paper_assets"/paper-play-*.png "$resources/"
fi

identity=${KEYDOG_SIGN_IDENTITY:--}
if [[ "$identity" == "-" ]]; then
    /usr/bin/codesign --force --sign - "$staged_app"
else
    /usr/bin/codesign --force --options runtime --timestamp --sign "$identity" "$staged_app"
fi
/usr/bin/codesign --verify --deep --strict "$staged_app"

publish_tmp=$(mktemp -d "$destination/.keydog-build.XXXXXX")
next_app="$publish_tmp/$app_name"
cp -RX "$staged_app" "$next_app"
verify_bundle "$next_app"
if [[ -e "$app_path" ]]; then mv "$app_path" "$publish_tmp/Previous.app"; fi
install_pending=1
mv "$next_app" "$app_path"
verify_bundle "$app_path"
install_complete=1
echo "已生成 $app_path"
