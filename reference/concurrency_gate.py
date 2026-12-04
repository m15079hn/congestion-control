#!/usr/bin/env python3
# concurrency_gate: 並行度の機械的なゲート（参照実装）。
#
# 位置付け：混雑見張り（congestion_watch）と同じ系統の歯止めであり、別系統は
# 増やさない。サブエージェント投入や外部ワーカーの起動など「非核の並行実行」を
# 始める前に呼び出し側が当たり、混雑の段階ごとの上限を超える新規実行を
# 機械的に止める。
#
# 判定の優先順位（先に当たったものが理由になる）：
#   0. 核の仕事：--core を付け、かつ作業キーが核リスト（状態フォルダの
#      core_keys.txt、1行1キー。末尾に * を付けると前方一致）に載っている
#      場合だけ、核として常に通す。上限の数にも数えず、停止フラグ・停止
#      スイッチでも止めない（止めてはならない基幹の仕事のため）。
#      --core は自己申告に過ぎないため、リストに無いキーの --core は
#      非核として扱う。核リストの雛形は core_keys.example.txt。
#   1. 停止フラグ（状態フォルダの SURGE_HOLD）がある → 非核は全て拒否。
#      取り消しをチャット等の送信に頼らず、ローカルのフラグで先に効かせる
#      ための仕組み。置き方：ファイルを作り、1行目に置いた時刻、2行目以降に
#      理由を書く。解除：ファイルを消す。再開の判断は resumecheck の条件で行う。
#      作成・解除の最小ヘルパーは surge_hold.sh。
#   2. 無人実行の停止スイッチ（状態フォルダの GLOBAL_STOP）がある → 非核は
#      全て拒否（導入側に既存の停止スイッチがあれば、環境変数
#      GATE_STOP_SWITCH でそのパスを指す）。
#   3. 混雑の段階（congestion_state.json の level）ごとの上限：
#      level 0 → コア数、level 1 → 2、level 2 → 0、level 3 → 0。
#      level 3 は全拒否に加えて運用者へのエスカレーションが要る段階であり、
#      拒否された仕事の再開は resumecheck が通るまで行わない（キューの凍結）。
#      状態ファイルが無い・壊れている・鮮度切れ（更新から
#      GATE_STATE_STALE_SEC 秒、既定600秒を超えた）の場合は「段階不明」と
#      して非核を拒否する（fail-closed）。見張りが止まると段階は古くなる
#      ため、鮮度を見ずに古い level を信じ続けないための扱いである。
#
# 使い方：
#   concurrency_gate.py check   --key <作業キー> [--core]
#       判定だけを行う（スロットは取らない）。終了コード 0=許可 / 3=拒否。
#       ただし副作用として、滞留スロットの掃除と判定ログへの記録は行う
#       （読み取り専用ではない）。
#   concurrency_gate.py acquire --key <作業キー> [--core] [--pid <実行本体のPID>]
#       許可ならスロットを取り（gate_slots/ に記録）、0 で返る。拒否なら 3。
#       実行が終わったら release を必ず呼ぶ。--pid には実行本体の PID を
#       渡すこと（既定の親 PID は、ラッパーが即座に抜ける形や常駐プロセス
#       から呼ぶ形では実態とずれる。SKILL.md の使い方を参照）。
#   concurrency_gate.py release --key <作業キー>
#   concurrency_gate.py status
#       現在の段階・上限・使用中スロット・フラグの有無を表示する。
#   concurrency_gate.py resumecheck
#       並行波の再開条件を congestion.log の直近30分で判定する：全ての記録が
#       level <= 1、load5 < 既定の light 閾値、MemAvailable >= 15% で、
#       30分を覆う記録（5件以上）があること。併せて現在の実測も同じ条件で
#       見る。終了コード 0=再開可 / 3=まだ。
#
# 再開の順序について：本ゲートが担うのは上限と再開条件の判定までであり、
# キュー自体は呼び出し側が持つ。再開時の順序付け（区分つき再開：利用者の
# 随時依頼→期限のある納品物→裏の継続生産の順で流し、上位が空になるまで
# 下位は開始しない）の設計は SKILL.md の「再開の優先順位（区分つき再開）」
# にあるが、区分の強制は本実装には含まれておらず、呼び出し側の再投入の
# 段取りとして実装側に残る。
#
# スロットの掃除：PID が死んでいるもの、最大滞留時間（環境変数
# GATE_SLOT_MAX_AGE_SEC、既定6時間）を超えたものは呼び出し時に滞留として
# 除く。除いたキーは判定ログへ action=sweep で残る。最大滞留時間を超える
# 正規の仕事は、分割するか、スロットの時刻を更新する延長の運用が要る
# （SKILL.md の作法）。掃除の対象は自形式（.json で、key と started_at を
# 持つスロットファイル）だけであり、読めないファイルは消さずに無視する。
# スロットのファイル名はキーから直接は作らず、一意な実行 ID を含む形に
# するため、異なるキーが衝突して潰れることはない。同じキーの二重の
# acquire は2件として数える（同一キーの単一実行の保証は、上限管理とは
# 別の作業キーロックの役目であり、本ゲートの範囲外）。
# acquire は排他ロック（gate_slots/.lock への flock）の中で数え直しから
# 書き込みまでを行うため、同時呼び出しで上限を超えることはない。
# 記録：状態フォルダの concurrency_gate.log（JSONL、判定の全件。
# 2000行を超えたら末尾1000行へ切り詰める）。
# 環境変数の一覧は SKILL.md の「環境変数」表を正とする。
# 台本の経路にしか効かない限界は正直に残す：エージェントが道具で直接投げる
# 投入は本ゲートを通らないため、投入の作法（SKILL.md）と、配分見直しの場で
# ブリーフを読む運用で縛る。

