# Congestion Control for Parallel Agents

**A Muse skill for keeping parallel AI agent workloads from overwhelming their host.** The SKILL.md format is shared with Claude Code and other agent runtimes, so the pack can be used there as well.

When you run many agents at once — subagents, background jobs, scheduled workers — the workload itself can take the host down: load spikes, memory pressure, and eventually the main agent stops responding. This skill is the operating pattern that prevents that. It was extracted from a real production setup and validated by replaying a real incident log.

## What it does

- **Signal-based detection** — a small watcher collects host signals (load, memory pressure, resident browser memory, failure rates, database-exhaustion markers) on a fixed cycle and writes a one-page brief.
- **Staged levels (0–3)** — the signals are judged into four levels: 0 normal, 1 light, 2 strong, 3 escalation. The level is the single source of truth every worker reads.
- **Level-linked concurrency caps** — a gate that dispatch points call before starting heavy parallel work. Caps shrink as the level rises (e.g. 4 → 2 → 0 for non-core work); core work is identified by an explicit core list, never by self-declaration.
- **Surge discipline** — even when told to "use everything", work stays inside the caps, scales up in stages with checks, and a cancellation takes effect immediately through a local stop-flag file — not by hoping a chat message arrives in time.

## Who this is for

Anyone running Muse (or a similar agent runtime) with parallel subagents or background jobs on a single host, who has felt the machine — or the agent itself — slow down or fall over under its own workload.

## Contents

- [SKILL.md](SKILL.md) — the full skill document: design, signals and level judgment, threshold calibration, gate usage and exit codes, rollout procedure, environment variables, operating notes.
- [reference/](reference/) — the reference implementation: `congestion_watch.py` (watcher and brief writer), `concurrency_gate.py` (the gate), plus the marker/stop-flag helpers and example brief/log formats.
- [BACKTEST.md](BACKTEST.md) — replay of the incident: the watcher would have raised level 1 sixty-five minutes and level 2 fifty-six minutes before the failure surfaced, with no level-2 false positives on normal days. Read the stated limits before citing it: it evidences detection lead time, not prevention.
- [REVIEW.md](REVIEW.md) — the persona review record (first-time adopter, parallel-workload operator, cautious adopter) and what changed in response.

## Using it as a Muse skill

Copy `SKILL.md` (and `reference/` alongside it) into your skills directory — Muse and Claude Code both load skills in this format — and adapt the thresholds to your host — the document explains how to calibrate them from your own normal-day measurements. Start in shadow mode: run the watcher and read the brief for a while before wiring the gate into your dispatch points.

## Honest limits

Thresholds are environment-specific and were calibrated in-sample; the gate only governs dispatch points that actually call it; and the backtest demonstrates detection lead time, not that the incident would have been prevented. The skill says all of this in its own text, on purpose.
---

## 日本語の説明

### これは何か

並行して走るAIエージェントの負荷で、ホストそのものが落ちないようにするための Muse スキルである。

サブエージェント、定期ジョブ、常駐の見張りといった仕組みを重ねていくと、仕事の量そのものよりも「同時に走る数」が問題になる。負荷の跳ね上がり、メモリの圧迫、データベース接続の枯渇が重なると、最後にはエージェント自身が応答を返せなくなる。本スキルは、そうした事故を「起きてから対処する」のではなく、混雑を早い段階で検知し、段階に応じて投入を絞り、ホストとエージェントの応答を守るための運用の型をまとめたものである。

実際にこの型を運用している環境で起きた事故の記録をもとに作られており、机上の設計ではない。事故当日の判定ログを再生するバックテストで、検知がどの時点で働いたかまで検証してある。

### 仕組み

全体は3つの部品からなる。

**1. 見張り（信号収集と段階判定）**
ホストの信号を一定周期（参照実装では約3分）で集め、混雑の段階を判定して、1枚のブリーフに書き出す。集める信号は、負荷（load）、メモリの空き、常駐ブラウザ等の大きな常駐プロセスのメモリ、フックやジョブの失敗率、データベース枯渇のマーカー、復旧動作の回数などである。単一の信号だけでは段階を決めず、複数の信号の組み合わせと持続で判定する。

