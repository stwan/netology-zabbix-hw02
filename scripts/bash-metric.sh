#!/bin/bash
set -eu
case "${1:-}" in
  1) cat "$(dirname "$0")/fio.txt" ;;
  2) date '+%Y-%m-%d' ;;
  *) printf 'Unsupported argument\n'; exit 1 ;;
esac
