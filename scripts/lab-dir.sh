#!/usr/bin/env bash
# lab-dir.sh dir|ns|context: print one of the current lab's settings.
# Used by the Makefile, so the per-lab names live in exactly one place.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HERE/lib.sh"

case "${1:-}" in
  dir)     printf '%s\n' "$LAB_DIR" ;;
  ns)      printf '%s\n' "$NS" ;;
  context) printf '%s\n' "$LAB_CONTEXT" ;;
  *)       printf 'usage: %s dir|ns|context\n' "$0" >&2; exit 2 ;;
esac
