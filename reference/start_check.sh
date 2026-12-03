#!/usr/bin/env bash
# start_check.sh — 重い定期ジョブの「開始時チェック」（参照実装）。
#
# 位置付け：
#   スケジューラ（cron 等）が直接起動するジョブは、並行実行の集約点（ワーカー
#   起動のラッパー）を通らないため、同時実行ゲート（concurrency_gate.py）の
#   対象外である。本台本は、そうしたジョブの冒頭で混雑の段階と停止フラグを
#   確かめ、「この回を始めてよいか」だけを判定する。スロットは取らず、
#   プロセスを止めることもしない。見送った回は、その回を静かに飛ばすだけで、
#   次の定期の回で改めて判定する（溜めて一斉に再投入しない）。
#
# 判定（先に当たったものが理由になる）：
#   1. 停止フラグ（SURGE_HOLD）または停止スイッチ（GLOBAL_STOP）がある → 見送り
#   2. ブリーフが無い・読めない・level が無い・updated_at が無い・鮮度切れ
#      → 見送り（fail-closed。見張りが止まった時に古い level を信じない）
#   3. level が開始を許す最大（既定1、--heavy の時は0）を超える → 見送り
#   3b. --heavy の時は、ブリーフの load1（signals.s0_load1）が上限
#       （既定はコア数×2）以上でも見送る。load1 が無い・読めない時も
#       見送る（fail-closed）。害は level 1 の窓でも起きるため、重い
#       ジョブは「静かな時だけ始める」側に倒す。
#   4. START_CHECK_GATE が指定されていれば concurrency_gate.py check を呼び、
#      その結果（0=許可／3=拒否）に従う。ゲート自体の異常（0・3以外）は
#      START_CHECK_GATE_ERROR（既定 skip＝見送り）に従う。
#   5. ここまで通れば開始してよい。
#
# 終了コード（concurrency_gate.py の check と同じ約束）：
#   0 = 開始してよい（何も出力しない）
#   3 = この回は見送る（理由を標準出力へ1行出す）
#   2 = 使い方の誤り
#
# 使い方（ジョブの冒頭に置く）：
#   重いジョブ（音声合成・大量生成・バックアップ等）は --heavy を付ける：
#     bash /path/to/start_check.sh --key nightly-report --heavy || exit 0
#   シェルで書いたジョブ：
#     bash /path/to/start_check.sh --key nightly-report || exit 0
#     # 見送り（3）の時はジョブを正常終了扱いで抜ける。以降が本体。
#     # 引数の誤り（2）も同じく抜ける。区別したい時は $? で分岐する。
#   エージェントが実行するジョブ（ジョブ本文の最初の指示として書く）：
#     「最初に bash /path/to/start_check.sh --key <作業キー> を実行し、
#       終了コードが0以外なら、出力された1行だけを記録してこの回を終える。
#       本体の作業・サブエージェントの投入・重いローカル実行は一切始めない。」
#   見送りを失敗として通知しないこと（見送りは停止であって障害ではない）。
#   重いジョブ同士は、本台本とは別に、開始時刻そのものを分散させておくこと
#   （本台本は始めるかどうかを決めるだけで、走っているジョブは止めない）。
#
# 環境変数（パスは絶対パスで渡すこと）：
#   CONGESTION_STATE_DIR    状態フォルダ（既定：台本のあるフォルダの congestion-state）。
#                           START_CHECK_GATE を使う時は、ゲートと同じ状態フォルダを
#                           指すよう、この変数を明示して渡すこと。
#   BRIEF_DIR               ブリーフの置き場（既定：状態フォルダ）
#   START_CHECK_BRIEF       ブリーフ JSON のパス（既定：$BRIEF_DIR/congestion_brief.json）
#   GATE_SURGE_HOLD         停止フラグのパス（既定：状態フォルダの SURGE_HOLD）
#   GATE_STOP_SWITCH        停止スイッチのパス（既定：状態フォルダの GLOBAL_STOP）
#   START_CHECK_MAX_LEVEL   開始を許す最大の level（既定 1。--heavy の時は
#                           この値によらず 0 になる）
#   START_CHECK_HEAVY_LOAD1_MAX
#                           --heavy の時の load1 の上限（既定はコア数×2）
#   START_CHECK_STALE_SEC   ブリーフの鮮度の上限・秒
#                           （既定：GATE_STATE_STALE_SEC、無ければ 600）
#   START_CHECK_GATE        concurrency_gate.py のパス（指定した時だけ check を併用）
#   START_CHECK_GATE_ERROR  ゲート異常時の扱い：skip（既定、見送り）／allow（素通り）。
#                           allow は、導入側が事前に「ゲート異常は素通り」と決めた
#                           場合だけ使う。
#   START_CHECK_PYTHON      Python の実行ファイル（既定 python3）
#
# 前提：Python 3.9 以上（ブリーフの JSON と時刻の読み取りに使う。標準ライブラリのみ）。
# 注意：ゲートの鮮度判定は updated_at が無い状態を通すが、本台本は無い場合も
#   見送る（定期ジョブの開始条件として、より慎重な側に倒す）。
set -u

usage() { echo "usage: $0 [--key <作業キー>] [--heavy]" >&2; exit 2; }

