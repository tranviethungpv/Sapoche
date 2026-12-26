#!/usr/bin/env bash
# The release rules a script can hold. release.sh --publish runs all three before it builds anything.
#
#   release_gates.sh cadence <x.y.z> [--early]   Updates go out once a week (each one makes Android users run a Play
#                                                Protect scan): fails when the newest v* tag other than v<x.y.z> is less
#                                                than 7 days old. --early only when the owner said yes to an early release.
#   release_gates.sh tested                      What is published is committed, and every suite of tool/check.sh passed for
#                                                exactly this code, android-device too. The stamps are of the machine
#                                                that ran them (tool/harness/stamps.py, private like check.sh itself).
#   release_gates.sh protocol                    The running Worker must speak at least the protocol of
#                                                server/src/protocol.ts: a protocol change is deployed before the app.
#                                                Prints the two numbers, never the Worker's address.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)

case ${1:-} in
  cadence)
    name=${2:?usage: release_gates.sh cadence <x.y.z> [--early]}
    last=$(git -C "$ROOT" for-each-ref --sort=-creatordate --format='%(refname:short) %(creatordate:unix)' 'refs/tags/v*' |
      awk -v self="v$name" '$1 != self { print; exit }')
    [ -n "$last" ] || exit 0
    days=$(( ($(date +%s) - ${last#* }) / 86400 ))
    if [ "$days" -lt 7 ] && [ "${3:-}" != --early ]; then
      echo "release gate: the last release ${last% *} was $days days ago and updates go out once a week." >&2
      echo "Release early only for a severe bug the owner agreed to ship now; then run again with --early." >&2
      exit 1
    fi
    ;;
  tested)
    stamps=$ROOT/tool/harness/stamps.py
    [ -f "$stamps" ] || { echo "release gate: tool/harness is not here, so nothing shows that this code was tested" >&2; exit 1; }
    python3 "$stamps" release
    ;;
  protocol)
    want=$(sed -nE 's/^export const PROTOCOL_VERSION = ([0-9]+);.*/\1/p' "$ROOT/server/src/protocol.ts")
    url=$(sed -n 's/^sapoche\.serverUrl=//p' "$ROOT/app/android/sapoche.properties")
    [ -n "$want" ] && [ -n "$url" ] || { echo "release gate: cannot read the protocol or the Worker's address" >&2; exit 1; }
    have=$(curl -sf --max-time 20 "${url%/}/health" | sed -nE 's/.*"protocol":([0-9]+).*/\1/p') || true
    [ -n "$have" ] || { echo "release gate: the Worker's /health did not answer with a protocol" >&2; exit 1; }
    if [ "$have" -lt "$want" ]; then
      echo "release gate: the Worker speaks protocol $have, this tree needs $want: deploy the server first (cd server && npm run deploy)" >&2
      exit 1
    fi
    echo "protocol: Worker $have, tree $want"
    ;;
  *) sed -n '2,12p' "$0" >&2; exit 2 ;;
esac
