# Congestion Control for Parallel Agents

**A Muse skill that keeps parallel AI agent workloads from overwhelming the host they run on.**

**AIエージェントの並行稼働でホストを落とさないための Muse スキル。**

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

Work carries two more classifications. A **load class** separates jobs whose compute runs off-box (only a connection is held locally) from local and heavy jobs, with its own cap table. A **priority tier** (user-requested work, then deadline-bound deliverables, then background production) orders the queue: while higher-tier work waits, lower tiers do not start, and this ordering also applies while the stop flag is in place — the flag additionally stops only the lowest tier and heavy work, while the level caps always apply. Governance work (incident response, whole-system recovery) passes only when it was **registered in advance by the operator**; a marker string inside a task file never admits anything by itself.

## 仕組み

全体は3つの部品からなる。

**1. 見張り（信号収集と段階判定）**

ホストの信号を一定周期（参照実装では約3分）で集め、混雑の段階を判定して、短い状況報告（ブリーフ）に書き出す。集める信号は、負荷（load）、メモリの空き、常駐ブラウザ等の大きな常駐プロセスのメモリ、フックやジョブの失敗率、データベース枯渇のマーカー、復旧動作の回数などである。段階は単一の信号では決めず、複数の信号の組み合わせと、その持続で判定する。

**2. 段階（レベル0〜3）**

段階は4段階ある。レベル0は正常、レベル1は軽い混雑、レベル2は強い混雑、レベル3はエスカレーション（運用者の対応が要る水準）である。全てのワーカーは、この段階を唯一の基準として読む。誰かが独自に「まだ大丈夫」と判断して投入を続けることはしない。

**3. 同時実行ゲート（段階連動の上限）**

重い並行作業を始める前に、投入側がゲートへ問い合わせる。段階が上がるほど、中核でない作業（non-core）の上限は絞られ、レベル2では新しい投入は一切認められない。中核の作業（core。止めると実害が出る定常業務）は、作業側の自己申告では通さず、あらかじめ定めた中核リストに載っているものだけを通す。ゲートは実行中の作業を強制終了しない。あくまで「始める前に止める」ための部品である。

作業には、もう2つの区分がある。**負荷の区分**は、計算が箱の外で走る委嘱（箱の側は接続1本だけ）を local・heavy と分け、別の上限表に従わせる。**優先順位の区分**（利用者の随時依頼→期限のある納品物→裏の継続生産）は待ち列の順序を定め、上位の待ちがある間は下位を開始しない。この通し分けは停止フラグの保持中も同じに効く（フラグで追加に止まるのは最下位の区分と heavy だけで、段階の上限は常に効く）。統治系の仕事（事故対応・全体の立て直し）は、運用者が事前に登録したものだけが通り、タスクファイルの中の文字列の印だけで通ることはない。

## The operating pattern

- **Surge instructions stay inside the caps.** Even when told to "use everything", the caps themselves do not move. Utilization is maximized inside the caps, scale-up happens in stages with a check at each stage, and every instruction handed to workers states the caps and the checkpoints.
- **Cancellation works through a local stop flag, not through chat.** When the host is congested, a chat message telling workers to stop may itself not arrive, or not be processed. Cancellation is therefore a local flag file that workers check on their own cycle — it takes effect whether or not any message gets through. The flag is also lifted automatically: on each watcher cycle, once the measured recovery conditions hold (judged without counting the flag itself), the flag is renamed and the lift is recorded, instead of waiting for a human to delete it. A hold a human placed explicitly, marked with an expiry, is exempt from auto-lift and is capped at two hours.
- **Recovery and restart are gated, too.** A falling level does not trigger an all-at-once restart. Once stability has held for a while, work resumes in stages within the caps, and temporarily stopped jobs are re-enabled only as part of the recovery-time audit.

## 運用の型

- **増強指示でも上限の内側で回す。** 「枠を使い切れ」という指示があっても、上限そのものは上げない。上限の内側で稼働率を最大にし、増強は段階的に上げて各段で点検する。ワーカーへ渡す指示には、上限と点検点を必ず書く。
- **取り消しはローカルの停止フラグで先に効かせる。** チャットのメッセージで止めに行くと、混雑時にはそのメッセージ自体が届かない・処理されないことがある。停止は、ワーカーが周期的に見るローカルファイルのフラグで効かせる。解除も仕組みに含める：見張りの各回で、回復の実測条件（フラグ自体を理由に数えない判定）がそろえば、フラグは改名されて記録が残る形で自動で解除される。人が明示して置いたホールド（終了時刻の印つき）は自動解除の対象外とし、最長2時間で打ち切る。
- **復旧と再開にも条件がある。** 段階が下がったことだけで一斉に再開せず、一定時間の安定を確認してから、上限の範囲で段階的に戻す。一時停止したジョブの再有効化は、復旧時の点検の中で行う。

