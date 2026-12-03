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

## Using it as a Muse skill

Copy `SKILL.md` (and `reference/` alongside it) into your skills directory — Muse and Claude Code both load skills in this format — and adapt the thresholds to your host — the document explains how to calibrate them from your own normal-day measurements. Start in shadow mode: run the watcher and read the brief for a while before wiring the gate into your dispatch points.

## Honest limits

Thresholds are environment-specific and were calibrated in-sample; the gate only governs dispatch points that actually call it; and the backtest demonstrates detection lead time, not that the incident would have been prevented. The skill says all of this in its own text, on purpose.
