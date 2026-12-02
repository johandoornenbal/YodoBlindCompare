#!/usr/bin/env bash
# Optional audio test using a locally built ysfx library.
set -euo pipefail
[[ $# == 2 ]] || { echo "Usage: $0 /path/to/ysfx/source /path/to/ysfx/build" >&2; exit 2; }
source_dir="$1"
build_dir="$2"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
# Add test-only pins exposing the gmem handshake and data. Keep the meter
# equations and gain stage identical to the distributed JSFX.
awk '
  /^@init$/ { print "out_pin:test sequence\nout_pin:test energy\n" }
  { print }
  /^@block$/ { print "gmem[0]=slider2;" }
  END { print "spl2=gmem[1];\nspl3=gmem[16+(max(0,gmem[1]-1)%2048)];" }
' "$root/effects/BlindCompareMeter.jsfx" > "$work/meter-test.jsfx"
"${CXX:-c++}" -std=c++17 -I"$source_dir/include" "$root/tests/meter_check.cpp" \
    "$build_dir/libysfx.a" -pthread -ldl -o "$work/meter-check"
"$work/meter-check" "$work/meter-test.jsfx"
"$work/meter-check" "$work/meter-test.jsfx" mono
