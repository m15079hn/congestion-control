#!/bin/sh
# db_marker.sh — 基盤枯渇マーカー（S6）を置く最小ヘルパー（参照実装）。
#
# 使い方： db_marker.sh <記録元> [メモ]
#   応答生成の失敗・基盤のタイムアウトを「実際に観測した」時だけ、その場で
#   1回だけ実行する。推測で置かない。再試行のたびに置くと escalate 判定
#   （30分に3回）が歪むため、ループの中で連打しないこと。
# 形式： 状態フォルダの DB_EXHAUSTION_MARKER へ「ISO時刻 記録元 メモ」を
#   1行追記する。24時間より古い行は実行時に掃除する（ファイルは小さいまま）。
# 置き場： 環境変数 MARKER_DB_PATH、無ければ CONGESTION_STATE_DIR、
#   無ければ $XDG_STATE_HOME/congestion-control（未設定時は ~/.local/state/congestion-control）配下の DB_EXHAUSTION_MARKER。
# 時刻： 環境変数 CONGESTION_TZ があればそのタイムゾーン、無ければローカル。
set -eu
_default_state_dir() {
  case "${XDG_STATE_HOME:-}" in
    /*) printf '%s\n' "${XDG_STATE_HOME%/}/congestion-control"; return ;;
  esac
  _home="${HOME:-}"
  if [ -z "$_home" ] && command -v getent >/dev/null 2>&1; then
    _home="$(getent passwd "$(id -u)" 2>/dev/null | cut -d: -f6 || true)"
  fi
  if [ -n "$_home" ]; then
    printf '%s\n' "${_home%/}/.local/state/congestion-control"
  else
    printf '%s\n' "$(dirname "$0")/congestion-state"
  fi
}
STATE_DIR="${CONGESTION_STATE_DIR:-$(_default_state_dir)}"
MARKER="${MARKER_DB_PATH:-$STATE_DIR/DB_EXHAUSTION_MARKER}"
mkdir -p "$(dirname "$MARKER")"
# 時刻印と掃除の切り目は、同じタイムゾーンで作る（片方だけホストの
# 地方時で作ると、行頭の文字列比較で切り目が数時間ずれる）
tzdate() { if [ -n "${CONGESTION_TZ:-}" ]; then TZ="$CONGESTION_TZ" date "$@"; else date "$@"; fi; }
TS=$(tzdate --iso-8601=seconds)
SRC="${1:-unknown}"
MEMO="${2:-}"
# 24時間より古い行の掃除（行頭の ISO 日付で粗く切る。厳密な窓判定は見張り側）
CUTOFF=$(tzdate -d '24 hours ago' +%Y-%m-%dT%H:%M:%S 2>/dev/null || tzdate -v-24H +%Y-%m-%dT%H:%M:%S)
LOCK="$MARKER.lock"
# ロックファイルは symlink を辿らず（O_NOFOLLOW）所有者専用（0600）で
# 開き、開いた fd に対して fchmod と flock を行う（パスを開き直さず、
# リンク先の権限変更・切り詰めを防ぐ）。ロックが取れない・開けない時は
# 失敗で終了し、未排他のまま書き換えない。
if command -v python3 >/dev/null 2>&1; then
  LOCK="$LOCK" TS="$TS" SRC="$SRC" MEMO="$MEMO" CUTOFF="$CUTOFF" MARKER="$MARKER" \
  python3 - <<'PYEOF'
import fcntl, os, stat, sys, tempfile

lock_path = os.environ["LOCK"]
marker_path = os.environ["MARKER"]
ts, src, memo, cutoff = (
    os.environ["TS"], os.environ["SRC"], os.environ["MEMO"], os.environ["CUTOFF"]
)
flags = os.O_CREAT | os.O_RDWR | getattr(os, "O_NOFOLLOW", 0)
fd = os.open(lock_path, flags, 0o600)
try:
    if not stat.S_ISREG(os.fstat(fd).st_mode):
        raise OSError("lock path is not a regular file")
    try:
        os.fchmod(fd, 0o600)
    except OSError:
        if os.fstat(fd).st_mode & 0o077:
            raise
    fcntl.flock(fd, fcntl.LOCK_EX)
    lines = []
    try:
        with open(marker_path, encoding="utf-8") as f:
            lines = f.readlines()
    except FileNotFoundError:
        pass
    lines.append(f"{ts} {src} {memo}\n")
    kept = [ln for ln in lines if (ln.split(None, 1) or [""])[0] >= cutoff]
    parent = os.path.dirname(os.path.abspath(marker_path))
    tfd, tmp = tempfile.mkstemp(prefix=os.path.basename(marker_path) + ".tmp.", dir=parent)
    try:
        with os.fdopen(tfd, "w", encoding="utf-8") as tf:
            tf.writelines(kept)
        os.replace(tmp, marker_path)
    except Exception:
        try:
            os.remove(tmp)
        except OSError:
            pass
        raise
finally:
    os.close(fd)
PYEOF
else
  echo "db_marker: python3 が無いため symlink 安全なロックを取得できず追記しない" >&2
  exit 1
fi
