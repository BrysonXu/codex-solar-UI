#!/bin/zsh
# Build a movable application with only the runtime assets.
set -eu
source_dir="${0:A:h}"
cd -- "$source_dir/.."
output="${1:-${PWD:h}/releases}"
mkdir -p -- "$output"
destination="$output/ChatGPT + Orbit.app"
if [[ -e "$destination" ]] && [[ "$(/usr/bin/plutil -extract CFBundleIdentifier raw -o - "$destination/Contents/Info.plist" 2>/dev/null)" != local.orbit.chatgpt-launcher ]]; then
  print -u2 "目标位置已有其他应用，已保留：$destination"
  exit 1
fi
staging="$(mktemp -d "$output/.orbit-build.XXXXXXXX")"
app="$staging/ChatGPT + Orbit.app"
resources="$app/Contents/Resources"
theme="$resources/Orbit"
mkdir -p "$app/Contents/MacOS" "$theme"/{media,prism}
/usr/bin/clang -fobjc-arc -arch arm64 -arch x86_64 -mmacosx-version-min=13.0 \
  -O2 -Wall -framework Cocoa macos/main.m -o "$app/Contents/MacOS/Orbit"
cp macos/Info.plist "$app/Contents/"
/usr/bin/sips -s format icns Orbit.ico --out "$resources/Orbit.icns" >/dev/null
cp Orbit.command launch.mjs macos.mjs host.css panel.css \
  planes.js signals.js projection.js instruments.js ignition.js orbit.js "$theme/"
cp media/{Luna,Terra,Sol,Astra}.{mp4,jpg} "$theme/media/"
cp prism/{target-filter.mjs,LICENSE} "$theme/prism/"
cp ../LICENSE ../LICENSE-MODEL README.md "$resources/"
/usr/bin/plutil -lint "$app/Contents/Info.plist"
/usr/bin/codesign --force --sign - --timestamp=none "$app"
/usr/bin/codesign --verify --strict "$app"
if [[ -e "$destination" ]]; then
  mv "$destination" "$staging/previous.app"
fi
mv "$app" "$destination"
if [[ -d "$staging/previous.app" ]]; then
  print "旧版本保存在 $staging/previous.app"
else
  rmdir "$staging"
fi
print "已生成 $destination"
