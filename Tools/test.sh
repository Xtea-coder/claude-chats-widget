#!/bin/zsh
# Собирает и запускает проверки из Tests/. Настоящие чаты не читает.
set -euo pipefail
cd "${0:A:h}/.."
mkdir -p build
xcrun swiftc -o build/tests Shared/Model.swift App/{CloudChats,Collector,Transcript,HotKey,Shortcut}.swift Tests/main.swift
build/tests