import argparse
import fcntl
import hashlib
import json
import os
import sys
import uuid
from datetime import datetime
from zoneinfo import ZoneInfo


def _tz():
    name = os.environ.get("CONGESTION_TZ")
    if name:
        try:
            return ZoneInfo(name)
        except Exception:
            pass
    return datetime.now().astimezone().tzinfo


JST = _tz()  # 変数名は互換のため残すが、実体は導入先のタイムゾーン
HOME = os.path.expanduser("~")
OPS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "congestion-state")
STATE_DIR = os.environ.get("CONGESTION_STATE_DIR", OPS)
CONGESTION_STATE = os.path.join(STATE_DIR, "congestion_state.json")
CONGESTION_LOG = os.path.join(STATE_DIR, "congestion.log")
SURGE_HOLD = os.environ.get("GATE_SURGE_HOLD", os.path.join(STATE_DIR, "SURGE_HOLD"))
STOP_SWITCH = os.environ.get("GATE_STOP_SWITCH", os.path.join(STATE_DIR, "GLOBAL_STOP"))
SLOTS_DIR = os.environ.get("GATE_SLOTS_DIR", os.path.join(STATE_DIR, "gate_slots"))
GATE_LOG = os.environ.get("GATE_LOG", os.path.join(STATE_DIR, "concurrency_gate.log"))
CORE_KEYS_FILE = os.environ.get("GATE_CORE_KEYS", os.path.join(STATE_DIR, "core_keys.txt"))
CORES = max(1, os.cpu_count() or 4)
CAPS = {0: CORES, 1: 2, 2: 0, 3: 0}
STATE_STALE_SEC = int(os.environ.get("GATE_STATE_STALE_SEC", "600"))
SLOT_MAX_AGE_SEC = int(os.environ.get("GATE_SLOT_MAX_AGE_SEC", str(6 * 3600)))


def now_jst():
    return datetime.now(JST)


def log_gate(rec):
    rec = {"ts": now_jst().isoformat(timespec="seconds"), **rec}
    try:
        os.makedirs(os.path.dirname(GATE_LOG), exist_ok=True)
        with open(GATE_LOG, "a", encoding="utf-8") as f:
            f.write(json.dumps(rec, ensure_ascii=False) + "\n")
        with open(GATE_LOG, encoding="utf-8") as f:
            lines = f.readlines()
        if len(lines) > 2000:
            tmp = GATE_LOG + ".tmp"
            with open(tmp, "w", encoding="utf-8") as f:
                f.writelines(lines[-1000:])
            os.replace(tmp, GATE_LOG)
    except OSError:
        pass
    return rec


def congestion_level():
    """(level, 状態の説明) を返す。読めない・鮮度切れの時は level=None。"""
    try:
        with open(CONGESTION_STATE, encoding="utf-8") as f:
            st = json.load(f)
        level = int(st.get("level") or 0)
    except Exception:
        return None, "状態ファイルが読めない"
    upd = st.get("updated_at")
    if upd:
        try:
            age = (now_jst() - datetime.fromisoformat(upd)).total_seconds()
            if age > STATE_STALE_SEC:
                return None, f"状態が鮮度切れ（更新から {int(age)} 秒、見張り停止の疑い）"
        except Exception:
            pass
    return level, "ok"


def is_core_key(key):
    """--core の照合：核リストに載っているキーだけを核として認める。"""
    try:
        with open(CORE_KEYS_FILE, encoding="utf-8") as f:
            entries = [ln.strip() for ln in f if ln.strip() and not ln.startswith("#")]
    except OSError:
        return False
    for e in entries:
        if e.endswith("*"):
            if key.startswith(e[:-1]):
                return True
        elif key == e:
            return True
    return False


