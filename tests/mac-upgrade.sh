#!/bin/bash
set -euo pipefail
[[ "$RUNNER_ENVIRONMENT" == github-hosted && "$GITHUB_ACTIONS" == true ]]
[[ "$PACKAGE_SHA" =~ ^[a-f0-9]{64}$ ]]
profile="$HOME/Library/Application Support/io.github.stack1245.classicchat"
[[ ! -e "$profile" ]]
work=$(mktemp -d "$RUNNER_TEMP/upgrade.XXXXXXXX")
app="$work/ClassicChat.app"
mkdir "$work/volume"
swiftc tests/mac-frame.swift -o "$work/frame"
for phase in original customized upgraded; do
  version=0.1.0
  if [[ "$phase" == upgraded ]]; then version=1.0.0; fi
  dmg="dist/ClassicChat_${version}_universal.dmg"
  expected="$PACKAGE_SHA"
  if [[ "$version" == 0.1.0 ]]; then
    expected=929d53be28a828c9b093b390a9e3349f04a7f947a24f695d77f40a17538d07bf
  fi
  echo "$expected  $dmg" | shasum -a 256 -c -
  echo "Verified $version $expected"
  hdiutil attach -readonly -nobrowse -mountpoint "$work/volume" "$dmg"
  ditto "$work/volume/ClassicChat.app" "$app"
  hdiutil detach "$work/volume"
  plist="$app/Contents/Info.plist"
  [[ "$(plutil -extract CFBundleShortVersionString raw "$plist")" == "$version" ]]
  [[ "$(plutil -extract CFBundleIdentifier raw "$plist")" == io.github.stack1245.classicchat ]]
  bin="$app/Contents/MacOS/$(plutil -extract CFBundleExecutable raw "$plist")"
  open "$app"
  sleep 10
  pid=$(pgrep -fx "$bin" || pgrep -f "^$bin ")
  [[ "$pid" =~ ^[0-9]+$ ]]
  "$work/frame" "$pid" "$version" > "$work/$phase.frame"
  echo "$phase $(cat "$work/$phase.frame")"
  for attempt in {1..30}; do
    if ! kill -0 "$pid" 2>/dev/null; then break; fi
    sleep 1
  done
  ! kill -0 "$pid" 2>/dev/null || exit 1
  config="$profile/settings.json"
  [[ "$(plutil -extract launcherTarget raw "$config")" == main ]]
  state="$profile/.window-state.json"
  test -s "$state"
  if [[ "$phase" == original ]]; then
    # Derive the display scale from the original saved width (pixels) and frame (points).
    node - "$state" "$work/original.frame" "$config" <<'JS'
const fs = require('node:fs');
const [stateFile, frameFile, configFile] = process.argv.slice(2);
const read = file => JSON.parse(fs.readFileSync(file, 'utf8'));
const state = read(stateFile);
const scale = state.main.width / read(frameFile)[2];
if (![1, 2].includes(scale)) throw Error('Unexpected display scale: ' + scale);
Object.assign(state.main, {x: 52*scale, y: 82*scale, width: 704*scale, height: 426*scale});
fs.writeFileSync(stateFile, JSON.stringify(state));
const prefs = read(configFile);
Object.assign(prefs, {shortcut: 'Ctrl+Alt+F10', shortcutEnabled: false, alwaysOnTop: true});
fs.writeFileSync(configFile, JSON.stringify(prefs));
JS
  elif [[ "$phase" == customized ]]; then
    node -e 'const [x,y,w,h]=JSON.parse(process.argv[1]); if(x!==52 || y!==82 || w!==704 || h<426 || h>480) throw Error("Legacy frame not customized")' "$(cat "$work/customized.frame")"
    [[ "$(plutil -extract shortcut raw "$config")" == Ctrl+Alt+F10 ]]
    cp "$config" "$work/legacy.json"
  else
    cmp "$work/legacy.json" "$config"
    diff -u "$work/customized.frame" "$work/upgraded.frame"
    echo 'PASS customized settings, launcher target and main frame survived DMG upgrade'
  fi
  if [[ "$phase" != upgraded ]]; then mv "$app" "$work/$phase.bundle"; fi
done