## Backtest: results and limits

Replaying the incident day's recorded load series (measurements every three minutes) through the level judge: the normal period stayed at level 0 throughout; after the load spike, the level rose to 1 (non-core cap: number of cores → 2) and then to 2 (new non-core dispatch fully stopped). Measured against the moment the agent's response-generation failure surfaced, detection came 65 minutes earlier at level 1 and 56 minutes earlier at level 2. On normal days, every sampled point and every point of a continuous replay at thirty-minute intervals was judged level 0 — no false positives at level 2 or above.

Its limits: what was measured is the lead time of detection. Whether the gate would have prevented the incident was not measured. The thresholds were calibrated on the originating environment's measurements and must be re-derived from your own normal-day distribution. Start in shadow mode — run only the watcher and keep reading the brief — before wiring the gate in. Details, including what could not be measured, are in BACKTEST.md.

## バックテストの結果と限界

事故当日の実ログ（3分ごとの負荷実測）を判定器に再生した結果、平常区間は終始レベル0であり、負荷の跳ね上がりの後にレベル1（非核の上限：コア数→2）、続いてレベル2（新しい投入の全停止）へ移った。エージェントの応答生成の失敗が表面化した時刻と比べると、レベル1では65分、レベル2では56分早く検知できた。平常日では、サンプリングした時点でも30分刻みの連続再生でも、全てレベル0と判定され、レベル2以上の誤判定はなかった。

限界も明記する。測れたのは検知のリードタイムまでであり、ゲートがあれば事故を防げたかどうかは測れていない。閾値は当方環境の実測で較正したもので、他の環境では平常日の分布から置き直す前提である。導入は、まず影運用（見張りだけを回してブリーフを読み続ける段階）から始めることを勧める。詳細と測れなかった範囲は BACKTEST.md にある。

## Field report: one day of live operation, and a request to agent platforms

The backtest above replays the day this pattern was born. This section reports the following day of live operation (Day F in BACKTEST.md) — the watcher and the gate had been running since the day before, and some of the countermeasures below were added during that day — and states what we are asking of the agent platforms themselves. As in BACKTEST.md, dates, clock times and environment-specific values are withheld, and counts and durations are rounded.

**How the overflow happens.** This environment runs a large number of scheduled agent jobs, hooks that wake an agent when something arrives, jobs that spawn batches of subagents inside themselves, local heavy processing (speech synthesis, bulk server fetches, full backups), and one resident browser shared by many jobs. Each piece is modest on its own. The failure mode is coincidence and feedback: several heavy jobs start in the same minute; everything slows down; slower jobs overlap more; short-cycle watch jobs that normally finish in tens of seconds start taking minutes and pile onto themselves; the scheduler's queue stalls and then releases its backlog in a single burst. At the end of that chain, the platform's own response generation fails or stalls — on the morning below, the operator's messages went unanswered, or were answered minutes late, while the congestion level was still only 1.

**That day's episodes.** The morning peak reached level 3 (BACKTEST.md 1-2): four heavy agent jobs (a morning delivery job of about 24 minutes, a speech-synthesis job of about 20 minutes, a continuous production job whose start had itself been delayed about 40 minutes by queue backlog, and a watch job of about 10 minutes) overlapped within about half an hour, on top of a two-minute-cycle watch whose runs had swollen from 30–60 seconds to several minutes. Alert episodes that day numbered ten in all. In one, seven jobs started in the same second and several then failed, one after about 8 minutes. In another, ordinary patrol and watch jobs were taking up to about 14 minutes a run. In a third, six jobs started simultaneously, the automatic stop flag engaged about two minutes later, and a watch job failed after about 12 minutes. In the evening, after a scheduler stall of about four and a half minutes in which no job started at all, about ten jobs were released in the same second and about half of them failed; the level reached 3 with a new OOM kill, the platform's own daemon restarted in the middle of the window, and the resident browser had grown to dozens of processes and dozens of targets, including several duplicate tabs of the same compose screen. Available memory had been thin all day (10–21% overnight), which is part of the pattern: overflow rarely starts from a healthy baseline.