def _slot_files():
    if not os.path.isdir(SLOTS_DIR):
        return []
    return [os.path.join(SLOTS_DIR, n) for n in sorted(os.listdir(SLOTS_DIR))
            if n.endswith(".json")]


def _read_slot(path):
    """自形式のスロットだけを読む。読めない・形式が違うファイルは None
    （＝掃除の対象にせず、数えもしない）。"""
    try:
        with open(path, encoding="utf-8") as f:
            slot = json.load(f)
        if not isinstance(slot, dict) or "key" not in slot or "started_at" not in slot:
            return None
        return slot
    except Exception:
        return None


def prune_slots():
    """死んだ PID・最大滞留時間超のスロットを除き、生きているスロット
    一覧を返す。除いたキーは action=sweep で判定ログへ残す。"""
    live = []
    for path in _slot_files():
        slot = _read_slot(path)
        if slot is None:
            continue
        try:
            pid = int(slot.get("pid") or 0)
            started = datetime.fromisoformat(slot["started_at"])
            alive = False
            if pid > 0:
                try:
                    os.kill(pid, 0)
                    alive = True
                except OSError:
                    alive = False
            age = (now_jst() - started).total_seconds()
        except Exception:
            continue
        if alive and age <= SLOT_MAX_AGE_SEC:
            live.append(slot)
            continue
        try:
            os.remove(path)
            log_gate({"action": "sweep", "key": slot.get("key"),
                      "reason": "pid が死んでいるか最大滞留時間を超過"})
        except OSError:
            pass
    return live


def slot_lock():
    """acquire の直列化（数え直し→書き込みを1つの臨界区間にする）。"""
    os.makedirs(SLOTS_DIR, exist_ok=True)
    fd = os.open(os.path.join(SLOTS_DIR, ".lock"), os.O_RDWR | os.O_CREAT, 0o644)
    fcntl.flock(fd, fcntl.LOCK_EX)
    return fd


def evaluate_gate(core, key=""):
    """(許可か, 理由, 段階, 上限, 非核の使用中数) を返す。"""
    level, level_note = congestion_level()
    slots = prune_slots()
    used = sum(1 for s in slots if not s.get("core"))
    if core and is_core_key(key):
        return True, "核リストに載っている核の仕事（常に通す）", level, None, used
    if core and key:
        core = False  # リストに無い --core は自己申告として扱わず非核にする
    if os.path.exists(SURGE_HOLD):
        return False, "SURGE_HOLD が置かれている（取り消し・停止が先に効いている）", level, 0, used
    if os.path.exists(STOP_SWITCH):
        return False, "停止スイッチ（GLOBAL_STOP）がある", level, 0, used
    if level is None:
        return False, f"混雑の段階が不明（{level_note}）。安全側に倒して拒否", level, 0, used
    cap = CAPS.get(level, 0)
    if used >= cap:
        return False, f"混雑 level {level} の非核上限 {cap} に達している（使用中 {used}）", level, cap, used
    return True, f"level {level} の上限 {cap} の内側（使用中 {used}）", level, cap, used


def cmd_check(args):
    ok, reason, level, cap, used = evaluate_gate(args.core, args.key)
    out = {"action": "check", "key": args.key, "core": args.core and is_core_key(args.key), "allow": ok,
           "reason": reason, "level": level, "cap": cap, "noncore_running": used}
    log_gate(out)
    print(json.dumps(out, ensure_ascii=False))
    return 0 if ok else 3


def cmd_acquire(args):
    lock_fd = slot_lock()
    try:
        ok, reason, level, cap, used = evaluate_gate(args.core, args.key)
        eff_core = args.core and is_core_key(args.key)
        out = {"action": "acquire", "key": args.key, "core": eff_core, "allow": ok,
               "reason": reason, "level": level, "cap": cap, "noncore_running": used}
        if ok:
            run_id = uuid.uuid4().hex[:12]
            digest = hashlib.sha256(args.key.encode("utf-8")).hexdigest()[:12]
            fname = f"{digest}-{run_id}.json"
            slot = {"key": args.key, "core": eff_core, "run_id": run_id,
                    "pid": args.pid or os.getppid(),
                    "started_at": now_jst().isoformat(timespec="seconds")}
            tmp = os.path.join(SLOTS_DIR, fname + ".tmp")
            with open(tmp, "w", encoding="utf-8") as f:
                json.dump(slot, f, ensure_ascii=False)
            os.replace(tmp, os.path.join(SLOTS_DIR, fname))
            out["slot"] = fname
    finally:
        fcntl.flock(lock_fd, fcntl.LOCK_UN)
        os.close(lock_fd)
    log_gate(out)
    print(json.dumps(out, ensure_ascii=False))
    return 0 if ok else 3


