# Congestion Control for Parallel Agents

**An agent skill that keeps parallel AI agent workloads from overwhelming the host they run on.**

**AIエージェントの並行稼働でホストを落とさないためのエージェント向けスキル。**

The SKILL.md format is shared with Claude Code and other agent runtimes, so this skill can be used there as well.

SKILL.md形式は Claude Code や他のエージェント基盤とも共通であり、本スキルはそちらでも使える。

## What this is

When you run many agents at once — subagents, background jobs, scheduled workers, resident watchers — the bottleneck is no longer how much work there is, but how much of it runs at the same time. Load spikes, memory pressure, and exhausted database connections compound, and eventually the agent itself stops responding. This skill is an operating pattern for preventing that: detect congestion early, throttle new work by stage, and protect the responsiveness of both the host and the agent.

This is not a design drawn up in the abstract. The pattern comes from an environment that actually runs this way, and the backtest below replays the incident that motivated it, so you can see when detection would have kicked in.

## これは何か

サブエージェント、定期ジョブ、常駐の見張りといった仕組みを重ねていくと、ボトルネックは仕事の量ではなく、同時に走る仕事の数になる。負荷の跳ね上がり、メモリの圧迫、データベース接続の枯渇が重なると、最後にはエージェント自身が応答を返せなくなる。本スキルは、そうした事故を起きてから対処するのではなく、混雑を早い段階で検知し、段階に応じて新しい仕事の投入を絞ることで、ホストとエージェントの応答を守るための運用の型である。

机上の設計ではない。実際にこの型で運用している環境から取り出したものであり、きっかけになった事故は下記のバックテストで再生し、検知がどの時点で働いたかまで検証してある。

## How it works

The system has three parts.

**1. The watcher (signal collection and level judgment).** On a fixed cycle (about three minutes in the reference implementation), the watcher collects host signals — load, free memory, the memory used by large resident processes such as a resident browser, failure rates of hooks and jobs, database-exhaustion markers, recovery-action counts — assigns a congestion level, and writes a short status brief. No single signal decides the level; it is based on combinations of signals and how long they persist.

**2. Staged levels (0–3).** There are four levels: 0 is normal, 1 is light congestion, 2 is strong congestion, and 3 is escalation, the level at which the operator has to step in. Every worker treats this level as the single source of truth. No worker decides on its own that things are "probably still fine" and keeps dispatching.

**3. The concurrency gate (level-linked caps).** Whoever is about to start heavy parallel work checks with the gate first. As the level rises, the cap for non-core work shrinks, and at level 2 no new non-core work is admitted at all. Core work — recurring work that would cause real harm if stopped — is admitted only if it matches a pre-declared core list, never on the worker's own say-so. The gate never kills work that is already running; it only stops work before it starts.

Work carries two more classifications. A **load class** separates jobs whose compute runs off-box (only a connection is held locally) from local and heavy jobs: the in-box level caps do not stop off-box work; only the provider's published cap applies. A **priority tier** (user-requested work, then deadline-bound deliverables, then background production) orders the queue: while higher-tier work waits, lower tiers do not start, and this ordering also applies while the stop flag is in place — the flag additionally stops only the lowest tier and heavy work, while the level caps always apply. Governance work (incident response, whole-system recovery) passes only when it was **registered in advance by the operator**; a marker string inside a task file never admits anything by itself.

## 仕組み

全体は3つの部品からなる。

**1. 見張り（信号収集と段階判定）**

ホストの信号を一定周期（参照実装では約3分）で集め、混雑の段階を判定して、短い状況報告（ブリーフ）に書き出す。集める信号は、負荷（load）、メモリの空き、常駐ブラウザ等の大きな常駐プロセスのメモリ、フックやジョブの失敗率、基盤枯渇のマーカー（データベース接続の枯渇など、応答生成の失敗を観測した側が置く印）、復旧動作の回数などである。段階は単一の信号では決めず、複数の信号の組み合わせと、その持続で判定する。

**2. 段階（レベル0〜3）**

段階は4段階ある。レベル0は正常、レベル1は軽い混雑、レベル2は強い混雑、レベル3はエスカレーション（運用者の対応が要る水準）である。全てのワーカーは、この段階を唯一の基準として読む。誰かが独自に「まだ大丈夫」と判断して投入を続けることはしない。

**3. 同時実行ゲート（段階連動の上限）**

重い並行作業を始める前に、投入側がゲートへ問い合わせる。段階が上がるほど、非核の作業（non-core）の上限は絞られ、レベル2では新しい投入は一切認められない。核の作業（core。止めると実害が出る定常業務）は、作業側の自己申告では通さず、あらかじめ定めた核リストに載っているものだけを通す。ゲートは実行中の作業を強制終了しない。あくまで「始める前に止める」ための部品である。

