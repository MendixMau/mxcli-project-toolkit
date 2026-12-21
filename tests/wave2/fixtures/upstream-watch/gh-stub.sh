#!/usr/bin/env bash
# gh stand-in for tests/wave2/test-upstream-watch.sh. Serves fixture JSON; records writes.
# env: FX (fixture dir), FX_RELEASES, FX_TRACKER (tracker list JSON), FX_CLOSED (issue numbers
# that read as closed), GH_LOG (write log), FX_FAIL_RELEASES=1 (releases call fails).
args="$*"
case "$args" in
  *"/releases?"*) [ "${FX_FAIL_RELEASES:-0}" = 1 ] && { echo "HTTP 502" >&2; exit 1; }; cat "$FX_RELEASES" ;;
  *"mendixlabs/mxcli/issues/"*) n="${args##*/}"; n="${n%% *}"
     case " ${FX_CLOSED:-} " in *" $n "*) sed "s/9001/$n/" "$FX/issue-closed.json" ;; *) sed "s/9002/$n/" "$FX/issue-open.json" ;; esac ;;
  *"/issues?state=all"*) cat "$FX_TRACKER" ;;
  *"/labels"*) echo "label" >> "$GH_LOG" ;;
  *PATCH*|*"/issues "*|*"/issues") echo "WRITE $args" >> "$GH_LOG"; for a in "$@"; do case "$a" in body=@*) f="${a#body=@}"; cp "$f" "$GH_LOG.body";; esac; done; echo "upstream-watch: stub wrote" ;;
  *) echo "stub: unhandled $args" >&2; exit 1 ;;
esac
