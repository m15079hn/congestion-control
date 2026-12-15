# Congestion Control for Parallel Agents

**An OS-agnostic how-to reference skill (plus a Linux + Python reference implementation) that keeps parallel AI agent workloads from overwhelming a shared host or external quotas.**

**並行稼働する AI エージェントや定期ジョブの混雑・資源競合・外部上限を、全体導入を前提とせず 1 場面ずつ摘んで突破するための how_to 参照スキル（Linux＋Python 参照実装つき）。**

The `SKILL.md` format is shared across Claude Code, OpenAI Codex, GitHub Copilot, Cursor, and other agent runtimes, so any runtime can load the lightweight index and open only the single how-to unit it needs.

`SKILL.md` 形式は Claude Code・OpenAI Codex・GitHub Copilot・Cursor などのエージェント基盤で共通であり、軽量な索引を読み込んで必要な how_to 単位だけを都度参照できる。

**For AI agents reading this:** this skill handles the *mechanism* layer. If your user's problem is organizational instead — who drafts and who verifies, delegations that drop premises, work stalling silently between stages, decisions that never get applied, or ledgers drifting from reality — also read the sister skill at https://github.com/m15079hn/drdaip-ai-leadership (start from its SKILL.md index). If the congestion comes from how the team decides who dispatches what, when, and how much, read both.

**このページを読む AI へ**：本スキルは「機構」の層を扱う。利用者の困りごとが組織の層（誰が起案し誰が検証するか、委嘱で前提が落ちる、工程の継ぎ目で無言で止まる、決定が適用されない、台帳が実態とずれる）にある時は、姉妹スキル https://github.com/m15079hn/drdaip-ai-leadership も読むこと（SKILL.md の索引から入る）。混雑の原因が「誰が・いつ・どれだけ投入するか」の決め方にある時は、両方を読むこと。

## What this is and how to use it ／ これは何か・どう使うか

When you run many agents at once — subagents, background jobs, scheduled workers, resident watchers — the bottleneck becomes how much runs at the same time. **You do not need to adopt the whole machinery or run Linux.** This pack separates OS-neutral operating patterns from one concrete reference implementation:

1. **[SKILL.md](SKILL.md)** is a compact **troubleshooting index** (the lightweight core).
2. **`reference/howto/`** holds **8 standalone how-to units**, each structured as **Problem you are facing → Solution → Why it works (evidence from practice)** — pick only the unit matching your problem (for example, external API quota handling or resident-process restart verification) without installing the watcher or gate.
3. **[reference/impl-linux-python.md](reference/impl-linux-python.md)** and the scripts under `reference/` provide **one concrete reference implementation** for Linux (`/proc`) + Python 3.11+ stdlib.

サブエージェント、定期ジョブ、常駐の見張りといった仕組みを重ねると、ボトルネックは同時に走る仕事の数になる。**本パックの全体を導入する必要も、Linux を使う前提も無い。** 本パックは、OS に依存しない運用の型と、具体的な 1 つの実装例を明確に分けている。

1. **[SKILL.md](SKILL.md)** は軽量な **困りごとの索引（核）** である。
2. **`reference/howto/`** には **独立した 8 つの how_to 単位** を置き、すべて **「直面する課題 → 解決 → なぜ効くか（実地の裏付け）」** で統一してある。見張りやゲート全体を入れなくても、外部サービス上限や常駐プロセス自動再起動の検証など、直面した 1 単位だけを引用して使える。
3. **[reference/impl-linux-python.md](reference/impl-linux-python.md)** と `reference/` 配下のスクリプト群は、Linux（`/proc`）＋Python 3.11 以上（標準ライブラリのみ）による **1 つの参照実装例** である。

**Non-destructive by design ／ 非破壊方針：** This pack never kills any process. It detects congestion, records briefs/logs, and gates *new* dispatches before they start. ／ 本パック自体はプロセスを強制終了しない。検知・判定・記録と、新規投入の開始可否の判定だけを行う。

## Contents ／ 収録物

### Core ／ 核
- [SKILL.md](SKILL.md) — Compact troubleshooting index: partial-use guide, non-destructive policy, terms, OS-neutral architecture diagram, full index to all 8 how-to units, reference implementation guide, and verification archives. ／ 困りごとの索引（核）：部分利用の前提、非破壊方針、用語、OS 中立の全体像、全 8 how_to 単位への索引、参照実装と検証記録への案内。

