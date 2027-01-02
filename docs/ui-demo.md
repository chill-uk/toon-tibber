# Temporary Toon 1 native UI trial

This development package is **not the production installer**. It contains
only our existing QML widgets and a frozen, explicitly labelled synthetic
three-day fixture (January 2, 2027, 12:00 local). No ARM binary, FileIO,
backend polling, service, network request, RRD access or credentials. A ten-second
UI-only timer refreshes native chooser thumbnails. Version 0.1.0 registered all
five tiles on Toon 1, but displayed blank thumbnails under General. Version
0.1.1 uses the optional EcoFlow picker mechanism; all five chooser previews,
home tiles and day navigation were verified on a physical Toon 1. Version 0.1.2
refined the dashboard. Version 0.1.3 introduces the approved Energy history
layout: dropdown, segmented unit and calendar selectors, summary card and
dual-axis chart; device validation is pending. The demo uses the
production app alias so it cannot coexist with an installed Tibber app.

Build from the repository on a Mac/Linux development host (Python 3.9+
with Amsterdam timezone data):

```sh
python3 tools/build-ui-demo.py
```

Output: `dist/toon-tibber-ui-demo-0.1.3.tar.gz`. Copy the archive to the test
thermostat with SCP (use legacy `scp -O` if its SSH lacks SFTP). On the
Toon root shell, extract into /tmp and inspect the dry run:

```sh
cd /tmp && tar -xzf toon-tibber-ui-demo-0.1.3.tar.gz && sh /tmp/toon-tibber-ui-demo/ui-demo.sh --dry-run
```

Only after reviewing the dry run and agreeing to a reboot and possible UI
recovery, install explicitly:

```sh
sh /tmp/toon-tibber-ui-demo/ui-demo.sh --apply
```

This checks checksums and conflicts, stages only our own folder, and
creates /qmf/qml/apps/tibber pointing to
/qmf/qml/apps/tibber-demo-0.1.3, using the layout verified for EcoFlow.
No reboot is triggered. To load widgets, manually use `shutdown -r now`
when ready. The demo remains frozen across reboot (no RAM file expiry).
Find the five tiles under Tibber demo (General with a D prefix if the optional
bridge is unavailable) and test the daily graph, settings,
and Day, Month and Year views. Do not remove the native widgets; add demo tiles to
available slots if possible.

## Upgrade from 0.1.0, 0.1.1 or 0.1.2

Keep the original installed-version archive; the removal script verifies the exact
installed content. Before upgrading, remove any demo tiles from the home
layout. Transfer both the original and new archives, then extract them
into separate RAM directories:

```sh
mkdir -p /tmp/tibber-old /tmp/tibber-new
tar -xzf /tmp/toon-tibber-ui-demo-0.1.2.tar.gz -C /tmp/tibber-old # substitute the exact installed version
tar -xzf /tmp/toon-tibber-ui-demo-0.1.3.tar.gz -C /tmp/tibber-new
(cd /tmp/tibber-new/toon-tibber-ui-demo && sha256sum -c SHA256SUMS)
```

Only after both extractions and the checksum check succeed, remove the
old demo with its own script and dry-run the new one:

```sh
sh /tmp/tibber-old/toon-tibber-ui-demo/ui-demo.sh --remove && sh /tmp/tibber-new/toon-tibber-ui-demo/ui-demo.sh --dry-run
```

The older uninstallers refuse runtime-generated .qmlc/.jsc files. If this happens,
inspect the unexpected files and remove only regular caches in the old
demo directory whose matching source belongs to the verified old package.
Do not delete native or EcoFlow caches. From 0.1.2 this check is automated.

If successful, apply the new package without an intervening reboot:

```sh
sh /tmp/tibber-new/toon-tibber-ui-demo/ui-demo.sh --apply
```

Reboot once when ready; if new installation fails, restore the old demo
with its original `--apply` before rebooting. Do not remove any other app.

## Remove

Before removing a working demo, remove its widgets from the native
picker/layout. Keep the original archive on the Mac; /tmp disappears
at reboot, so copy the archive back and extract it if necessary.

```sh
sh /tmp/toon-tibber-ui-demo/ui-demo.sh --remove
```

This refuses unrelated apps, modified demo files and unknown entries.
It permits only regular .qmlc/.jsc caches paired with verified packaged sources;
symlinks, directories and unpaired caches are rejected. On success it
removes only the exact matching alias and demo directory; manually reboot
when ready. If the GUI does not start but SSH remains available, copy the
same package back to /tmp, extract and use the same removal command.
If SSH is inaccessible we cannot guarantee remote recovery; use the spare
Toon for initial testing if possible. No RRD/configuration rollback is
needed for this trial, because it does not touch either.

The 0.1.3 dashboard has not yet been hardware-tested. Host fixtures test
package creation, install, conflict rejection, uninstall, and the actual
QML JS data model.


## Energy history

Choose Grid import, Grid export, Electricity prices or Net cost from the
dropdown. The import/export charts switch between kWh and euros, with the
respective price line on the right axis (ct/kWh). Price-only and net-cost
views have a fixed unit. Tap a bar to inspect its period and tap × to close.
Use previous/next to change dates and tap the central date to return to the
current period.

The day chart displays actual quarter bins (including 92/100-quarter DST
days); unclosed energy is not displayed as final. Negative values remain
signed, and missing values are gaps, not zeros. Month bars use only daily
data available in the existing recent snapshot; the summary card can use
the existing calendar summary when available. Year bars use existing monthly
summary records. The current month/year is measured through the summary
cutoff, not a forecast or final bill. Aggregated rate lines are effective
energy-weighted prices from complete energy and settlement inputs, not
historical market rate averages; missing/zero-energy effective rates are
unavailable. The aggregate Electricity prices view shows these effective
rates rather than inventing older quarter tariffs. No new RRD reads, writes,
loggers or backend changes are introduced.

The QML workflow creates a `toon1-ui-preview` artifact with all four
dropdown views, month/year, the open dropdown, quarter details and dim mode.
