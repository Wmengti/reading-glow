#!/bin/zsh
set -euo pipefail

# This uses the same direct-SDK build path as the working “流量侦探” app.
# It deliberately avoids Swift Package Manager: on this Mac, SwiftPM's manifest
# compiler and the Command Line Tools SDK can disagree on their patch versions.
#
# Each person builds Reading Glow on their own Mac. To preserve macOS
# Accessibility permission across local rebuilds without touching Keychain,
# we create one random local bundle identifier in build/. It is not a secret;
# it only prevents accidental identity collisions between separate local builds.
script_dir="${0:A:h}"
project_dir="${script_dir:h}"
build_dir="${project_dir}/build"
module_cache="${build_dir}/ModuleCache"
app_dir="${project_dir}/dist/Reading Glow.app"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
identity_file="${build_dir}/local-bundle-identifier"
machine_arch="$(uname -m)"

fail() {
  print -u2 -- "Reading Glow: $1"
  exit 1
}

case "$machine_arch" in
  arm64|x86_64) ;;
  *) fail "不支持的 Mac 架构：${machine_arch}" ;;
esac

mkdir -p "$build_dir" "$module_cache" "$app_dir/Contents/MacOS"

if [[ ! -s "$identity_file" ]]; then
  umask 077
  local_suffix="$(uuidgen | tr '[:upper:]' '[:lower:]' | tr -d '-')"
  print -- "com.readingglow.local.${local_suffix}" > "$identity_file"
fi

bundle_identifier="$(<"$identity_file")"
if [[ ! "$bundle_identifier" =~ '^com\.readingglow\.local\.[a-f0-9]{32}$' ]]; then
  fail "本地 App 身份文件格式不正确：${identity_file}"
fi

requirement="designated => identifier \"${bundle_identifier}\""

CLANG_MODULE_CACHE_PATH="$module_cache" swiftc \
  -sdk "$sdk" \
  -target "${machine_arch}-apple-macosx15.0" \
  -module-cache-path "$module_cache" \
  -swift-version 5 \
  -O \
  -parse-as-library \
  "$project_dir/Sources/ReadingGlow/ReadingGlowApp.swift" \
  "$project_dir/Sources/ReadingGlow/GlobalHotKey.swift" \
  "$project_dir/Sources/ReadingGlow/SelectionWatcher.swift" \
  "$project_dir/Sources/ReadingGlow/TranslationController.swift" \
  "$project_dir/Sources/ReadingGlow/OfflineTranslationService.swift" \
  "$project_dir/Sources/ReadingGlow/ResultPanel.swift" \
  -o "$build_dir/ReadingGlow" \
  -framework AppKit \
  -framework ApplicationServices \
  -framework Carbon \
  -framework Combine \
  -framework SwiftUI

cp "$build_dir/ReadingGlow" "$app_dir/Contents/MacOS/ReadingGlow"
cp "$project_dir/Resources/Info.plist" "$app_dir/Contents/Info.plist"
mkdir -p "$app_dir/Contents/Resources"
cp "$project_dir/Resources/offline_translate.py" "$app_dir/Contents/Resources/offline_translate.py"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier ${bundle_identifier}" "$app_dir/Contents/Info.plist"
chmod +x "$app_dir/Contents/MacOS/ReadingGlow"

# Swift may ad-hoc-sign the freshly linked Mach-O. We explicitly replace that
# signature on both the executable and its bundle with the same local designated
# requirement, which remains stable when the source is rebuilt.
codesign --force --sign - --identifier "$bundle_identifier" --requirements "=$requirement" "$app_dir/Contents/MacOS/ReadingGlow" >/dev/null
codesign --force --sign - --identifier "$bundle_identifier" --requirements "=$requirement" "$app_dir" >/dev/null
codesign --verify --strict --verbose=2 "$app_dir" >/dev/null

print -- "本地 App 身份：${bundle_identifier}"
echo "$app_dir"
