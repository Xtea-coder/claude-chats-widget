#!/bin/bash
# Собирает приложение для Windows и упаковывает его в build/ClaudeChats-<версия>-windows-<процессор>.zip
# Нужен .NET SDK 10. Работает и на Mac: сама Windows для сборки не нужна.
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(sed -n 's/.*<Version>\(.*\)<\/Version>.*/\1/p' windows/Directory.Build.props)

build() {
  local folder="build/windows-$1" zip="build/ClaudeChats-$version-windows-$1.zip"
  rm -rf "$folder" "$zip"
  # У каждого процессора свои промежуточные файлы, поэтому сборки не мешают друг другу.
  dotnet publish windows/App -c Release -r "win-$1" -o "$folder" --artifacts-path "build/windows-obj-$1" -v quiet
  (cd "$folder" && zip -q "../../$zip" ClaudeChats.exe)
  echo "$zip"
}

build x64 & x64=$!
build arm64 & arm64=$!
wait $x64
wait $arm64
