# Roadmap

- [x] Verify custom native RRD registration without restarting service.
- [x] Verify signed integer, batch, overwrite and future writes.
- [x] Check existing logger definitions and ongoing native meter readings.
- [ ] Verify archive rollover, restart persistence and historical integrity.
- [ ] Validate quarter-boundary semantics, active export and counter resets.
- [ ] Implement safe idempotent installer with backup, validation and rollback.
- [ ] Implement lightweight ARM-compatible C backend and host tests.
- [ ] Verify Tibber quarter-hour import/export price access, taxes and contract rules.
- [ ] Implement reconciliation, missing-data handling and restart recovery.
- [ ] Build QtQuick-compatible price, usage and financial widgets.
- [ ] Validate Toon 2 separately.

No production deployment until the validation gates are met.
