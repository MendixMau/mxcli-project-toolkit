**From:** ChristmasGift2
**Date:** 2026-12-19
**Kind:** metrics
**Field evidence:** metrics-ledger.tsv from ChristmasGift2: 81 exec rows; summary only, no script names
**Proposed target:** see per-item notes below

---

```
== metrics-trend: 80 execs, 2026-12-18 → 2026-12-20

outcomes
  applied, clean gate+lint   66 (82%)
  applied, lint rose         0 (0%)
  applied, other             0 (0%)
  gate failed / rolled back  5 (6%)
  blocked / refused          6 (8%)
  snapshot restores          5
  blocked by guard: mxbuild-gate 5, uncommitted-model 5, mxcli-check 1

speed (elapsed seconds per exec)
  median 34   worst 110   runs 80
  first half median 36 → second half median 31 (-5)

score (mxcli report, 0-100; 1 points: 1 at module close)
  first 2026-12-19 (module close) → last 2026-12-19 (module close)
  overall          39.9 →   39.9   +0.0
  security           55 →     55   +0
  quality             0 →      0   +0
  architecture        4 →      4   +0
  performance        85 →     85   +0
  naming             76 →     76   +0
  design             52 →     52   +0
  other               0 →      0   +0
  violations        264 →    264   +0
```
