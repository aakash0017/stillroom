#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build/cache
export CLANG_MODULE_CACHE_PATH="$PWD/.build/cache"
xcrun swiftc Colors.swift Hardware.swift Limits.swift Model.swift IslandLayout.swift Daily.swift Tests.swift -o .build/Tests
.build/Tests
