#!/bin/zsh
# Рисует картинки для README на двух языках: Tools/render.sh [папка]. По умолчанию docs/.
set -euo pipefail
cd "${0:A:h}/.."
out=${1:-docs}
bundle=build/Render.app/Contents
rm -rf build/Render.app && mkdir -p $bundle/MacOS $bundle/Resources "$out"
cp Widget/Fonts/*.ttf $bundle/Resources/
xcrun xcstringstool compile Shared/Localizable.xcstrings --output-directory $bundle/Resources
plutil -create xml1 $bundle/Info.plist
plutil -insert CFBundleIdentifier -string io.github.xtea-coder.claudechats.render $bundle/Info.plist
plutil -insert CFBundleExecutable -string render $bundle/Info.plist
plutil -insert CFBundleDevelopmentRegion -string en $bundle/Info.plist
xcrun swiftc -o $bundle/MacOS/render Shared/*.swift App/Transcript.swift App/Collector.swift App/PanelView.swift Tools/main.swift
$bundle/MacOS/render "$out" "" -AppleLanguages '(ru)' & runs=($!)
$bundle/MacOS/render "$out" "-en" -AppleLanguages '(en)' & runs+=($!)
$bundle/MacOS/render "$out" "" --panel -AppleLanguages '(ru)' & runs+=($!)
$bundle/MacOS/render "$out" "-en" --panel -AppleLanguages '(en)' & runs+=($!)
# По одному: общий wait не сообщает, что какая-то картинка не нарисовалась.
for run in $runs; do wait $run; done