**2. 段階（レベル0〜3）**
段階は4つである。レベル0は正常、レベル1は軽い混雑、レベル2は強い混雑、レベル3はエスカレーション（本人の対応が要る水準）。全てのワーカーは、この段階だけを唯一の正として読む。誰かが独自に「まだ大丈夫」と判断して投入を続けることはしない。

**3. 同時実行ゲート（段階連動の上限）**
重い並行作業を始める前に、投入側がゲートへ問い合わせる。段階が上がるほど非核（non-core）の作業の上限は絞られ、レベル2では新規の非核投入は0になる。核（core）の作業（止めると実害が出る定常業務）は、自己申告ではなく、あらかじめ定めた核リストとの照合でだけ通す。ゲートは作業を強制終了しない。あくまで「始める前に止める」ための部品である。

### 運用の型

- **増強指示でも上限の内側で回す。** 「枠を使い切れ」という指示があっても、上限そのものは上げない。上限の内側で稼働率を最大にし、増強は段階的に上げて各段で点検する。
- **取り消しはローカルの停止フラグで先に効かせる。** チャットのメッセージで止めに行くと、混雑時にはそのメッセージ自体が届かない・処理されないことがある。停止は、ワーカーが周期的に見るローカルファイルのフラグで効かせる。
- **復旧と再開にも条件がある。** 段階が下がったことだけで一斉に再開せず、一定時間の安定を確認してから、上限の範囲で段階的に戻す。一時停止したジョブの再有効化も、復旧時の点検と対にする。

### バックテストの結果と限界

事故当日の実ログ（3分ごとの負荷実測）を判定器へ再生した結果、平常区間は終始レベル0であり、負荷の跳ね上がりの後にレベル1（上限4→2）、続いてレベル2（新規の非核投入の全停止）へ移った。エージェントの応答生成の失敗が表面化した時刻に対して、レベル1で65分、レベル2で56分のリードタイムがあった。平常日については、サンプリングと30分刻みの連続再生の全点でレベル0であり、レベル2以上の誤判定はなかった。

限界も明記する。測れたのは「検知のリードタイム」までであり、ゲートがあれば事故を防げたかどうかは測れていない。閾値は当方環境の実測で較正したもので、他の環境では平常日の分布から置き直す前提である。導入は、まず影運用（見張りだけを回してブリーフを読み続ける段階）から始めることを勧める。詳細と測れなかった範囲は BACKTEST.md にある。

### 導入の手順（概要）

1. 見張りを常駐の仕組み（資源ガード等）に相乗りさせ、ブリーフが出続ける状態を作る。
2. 影運用で平常日の信号の分布を観察し、閾値を自分の環境に合わせて較正する。
3. 投入の集約点（サブエージェントの投入口、重いジョブの起動口）にゲートを接続する。核リストは最初は小さく保つ。
4. 段階に応じた各部屋・各ワーカーの作法（新規投入の見合わせ、一時停止の候補、再開の条件）を文書化し、停止フラグの置き場と併せて周知する。

### 収録物

- SKILL.md — スキル文書の正本。設計、信号と段階判定、閾値の較正、ゲートの使い方と終了コード、導入手順、環境変数、運用の注意。
- reference/ — 参照実装。見張り（congestion_watch.py）とゲート（concurrency_gate.py）、マーカーと停止フラグのヘルパー、ブリーフとログの作例。
- BACKTEST.md — バックテストの方法と結果、測れなかった範囲。
- REVIEW.md — ペルソナレビューの記録（初回導入者、並行稼働の運用者、慎重な利用者）と、指摘への反映。

### 向いている環境・向いていない環境

向いているのは、1台のホストの上で複数のエージェントやジョブを常時並行稼働させており、混雑でエージェント自身の応答が落ちる経験がある環境である。逆に、単発の対話だけを使う環境では、本スキルの部品は過剰であり、見張りとブリーフの考え方だけを参考にする程度で十分である。
