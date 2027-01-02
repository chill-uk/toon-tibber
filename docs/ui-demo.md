# Temporary Toon 1 native UI trial

This development package is **not the production installer**. It contains
only our existing QML widgets and a frozen, explicitly labelled synthetic
three-day fixture (January 2, 2027, 12:00 local). No ARM binary, FileIO,
timer, service, network request, RRD access or credentials. Actual native
registration and rendering are not yet validated. The demo uses the
production app alias so it cannot coexist with an installed Tibber app.

Build from the repository on a Mac/Linux development host (Python 3.9+
with Amsterdam timezone data):

```sh
python3 tools/build-ui-demo.py
```

Output: `dist/toon-tibber-ui-demo.tar.gz`. Copy the archive to the test
thermostat with SCP (use legacy `scp -O` if its SSH lacks SFTP). On the
Toon root shell, extract into /tmp and inspect the dry run:

```sh
cd /tmp && tar -xzf toon-tibber-ui-demo.tar.gz && sh /tmp/toon-tibber-ui-demo/ui-demo.sh --dry-run
```

Only after reviewing the dry run and agreeing to a reboot and possible UI
recovery, install explicitly:

```sh
sh /tmp/toon-tibber-ui-demo/ui-demo.sh --apply
```

This checks checksums and conflicts, stages only our own folder, and
creates /qmf/qml/apps/tibber pointing to
/qmf/qml/apps/tibber-demo-0.1.0, using the layout verified for EcoFlow.
No reboot is triggered. To load widgets, manually use `shutdown -r now`
when ready. The demo remains frozen across reboot (no RAM file expiry).
Find the Demo tiles under General and test the daily graph, settings,
and Totals view. Do not remove the native widgets; add demo tiles to
available slots if possible.

## Remove

Before removing a working demo, remove its widgets from the native
picker/layout. Keep the original archive on the Mac; /tmp disappears
at reboot, so copy the archive back and extract it if necessary.

```sh
sh /tmp/toon-tibber-ui-demo/ui-demo.sh --remove
```

This refuses unrelated apps and modified demo files. On success it
removes only the exact matching alias and demo directory; manually reboot
when ready. If the GUI does not start but SSH remains available, copy the
same package back to /tmp, extract and use the same removal command.
If SSH is inaccessible we cannot guarantee remote recovery; use the spare
Toon for initial testing if possible. No RRD/configuration rollback is
needed for this trial, because it does not touch either.

No hardware test has been performed by the build. Host fixtures test
package creation, install, conflict rejection, uninstall, and the actual
QML JS data model.
