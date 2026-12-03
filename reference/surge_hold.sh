#!/bin/sh
# surge_hold.sh — 取り消しの即時化フラグ（SURGE_HOLD）の作成・解除（参照実装）。
#
# 使い方：
#   surge_hold.sh on  "理由"   フラグを置く（非核の新規投入が全て止まる）
#   surge_hold.sh off          フラグを消す（再開の可否はゲートの resumecheck で判定）
#   surge_hold.sh status       有無と中身を表示
# 形式： 1行目に置いた時刻、2行目以降に理由。効力はこのファイルが持ち、
#   チャット等の送信は通知に回す（送信自体が混雑で届かないことがあるため）。
# 置き場： 環境変数 GATE_SURGE_HOLD、無ければ CONGESTION_STATE_DIR、
#   無ければこの台本のあるフォルダの congestion-state/SURGE_HOLD。
set -eu
FLAG="${GATE_SURGE_HOLD:-${CONGESTION_STATE_DIR:-$(dirname "$0")/congestion-state}/SURGE_HOLD}"
case "${1:-status}" in
  on)
    mkdir -p "$(dirname "$FLAG")"
    { date --iso-8601=seconds; printf '%s\n' "${2:-理由の記載なし}"; } > "$FLAG"
    echo "SURGE_HOLD を置いた: $FLAG"
    ;;
  off)
    rm -f "$FLAG"
    echo "SURGE_HOLD を解除した（再開の可否は concurrency_gate.py resumecheck で判定すること）"
    ;;
  status)
    if [ -f "$FLAG" ]; then echo "あり:"; cat "$FLAG"; else echo "なし"; fi
    ;;
  *)
    echo "usage: $0 {on \"理由\"|off|status}" >&2; exit 2
    ;;
esac
