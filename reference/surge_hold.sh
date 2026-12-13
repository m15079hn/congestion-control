#!/bin/sh
# surge_hold.sh — 取り消しの即時化フラグ（SURGE_HOLD）の作成・解除（参照実装）。
#
# 使い方：
#   surge_hold.sh on  "理由"                フラグを置く（自動解除の対象）
#   surge_hold.sh on-manual "<ISO時刻>" "理由"
#                                           手動ホールドとして置く。その時刻
#                                           （設置から最長2時間で打ち切り）まで
#                                           自動解除されず、非核は全て止まる
#   surge_hold.sh off                       フラグを消す（手作業の解除）
#   surge_hold.sh status                    有無と中身を表示
# 形式： 1行目に置いた時刻、2行目以降に理由。手動ホールドは理由の中に
#   「release: manual until <ISO時刻>」の行を含める（ゲートがこの印を
#   読んで手動扱いにする）。効力はこのファイルが持ち、チャット等の
#   送信は通知に回す（送信自体が混雑で届かないことがあるため）。
# 解除の原則： 通常の（自動解除の対象の）フラグは、見張りが各回で
#   ゲートの autolift を呼び、再開判定の通過で自動で解除する。off は
#   手作業で即時に消したい場合の非常用であり、再開の可否はゲートの
#   resumecheck で判定してから使うこと。
# 置き場： 環境変数 GATE_SURGE_HOLD、無ければ CONGESTION_STATE_DIR、
#   無ければこの台本のあるフォルダの congestion-state/SURGE_HOLD。
# 時刻： 1行目の時刻は CONGESTION_TZ（無ければローカル）で書く記録用である。
#   ゲートの判定は、ファイルの更新時刻（手動ホールドでは初回観測時刻）で
#   行う。on-manual の時刻に時差を付けない時は、ゲートが CONGESTION_TZ の
#   時刻として読む。
set -eu
# 時刻印は CONGESTION_TZ があればそのタイムゾーン、無ければローカルで書く
# （見張り・ゲート・db_marker.sh と同じ決め方）
tzdate() { if [ -n "${CONGESTION_TZ:-}" ]; then TZ="$CONGESTION_TZ" date "$@"; else date "$@"; fi; }
FLAG="${GATE_SURGE_HOLD:-${CONGESTION_STATE_DIR:-$(dirname "$0")/congestion-state}/SURGE_HOLD}"
case "${1:-status}" in
  on)
    mkdir -p "$(dirname "$FLAG")"
    TMP="$FLAG.tmp.$$"
    trap 'rm -f "$TMP"' EXIT
    { tzdate --iso-8601=seconds; printf '%s\n' "${2:-理由の記載なし}"; } > "$TMP" && mv "$TMP" "$FLAG"
    echo "SURGE_HOLD を置いた（自動解除の対象）: $FLAG"
    ;;
  on-manual)
    mkdir -p "$(dirname "$FLAG")"
    TMP="$FLAG.tmp.$$"
    trap 'rm -f "$TMP"' EXIT
    { tzdate --iso-8601=seconds; printf 'release: manual until %s\n' "${2:?手動ホールドの終了時刻（ISO）が必要}"; printf '%s\n' "${3:-理由の記載なし}"; } > "$TMP" && mv "$TMP" "$FLAG"
    echo "SURGE_HOLD を手動ホールドとして置いた（最長2時間で打ち切り）: $FLAG"
    ;;
  off)
    rm -f "$FLAG"
    echo "SURGE_HOLD を解除した（再開の可否は concurrency_gate.py resumecheck で判定すること）"
    ;;
  status)
    if [ -f "$FLAG" ]; then echo "あり:"; cat "$FLAG"; else echo "なし"; fi
    ;;
  *)
    echo "usage: $0 {on \"理由\"|on-manual \"<ISO時刻>\" \"理由\"|off|status}" >&2; exit 2
    ;;
esac