作業には、もう2つの区分がある。**負荷の区分**は、計算が箱の外で走る委嘱（箱の側は接続1本だけ）を local・heavy と分け、箱の中の段階では止めず、提供元の上限だけに従わせる。**優先順位の区分**（利用者の随時依頼→期限のある納品物→裏の継続生産）は待ち列の順序を定め、上位の待ちがある間は下位を開始しない。この通し分けは停止フラグの保持中も同じに効く（フラグで追加に止まるのは最下位の区分と heavy だけで、段階の上限は常に効く）。統治系の仕事（事故対応・全体の立て直し）は、運用者が事前に登録したものだけが通り、タスクファイルの中の文字列の印だけで通ることはない。

## The operating pattern

- **Surge instructions stay inside the caps.** Even when told to "use everything", the caps themselves do not move. Utilization is maximized inside the caps, scale-up happens in stages with a check at each stage, and every instruction handed to workers states the caps and the checkpoints.
- **Cancellation works through a local stop flag, not through chat.** When the host is congested, a chat message telling workers to stop may itself not arrive, or not be processed. Cancellation is therefore a local flag file that workers check on their own cycle — it takes effect whether or not any message gets through. The flag is also lifted automatically: on each watcher cycle, once the measured recovery conditions hold (judged without counting the flag itself), the flag is renamed and the lift is recorded, instead of waiting for a human to delete it. A hold a human placed explicitly, marked with an expiry, is exempt from auto-lift and is capped at two hours.
- **Recovery and restart are gated, too.** A falling level does not trigger an all-at-once restart. Once stability has held for a while, work resumes in stages within the caps, and temporarily stopped jobs are re-enabled only as part of the recovery-time audit.

## 運用の型

- **増強指示でも上限の内側で回す。** 「枠を使い切れ」という指示があっても、上限そのものは上げない。上限の内側で稼働率を最大にし、増強は段階的に上げて各段で点検する。ワーカーへ渡す指示には、上限と点検点を必ず書く。
- **取り消しはローカルの停止フラグで先に効かせる。** チャットのメッセージで止めに行くと、混雑時にはそのメッセージ自体が届かない・処理されないことがある。停止は、ワーカーが周期的に見るローカルファイルのフラグで効かせる。解除も仕組みに含める：見張りの各回で、回復の実測条件（フラグ自体を理由に数えない判定）がそろえば、フラグは改名されて記録が残る形で自動で解除される。人が明示して置いたホールド（終了時刻の印つき）は自動解除の対象外とし、最長2時間で打ち切る。
- **復旧と再開にも条件がある。** 段階が下がったことだけで一斉に再開せず、一定時間の安定を確認してから、上限の範囲で段階的に戻す。一時停止したジョブの再有効化は、復旧時の点検の中で行う。

## Backtest: results and limits

Replaying the incident day's recorded load series (measurements every three minutes) through the level judge: the normal period stayed at level 0 throughout; after the load spike, the level rose to 1 (non-core cap: the core count at level 0, half of it at level 1) and then to 2 (new non-core dispatch fully stopped). Measured against the moment the agent's response-generation failure surfaced, detection came 65 minutes earlier at level 1 and 56 minutes earlier at level 2. On normal days, every sampled point and every point of a continuous replay at thirty-minute intervals was judged level 0 — no false positives at level 2 or above.

Its limits: what was measured is the lead time of detection. Whether the gate would have prevented the incident was not measured. The thresholds were calibrated on the originating environment's measurements and must be re-derived from your own normal-day distribution. Start in shadow mode — run only the watcher and keep reading the brief — before wiring the gate in. Details, including what could not be measured, are in BACKTEST.md.

## バックテストの結果と限界

事故当日の実ログ（3分ごとの負荷実測）を判定器に再生した結果、平常区間は終始レベル0であり、負荷の跳ね上がりの後にレベル1（非核の上限：レベル0でコア数、レベル1でその半分）、続いてレベル2（新しい投入の全停止）へ移った。エージェントの応答生成の失敗が表面化した時刻と比べると、レベル1では65分、レベル2では56分早く検知できた。平常日では、サンプリングした時点でも30分刻みの連続再生でも、全てレベル0と判定され、レベル2以上の誤判定はなかった。

限界も明記する。測れたのは検知のリードタイムまでであり、ゲートがあれば事故を防げたかどうかは測れていない。閾値は当方環境の実測で較正したもので、他の環境では平常日の分布から置き直す前提である。導入は、まず影運用（見張りだけを回してブリーフを読み続ける段階）から始めることを勧める。詳細と測れなかった範囲は BACKTEST.md にある。