def cmd_release(args):
    removed = 0
    for path in _slot_files():
        slot = _read_slot(path)
        if slot is not None and slot.get("key") == args.key:
            try:
                os.remove(path)
                removed += 1
            except OSError:
                pass
    out = {"action": "release", "key": args.key, "released": removed > 0, "count": removed}
    log_gate(out)
    print(json.dumps(out, ensure_ascii=False))
    return 0


def cmd_status(args):
    level, level_note = congestion_level()
    slots = prune_slots()
    out = {"level": level, "level_note": level_note,
           "cap": CAPS.get(level) if level is not None else None,
           "surge_hold": os.path.exists(SURGE_HOLD),
           "stop_switch": os.path.exists(STOP_SWITCH),
           "slots": slots,
           "noncore_running": sum(1 for s in slots if not s.get("core"))}
    print(json.dumps(out, ensure_ascii=False, indent=1))
    return 0


def cmd_resumecheck(args):
    """再開条件：level <= 1・load5 < 8・MemAvailable >= 15% が30分続くこと。"""
    at = now_jst()
    reasons = []
    entries = []
    try:
        with open(CONGESTION_LOG, encoding="utf-8") as f:
            for line in f:
                try:
                    rec = json.loads(line)
                    ts = datetime.fromisoformat(rec["ts"])
                except Exception:
                    continue
                if (at - ts).total_seconds() <= 1800:
                    entries.append(rec)
    except OSError:
        entries = []
    if len(entries) < 5:
        reasons.append(f"直近30分の congestion 記録が {len(entries)} 件しかない（5件以上で30分の持続とみなす）")
    else:
        span = (at - datetime.fromisoformat(entries[0]["ts"])).total_seconds()
        if span < 1500:
            reasons.append(f"記録の覆う範囲が {span:.0f} 秒で、30分の持続を確認できない")
        for rec in entries:
            if int(rec.get("level") or 0) > 1:
                reasons.append(f"{rec['ts']} の記録が level {rec.get('level')}（>1）")
                break
        for rec in entries:
            l5 = (rec.get("signals") or {}).get("s0_load5")
            if l5 is None:
                reasons.append(f"{rec['ts']} の記録に load5 が無い（S0 導入前の記録）")
                break
            if l5 >= CORES * 2:
                reasons.append(f"{rec['ts']} の load5 が {l5}（>={CORES * 2}、light の閾値）")
                break
        for rec in entries:
            mp = (rec.get("signals") or {}).get("mem_available_pct")
            if mp is None or mp < 15:
                reasons.append(f"{rec['ts']} の MemAvailable が {mp}%（<15%）")
                break
    # 現在の実測も同じ条件で見る
    try:
        with open("/proc/loadavg") as f:
            cur5 = float(f.read().split()[1])
    except Exception:
        cur5 = None
    if cur5 is None or cur5 >= CORES * 2:
        reasons.append(f"現在の load5 が {cur5}（>={CORES * 2} または不明）")
    try:
        total = avail = None
        with open("/proc/meminfo") as f:
            for line in f:
                if line.startswith("MemTotal:"):
                    total = int(line.split()[1])
                elif line.startswith("MemAvailable:"):
                    avail = int(line.split()[1])
        cur_pct = avail * 100 // total if total and avail is not None else None
    except Exception:
        cur_pct = None
    if cur_pct is None or cur_pct < 15:
        reasons.append(f"現在の MemAvailable が {cur_pct}%（<15%）")
    if os.path.exists(SURGE_HOLD):
        reasons.append("SURGE_HOLD が置かれている（解除が先）")
    if os.path.exists(STOP_SWITCH):
        reasons.append("停止スイッチ（GLOBAL_STOP）がある（再開してもゲートは拒否する）")
    out = {"action": "resumecheck", "resume_ok": not reasons, "reasons": reasons,
           "entries_in_window": len(entries),
           "note": "再開しても同時2本まで、10分ごとの点検つき（SKILL.md の増強時の作法）"}
    log_gate(out)
    print(json.dumps(out, ensure_ascii=False, indent=1))
    return 0 if not reasons else 3


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    for name in ("check", "acquire"):
        p = sub.add_parser(name)
        p.add_argument("--key", required=True)
        p.add_argument("--core", action="store_true")
        if name == "acquire":
            p.add_argument("--pid", type=int, default=None)
    p = sub.add_parser("release")
    p.add_argument("--key", required=True)
    sub.add_parser("status")
    sub.add_parser("resumecheck")
    args = ap.parse_args()
    return {"check": cmd_check, "acquire": cmd_acquire, "release": cmd_release,
            "status": cmd_status, "resumecheck": cmd_resumecheck}[args.cmd](args)


if __name__ == "__main__":
    sys.exit(main())