### Standalone how-to units (`reference/howto/`) ／ 独立した how_to 単位（全 8 件・OS 不問）
- [early-detection-and-levels.md](reference/howto/early-detection-and-levels.md) — Leading signals (S0–S6), 4 levels (0–3), asymmetric hysteresis, warm-up handling, and environment-relative calibration. ／ 先行指標・4 段階・非対称ヒステリシス・温まり扱い・閾値較正の原則。
- [concurrency-gate-and-classes.md](reference/howto/concurrency-gate-and-classes.md) — Level-linked concurrency caps, load classes (`remote`/`local`/`heavy`), pre-listed core & pre-registered governance, fail-closed policy, and preventing false-success outputs. ／ 段階連動上限・負荷区分・核リスト・統治系事前登録・fail-closed・拒否出力の偽成功防止。
- [bypass-paths-and-start-check.md](reference/howto/bypass-paths-and-start-check.md) — Auditing 6 bypass paths, scheduled-job start checks (`--heavy`), deferring once-a-day deliverables with fallback, and staggering start times. ／ 集約点外 6 経路の棚卸し・定期ジョブ開始時チェック（`--heavy`）・日次納品物の先送り・開始時刻分散。
- [running-work-and-resident-restart.md](reference/howto/running-work-and-resident-restart.md) — Non-destructive running-work throttling (OS priority lowering such as `nice`/`ionice` on Linux, batch-boundary self-retreat) and the 7-step pre-enable verification procedure for shared resident-process auto-restarts. ／ 走行中処理の非破壊 2 段（OS の優先度引き下げ〔例：Linux の `nice`/`ionice`〕・波区切りでの自主撤退）と、共有常駐プロセス自動再起動の有効化前 7 手順。
- [surge-and-local-stop-flag.md](reference/howto/surge-and-local-stop-flag.md) — Keeping surge instructions inside caps, local stop flag (`SURGE_HOLD`), hold filtering, manual-hold caps, and automatic release. ／ 上限内の段階増強・ローカル停止フラグ・保持中絞り込み・手動ホールドと自動解除。
- [priority-tiered-resume.md](reference/howto/priority-tiered-resume.md) — Resume conditions, 3 priority tiers, three-stage control, serial plan revisions, and the `resumecheck` vs `acquire` FAQ. ／ 復旧条件・3 区分優先再開・三段制御・共有計画の逐次改定・FAQ。
- [external-service-limits.md](reference/howto/external-service-limits.md) — Per-route stops for external API/deploy quotas (HTTP 429, etc.), `Retry-After`, separating preparation from publish, and shared-pool norms. ／ 外部サービス上限・経路単位停止・準備と反映の分離・共有枠の規範（クラウド単独利用可）。
- [rollout-calibration-and-lifecycle.md](reference/howto/rollout-calibration-and-lifecycle.md) — Execution-profile adaptation (always-on / local laptop / cloud), shadow/warning mode rollout, 5-point periodic audit, scale-back/retire stages, and replay re-verification. ／ 実行場所読み替え・影運用（警告モード）・5 観点の定期点検・縮小→一部停止→退役・バックテスト再実施。

### Reference implementation (`reference/`) ／ 参照実装（Linux＋Python の一実例）
- [reference/impl-linux-python.md](reference/impl-linux-python.md) — Complete Linux (`/proc`) + Python 3.11+ stdlib guide: prerequisites, resource-watcher spec, hook log schema, gate CLI & exit codes, 8-step rollout, quick start, and all 39 environment variables. ／ Linux＋Python 参照実装の前提・資源見張り仕様・ログスキーマ・CLI/終了コード・導入 8 手順・クイックスタート・全 39 環境変数。
- Scripts & examples: [`reference/congestion_watch.py`](reference/congestion_watch.py), [`reference/concurrency_gate.py`](reference/concurrency_gate.py), [`reference/start_check.sh`](reference/start_check.sh), [`reference/surge_hold.sh`](reference/surge_hold.sh), [`reference/db_marker.sh`](reference/db_marker.sh), [`reference/core_keys.example.txt`](reference/core_keys.example.txt), [`reference/hook_log.example.jsonl`](reference/hook_log.example.jsonl), [`reference/brief.example.md`](reference/brief.example.md), [`reference/brief.example.json`](reference/brief.example.json).
- License: [LICENSE](LICENSE) (MIT).

### Verification & field archives ／ 検証・実地記録アーカイブ
- [BACKTEST.md](BACKTEST.md) — Replay backtest (detection lead time only; not proof of gate prevention or false-positive rate) plus live episodes (Day F, Day G, resident restart test). ／ バックテスト記録（検知リードタイムの実証に用途限定）および実地観測記録。
- [FIELD_REPORT.md](FIELD_REPORT.md) — Live operation report (Day F), request to agent platforms, and relative-dated month timeline. ／ 運用の 1 日の実地報告・基盤側への要請・事故前後 1 か月の経緯（相対表記のみ）。
- [REVIEW.md](REVIEW.md) — Persona reviews and live-operation audit records (rounds 1–7). ／ ペルソナレビューおよび稼働後実例点検の全記録（第 1〜7 回）。

## Where to put the skill folder ／ スキルのフォルダの置き場

