#!/bin/zsh
# Собирает универсальное приложение и упаковывает его в build/ClaudeChats-<версия>-macos-universal.zip
set -euo pipefail
cd "${0:A:h}"
rm -rf build
xcodebuild -quiet -project ClaudeChats.xcodeproj -scheme ClaudeChats -configuration Release \
  -derivedDataPath build/derived -destination 'generic/platform=macOS' build
ditto build/derived/Build/Products/Release/ClaudeChats.app build/ClaudeChats.app
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' build/ClaudeChats.app/Contents/Info.plist)
rm -rf build/derived # Иначе macOS запомнит вторую копию приложения.
codesign --verify --deep --strict build/ClaudeChats.app
ditto -c -k --keepParent build/ClaudeChats.app "build/ClaudeChats-$version-macos-universal.zip"
echo "build/ClaudeChats.app"
echo "build/ClaudeChats-$version-macos-universal.zip"