KEY="job"
HEAVY=0
while [ $# -gt 0 ]; do
  case "$1" in
    --key) [ $# -ge 2 ] || usage; KEY="$2"; shift 2 ;;
    --heavy) HEAVY=1; shift ;;
    -h|--help) sed -n '2,/^set -u/p' "$0" | sed '$d'; exit 0 ;;
    *) usage ;;
  esac
done
[ -n "$KEY" ] || usage

HERE="$(cd "$(dirname "$0")" && pwd)"
STATE_DIR="${CONGESTION_STATE_DIR:-$HERE/congestion-state}"
BRIEF="${START_CHECK_BRIEF:-${BRIEF_DIR:-$STATE_DIR}/congestion_brief.json}"
HOLD="${GATE_SURGE_HOLD:-$STATE_DIR/SURGE_HOLD}"
STOP="${GATE_STOP_SWITCH:-$STATE_DIR/GLOBAL_STOP}"
MAX_LEVEL="${START_CHECK_MAX_LEVEL:-1}"
# --heavy の時は level 0 だけを許す（環境変数より引数を優先する）
if [ "$HEAVY" -eq 1 ]; then MAX_LEVEL=0; fi
HEAVY_LOAD1_MAX="${START_CHECK_HEAVY_LOAD1_MAX:-}"
STALE="${START_CHECK_STALE_SEC:-${GATE_STATE_STALE_SEC:-600}}"
PY="${START_CHECK_PYTHON:-python3}"

skip() {
  # 見送りの1行。時刻・作業キー・理由だけを出す。
  echo "start_check: skip key=$KEY at=$(date --iso-8601=seconds 2>/dev/null || date) reason=$1"
  exit 3
}

# 1. 停止フラグ・停止スイッチ（取り消しはローカルのフラグで先に効かせる）
[ -e "$HOLD" ] && skip "停止フラグ（SURGE_HOLD）あり"
[ -e "$STOP" ] && skip "停止スイッチ（GLOBAL_STOP）あり"

# 2〜3・3b. ブリーフの level・鮮度と、--heavy の時の load1（読めない・古い時は fail-closed）
VERDICT="$("$PY" - "$BRIEF" "$STALE" "$MAX_LEVEL" "$HEAVY" "$HEAVY_LOAD1_MAX" 2>/dev/null <<'PYEOF'
import json, os, sys
from datetime import datetime, timezone
path, stale, max_level = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
heavy = sys.argv[4] == "1"
try:
    with open(path, encoding="utf-8") as f:
        b = json.load(f)
except Exception:
    print("SKIP ブリーフが無い・読めない"); sys.exit(0)
lv, upd = b.get("level"), b.get("updated_at")
if not isinstance(lv, int) or isinstance(lv, bool):
    print("SKIP ブリーフに level が無い"); sys.exit(0)
try:
    t = datetime.fromisoformat(upd)
    if t.tzinfo is None:
        t = t.astimezone()  # 時差の無い表記はホストのローカル時刻とみなす
    age = (datetime.now(timezone.utc) - t).total_seconds()
except Exception:
    print("SKIP ブリーフの updated_at が無い・読めない"); sys.exit(0)
if age > stale:
    print("SKIP ブリーフが鮮度切れ（更新から%d秒、見張り停止の疑い）" % int(age)); sys.exit(0)
if lv > max_level:
    print("SKIP level %d（開始を許すのは level %d まで）" % (lv, max_level)); sys.exit(0)
if heavy:
    # 重いジョブは load1 も見る。上限は既定でコア数×2。
    lim_raw = sys.argv[5]
    if lim_raw:
        try:
            lim = float(lim_raw)
        except ValueError:
            print("SKIP load1 の上限の指定が読めない"); sys.exit(0)
    else:
        lim = float((os.cpu_count() or 4) * 2)
    sig = b.get("signals") or {}
    l1 = sig.get("s0_load1")
    if not isinstance(l1, (int, float)) or isinstance(l1, bool):
        print("SKIP ブリーフに load1 が無い（重いジョブは fail-closed）"); sys.exit(0)
    if l1 >= lim:
        print("SKIP load1 %s（重いジョブの上限 %s 以上）" % (l1, lim)); sys.exit(0)
    print("OK level %d load1 %s" % (lv, l1))
else:
    print("OK level %d" % lv)
PYEOF
)" || VERDICT=""
case "$VERDICT" in
  OK*) : ;;
  SKIP*) skip "${VERDICT#SKIP }" ;;
  *) skip "ブリーフの判定ができない（Python の実行に失敗）" ;;
esac

# 4. ゲートが使える環境では check を併用する（スロットは取らない）
if [ -n "${START_CHECK_GATE:-}" ]; then
  "$PY" "$START_CHECK_GATE" check --key "$KEY" >/dev/null 2>&1
  rc=$?
  case "$rc" in
    0) : ;;
    3) skip "同時実行ゲートが拒否（concurrency_gate.py check）" ;;
    *) if [ "${START_CHECK_GATE_ERROR:-skip}" = "allow" ]; then
         :  # 導入側が「ゲート異常は素通り」と事前に決めた場合だけ
       else
         skip "同時実行ゲートの異常（終了コード $rc）"
       fi ;;
  esac
fi

# 5. 開始してよい
exit 0