## Field report and episode record

A report on one day of live operation after the incident, the request we make of agent platforms, and a timeline of the month around the incident are kept in a separate document, [FIELD_REPORT.md](FIELD_REPORT.md), so that this README and SKILL.md stay general. It follows the same policy as BACKTEST.md: dates, clock times and environment-specific values are withheld, and days are given relative to the incident day.

## 実地報告と経緯の記録

事故の後の運用の1日の実地報告、エージェント基盤への要請、事故の前後1か月の経緯は、本 README と SKILL.md を一般的な形に保つため、別文書 [FIELD_REPORT.md](FIELD_REPORT.md) に分けた。BACKTEST.md と同じ方針で、日付・時計の時刻・環境の固有値は伏せ、日付は事故日からの相対で示している。

## Contents

- [SKILL.md](SKILL.md) — the full skill document: design, signals and level judgment, threshold calibration, gate usage and exit codes, rollout procedure, environment variables, operating notes, and an FAQ.
- [reference/](reference/) — the reference implementation: `congestion_watch.py` (watcher and brief writer), `concurrency_gate.py` (the gate), `start_check.sh` (start check for heavy scheduled jobs), `core_keys.example.txt` (core-list template), plus the marker/stop-flag helpers and example brief/log formats.
- [BACKTEST.md](BACKTEST.md) — the backtest method and results, including what could not be measured.
- [REVIEW.md](REVIEW.md) — the persona review record (first-time adopter, parallel-workload operator, cautious adopter) and how each finding was addressed.
- [FIELD_REPORT.md](FIELD_REPORT.md) — a field report on one day of live operation, the request to agent platforms, and the timeline of the month around the incident (relative dates only).

## 収録物

- [SKILL.md](SKILL.md) — スキルの正本文書。設計、信号と段階判定、閾値の較正、ゲートの使い方と終了コード、導入手順、環境変数、運用の注意、よくある問い。
- [reference/](reference/) — 参照実装。見張り（`congestion_watch.py`）とゲート（`concurrency_gate.py`）、重い定期ジョブの開始時チェック（`start_check.sh`）、核リストの雛形（`core_keys.example.txt`）、マーカーと停止フラグのヘルパー、ブリーフとログの作例。
- [BACKTEST.md](BACKTEST.md) — バックテストの方法と結果、測れなかった範囲。
- [REVIEW.md](REVIEW.md) — ペルソナレビューの記録（初回導入者、並行稼働の運用者、慎重な利用者）と、指摘への反映。
- [FIELD_REPORT.md](FIELD_REPORT.md) — 運用の1日の実地報告と基盤側への要請、事故の前後1か月の経緯（日付は相対表記のみ）。

## Where to put the skill folder ／ スキルのフォルダの置き場

Put this folder, named exactly `<name>` (the `name` field; `congestion-control` for this skill), where your agent runtime looks for skills. Several runtimes read `.agents/skills/`; others use their own folder. Check your runtime's documentation; the list below was compiled from vendor documentation as of December 2026 and may change.

| Runtime | Project folder | Personal folder |
|---|---|---|
| Claude Code | `.claude/skills/<name>/` | `~/.claude/skills/<name>/` |
| GitHub Copilot | `.github/skills/<name>/` (`.agents/skills/` and `.claude/skills/` are also read) | `~/.copilot/skills/<name>/` |
| OpenAI Codex | `.agents/skills/<name>/` | `~/.agents/skills/<name>/` |
| Cursor | `.agents/skills/<name>/` or `.cursor/skills/<name>/` | `~/.cursor/skills/<name>/` |

Keep the folder name equal to `<name>`; some runtimes do not load a skill whose folder name differs. A subagent or custom agent may not load the skill unless its own definition names it.

本フォルダは、名前を `<name>`（frontmatter の `name`。本スキルでは `congestion-control`）のままにして、利用するエージェント基盤がスキルを探す場所に置く。`.agents/skills/` を読む基盤が多いが、独自のフォルダを使うものもある。上の表は2026年12月時点の各提供元の文書からまとめたもので、変わりうる。利用する基盤の文書で確かめること。フォルダ名は `<name>` と同じにする（違うと読み込まない基盤がある）。サブエージェントやカスタムエージェントは、その定義でスキルを名指ししないと読み込まないことがある。

## Using it

Copy `SKILL.md` (and `reference/` alongside it) into your skills directory (see the placement table above) and adapt the thresholds to your host; the document explains how to calibrate them from your own normal-day measurements.

