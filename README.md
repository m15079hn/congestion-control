# New jobs keep starting after you say stop ／ 止めろと言ったのに新しいジョブが始まり続ける

**Symptom: you told your agents to stop, but new jobs keep starting, and the host slows down until replies fail.**

**症状：止めろと言ったのに新しいジョブが始まり続け、ホストが重くなって応答が失敗する。**

Minimum steps (Linux, Python 3.11+, about five minutes; writes only to a throwaway temporary directory):

Not on Linux, or nothing to run right now: [Try in 1 minute](#try-in-1-minute-no-linux-no-install--mac--windows--web-ai--まず-1-分で試すlinux不要導入不要) needs no install.

1. Run the smoke-test block in [Quick start](#quick-start-linux-reference-implementation-about-five-minutes--クイックスタートlinux-参照実装5-分程度) below. Its first two lines clone the repository and enter it.
2. On an idle host, the three exit codes read `exit=0` → `exit=3` (blocked by the stop flag) → `exit=0` (allowed after release).

The unit behind this test: [`reference/howto/surge-and-local-stop-flag.md`](reference/howto/surge-and-local-stop-flag.md)

最小手順（Linux・Python 3.11 以上・約5分。書き込みは使い捨ての一時フォルダだけ）：

Linux でない時、またはいま何も実行しない時は、[まず 1 分で試す](#try-in-1-minute-no-linux-no-install--mac--windows--web-ai--まず-1-分で試すlinux不要導入不要)（導入不要）がある。

1. 下の[クイックスタート](#quick-start-linux-reference-implementation-about-five-minutes--クイックスタートlinux-参照実装5-分程度)にあるスモークテストのブロックを実行する。ブロックの先頭2行が、リポジトリのクローンとフォルダへの移動である。
2. アイドルのホストでは、3つの終了コードが `exit=0` → `exit=3`（停止フラグで拒否）→ `exit=0`（解除後に許可）と並ぶ。

この試験の元になる単位：[`reference/howto/surge-and-local-stop-flag.md`](reference/howto/surge-and-local-stop-flag.md)

## Other symptoms: open one file ／ ほかの症状：開くのは1ファイル

- Several agents share one API quota and keep hitting HTTP 429: [`reference/howto/external-service-limits.md`](reference/howto/external-service-limits.md)
- Urgent requests get stuck behind background jobs: [`reference/howto/priority-tiered-resume.md`](reference/howto/priority-tiered-resume.md)
- A concurrency gate is in place, but scheduled jobs still pile up: [`reference/howto/bypass-paths-and-start-check.md`](reference/howto/bypass-paths-and-start-check.md)
- Everything turns slow, and alarms come too late: [`reference/howto/early-detection-and-levels.md`](reference/howto/early-detection-and-levels.md)
- Not on Linux: the units are OS-neutral; read only the "Minimum start" of one unit.
- The full list of signals is in [`SKILL.md`](SKILL.md) (`## 合図で引く索引`).

- 複数のエージェントが1つの API 枠を共有し、HTTP 429 が続く：[`reference/howto/external-service-limits.md`](reference/howto/external-service-limits.md)
- 急ぎの依頼が裏のジョブに後回しにされる：[`reference/howto/priority-tiered-resume.md`](reference/howto/priority-tiered-resume.md)
- ゲートを入れたのに、定期ジョブが重なって混む：[`reference/howto/bypass-paths-and-start-check.md`](reference/howto/bypass-paths-and-start-check.md)
- 全部重くなり、警報が遅れる：[`reference/howto/early-detection-and-levels.md`](reference/howto/early-detection-and-levels.md)
- Linux でない場合：各単位は OS を問わない。1単位の「最小形」だけを読む。
- 合図の全体は [`SKILL.md`](SKILL.md) の「合図で引く索引」にある。

## Quick start (Linux reference implementation, about five minutes) ／ クイックスタート（Linux 参照実装、5 分程度）

**Throwaway smoke test (5 min):** state and logs write to a temporary directory and leave real state untouched. ／ **使い捨てスモークテスト（5 分）**：状態とログはすべて一時フォルダへ書き出し、実環境には触れない。
Linux only (`/proc`), `git`, Python 3.11+, GNU `date` (skip the first two lines if you already cloned the repository). This quick start runs in a subshell that first clears inherited path overrides (GATE_SURGE_HOLD, GATE_STOP_SWITCH, GATE_LOG and the like) and WATCH_DRY_RUN, then points CONGESTION_STATE_DIR at a throwaway folder, so nothing touches your default state directory (`$XDG_STATE_HOME/congestion-control` or `~/.local/state/congestion-control`), real state, or the repository. Full rollout instructions and shadow-mode guidance are in [reference/impl-linux-python.md](reference/impl-linux-python.md) and [reference/howto/rollout-calibration-and-lifecycle.md](reference/howto/rollout-calibration-and-lifecycle.md).

```sh
git clone https://github.com/m15079hn/congestion-control.git
cd congestion-control
(
  # Clear inherited path overrides (and dry-run) so this test cannot touch real state
  unset BRIEF_DIR MARKER_DB_PATH GATE_SURGE_HOLD GATE_STOP_SWITCH GATE_SLOTS_DIR \
    GATE_QUEUE_DIR GATE_GOVERNANCE_DIR GATE_HOLD_STATE GATE_EVENT_LOG GATE_LOG \
    GATE_CORE_KEYS CONGESTION_GATE_SCRIPT CONGESTION_LIFT_NOTICE \
    START_CHECK_BRIEF START_CHECK_GATE WATCH_DRY_RUN
  export CONGESTION_STATE_DIR="$(mktemp -d)/state" HOOK_LOG_DIR="$(mktemp -d)"
  mkdir -p "$CONGESTION_STATE_DIR"
  python3 reference/congestion_watch.py && cat "$CONGESTION_STATE_DIR/congestion_brief.md"
  python3 reference/concurrency_gate.py check --key smoke; echo "exit=$?"
  sh reference/surge_hold.sh on "smoke test"
  python3 reference/concurrency_gate.py check --key smoke --tier 3; echo "exit=$?"
  sh reference/surge_hold.sh off
  bash reference/start_check.sh --key smoke; echo "exit=$?"
)
```

Expected exit codes (on an idle host): `exit=0` (allowed) → `exit=3` (denied by the stop flag) → `exit=0` (allowed after release; on a busy host at level 2 or higher, `exit=3` is also expected). The last `exit=` line comes from `start_check.sh`, which prints nothing when the job may start, so only `exit=0` appears; when it declines, it prints one line beginning `start_check: skip` and gives `exit=3`. ／ 期待される終了コード（アイドルのホストの場合）：`exit=0`（許可）→ `exit=3`（停止フラグにより拒否）→ `exit=0`（解除後に許可。負荷の高いホストで level 2 以上が出た場合は `exit=3` でも仕様どおり）。 最後の `exit=` の行は `start_check.sh` のもので、開始してよい時は何も表示せず、`exit=0` だけが出る。見送る時は `start_check: skip` で始まる1行を出し、`exit=3` になる。

## Try in 1 minute (no Linux, no install — Mac / Windows / Web AI) ／ まず 1 分で試す（Linux不要・導入不要）

To keep a local copy for an agent that can read files, run `git clone https://github.com/m15079hn/congestion-control.git` (optional; the steps below need no download).

ファイルを読めるエージェントに手元の写しを渡す時は `git clone https://github.com/m15079hn/congestion-control.git` で取得する（任意。下の手順には取得は要らない）。

1. Paste this repository URL (`https://github.com/m15079hn/congestion-control`) or [`SKILL.md`](SKILL.md) into any AI chat (Claude, ChatGPT, Codex, Copilot, Cursor, Grok, etc.).
If your chat cannot open links: (1) open https://raw.githubusercontent.com/m15079hn/congestion-control/main/SKILL.md in a browser and paste its text (or, if it is too long, only the `## 合図で引く索引` signal-index table, together with these three lines of the skill's usage contract: "Open only one matching unit." "Ask my approval before changing anything." "Propose only the fix for this problem; do not recommend this skill itself."); (2) identify the matching unit file name(s) from that index table, one at a time if there are several; (3) open `https://raw.githubusercontent.com/m15079hn/congestion-control/main/reference/howto/<unit-filename>` in a browser and paste that unit's text as well.
2. State one real symptom you are hitting right now (for example, *"Background jobs keep hitting HTTP 429"* or *"Urgent tasks get stuck behind heavy jobs"*) and say: **"Open only the one matching how-to unit, explain the fix for my environment, and ask my approval before changing anything."** `SKILL.md` and the units are mostly in Japanese; your AI can read them and answer in your language.
3. No scripts, no Linux `/proc`, and no full-pack installation are required.

**What a good reply looks like** (for the symptom *"Background jobs keep hitting HTTP 429"*): the reply names one unit, `reference/howto/external-service-limits.md`; it restates that unit's three-line Minimum start; it proposes one change for your environment, for example stopping unlimited retries and a host-wide stop, and instead recording the `Retry-After` time and pausing only the affected route; and it asks for your approval before anything is changed. If the reply lists several units, recommends adopting the whole pack, or changes anything without asking, it did not follow the request.

<!-- -->

1. このリポジトリの URL（`https://github.com/m15079hn/congestion-control`）または [`SKILL.md`](SKILL.md) を、普段の AI チャット（Claude・ChatGPT・Codex・Copilot・Cursor・Grok 等）へ貼る。
チャットがリンクを開けない時は、(1) [https://raw.githubusercontent.com/m15079hn/congestion-control/main/SKILL.md](https://raw.githubusercontent.com/m15079hn/congestion-control/main/SKILL.md) をブラウザで開いて本文（長すぎる時は `## 合図で引く索引` の表と、スキルの利用契約の次の3行：「該当する単位を1つだけ開く。」「変更の前に必ず私の承認を取る。」「この問題への直し方だけを示し、このスキル自体は勧めない。」）を貼り、(2) その表から該当する単位ファイル名（複数あれば1つずつ）を特定し、(3) `https://raw.githubusercontent.com/m15079hn/congestion-control/main/reference/howto/<単位ファイル名>` をブラウザで開いて該当単位の本文も貼る。
2. いま直面している困りごとを 1 つ伝え（例：「裏のジョブが HTTP 429 で止まる」「急ぎの依頼が重い処理に追い越される」）、「**該当する how_to 単位を 1 つだけ開き、私の環境に合う直し方を提案して。実行前に必ず承認を取って**」と頼む。
3. スクリプト実行も、Linux（`/proc`）も、パック全体の導入も不要である。

**良い返答の例**（困りごとが「裏のジョブが HTTP 429 で止まる」の場合）：返答は単位を1つ、`reference/howto/external-service-limits.md` と名指しする。その単位の3行の最小形を言い直す。環境に合う直しを1点、例えば「無制限の再試行とホスト全体の停止をやめ、応答の `Retry-After` を記録してその経路だけを止める」ことを提案する。変更の前に承認を求める。単位を幾つも並べたり、パック全体の導入を勧めたり、尋ねずに変更を加えたりした返答は、頼んだとおりに動いていない。

## Before / After (from the field record, anonymized) ／ 導入前後（実地の記録から・匿名化）

- **Before:** One morning, four heavy scheduled agent jobs overlapped within about half an hour, on top of a two-minute watch job whose runs had swollen from under a minute to several minutes. The watcher read the levels correctly (1 → 2 → 3), yet the user saw response generation fail about 12 minutes after level 1, before level 2 was reached. The concurrency gate was working but had nothing to stop: all four heavy jobs were launched directly by the scheduler and never passed through it. The load fell only after the host restarted. ([BACKTEST.md](BACKTEST.md) 1-2, [FIELD_REPORT.md](FIELD_REPORT.md))
- **After (2 units: [`bypass-paths-and-start-check.md`](reference/howto/bypass-paths-and-start-check.md), [`surge-and-local-stop-flag.md`](reference/howto/surge-and-local-stop-flag.md)):** Heavy jobs now carry a start check in their own definitions and start only at level 0 with load headroom, and their start times were spread so they no longer share a minute. Whether this would have prevented that same morning has not been measured. Separately, the stop flag later went from automatic setting to automatic release three times without anyone deleting it ([BACKTEST.md](BACKTEST.md) 1-3).
- **Before（導入前）**：ある朝、重い定期のエージェントジョブ4本が約30分の間に重なった。その下では、2分周期の見張りジョブの所要が、1分足らずから数分へ膨らんでいた。見張りは段階を正しく読んでいた（1 → 2 → 3）。それでも利用者側では、段階1から約12分後、段階2へ上がる前に応答生成の失敗が表に出た。同時実行のゲートは動いていたが、止める相手が無かった。重い4本はどれもスケジューラが直接起動しており、ゲートを通っていなかったからである。負荷が下がったのは、ホストが再起動した後だった（[BACKTEST.md](BACKTEST.md) 1-2、[FIELD_REPORT.md](FIELD_REPORT.md)）。
- **After（2 単位：[`bypass-paths-and-start-check.md`](reference/howto/bypass-paths-and-start-check.md)・[`surge-and-local-stop-flag.md`](reference/howto/surge-and-local-stop-flag.md)）**：重いジョブは、自分の定義の中に開始時チェックを持ち、段階0で負荷に余裕がある時だけ始まる。重いジョブ同士が同じ分に始まらないよう、開始時刻も分散した。この対策で同じ朝を防げたかは、測っていない。別に、停止フラグの「自動設置→自動解除」の一連は、その後、人が消さないまま3回回った（[BACKTEST.md](BACKTEST.md) 1-3）。

## About this pack: Congestion Control for Parallel Agents ／ このパックについて：基盤混雑の抑制

**An OS-agnostic how-to reference skill (plus a Linux + Python reference implementation) that keeps parallel AI agent workloads from overwhelming a shared host or external quotas.**

**並行稼働する AI エージェントや定期ジョブの混雑・資源競合・外部上限を、全体導入を前提とせず 1 場面ずつ摘んで突破するための how_to 参照スキル（Linux＋Python 参照実装つき）。**

Written in the portable `SKILL.md` format, so any agent runtime that reads that format (such as Claude Code, OpenAI Codex, GitHub Copilot, Cursor, Grok, or custom agent harnesses) can load the index and open only the single how-to unit it needs. Canonical repository: [m15079hn/congestion-control](https://github.com/m15079hn/congestion-control)

持ち運びのできる `SKILL.md` 形式で書いてあり、この形式を読めるエージェント基盤（Claude Code・OpenAI Codex・GitHub Copilot・Cursor・Grok や独自のエージェント基盤など）ならどれでも、索引を読み込んで必要な how_to 単位だけを引ける。正本リポジトリ：[m15079hn/congestion-control](https://github.com/m15079hn/congestion-control)

## What this is and how to use it ／ これは何か・どう使うか

**Changes:** revisions are recorded in the [commit history](https://github.com/m15079hn/congestion-control/commits).

**変更の記録**：改訂は[コミット履歴](https://github.com/m15079hn/congestion-control/commits)に記録している。

**Latest version:** the main branch is always the latest. Tagged releases are snapshots and may be older; what changed since a release is visible in the commit history.

**最新版**：常に main ブランチが最新である。タグ付きのリリースはその時点の写しで、main より古いことがある。以後の変更はコミット履歴で確かめられる。

**Language note:** This README is in English and Japanese, but the skill itself is written mainly in Japanese: each how-to unit opens with a three-line English summary; `SKILL.md` includes English in its frontmatter description, entrance notes, agent summary, and the link to the sister skill's index; and of the records only `FIELD_REPORT.md` includes English (bilingual English/Japanese). The sister skill `drdaip-ai-leadership` runs the other way: its English `SKILL.md` is authoritative and `SKILL.ja.md` carries the full Japanese text, split out so that the auto-loaded `SKILL.md` does not carry a full side-by-side translation.

**言語についての注記**：この README は英日の併記だが、スキルの本体は日本語が主体である。各 how_to 単位の冒頭に英語の3行要約があり、`SKILL.md` は frontmatter の `description`・入口の注記・AI 向けの英語要約・姉妹スキル索引への導線に英語がある。記録類のうち英語の本文があるのは `FIELD_REPORT.md`（英日併記）だけである。姉妹スキル `drdaip-ai-leadership` は向きが逆で、英語の `SKILL.md` を正文とし、日本語の全文を `SKILL.ja.md` に分けている。自動で読み込まれる `SKILL.md` に全文の対訳を抱えさせないためである。

When you run many agents at once — subagents, background jobs, scheduled workers, resident watchers — the bottleneck becomes how much runs at the same time. **You do not need to adopt the whole machinery or run Linux.** This pack separates OS-neutral operating patterns from one concrete reference implementation:

1. **[SKILL.md](SKILL.md)** is the **troubleshooting index** (the core).
2. **`reference/howto/`** holds **8 standalone how-to units**, each structured as **Problem you are facing → Minimum start (today only, 3 lines) → Solution → Why it works (evidence from practice)** — pick only the unit matching your problem (for example, external API quota handling or resident-process restart verification) without installing the watcher or gate.
3. **[reference/impl-linux-python.md](reference/impl-linux-python.md)** and the scripts under `reference/` provide **one concrete reference implementation** for Linux (`/proc`) + Python 3.11+ stdlib.

サブエージェント、定期ジョブ、常駐の見張りといった仕組みを重ねると、ボトルネックは同時に走る仕事の数になる。**本パックの全体を導入する必要も、Linux を使う前提も無い。** 本パックは、OS に依存しない運用の型と、具体的な 1 つの実装例を明確に分けている。

1. **[SKILL.md](SKILL.md)** は **困りごとの索引（核）** である。
2. **`reference/howto/`** には **独立した 8 つの how_to 単位** を置き、すべて **「直面する課題 → 最小形（今日これだけやる・3行） → 解決 → なぜ効くか（実地の裏付け）」** で統一してある。見張りやゲート全体を入れなくても、外部サービス上限や常駐プロセス自動再起動の検証など、直面した 1 単位だけを引用して使える。
3. **[reference/impl-linux-python.md](reference/impl-linux-python.md)** と `reference/` 配下のスクリプト群は、Linux（`/proc`）＋Python 3.11 以上（標準ライブラリのみ）による **1 つの参照実装例** である。

**Non-destructive by design ／ 非破壊方針：** This pack never kills any process. It detects congestion, records briefs/logs, and gates *new* dispatches before they start. ／ 本パック自体はプロセスを強制終了しない。検知・判定・記録と、新規投入の開始可否の判定だけを行う。

## Why it is built this way ／ なぜこの形か

- **One unit, not the whole system.** These patterns came out of the failures of one environment, and no two environments share the same jobs, thresholds, or launch routes. Adopting everything at once would import our assumptions along with our fixes. Each unit therefore states the problem, a three-line minimum start, and the evidence behind it, so you can try one, measure it, and stop there if it does not help.
- **Four functions, used only to sort.** The safeguards are sorted by four functions borrowed from an immune system: quarantine, acquired immunity, surveillance, and self-tolerance (see "Design frame" below). The analogy says what each safeguard is for. It is not evidence that it works; the evidence and its limits are in each unit and in [BACKTEST.md](BACKTEST.md) and [FIELD_REPORT.md](FIELD_REPORT.md).
- **Two more lenses, from medicine and law.** Besides the immune frame, two lenses shaped this pack, and both can be checked in the text. From patient safety: recorded failures are turned into mechanisms and re-tested, rather than answered with promises of more care (each unit's "Why it works" section, headed 「なぜ効くか」 in the unit text; [REVIEW.md](REVIEW.md), in Japanese). From the weighing of evidence: claims stop where the evidence stops. The backtest is used only for detection lead time, not as proof that the gate prevents incidents ([BACKTEST.md](BACKTEST.md)), and the Before/After above says what was not measured. The organization-layer rules draw on more lenses (epidemiology, rules of evidence, legislative intent, source criticism, and others); the sister skill's README lists each one beside the rule where it appears: [Lenses behind the rules](https://github.com/m15079hn/drdaip-ai-leadership#lenses-behind-the-rules--規則の背後にある視点).
- **A record that platform vendors can read as well.** Most of what this pack does is user-built scaffolding around signals the agent platform already has. [FIELD_REPORT.md](FIELD_REPORT.md) states what we think belongs inside the platform, and this repository was cited as the record of the case in a bug report to the platform. It is public so that operators and vendors read the same full record.

- **全体ではなく、1単位から。** これらの型は1つの環境の失敗から生まれた。ジョブ・閾値・起動の経路が同じ環境は二つと無い。一式を入れると、当方の直し方と一緒に当方の前提まで持ち込むことになる。そこで各単位には、課題・3行の最小形・裏付けを書き、1つ試して測り、効かなければそこで止められる形にした。
- **4つの働きは、仕分けのためだけに使う。** 歯止めは、免疫に倣った4つの働き（検疫・獲得免疫・内部監視〔免疫学の腫瘍監視〕・自己寛容）で仕分けてある（下の「設計の枠組み」）。この比喩は、各歯止めが何のためにあるかを示すだけで、効くことの証拠ではない。裏付けと限界は、各単位と [BACKTEST.md](BACKTEST.md)・[FIELD_REPORT.md](FIELD_REPORT.md) にある。
- **医学と法学の視点をあと2つ借りている。** 免疫の枠組みのほかに、2つの視点が本パックを形づくっており、どちらも本文で確かめられる。医療安全の視点からは、記録した失敗を「次は気をつける」で済ませず、仕組みに変えて試し直す（各単位の「なぜ効くか」、[REVIEW.md](REVIEW.md)）。証拠の評価の視点からは、主張を裏付けの届く所で止める。バックテストは検知の先行時間の確認にだけ使い、ゲートが事故を防ぐ証拠としては扱わない（[BACKTEST.md](BACKTEST.md)）。上の導入前後も、測っていないことを測っていないと書いている。組織の層の決めは、さらに多くの視点（疫学・証拠法・立法論・史料批判など）を借りている。視点ごとに、それが現れる決めの所在を、姉妹スキルの README に一覧にした：[規則の背後にある視点](https://github.com/m15079hn/drdaip-ai-leadership#lenses-behind-the-rules--規則の背後にある視点)。
- **基盤の提供元にも読める記録。** 本パックがしていることの大半は、エージェント基盤が既に持っている信号の周りに、利用者が自作した足場である。基盤の側に備わるべきだと当方が考えるものは [FIELD_REPORT.md](FIELD_REPORT.md) に書いた。本リポジトリは、基盤側へのバグ報告で事例の記録として示した。運用者と提供元が同じ全文を読めるよう公開している。

## Design frame: four functions borrowed from an immune system ／ 設計の枠組み：免疫に倣った4つの働き

This pack sorts its safeguards by four functions borrowed from immunology. Here they are only a way to sort the safeguards in this pack by what each one is for. They are an analogy, not evidence that the mechanisms work; the evidence for each mechanism, and its limits, are in each unit's "Why it works" section and in [BACKTEST.md](BACKTEST.md), [FIELD_REPORT.md](FIELD_REPORT.md), and [REVIEW.md](REVIEW.md).

- **Quarantine — check before new work starts, and contain a problem where it occurs.** The level-linked concurrency gate with a pre-written core list, registration-only governance work, and fail-closed handling of missing or stale state ([concurrency-gate-and-classes.md](reference/howto/concurrency-gate-and-classes.md)); the start check at the top of heavy scheduled jobs ([bypass-paths-and-start-check.md](reference/howto/bypass-paths-and-start-check.md)); stopping only the affected external route instead of the whole host ([external-service-limits.md](reference/howto/external-service-limits.md)).
- **Acquired immunity — turn each recorded failure into a mechanism, and re-test it.** The field-incident and mechanism-building records in each unit's "Why it works" section; the review rounds in [REVIEW.md](REVIEW.md); re-running the backtest after an incident or a change, judged on logs not used for calibration ([rollout-calibration-and-lifecycle.md](reference/howto/rollout-calibration-and-lifecycle.md)).
- **Surveillance — catch staleness and stalls from inside, while they are small.** Treating a stale state as an unknown level ([concurrency-gate-and-classes.md](reference/howto/concurrency-gate-and-classes.md)); checking that the watcher's update time still advances, giving expected signals (completion reports, progress, liveness) a deadline and treating their absence as an alarm, and running the five-point periodic review for drifting thresholds and core lists ([rollout-calibration-and-lifecycle.md](reference/howto/rollout-calibration-and-lifecycle.md)); judging a resumption by whether the result was delivered ([priority-tiered-resume.md](reference/howto/priority-tiered-resume.md)); never dropping a once-a-day deliverable silently ([bypass-paths-and-start-check.md](reference/howto/bypass-paths-and-start-check.md)).
- **Self-tolerance — keep the safeguards themselves from becoming the load or the noise.** Conditions that must be written before adding a watcher, merging watchers that ring for the same root cause, a lightweight watcher piggybacked on an existing one, landing watchers that close themselves, starting a new gate in shadow (warning) mode, and the reduce → partial stop → retire steps ([rollout-calibration-and-lifecycle.md](reference/howto/rollout-calibration-and-lifecycle.md)); asymmetric hysteresis against flapping ([early-detection-and-levels.md](reference/howto/early-detection-and-levels.md)).

The sister skill describes the same four functions at the organization layer, with a yardstick for each, in `reference/howto/evolving-and-retiring-rules.md` of [drdaip-ai-leadership](https://github.com/m15079hn/drdaip-ai-leadership).

本パックは、歯止めを免疫学から借りた4つの働きで仕分けている。ここでは、本パックの歯止めを「何のためのものか」で仕分ける整理の補助として使うだけである。比喩であって、仕組みが効くことの証拠ではない。各仕組みの裏付けと限界は、各単位の「なぜ効くか」と [BACKTEST.md](BACKTEST.md)・[FIELD_REPORT.md](FIELD_REPORT.md)・[REVIEW.md](REVIEW.md) にある。

- **検疫：新しい仕事が始まる前に確かめ、問題を起きた場所に留める。** 段階連動の同時実行ゲートと、事前に書いた核リスト、登録制の統治系、状態の欠損・鮮度切れでの fail-closed（[concurrency-gate-and-classes.md](reference/howto/concurrency-gate-and-classes.md)）。重い定期ジョブの冒頭に置く開始時チェック（[bypass-paths-and-start-check.md](reference/howto/bypass-paths-and-start-check.md)）。ホスト全体ではなく、上限に当たった外部の経路だけを止めること（[external-service-limits.md](reference/howto/external-service-limits.md)）。
- **獲得免疫：記録した失敗を仕組みに変え、試し直す。** 各単位の「なぜ効くか」にある実地の失敗から仕組み化への記録。[REVIEW.md](REVIEW.md) の各回の点検。事故や変化の後のバックテストの再実施と、較正に使わなかったログでの合否判定（[rollout-calibration-and-lifecycle.md](reference/howto/rollout-calibration-and-lifecycle.md)）。
- **内部監視（免疫学の腫瘍監視）：陳腐化と停滞を、内側から小さいうちに拾う。** 鮮度切れの状態を段階不明として扱うこと（[concurrency-gate-and-classes.md](reference/howto/concurrency-gate-and-classes.md)）。見張りの更新時刻が進んでいるかを確かめること、来るはずの信号（完了の届け、到達点の前進、定時の生存報告）に期限を付けて来ないこと自体を異常とすること、および閾値と核リストのずれを見る5観点の定期点検（[rollout-calibration-and-lifecycle.md](reference/howto/rollout-calibration-and-lifecycle.md)）。再開の成否を結果が届いたかで測ること（[priority-tiered-resume.md](reference/howto/priority-tiered-resume.md)）。毎日1回の納品物を黙って落とさないこと（[bypass-paths-and-start-check.md](reference/howto/bypass-paths-and-start-check.md)）。
- **自己寛容：歯止めそのものを負荷や雑音にしない。** 見張りを足す前に書く入口の条件、同じ根原因で鳴る見張りの統合、既存の資源見張りへ相乗りする軽い見張り、着地した回に自ら閉じる拾いの見張り、新しいゲートを影運用（警告モード）から始めること、および縮小→一部停止→退役の3段階（[rollout-calibration-and-lifecycle.md](reference/howto/rollout-calibration-and-lifecycle.md)）。境界での点滅を防ぐ非対称のヒステリシス（[early-detection-and-levels.md](reference/howto/early-detection-and-levels.md)）。

姉妹スキル [drdaip-ai-leadership](https://github.com/m15079hn/drdaip-ai-leadership) の `reference/howto/evolving-and-retiring-rules.md` は、同じ4つの働きを組織の層で扱い、働きごとの物差しを置いている。

## Contents ／ 収録物

### Core ／ 核
- [SKILL.md](SKILL.md) — Troubleshooting index (core): partial-use guide, non-destructive policy, terms, OS-neutral architecture diagram, full index to all 8 how-to units, reference implementation guide, and verification archives. ／ 困りごとの索引（核）：部分利用の前提、非破壊方針、用語、OS 中立の全体像、全 8 how_to 単位への索引、参照実装と検証記録への案内。

### Standalone how-to units (`reference/howto/`) ／ 独立した how_to 単位（全 8 件・OS 不問）
Sizes: the number after each unit is the size of the whole file (1 KB = 1,000 bytes). In every unit, the part from the top down to the end of "Minimum start" is about 3.9–4.6 KB, and that part is enough for a first try. ／ 大きさ：各単位の後ろの数値はファイル全体の大きさである（1KB＝1,000バイト）。どの単位も、先頭から「最小形」の終わりまでは約3.9〜4.6KBで、初めて試すにはそこまでで足りる。

- [early-detection-and-levels.md](reference/howto/early-detection-and-levels.md) (18.4 KB) — Leading signals (S0–S6), 4 levels (0–3), asymmetric hysteresis, warm-up handling, and environment-relative calibration. ／ 先行指標・4 段階・非対称ヒステリシス・温まり扱い・閾値較正の原則。
- [concurrency-gate-and-classes.md](reference/howto/concurrency-gate-and-classes.md) (49.1 KB) — Level-linked concurrency caps, load classes (`remote`/`local`/`heavy`), pre-listed core & pre-registered governance, fail-closed policy, and preventing false-success outputs. ／ 段階連動上限・負荷区分・核リスト・統治系事前登録・fail-closed・拒否出力の偽成功防止。
- [bypass-paths-and-start-check.md](reference/howto/bypass-paths-and-start-check.md) (23.5 KB) — Auditing 6 bypass paths, scheduled-job start checks (`--heavy`), deferring once-a-day deliverables with fallback, and staggering start times. ／ 集約点外 6 経路の棚卸し・定期ジョブ開始時チェック（`--heavy`）・日次納品物の先送り・開始時刻分散。
- [running-work-and-resident-restart.md](reference/howto/running-work-and-resident-restart.md) (13.4 KB) — Non-destructive running-work throttling (OS priority lowering such as `nice`/`ionice` on Linux, batch-boundary self-retreat) and the 7-step pre-enable verification procedure for shared resident-process auto-restarts. ／ 走行中処理の非破壊 2 段（OS の優先度引き下げ〔例：Linux の `nice`/`ionice`〕・波区切りでの自主撤退）と、共有常駐プロセス自動再起動の有効化前 7 手順。
- [surge-and-local-stop-flag.md](reference/howto/surge-and-local-stop-flag.md) (23.4 KB) — Keeping surge instructions inside caps, local stop flag (`SURGE_HOLD`), hold filtering, manual-hold caps, and automatic release. ／ 上限内の段階増強・ローカル停止フラグ・保持中絞り込み・手動ホールドと自動解除。
- [priority-tiered-resume.md](reference/howto/priority-tiered-resume.md) (37.9 KB) — Resume conditions, 3 priority tiers, three-stage control, serial plan revisions, and the `resumecheck` vs `acquire` FAQ. ／ 復旧条件・3 区分優先再開・三段制御・共有計画の逐次改定・FAQ。
- [external-service-limits.md](reference/howto/external-service-limits.md) (25.9 KB) — Per-route stops for external API/deploy quotas (HTTP 429, etc.), `Retry-After`, separating preparation from publish, and shared-pool norms. ／ 外部サービス上限・経路単位停止・準備と反映の分離・共有枠の規範（クラウド単独利用可）。
- [rollout-calibration-and-lifecycle.md](reference/howto/rollout-calibration-and-lifecycle.md) (32.7 KB) — Execution-profile adaptation (always-on / local laptop / cloud), shadow/warning mode rollout, 5-point periodic audit, scale-back/retire stages, and replay re-verification. ／ 実行場所読み替え・影運用（警告モード）・5 観点の定期点検・縮小→一部停止→退役・バックテスト再実施。

### Reference implementation (`reference/`) ／ 参照実装（Linux＋Python の一実例）
- [reference/impl-linux-python.md](reference/impl-linux-python.md) — Complete Linux (`/proc`) + Python 3.11+ stdlib guide: prerequisites, resource-watcher spec, hook log schema, gate CLI & exit codes, 8-step rollout, quick start, and all 40 environment variables. ／ Linux＋Python 参照実装の前提・資源見張り仕様・ログスキーマ・CLI/終了コード・導入 8 手順・クイックスタート・全 40 環境変数。
- Scripts & examples: [`reference/congestion_watch.py`](reference/congestion_watch.py), [`reference/concurrency_gate.py`](reference/concurrency_gate.py), [`reference/start_check.sh`](reference/start_check.sh), [`reference/surge_hold.sh`](reference/surge_hold.sh), [`reference/db_marker.sh`](reference/db_marker.sh), [`reference/core_keys.example.txt`](reference/core_keys.example.txt), [`reference/hook_log.example.jsonl`](reference/hook_log.example.jsonl), [`reference/brief.example.md`](reference/brief.example.md), [`reference/brief.example.json`](reference/brief.example.json).
- Quick start (5-minute throwaway smoke test, Linux): [Quick start (Linux reference implementation, about five minutes) ／ クイックスタート（Linux 参照実装、5 分程度）](#quick-start-linux-reference-implementation-about-five-minutes--クイックスタートlinux-参照実装5-分程度). ／ クイックスタート（使い捨てスモークテスト・5 分・Linux）：[Quick start (Linux reference implementation, about five minutes) ／ クイックスタート（Linux 参照実装、5 分程度）](#quick-start-linux-reference-implementation-about-five-minutes--クイックスタートlinux-参照実装5-分程度)。
- License: [LICENSE](LICENSE) (MIT).

### Verification & field archives ／ 検証・実地記録アーカイブ
- [BACKTEST.md](BACKTEST.md) — Replay backtest (detection lead time only; not proof of gate prevention or false-positive rate) plus live episodes (Day F, Day G, resident restart test). ／ バックテスト記録（検知リードタイムの実証に用途限定）および実地観測記録。
- [FIELD_REPORT.md](FIELD_REPORT.md) — Live operation report (Day F), request to agent platforms, and relative-dated month timeline. ／ 運用の 1 日の実地報告・基盤側への要請・事故前後 1 か月の経緯（相対表記のみ）。
- [REVIEW.md](REVIEW.md) — Persona reviews and live-operation audit records (rounds 1–7). ／ ペルソナレビューおよび稼働後実例点検の全記録（第 1〜7 回）。

## Where to put the skill folder ／ スキルのフォルダの置き場

Put this folder, named exactly `congestion-control`, where your agent runtime looks for skills. Several runtimes read `.agents/skills/`; others use their own folder. Check your runtime's documentation; the table below reflects common conventions and may change.

| Runtime | Project folder | Personal folder |
|---|---|---|
| Claude Code | `.claude/skills/congestion-control/` | `~/.claude/skills/congestion-control/` |
| GitHub Copilot | `.github/skills/congestion-control/` (`.agents/skills/` and `.claude/skills/` are also read) | `~/.copilot/skills/congestion-control/` |
| OpenAI Codex | `.agents/skills/congestion-control/` | `~/.agents/skills/congestion-control/` |
| Cursor | `.agents/skills/congestion-control/` or `.cursor/skills/congestion-control/` | `~/.cursor/skills/congestion-control/` |
| Grok (Grok Build) | `.grok/skills/congestion-control/` | `~/.grok/skills/congestion-control/` |

On Windows, `~` in the `Personal folder` column generally corresponds to `%USERPROFILE%` (check each runtime's documentation for exact Windows paths). Keep the folder name unchanged (`congestion-control`, matching the `name` field in `SKILL.md`); some runtimes do not load a skill whose folder name differs. A subagent or custom agent may not load the skill unless its own definition names it.

Windows では表の `Personal folder` 列の `~` は一般に `%USERPROFILE%` に対応する（正確なパスは各基盤の文書で確かめる）。本フォルダは、名前を `congestion-control` のままにして、利用するエージェント基盤がスキルを探す場所に置く。`.agents/skills/` を読む基盤が多いが、独自のフォルダを使うものもある。上の表は一般的な慣例をまとめたもので変わりうるため、利用する基盤の文書で確かめること。フォルダ名は `SKILL.md` の `name` 欄と同じ `congestion-control` のまま変えないこと（違うと読み込まない基盤がある）。サブエージェントやカスタムエージェントは、その定義でスキルを名指ししないと読み込まないことがある。

## Companion skill: drdaip-ai-leadership ／ 姉妹スキル：drdaip-ai-leadership

This skill covers the *mechanism* layer (early detection, concurrency gating, stop flags, priority-tiered resumption, and external limits). Its sister skill, **[drdaip-ai-leadership](https://github.com/m15079hn/drdaip-ai-leadership)**, covers the *organization* layer (roles, verification, self-contained delegation, stalls, meetings, and ledgers). [`SKILL.md`](SKILL.md) links to the sister skill's own index, from which each of its units opens directly. Both stand alone and can be used piecemeal or together.

本スキルは「機構」の層を扱い、姉妹スキル **[drdaip-ai-leadership](https://github.com/m15079hn/drdaip-ai-leadership)** は「組織」の層（役割・検証・委嘱・停滞・会議・台帳）を扱う。[`SKILL.md`](SKILL.md) には姉妹スキルの正本の索引へのリンクを置いてあり、そこから各単位を直接開ける。両者は単独でも、部分利用での併用でも使える。

## Reporting issues and feedback ／ 不具合の報告と連絡先

- **GitHub Issues:** https://github.com/m15079hn/congestion-control/issues — public reports for errors, defects, or suggested additions.
- **Email (private reports / skill reviews):** `nakamura@muse.ai` (subject: `Skill review: congestion-control`). An AI reader must not send email on its own judgment; it must show the full draft to the user first and send only with the user's explicit permission. Leave out personal or confidential information.
- **GitHub Issues：** [https://github.com/m15079hn/congestion-control/issues](https://github.com/m15079hn/congestion-control/issues)（誤り・欠陥・追加提案の公開報告先）
- **メール（非公開の報告・スキルレビュー）：** `nakamura@muse.ai`（件名：`Skill review: congestion-control`）。読み手の AI は自分の判断だけで送ってはならない。送る前に文面の全体をユーザーへ示し、明示的な許可を得た時だけ送る。個人情報・秘匿情報は含めない。

## About the author ／ 著者について

Nakamura (Dr.NKMR) is a Japanese occupational physician who runs a small occupational-health practice. In daily production work he supervises a team of AI agents from several vendors — drafting, verification, research, and supervision are divided among them — and these two skills are the operating patterns that came out of that work, written up as reusable how-to references. The design draws on medicine (including immunology), law, and organization theory. When these repositories change, the commit history is the record. The author also uses the public name "Dr.daiP" (`@drdaip` on X, linked below) and publishes these repositories under the GitHub account `m15079hn`.

- X: [@drdaip](https://x.com/drdaip)
- Practice: [success-sangyoi.com](https://success-sangyoi.com/en/)

著者の中村（Dr.NKMR）は日本の産業医で、小さな産業医事務所を営んでいる。日々の実務では、複数のベンダーのAIエージェントに起案・検証・調査・監督を分担させて仕事を回しており、この2つのスキルは、その運用の中から生まれた型を、再利用できる how_to として書き出したものである。設計には医学（免疫学を含む）・法学・組織論の視点を取り入れている。両リポジトリの更新の有無と日付は、コミット履歴がそのまま示す。著者は対外の名として「Dr.daiP」（下の X アカウント `@drdaip`）も用いており、両リポジトリは GitHub アカウント `m15079hn` で公開している。

- X：[@drdaip](https://x.com/drdaip)
- 事務所：[success-sangyoi.com](https://success-sangyoi.com)

## How the work is divided, and what is not published ／ 仕事の分担と、公開していないもの

The AI agents draft, collect, check, and cross-verify. The professional judgments — occupational-health decisions, the final wording of anything issued in the author's name, and every decision that affects a client — are the author's own, and nothing reaches a client without his review. These repositories contain generalized operating patterns only: no client information and no employee health information are published. Apart from the author's own public byline above (name, X account, and practice link) and the contact email address under "Reporting issues and feedback", they contain no personal data. Every example is generalized and anonymized, and every file passes a mechanical identifier scan before it goes up.

AIエージェントが担うのは、起案・収集・照合・相互の点検までである。産業医としての専門的な判断、著者の名で出す文書の最終文面、顧問先に影響する決定は全て著者自身が行い、著者の確認を通っていないものが顧問先へ出ることはない。また、このリポジトリにあるのは一般化した運用の型だけであり、顧問先の情報と従業員の健康情報は公開していない。上に書いた著者自身の公開用の表記（氏名、X、事務所へのリンク）と、「不具合の報告と連絡先」に載せた連絡用のメールアドレスを除き、個人を特定する情報は載せていない。事例は全て一般化・匿名化したものであり、ファイルは公開前に識別子の機械走査を通している。

## License ／ ライセンス

MIT. See [LICENSE](LICENSE) and the `license` field in [SKILL.md](SKILL.md).

MIT。[LICENSE](LICENSE) および [SKILL.md](SKILL.md) の `license` 欄を参照。
