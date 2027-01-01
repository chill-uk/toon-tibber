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
- [ ] Verify continued probe updates, active export, boundary behavior and restart.
- [ ] Decide permanent storage and boot service after the probe.
- [x] Verify Toon 1 HTTPS connectivity and authenticated Tibber API access (empty price list).
- [x] Implement fixture-tested bounded daily/history price backend, explicit optional export adjustment and variable-cost reconciliation.
- [ ] Verify real non-empty quarter-hour prices, Dutch contract import/export rules, ARM build and on-device readback.
- [ ] Implement reconciliation, missing-data handling and restart recovery.
- [ ] Build QtQuick-compatible price, usage and financial widgets.
- [ ] Validate Toon 2 separately.

No production deployment until the validation gates are met.