Rollout, in outline:

1. Build the watcher into a resident mechanism (such as an existing resource watcher) so that a brief is written every cycle.
2. In shadow mode, observe your normal-day signal distribution and calibrate the thresholds to your environment.
3. Wire the gate into the points where work is dispatched (where subagents are spawned, where heavy jobs start). Keep the core list small at first.
4. Write down, for each level, the rules for every team and worker (holding new dispatch, which jobs are candidates for a temporary stop, resumption conditions), and make sure everyone knows where the stop flag lives.


## 導入の手順（概要）

1. 見張りを常駐の仕組み（既存の資源見張り等）に組み込み、ブリーフが周期ごとに書き出される状態を作る。
2. 影運用で平常日の信号の分布を観察し、閾値を自分の環境に合わせて較正する。
3. 投入の集約点（サブエージェントの投入口、重いジョブの起動口）にゲートを接続する。核リストは最初は小さく保つ。
4. 段階に応じた各チーム・各ワーカーの作法（新規投入の見合わせ、一時停止の候補、再開の条件）を文書化し、停止フラグの置き場と併せて周知する。

## Quick start (smoke test, about five minutes)

Linux only (the watcher reads `/proc`), Python 3.9 or later, GNU `date`. Run from the repository root. Everything is written to a throwaway folder; nothing touches your real state.

```sh
export CONGESTION_STATE_DIR="$(mktemp -d)/state" HOOK_LOG_DIR="$(mktemp -d)"
mkdir -p "$CONGESTION_STATE_DIR"
python3 reference/congestion_watch.py && cat "$CONGESTION_STATE_DIR/congestion_brief.md"
python3 reference/concurrency_gate.py check --key smoke; echo "exit=$?"
sh reference/surge_hold.sh on "smoke test"
python3 reference/concurrency_gate.py check --key smoke --tier 3; echo "exit=$?"
sh reference/surge_hold.sh off
bash reference/start_check.sh --key smoke; echo "exit=$?"
```

Expected on an idle host: the brief shows level 0 and "warming up" (the watcher needs the longest aggregation window of logs — about an hour in the reference implementation — before its level means anything); the first `check` exits 0; with the stop flag in place, a tier-3 `check` exits 3 with the reason in its JSON; `start_check.sh` exits 0. A busy host may legitimately show level 1 or more. This only proves the pieces are wired together. Real use starts with shadow mode (see SKILL.md, "Rollout").

## クイックスタート（動作確認、5分程度）

Linux 専用（見張りが `/proc` を読む）で、Python 3.9 以上と GNU の `date` が要る。リポジトリの最上位で実行する。書き込みは全て使い捨てのフォルダに行い、実運用の状態には触れない。

```sh
export CONGESTION_STATE_DIR="$(mktemp -d)/state" HOOK_LOG_DIR="$(mktemp -d)"
mkdir -p "$CONGESTION_STATE_DIR"
python3 reference/congestion_watch.py && cat "$CONGESTION_STATE_DIR/congestion_brief.md"
python3 reference/concurrency_gate.py check --key smoke; echo "exit=$?"
sh reference/surge_hold.sh on "smoke test"
python3 reference/concurrency_gate.py check --key smoke --tier 3; echo "exit=$?"
sh reference/surge_hold.sh off
bash reference/start_check.sh --key smoke; echo "exit=$?"
```

アイドルのホストでの期待値は次のとおり。ブリーフは level 0 で「温まり中」と出る（見張りの段階が意味を持つまで、最長の集計窓（参照実装では約1時間）分のログが要る）。最初の `check` は終了コード 0 になる。停止フラグを置いた状態では、第3区分の `check` が終了コード 3 になり、理由が JSON に出る。`start_check.sh` は終了コード 0 になる。負荷の高いホストでは、level 1 以上が出ても誤りではない。この手順で確かめられるのは部品のつながりだけである。実際の導入は、影運用から始める（SKILL.md「導入手順」）。

## Who this is for — and who it is not for

This is for environments that run multiple agents and jobs in parallel on a single host around the clock, and that have seen the agent's own responsiveness degrade under congestion. If you only hold single, one-off conversations, most of this is more machinery than you need; the one idea worth borrowing is the watcher and its brief.

## 向いている環境・向いていない環境

向いているのは、1台のホストの上で複数のエージェントやジョブを常時並行稼働させており、混雑でエージェント自身の応答が落ちる経験がある環境である。逆に、単発の対話だけを使う環境では、本スキルの部品は過剰であり、見張りとブリーフの考え方だけを参考にする程度で十分である。