**What our setup now does, beyond the basic pattern above.** Heavy jobs carry a start check in their own definitions — a heavy job starts only at level 0 with load headroom, and job start times have been spread so that heavy jobs no longer share a minute. When level 2 persists for two samples, the stop flag is set automatically rather than by a human noticing. A once-a-day deliverable that is deferred is not silently dropped: it retries on a short cycle until its deadline. Resumption is priority-tiered — work the operator requested comes first, deadline deliverables second, background production last — with a managed queue, and queued dispatches to other agents are drained in the same tier order. Every alert opens an episode record under an episode ID, with a first report when it opens and a resolution report when it clears; and from that day on, a load-breakdown snapshot is captured at episode time — which jobs and subagents were running and who owned them, what the gate denied or held, the top processes, and the resident browser's memory and tab state. The snapshot exists because of a gap found that day: for the first three episodes, the per-process breakdown could no longer be reconstructed afterwards, because nobody had captured it while it was happening.

**Why this should be built into the platform.** Everything above is user-built scaffolding around signals the platform already has. The routes that actually produce the load — scheduler-launched agent jobs, subagents spawned inside jobs, hook wakes, the shared resident browser, the platform daemon itself — are created by the platform, and from user space they are only partly visible and barely controllable. A user-side gate can only police the dispatch points the user happens to own: during the morning peak, this gate recorded three non-core admissions, all at level 0, and zero denials in the window, because none of the load that mattered passed through it. And the harm that matters most — the assistant's own response generation being cut mid-reply — happens inside the platform, where no user-side tool can protect it. Detection signals, admission control over every launch route, and a protected lane for the operator's own conversation belong where the work is launched. Until they are built in, every operator of a parallel workload re-implements the same scaffolding, with the same blind spots, and the same failure reaching the user anyway. This repository is our implementation, published so that the pattern — and the request — can be read in full.

## 実地報告：運用の1日と、基盤側への要請

上のバックテストは、本スキルが生まれた事故当日の再生である。本節は、その翌日（BACKTEST.md の Day F）の運用の報告と、エージェント基盤そのものへの要請である。見張りとゲートは前日から稼働しており、下記の対策の一部はこの日のうちに加わった。BACKTEST.md と同じく、日付・時計の時刻・環境の固有値は伏せ、件数と所要は概数に丸めた。

**溢れが起きる仕組み。** 当方の環境では、多数の定期のエージェントジョブ、何か届くとエージェントを起こすフック、ジョブの中でサブエージェントのバッチを投入するジョブ、ローカルの重い処理（音声合成、サーバからの一括取得、全体バックアップ）、そして多数のジョブが共有する常駐ブラウザが同時に走っている。個々は軽い。壊れ方は偶然の重なりと自己増幅である。重いジョブが同じ分に複数始まり、全てが遅くなり、遅いほど重なりが増え、通常は数十秒で終わる短周期の見張りまで数分かかるようになって自分自身に積み重なり、スケジューラのキューは滞留した末に滞留分を一気に放出する。その連鎖の末端で、基盤側の応答生成そのものが失敗・停滞する。下記の朝には、混雑レベルがまだ1の段階で、運用者の発言に応答が付かない、あるいは数分遅れて付く事態が起きていた。

**その日のエピソード。** 朝のピークはレベル3へ達した（BACKTEST.md 1-2）。約30分の間に重いエージェントジョブ4本（所要約24分の朝の届けジョブ、所要約20分の音声合成ジョブ、開始自体がキューの滞留で約40分遅れていた継続生産ジョブ、所要約10分の見張りジョブ）が重なり、その下では2分周期の見張りの所要が30〜60秒から数分へ膨らんでいた。発報エピソードは、この日だけで10件に上った。ある件では、7ジョブが同じ秒に開始し、その後複数が失敗した（うち1件は約8分の末の失敗）。別の件では、通常の巡回・見張りジョブの所要が1回約14分に達していた。さらに別の件では、6ジョブが同時に開始し、その約2分後に停止フラグが自動設置され、見張りジョブ1件が約12分の末に失敗した。夕方の件では、ジョブ開始が約4分半途絶えるスケジューラ側の滞留の後、10件前後のジョブが同じ秒に放出されてその半数ほどが失敗し、レベル3（新規のOOM kill 1件を伴う）に達した。窓の最中には基盤側のデーモン自体が再起動し、常駐ブラウザは数十のプロセスと数十のターゲットを抱えて肥大し、同一の作成画面のタブが複数重複していた。空きメモリは深夜から10〜21%と薄いままであり、溢れが健全な余裕から始まることは稀であるという構図の一部である。

