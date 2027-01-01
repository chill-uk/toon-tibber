# Off-device installation backup (experimental)

The ordinary installer stores a full installation recovery copy and
reserves room for rollback on permanent flash. On a constrained Toon 1,
the optional two-stage workflow instead stages the installation copy in
`/var/volatile` (verified tmpfs), transfers it to another machine and
requires a separately computed checksum receipt before applying.

This is not a reduction of the 8 MiB flash reserve and does not rely on
UBIFS compression. The flash budget includes new archives and space for
a later full rollback snapshot; the RAM budget includes the current
installation snapshot, overhead and a separate 8 MiB RAM reserve.
No system cache or log deletion is required. The fixture-only variable
`TOON_RAM_ROOT` selects a test mount; the installer checks that it is
actually tmpfs in production.

## 1. Read-only preflight on Toon

For permanent native counter archives use the existing installed
retention:

```sh
sh /tmp/rrd-install.sh --native-counters --years 5 --dry-run --off-device
```

If either storage check fails, stop. The existing standard dry-run and
apply syntax continue to use persistent on-device backup storage.

## 2. Prepare on Toon

After reviewing the plan and stopping other integration/configuration
writers:

```sh
sh /tmp/rrd-install.sh --native-counters --years 5 --prepare-off-device
```

The installer locks cooperating writers, verifies existing definitions
and file sizes, builds an additive candidate, copies original live/disk
XML and all RRA/DAT files, and hashes the snapshot. It validates again
before releasing the lock. The only snapshot is in RAM; no registration
POST or archive writes are made by this phase.

It prints a path such as `/var/volatile/toon-tibber-install.XXXXXX`.
Record the exact path. If preparation fails, do not apply or use an
incomplete directory. RAM files disappear upon reboot.

## 3. Transfer and verify on the Mac

Set STAGE to the actual directory basename printed by the installer
(not the example below). These commands assume the existing Toon SSH
key and hostname; adapt them for other installations.

```sh
(
    set -eu
    set -o pipefail
    umask 077
    STAGE=toon-tibber-install.XXXXXX
    DEST="$HOME/Documents/Toon-analysis/tibber-backups"
    mkdir -p "$DEST"
    cd "$DEST"
    test ! -e "$STAGE"
    scp -O -i "$HOME/Documents/ToonRooter/id_rsa" -o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedAlgorithms=+ssh-rsa -r "root@eneco-001-265519:/var/volatile/$STAGE" .
    (
        cd "$STAGE"
        md5 -r original.xml disk.xml candidate.xml years profile added archive-manifest prepared-epoch
        find archives -type f -exec md5 -r {} \;
    ) | awk '{print $1,$2}' | LC_ALL=C sort > "$STAGE.verified.md5"
    test -s "$STAGE.verified.md5"
    diff -u "$STAGE/checksums.md5" "$STAGE.verified.md5"
    scp -O -i "$HOME/Documents/ToonRooter/id_rsa" -o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedAlgorithms=+ssh-rsa "$STAGE.verified.md5" "root@eneco-001-265519:/var/volatile/$STAGE.verified.md5"
    echo 'Off-device checksum verification completed.'
)
```

If there is any error or mismatch, stop rather than applying. Keep the
copy private: it contains household history and configuration.

## 4. Apply on Toon

Replace both example paths with the actual prepared basename:

```sh
sh /tmp/rrd-install.sh --apply-prepared /var/volatile/toon-tibber-install.XXXXXX --verified-manifest /var/volatile/toon-tibber-install.XXXXXX.verified.md5 --confirm-off-device-backup
```

The receipt must be the manifest computed from the copied files, not a
copy of the prepared manifest itself. The explicit confirmation is an
operator assertion that the backup is safely retained off-device; the
installer can compare the receipts but cannot prove remote persistence.
MD5 here detects inadvertent transfer corruption, not hostile tampering.

The installer reacquires the lock, rehashes the staged files, checks
the external receipt, validates original live and disk XML, reconstructs
the candidate from the saved original, validates existing archive
inventory, checks free RAM and flash again, and checks for configuration
changes immediately before POST. Retention and profile come from the
verified preparation rather than being specified again. Preparation
expires after 30 minutes or on a backwards clock jump. If stale, prepare
and transfer a new snapshot.

An unchanged candidate already installed with valid archives is a no-op
on a repeated prepared apply within the allowed time window. A timeout
or error does not cause automatic retries or rollback. Retain the RAM
copy for inspection in that case.

## 5. Cleanup and rollback

After successful installation and verification, the RAM staging copy and
receipt can be removed using their exact paths. Do not remove the Mac
backup. Nothing is automatically deleted by the installer.

If rollback is required later, copy the verified backup directory from
the Mac back into RAM, then run the ordinary guarded rollback command
with its exact restored directory:

```sh
sh /tmp/rrd-install.sh --rollback /var/volatile/toon-tibber-install.XXXXXX --confirm-rollback
```

For these backups rollback checks the checksum manifest as well as saved
original/candidate XML. It still creates a fresh persistent recovery
snapshot of the current archives before restoring configuration. It
requires free space and no unrelated configuration changes, and may
remove the newly registered archive definitions/data. No live archive
file is manually deleted and no service is restarted. The fresh
rollback snapshot is retained, and should also be copied off-device
and verified before local cleanup.

As with standard installation, native archive contents can advance
during the snapshot and transfer. Configuration and archive inventory
checks do not provide a transactional byte-for-byte history snapshot
or protect against non-cooperating writers. Keep the interval between
prepare and apply short and retain any newer recovery copies. Hardware
validation of this optional path is pending.
