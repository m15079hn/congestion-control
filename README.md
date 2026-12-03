# Congestion Control for Parallel Agents

**A Muse skill for keeping parallel AI agent workloads from overwhelming their host.**
**並行して走るAIエージェントの負荷で、ホストそのものが落ちないようにするための Muse スキル。**

The SKILL.md format is shared with Claude Code and other agent runtimes, so the pack can be used there as well.
SKILL.md形式は Claude Code や他のエージェント基盤とも共通であり、本パックはそちらでも使える。

## What this is

When you run many agents at once — subagents, background jobs, scheduled workers, resident watchers — the problem stops being the amount of work and becomes the number of things running at the same time. Load spikes, memory pressure, and exhausted database connections compound, and eventually the agent itself stops responding. This skill is the operating pattern that prevents that: detect congestion early, throttle intake by stage, and protect the responsiveness of both the host and the agent.

It is not a paper design. The pattern was extracted from an environment that runs this way in production, and the incident that motivated it is replayed in the backtest below, so you can see at which point detection would have fired.

## これは何か

サブエージェント、定期ジョブ、常駐の見張りといった仕組みを重ねていくと、仕事の量そのものよりも「同時に走る数」が問題になる。負荷の跳ね上がり、メモリの圧迫、データベース接続の枯渇が重なると、最後にはエージェント自身が応答を返せなくなる。本スキルは、そうした事故を「起きてから対処する」のではなく、混雑を早い段階で検知し、段階に応じて投入を絞り、ホストとエージェントの応答を守るための運用の型をまとめたものである。

実際にこの型を運用している環境で起きた事故の記録をもとに作られており、机上の設計ではない。事故当日の判定ログを再生するバックテストで、検知がどの時点で働いたかまで検証してある。

## How it works

The system has three parts.

**1. The watcher (signal collection and level judgment).** On a fixed cycle (about three minutes in the reference implementation), the watcher collects host signals — load, free memory, the memory of large resident processes such as a resident browser, failure rates of hooks and jobs, database-exhaustion markers, recovery-action counts — judges the congestion level, and writes a one-page brief. No single signal decides the level; the judgment uses combinations of signals and their persistence.

