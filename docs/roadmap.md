# Roadmap

- [x] Verify custom native RRD registration without restarting service.
- [x] Verify signed integer, batch, overwrite and future writes.
- [x] Check existing logger definitions and ongoing native meter readings.
- [ ] Verify archive rollover, restart persistence and historical integrity.
- [x] Observe future-labelled incomplete native RRD bins; use UTC end boundaries and conservative grace.
- [ ] Validate exact meter boundary reporting latency, active export and counter resets on hardware.
- [x] Implement safe idempotent installer with backup, validation and rollback; host fixtures pass.
- [x] Verify installer application and idempotency on Toon 1; native import logging continues.
- [ ] Validate rollback and restart persistence on Toon 1.
- [x] Implement one-shot C quarter-hour aggregation and guarded backfill; host fixtures pass.
- [x] Validate initial ARM build, dry-run energy figures, explicit backfill and sampled readback on Toon 1.
- [x] Implement bounded incremental collection, write-diff/readback and checkpoint scheduler with host tests.
- [ ] Validate updated collector/scheduler on Toon 1 (paused pending native subscription experiment).
- [x] Verify native query-time quarter-hour difference resampling with a leading interval.
- [x] Implement guarded short native subscription probe; host fixtures pass.
- [x] Verify initial parallel native P1 listener fan-out on Toon 1 without a restart.
- [x] Verify continued one-minute probe import updates and matching five-minute boundaries.
- [ ] Verify active export, permanent 15-minute boundary behavior, missing notifications, flash writes and restart.
- [x] Implement optional permanent native counter profile and fill-only manual recovery using retained counters; host fixtures pass.
- [x] Implement guarded two-stage RAM/off-device installation backup with independent checksum receipt; host fixtures pass.
- [ ] Validate RAM/off-device installation and rollback on Toon 1.
- [ ] Install/test permanent counters on Toon 1; decide source transition and automatic long-range catch-up and boot service.
- [x] Verify Toon 1 HTTPS connectivity and authenticated Tibber API access (empty price list).
- [x] Implement fixture-tested bounded daily/history price backend, explicit optional export adjustment and variable-cost reconciliation.
- [x] Verify ARM pricing build and execution, authenticated empty-price handling and read-only settlement on Toon 1.
- [ ] Verify real non-empty quarter-hour prices, Dutch contract import/export rules and on-device financial writes.
- [ ] Implement reconciliation, missing-data handling and restart recovery.
- [x] Build offline QtQuick-compatible price, usage and financial widget candidates with synthetic snapshots and JavaScript fixtures.
- [x] Verify standalone desktop QML component fixtures in CI.
- [x] Implement bounded read-only RRD snapshot publishing and C-to-QML model fixtures.
- [ ] Validate updated ARM binary, live snapshot queries, FileIO and native Toon registration on hardware.
- [x] Add current-year monthly and year-to-date summary publisher and UI with fixtures.
- [ ] Validate bounded year scans and summary rendering on hardware; implement automatic/incremental refresh and prior-year browsing.
- [ ] Validate Toon 2 separately.

No production deployment until the validation gates are met.