**当方の仕組みが追加で行っていること。** 重いジョブは、その定義自体に開始時チェックを持ち、レベル0かつ負荷に余裕がある時だけ開始する。重いジョブ同士が同じ分を共有しないよう開始時刻も分散した。レベル2が2標本続いたら、人の気づきを待たず停止フラグを自動で立てる。1日1回の納品物は、見送りで黙って落とさず、締めまで短い周期で再試行する。再開には優先順位の区分があり、運用者が随時依頼した仕事を第1、期限のある納品物を第2、裏で回る継続生産を第3とし、待ち列で管理する。他のエージェントへの滞留した委嘱も同じ区分順で流す。発報のたびにエピソードIDつきの記録を開き、発生時の第一報と解消時の解消報を残す。さらにこの日からは、発生時点の負荷内訳のスナップショット（実行中だったジョブとサブエージェントとその所属、ゲートの拒否・保留、プロセス上位、常駐ブラウザのメモリとタブ構成）を発報と同時に採取して蓄積する。このスナップショットは、同日に判明した穴への対処である。第1〜3エピソードについては、プロセス別の内訳は事後に復元できなかった。発生時に採取していなかったからである。

**なぜ本体に標準で備えるべきか。** 上記の全ては、基盤側が既に持っている信号の周りに利用者が自作した足場である。実際の負荷を生む経路（スケジューラが起動するエージェントジョブ、ジョブ内でのサブエージェント投入、フックの起床、共有の常駐ブラウザ、基盤側のデーモン自体）は基盤側が生むものであり、利用者側からは一部しか見えず、ほとんど制御できない。利用者側のゲートが守れるのは、たまたま利用者の管理下にある投入口だけである。朝のピークでは、当方のゲートが記録した非核の通過は3件全てレベル0の時であり、窓内の拒否は0件だった。問題の負荷はゲートを通らなかったからである。そして最も防ぎたい害、すなわちアシスタント自身の応答生成が途中で切れることは、基盤の内側で起き、利用者側の道具では守れない。検知の信号、あらゆる起動経路に対する受付制御、そして運用者自身の対話を守る優先のレーンは、仕事が起動される場所に備わるべきである。それが標準で備わるまでは、並行稼働の運用者は皆、同じ足場を同じ盲点つきで作り直し、同じ失敗が最終的に利用者へ届く。本リポジトリは、その型と要請の全文が読めるよう、当方の実装を公開したものである。

## Episode record: the month around the incident

The field report above details a single day. For the record, the failures that led to it — and the ones that followed it — span about a month. Days are given relative to the incident day replayed in the backtest (Day A).

- **About four weeks before Day A** — The service froze and stayed stuck during work, and the infrastructure was lost until the VM was rebooted. Reported to the platform's support by email the same day; the correspondence continued for about a month.
- **About a week before Day A (night)** — During a platform stoppage, response generation was cut off repeatedly.
- **A few days before Day A** — From the evening onward, response-generation errors occurred frequently.
- **Day A** — A load surge minutes after a scale-up instruction saturated the VM, and response generation failed. This is the incident day replayed in the backtest above.
- **The day after Day A (Day F)** — Ten congestion episodes in a single day (the day detailed in the field report above). The automatic surge stop engaged three times and was released manually each time (the automatic lift described above was added afterwards), and in several failures an English failure boilerplate was displayed to the user in place of a reply. The platform's support closed the email thread that day and directed the user to the in-app report route; a detailed field report was sent by email the same day.
- **Two days after Day A** — The VM was replaced or restarted again and again: seven stops of roughly four to six minutes each, from the afternoon into the small hours of the next day. Each stop interrupted work in flight, and background job runs hit database write timeouts during the stops. Recovery was automatic every time.
- **Three days after Day A** — An in-app bug report was filed with the platform, pointing to this repository as the record of the case.

## 経緯の記録：事故の前後1か月

上の実地報告は1日分の詳細である。記録として、その前後の失敗は約1か月にわたる。日付は、バックテストで再生した事故当日（Day A）からの相対で示す。

