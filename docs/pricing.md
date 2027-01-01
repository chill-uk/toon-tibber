# Tibber pricing and variable-cost backend

Host fixture-tested; authenticated HTTPS and an empty subscription price
response were observed on rooted Toon 1. Non-empty live Tibber prices,
contract-specific return tariffs, ARM build/device execution and physical
RRD persistence still need validation. No automatic startup changes.

## Build and copy

On a development machine with Docker and ARM emulation:

```sh
sh scripts/build-toon1.sh
```

The existing pinned armel/glibc 2.19 builder now also builds
`dist/toon1/toon-tibber-pricing` and generates `pricing-abi.txt`.
Copy that executable and the four scripts below into one directory on Toon
(e.g. /tmp), over SCP:

- scripts/fetch-prices.sh
- scripts/settle-costs.sh
- scripts/pricing-common.sh
- scripts/rrd-install.sh

Set the executable mode on the new binary (`chmod 700 /tmp/toon-tibber-pricing`).
The six project RRDs must already exist for any apply operation. Use the same
retention as installed (default five years).

## Token setup (local)

Create a personal token through the
[Tibber developer portal](https://developer.tibber.com/settings/access-token).
For this first version, exactly one home must be visible to the token;
multiple homes are rejected instead of guessing. Do not copy tokens to
GitHub, QML, screenshots or chat.

On the rooted Toon, create a private token file. This subshell restores
terminal echo on exit and does not put the token into command history:

```sh
(
    set +x
    set -eu
    umask 077
    dir=/mnt/data/tsc/toon-tibber
    mkdir -p "$dir"
    tmp=$(mktemp "$dir/token.XXXXXX")
    trap 'stty echo 2>/dev/null || :; rm -f "$tmp"' EXIT
    trap 'exit 1' HUP INT TERM
    printf 'Tibber token: '
    stty -echo
    read -r TOKEN
    stty echo
    echo
    case "$TOKEN" in ''|*[!a-zA-Z0-9._~-]*) echo 'Invalid token'; exit 1;; esac
    printf '%s\n' "$TOKEN" > "$tmp"
    unset TOKEN
    chmod 600 "$tmp"
    mv -f "$tmp" "$dir/token"
)
```

The wrapper requires a regular, non-symlink token file owned by the current
user with mode 600 or 400. The permission check uses numeric BusyBox
`ls -ldn` output (no `stat` applet required). Override its path with `--token-file PATH`.
The file is plaintext and must remain private; root can read it. The header
is passed to curl over stdin, not an external process argument, and TLS
certificate checks remain enabled. Do not execute it with shell tracing.
The device's existing CA store and clock must remain valid. API responses
are temporary, not persistent JSON caches; RRD is the price cache.

## Read-only price preview

```sh
sh /tmp/fetch-prices.sh --dry-run
```

Queries the [official GraphQL endpoint](https://developer.tibber.com/docs/guides/calling-api)
for today and tomorrow using explicit `QUARTER_HOURLY` resolution, requesting
startsAt, total, energy, tax, currency. Prints CSV with UTC epoch start keys,
import tariff, spot price, tax component and (by default blank) export tariff
in integer microEUR/kWh. An empty response exits successfully with a message
and no writes. Missing slots are never filled with zero; malformed JSON,
GraphQL errors, multiple homes, duplicate UTC keys, invalid timestamps,
non-EUR currencies and out-of-range values are rejected.

The first version uses the API's `total` for the variable import price, without
adding `tax` again. Confirm this against Dutch contract/invoice pricing before
treating the result as billing-grade. Spot price and tax are diagnostic only.
It does not include daily charges, network fees or annual settlement/netting.

A bounded history request is available:

```sh
sh /tmp/fetch-prices.sh --dry-run --history-days 7
```

Uses `priceInfoRange(resolution: QUARTER_HOURLY, last: 672)` and the
connection's nodes. `--history-days N` controls the number of requested
quarter-hour samples (N × 96, max 672), not exact local calendar dates.
Provider coverage, pagination and results before the contract start are
not guaranteed. No arbitrary older historical requests in this implementation.
To replay a private saved API response without contacting Tibber, use
`--json PATH` (with the matching history option, if applicable).

## Separate export prices

No export pricing formula has been verified for this Dutch contract.
The default leaves the export price RRD untouched. An optional
`--export-adjustment SIGNED_MICROEUR_PER_KWH` is available only for contracts
whose verified effective export rate is spot price plus a constant signed
adjustment in the same units. This explicitly chosen rule is applied to
each fetched sample, including negative prices. It is not a built-in Tibber
tariff, and is not suitable for contracts with other formulas or changing
adjustments. Do not use it to backfill across tariff changes without
verifying applicability. Prior to a verified export rule, omit it.

## Explicit writes and settlement

After inspecting a real dry-run response, and only with the installed
retention:

```sh
sh /tmp/fetch-prices.sh --apply --years 5
sh /tmp/settle-costs.sh --dry-run --days 1
```

Price apply uses the installer lock and exact six-logger preflight. It
bounds the local queries, verifies the complete destination timestamp range,
writes changed valid values only, in batches of 12, then reads them back.
Price samples are keyed by start epoch, not end. The window allows up to
eight days in the past and 199 quarters after the current quarter boundary.
The native future range still needs validation with real live prices.
Missing, empty or failed API results never clear cached prices.

Settlement reads the four existing project energy/price archives. It
processes completed quarters (two-minute grace) only and emits
`start_epoch,import_cost,export_revenue` CSV in integer microEUR. Both
directions are independent. The signed 64-bit intermediate is
Wh × microEUR/kWh; division by 1000 rounds to nearest microEUR, half away
from zero. Input prices are decimal-rounded to nearest microEUR/kWh, half
away from zero. Negative energy, missing energy/price or a value outside
the signed RRD storage range yields a blank, not zero. Even valid zero Wh
requires a valid tariff. Negative prices yield negative cost or revenue.

After comparing real inputs and results:

```sh
sh /tmp/settle-costs.sh --apply --days 1 --years 5
```

A missing input leaves an existing calculated value untouched (not a
claim that the source is currently valid). Repeat after delayed prices
or energy arrive; overlapping recalculations are idempotent and can
recover partial writes. No cross-archive atomicity; a failure stops and
may leave earlier batches written. The calculation does not poll raw
P1, alter native loggers or depend on the EcoFlow integration.
For older retained Wh and tariff samples, use explicit UTC quarter-aligned
`--from START_EPOCH --to END_EPOCH` (exclusive end, maximum seven days
per request). Repeat bounded adjacent ranges as needed. No daemon or boot
service is installed yet. Use a manual bounded replay after a restart; the RRD remains the cache. Hardware verification gates
remain before enabling automatic jobs. The energy archive input is the
existing quarter-hour Wh archive, not the experimental cumulative probe.

## Tests

```sh
python3 -m unittest discover -s tests -v
sh tests/run-busybox.sh  # if BusyBox is installed
```

Synthetic tests cover daily DST counts, explicit UTC offsets, negative
tariffs, precision, historical result shape, missing data, invalid JSON,
signed readback, settlement, empty API results, private token permissions,
mocked curl, repeat writes and readback failure. No private prices or
credentials and no live device calls.
