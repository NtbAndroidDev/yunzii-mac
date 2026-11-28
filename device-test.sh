#!/bin/bash
# End-to-end test on a USB-connected AL80 (see Tests/DeviceTest.swift for what it changes).
# usage: ./device-test.sh [picture-file]
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
swiftc -swift-version 5 -parse-as-library -o build/devicetest $(ls Sources/*.swift | grep -v /App.swift) Tests/DeviceTest.swift
pkill -x AL80Screen || true
./build/devicetest "$@"
