# Congestion Control for Parallel Agents

A skill pack for keeping parallel AI agent workloads from overwhelming their host: signal-based congestion detection with staged levels (0-3), level-linked concurrency caps, and an operating pattern that keeps surge instructions inside the caps with a local stop flag for instant cancellation.

- [SKILL.md](SKILL.md) — the full skill document (design, thresholds, gate usage, rollout)
- [BACKTEST.md](BACKTEST.md) — replay results against a real incident log, including stated limits
- [REVIEW.md](REVIEW.md) — persona review record and what was changed in response
- Reference implementation under [reference/](reference/)