**2. Staged levels (0–3).** There are four levels: 0 is normal, 1 is light congestion, 2 is strong congestion, and 3 is escalation (the level that needs the operator's own action). Every worker reads this level as the single source of truth. Nobody keeps dispatching on their own judgment that "it is probably still fine".

**3. The concurrency gate (level-linked caps).** Before starting heavy parallel work, the dispatch side asks the gate. As the level rises, the cap for non-core work shrinks, and at level 2 new non-core dispatch stops entirely. Core work — the standing work whose stoppage causes real harm — passes only by matching against a pre-declared core list, never by self-declaration. The gate never kills running work; it only stops work before it starts.

## 仕組み

全体は3つの部品からなる。

**1. 見張り（信号収集と段階判定）**
ホストの信号を一定周期（参照実装では約3分）で集め、混雑の段階を判定して、1枚のブリーフに書き出す。集める信号は、負荷（load）、メモリの空き、常駐ブラウザ等の大きな常駐プロセスのメモリ、フックやジョブの失敗率、データベース枯渇のマーカー、復旧動作の回数などである。単一の信号だけでは段階を決めず、複数の信号の組み合わせと持続で判定する。

**2. 段階（レベル0〜3）**
段階は4つである。レベル0は正常、レベル1は軽い混雑、レベル2は強い混雑、レベル3はエスカレーション（本人の対応が要る水準）。全てのワーカーは、この段階だけを唯一の正として読む。誰かが独自に「まだ大丈夫」と判断して投入を続けることはしない。

**3. 同時実行ゲート（段階連動の上限）**
重い並行作業を始める前に、投入側がゲートへ問い合わせる。段階が上がるほど非核（non-core）の作業の上限は絞られ、レベル2では新規の非核投入は0になる。核（core）の作業（止めると実害が出る定常業務）は、自己申告ではなく、あらかじめ定めた核リストとの照合でだけ通す。ゲートは作業を強制終了しない。あくまで「始める前に止める」ための部品である。

## The operating pattern

- **Surge instructions stay inside the caps.** Even when told to "use everything", the caps themselves do not move. Utilization is maximized inside the caps, scale-up happens in stages with a check at each stage, and the caps and checkpoints are written into every relay instruction.
- **Cancellation takes effect through a local stop flag first.** When the host is congested, a chat message telling workers to stop may itself not arrive or not be processed. Cancellation is therefore a local flag file that workers check on their cycle — it takes effect before any message does.
- **Recovery and resumption have conditions too.** A falling level does not trigger an all-at-once restart. After a period of confirmed stability, work resumes in stages within the caps, and re-enabling temporarily stopped jobs is paired with the recovery-time audit.

## 運用の型

- **増強指示でも上限の内側で回す。** 「枠を使い切れ」という指示があっても、上限そのものは上げない。上限の内側で稼働率を最大にし、増強は段階的に上げて各段で点検する。中継の文面には、上限と点検点を必ず書く。
- **取り消しはローカルの停止フラグで先に効かせる。** チャットのメッセージで止めに行くと、混雑時にはそのメッセージ自体が届かない・処理されないことがある。停止は、ワーカーが周期的に見るローカルファイルのフラグで効かせる。
- **復旧と再開にも条件がある。** 段階が下がったことだけで一斉に再開せず、一定時間の安定を確認してから、上限の範囲で段階的に戻す。一時停止したジョブの再有効化も、復旧時の点検と対にする。

## Backtest: results and limits

Replaying the incident day's recorded load series (three-minute measurements) through the judge: the normal period stayed at level 0 throughout; after the load spike the level rose to 1 (cap 4 → 2) and then to 2 (new non-core dispatch fully stopped). Against the moment the agent's response-generation failure surfaced, detection led by sixty-five minutes at level 1 and fifty-six minutes at level 2. On normal days, across spot samples and a continuous thirty-minute-interval replay, every point judged level 0 — no false positives at level 2 or above.

The limits are stated plainly. What was measured is detection lead time; whether the gate would have prevented the incident was not measured. The thresholds were calibrated on the originating environment's measurements and must be re-derived from your own normal-day distribution. Start in shadow mode — run the watcher and keep reading the brief — before wiring the gate in. Details, including what could not be measured, are in BACKTEST.md.

## バックテストの結果と限界

事故当日の実ログ（3分ごとの負荷実測）を判定器へ再生した結果、平常区間は終始レベル0であり、負荷の跳ね上がりの後にレベル1（上限4→2）、続いてレベル2（新規の非核投入の全停止）へ移った。エージェントの応答生成の失敗が表面化した時刻に対して、レベル1で65分、レベル2で56分のリードタイムがあった。平常日については、サンプリングと30分刻みの連続再生の全点でレベル0であり、レベル2以上の誤判定はなかった。

限界も明記する。測れたのは「検知のリードタイム」までであり、ゲートがあれば事故を防げたかどうかは測れていない。閾値は当方環境の実測で較正したもので、他の環境では平常日の分布から置き直す前提である。導入は、まず影運用（見張りだけを回してブリーフを読み続ける段階）から始めることを勧める。詳細と測れなかった範囲は BACKTEST.md にある。

## Contents

- [SKILL.md](SKILL.md) — the full skill document: design, signals and level judgment, threshold calibration, gate usage and exit codes, rollout procedure, environment variables, operating notes.
- [reference/](reference/) — the reference implementation: `congestion_watch.py` (watcher and brief writer), `concurrency_gate.py` (the gate), plus the marker/stop-flag helpers and example brief/log formats.
- [BACKTEST.md](BACKTEST.md) — the backtest method and results, including what could not be measured.
- [REVIEW.md](REVIEW.md) — the persona review record (first-time adopter, parallel-workload operator, cautious adopter) and what changed in response.

## 収録物

- SKILL.md — スキル文書の正本。設計、信号と段階判定、閾値の較正、ゲートの使い方と終了コード、導入手順、環境変数、運用の注意。
- reference/ — 参照実装。見張り（congestion_watch.py）とゲート（concurrency_gate.py）、マーカーと停止フラグのヘルパー、ブリーフとログの作例。
- BACKTEST.md — バックテストの方法と結果、測れなかった範囲。
- REVIEW.md — ペルソナレビューの記録（初回導入者、並行稼働の運用者、慎重な利用者）と、指摘への反映。

## Using it as a Muse skill

Copy `SKILL.md` (and `reference/` alongside it) into your skills directory — Muse and Claude Code both load skills in this format — and adapt the thresholds to your host; the document explains how to calibrate them from your own normal-day measurements.

Rollout, in outline:

1. Attach the watcher to a resident mechanism (such as a resource guard) so the brief keeps being written.
2. In shadow mode, observe your normal-day signal distribution and calibrate the thresholds to your environment.
3. Wire the gate into the dispatch aggregation points (where subagents are spawned, where heavy jobs start). Keep the core list small at first.
4. Write down each room's and worker's conduct per level (holding new dispatch, temporary-stop candidates, resumption conditions) and publish the stop flag's location with it.

## 導入の手順（概要）

1. 見張りを常駐の仕組み（資源ガード等）に相乗りさせ、ブリーフが出続ける状態を作る。
2. 影運用で平常日の信号の分布を観察し、閾値を自分の環境に合わせて較正する。
3. 投入の集約点（サブエージェントの投入口、重いジョブの起動口）にゲートを接続する。核リストは最初は小さく保つ。
4. 段階に応じた各部屋・各ワーカーの作法（新規投入の見合わせ、一時停止の候補、再開の条件）を文書化し、停止フラグの置き場と併せて周知する。

## Who this is for — and who it is not for

This is for environments that run multiple agents and jobs in parallel on a single host around the clock, and that have experienced the agent's own responsiveness falling over under congestion. If you only use single, one-off conversations, most of these parts are more than you need; the watcher-and-brief idea alone is the part worth taking.

## 向いている環境・向いていない環境

向いているのは、1台のホストの上で複数のエージェントやジョブを常時並行稼働させており、混雑でエージェント自身の応答が落ちる経験がある環境である。逆に、単発の対話だけを使う環境では、本スキルの部品は過剰であり、見張りとブリーフの考え方だけを参考にする程度で十分である。
