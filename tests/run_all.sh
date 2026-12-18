#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "=============================================="
echo "Running neovim-config-spec Super-* Test Suites"
echo "=============================================="

echo ""
echo "--- [1/2] 10-Plugin Integration & Colorful Cheatsheet Suite ---"
nvim -n --headless -u NONE -c "luafile ${SCRIPT_DIR}/test_super_plugins_spec.lua" -c "qa!"

echo ""
echo "--- [2/2] 10-Plugin UI Performance & Responsiveness Suite ---"
nvim -n --headless -u NONE -c "luafile ${SCRIPT_DIR}/test_ui_performance_spec.lua" -c "qa!"

echo ""
echo "=============================================="
echo "✅ ALL NEOVIM-CONFIG-SPEC TEST SUITES PASSED!"
echo "=============================================="
