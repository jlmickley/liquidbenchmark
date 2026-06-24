#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/LiquidVisionClassifierTests"
swift run LiquidVisionClassifierUnitTests
