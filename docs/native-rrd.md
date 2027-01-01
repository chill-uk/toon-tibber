# Native RRD proof of concept

Observed on rooted Toon 1, January 2027. Toon 2 untested.

## Read-only interfaces

```sh
curl -s 'http://127.0.0.1/hcb_config?action=getPackageConfig.xml&package=hcb_rrd'
curl -s 'http://127.0.0.1/hcb_rrd?action=getRrdData&loggerName=elec_delivered_&rra=5minweek&nullForNaN=1'
curl -s 'http://127.0.0.1/hcb_rrd?action=getRrdData&loggerName=elec_received_&rra=5minweek&nullForNaN=1'
```

The native aggregate counters have offsets relative to raw P1 totals; observed import increments matched. Export increments and precise bin boundaries still require validation. Native five-minute aggregate history is limited to one week.

## Configuration registration

A complete live XML configuration with one appended experimental logger was accepted using the following request format (not an installer):

```sh
curl -s -m 15 -H 'Expect:' --data-urlencode 'action=setPackageConfig' --data-urlencode 'package=hcb_rrd' --data-urlencode 'config@/tmp/rrd-candidate.xml' http://127.0.0.1/hcb_config
```

Without suppressing Expect, the server returned HTTP 417. With it, the response was success and the RRD process PID was unchanged. Existing logger definitions remained present and native import/export readings continued. Full historical archive integrity and restart recovery have not been exhaustively checked. Always back up configuration, compare the live configuration against the candidate baseline, and preserve every existing definition. Merge semantics are not established.

The test logger used integer samples, binLength=900, bins=288, futureBins=200, consolidator=last, minSamplesPerBin=1, saveInterval=1. Its archive was 1152 bytes, confirming four bytes per configured bin and no extra allocation for future bins.

## Sample writes

The local endpoint accepts URL-encoded JSON mapping epoch seconds to integer values:
```text
/hcb_rrd?action=setRrdData&loggerName=TEST_LOGGER&rra=TEST_ARCHIVE&samples=ENCODED_JSON
```
Only write to dedicated project loggers. Historical, negative, overwrite, batch and future samples were retrieved exactly. A future write to an archive with zero future bins was rejected. Floating-point HTTP reads displayed two decimal places; fixed-point integers avoid that interface limitation. INT32_MAX was observed as the missing-value sentinel.

Archive files reside under /mnt/data/qmf/var/hcb_rrd. Configuration is persisted at /mnt/data/qmf/config/config_hcb_rrd.xml. No proprietary binaries or household-specific identifiers are included here.