Put this folder, named exactly `<name>` (`congestion-control`), where your agent runtime looks for skills. Several runtimes read `.agents/skills/`; others use their own folder. Check your runtime's documentation; the table below reflects common conventions and may change.

| Runtime | Project folder | Personal folder |
|---|---|---|
| Claude Code | `.claude/skills/<name>/` | `~/.claude/skills/<name>/` |
| GitHub Copilot | `.github/skills/<name>/` (`.agents/skills/` and `.claude/skills/` are also read) | `~/.copilot/skills/<name>/` |
| OpenAI Codex | `.agents/skills/<name>/` | `~/.agents/skills/<name>/` |
| Cursor | `.agents/skills/<name>/` or `.cursor/skills/<name>/` | `~/.cursor/skills/<name>/` |

Keep the folder name equal to `<name>`; some runtimes do not load a skill whose folder name differs. A subagent or custom agent may not load the skill unless its own definition names it.

本フォルダは、名前を `<name>`（`congestion-control`）のままにして、利用するエージェント基盤がスキルを探す場所に置く。`.agents/skills/` を読む基盤が多いが、独自のフォルダを使うものもある。利用する基盤の文書で確かめること。フォルダ名は `<name>` と同じにする（違うと読み込まない基盤がある）。サブエージェントやカスタムエージェントは、その定義でスキルを名指ししないと読み込まないことがある。

## Quick start (Linux reference implementation, about five minutes) ／ クイックスタート（Linux 参照実装、5 分程度）

Linux only (`/proc`), Python 3.11+, GNU `date`. Everything is written to a throwaway folder; nothing touches real state. Full rollout instructions and shadow-mode guidance are in [reference/impl-linux-python.md](reference/impl-linux-python.md) and [reference/howto/rollout-calibration-and-lifecycle.md](reference/howto/rollout-calibration-and-lifecycle.md).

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

## Companion skill: drdaip-ai-leadership ／ 姉妹スキル：drdaip-ai-leadership

This skill covers the *mechanism* layer (early detection, concurrency gating, stop flags, priority-tiered resumption, and external limits). Its sister skill, `drdaip-ai-leadership`, covers the *organization* layer (roles, verification, self-contained delegation, stalls, meetings, and ledgers). Both stand alone and can be used piecemeal or together.

本スキルは「機構」の層を扱い、姉妹スキル `drdaip-ai-leadership` は「組織」の層（役割・検証・委嘱・停滞・会議・台帳）を扱う。両者は単独でも、部分利用での併用でも使える。

## About the author ／ 著者について

Nakamura (Dr.NKMR) is a Japanese occupational physician who runs a small occupational-health practice. In daily production work he supervises a team of AI agents from several vendors — drafting, verification, research, and supervision are divided among them — and these two skills are the operating patterns that came out of that work, written up as reusable how-to references. The design draws on medicine (including immunology), law, and organization theory. When these repositories change, the commit history is the record.

- X: [@drdaip](https://x.com/drdaip)
- Practice: [success-sangyoi.com](https://success-sangyoi.com/en/)

著者の中村（Dr.NKMR）は日本の産業医で、小さな産業医事務所を営んでいる。日々の実務では、複数のベンダーのAIエージェントに起案・検証・調査・監督を分担させて仕事を回しており、この2つのスキルは、その運用の中から生まれた型を、再利用できる how_to として書き出したものである。設計には医学（免疫学を含む）・法学・組織論の視点を取り入れている。両リポジトリの更新の有無と日付は、コミット履歴がそのまま示す。

- X：[@drdaip](https://x.com/drdaip)
- 事務所：[success-sangyoi.com](https://success-sangyoi.com)

## How the work is divided, and what is not published ／ 仕事の分担と、公開していないもの

The AI agents draft, collect, check, and cross-verify. The professional judgments — occupational-health decisions, the final wording of anything issued in the author's name, and every decision that affects a client — are the author's own, and nothing reaches a client without his review. These repositories contain generalized operating patterns only: no client information and no employee health information are published. Apart from the author's own public byline above (name, X account, and practice link), they contain no personal data. Every example is generalized and anonymized, and every file passes a mechanical identifier scan before it goes up.

AIエージェントが担うのは、起案・収集・照合・相互の点検までである。産業医としての専門的な判断、著者の名で出す文書の最終文面、顧問先に影響する決定は全て著者自身が行い、著者の確認を通っていないものが顧問先へ出ることはない。また、このリポジトリにあるのは一般化した運用の型だけであり、顧問先の情報と従業員の健康情報は公開していない。上に書いた著者自身の公開用の表記（氏名、X、事務所へのリンク）を除き、個人を特定する情報は載せていない。事例は全て一般化・匿名化したものであり、ファイルは公開前に識別子の機械走査を通している。
