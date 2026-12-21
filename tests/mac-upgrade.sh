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
for version in 0.1.0 1.0.0; do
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
  "$work/frame" "$pid" "$version" > "$work/$version.frame"
  cat "$work/$version.frame"
  for attempt in {1..30}; do
    if ! kill -0 "$pid" 2>/dev/null; then break; fi
    sleep 1
  done
  ! kill -0 "$pid" 2>/dev/null || exit 1
  config="$profile/settings.json"
  [[ "$(plutil -extract launcherTarget raw "$config")" == main ]]
  test -s "$profile/.window-state.json"
  if [[ "$version" == 0.1.0 ]]; then
    cp "$config" "$work/legacy.json"
    mv "$app" "$work/previous.bundle"
  else
    cmp "$work/legacy.json" "$config"
    diff -u "$work/0.1.0.frame" "$work/1.0.0.frame"
    echo 'PASS original settings, launcher target and main frame survived DMG upgrade'
  fi
done
