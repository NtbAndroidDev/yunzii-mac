#!/bin/zsh
# Logic self-tests (no keyboard needed, uses a temp data folder).
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
srcs=(${(f)"$(ls Sources/*.swift | grep -v '/App.swift$')"})
swiftc -swift-version 5 -parse-as-library -o build/selftest "${srcs[@]}" Tests/SelfTest.swift
./build/selftest