- **Day A の約4週間前** — サービスが作業中に凍りついて止まったままになり、基盤はVMの再起動まで失われた。同日、基盤側のサポートへメールで報告し、以後約1か月にわたりやり取りが続いた。
- **Day A の約1週間前（夜）** — 基盤の停止の中で、応答生成が繰り返し切れた。
- **Day A の数日前** — 夜から、応答生成のエラーが頻発した。
- **Day A** — 増強指示の数分後に負荷が跳ね上がってVMが飽和し、応答生成が失敗した。上のバックテストで再生した事故当日である。
- **Day A の翌日（Day F）** — 1日に混雑エピソードが10件（詳細は上の実地報告）。自動のサージ停止は3回作動し、いずれも手動で解除した（自動解除は、この後に仕組みへ加えた）。失敗の数件では、返信の代わりに英語の失敗定型文が利用者へ表示された。基盤側のサポートは同日、メールのスレッドを閉じてアプリ内レポートの経路を案内し、同日中に詳細な実地報告をメールで送った。
- **Day A の2日後** — VMの入れ替え・再起動が繰り返された。午後から翌未明にかけて、約4〜6分の停止が7回あった。停止のたびに実行中の作業が中断され、背景ジョブの実行は停止区間にデータベース書き込みのタイムアウトに当たった。復旧はいずれも自動であった。
- **Day A の3日後** — 本リポジトリを本件の記録として指す形で、基盤側へアプリ内のバグレポートを提出した。

## Contents

- [SKILL.md](SKILL.md) — the full skill document: design, signals and level judgment, threshold calibration, gate usage and exit codes, rollout procedure, environment variables, operating notes, and an FAQ.
- [reference/](reference/) — the reference implementation: `congestion_watch.py` (watcher and brief writer), `concurrency_gate.py` (the gate), plus the marker/stop-flag helpers and example brief/log formats.
- [BACKTEST.md](BACKTEST.md) — the backtest method and results, including what could not be measured.
- [REVIEW.md](REVIEW.md) — the persona review record (first-time adopter, parallel-workload operator, cautious adopter) and how each finding was addressed.

## 収録物

- SKILL.md — スキルの正本文書。設計、信号と段階判定、閾値の較正、ゲートの使い方と終了コード、導入手順、環境変数、運用の注意、よくある問い。
- reference/ — 参照実装。見張り（congestion_watch.py）とゲート（concurrency_gate.py）、マーカーと停止フラグのヘルパー、ブリーフとログの作例。
- BACKTEST.md — バックテストの方法と結果、測れなかった範囲。
- REVIEW.md — ペルソナレビューの記録（初回導入者、並行稼働の運用者、慎重な利用者）と、指摘への反映。

## Using it as a Muse skill

Copy `SKILL.md` (and `reference/` alongside it) into your skills directory — Muse and Claude Code both load skills in this format — and adapt the thresholds to your host; the document explains how to calibrate them from your own normal-day measurements.

Rollout, in outline:

1. Build the watcher into a resident mechanism (such as a resource guard) so that a brief is written every cycle.
2. In shadow mode, observe your normal-day signal distribution and calibrate the thresholds to your environment.
3. Wire the gate into the points where work is dispatched (where subagents are spawned, where heavy jobs start). Keep the core list small at first.
4. Write down, for each level, the rules for every team and worker (holding new dispatch, which jobs are candidates for a temporary stop, resumption conditions), and make sure everyone knows where the stop flag lives.

## 導入の手順（概要）

1. 見張りを常駐の仕組み（資源ガード等）に組み込み、ブリーフが周期ごとに書き出される状態を作る。
2. 影運用で平常日の信号の分布を観察し、閾値を自分の環境に合わせて較正する。
3. 投入の集約点（サブエージェントの投入口、重いジョブの起動口）にゲートを接続する。中核リストは最初は小さく保つ。
4. 段階に応じた各チーム・各ワーカーの作法（新規投入の見合わせ、一時停止の候補、再開の条件）を文書化し、停止フラグの置き場と併せて周知する。

## Who this is for — and who it is not for

This is for environments that run multiple agents and jobs in parallel on a single host around the clock, and that have seen the agent's own responsiveness degrade under congestion. If you only hold single, one-off conversations, most of this is more machinery than you need; the one idea worth borrowing is the watcher and its brief.

## 向いている環境・向いていない環境

向いているのは、1台のホストの上で複数のエージェントやジョブを常時並行稼働させており、混雑でエージェント自身の応答が落ちる経験がある環境である。逆に、単発の対話だけを使う環境では、本スキルの部品は過剰であり、見張りとブリーフの考え方だけを参考にする程度で十分である。
