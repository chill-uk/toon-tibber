"""Offline fixture tests; no thermostat or external network needed."""
import json
import os
from pathlib import Path
import tempfile
import unittest
import xml.etree.ElementTree as ET
from shell_fixture import run_shell_fixture

SCRIPT = Path(__file__).resolve().parents[1] / "scripts/rrd-install.sh"
NATIVE = """<Config packageRevision="235">
 <sysConfig><locale>en_GB</locale><timezone>Europe/Amsterdam</timezone></sysConfig>
 <rrdLogger><package>hcb_rrd</package><uuid>fixture-native</uuid>
 <name>elec_delivered_</name><sampleType>integer</sampleType>
 <rra><name>5minweek</name><bins>10</bins></rra></rrdLogger>
</Config>"""
# Synthetic bindings (not real household UUIDs).
PROBE_NATIVE = """<Config packageRevision="235"><sysConfig><locale>en_GB</locale></sysConfig>
<rrdLogger><package>hcb_rrd</package><uuid>fixture-native</uuid>
<name>elec_delivered_</name><internalAddress>elec_delivered_</internalAddress>
<deviceUuid>aaaaaaaa-1111-4111-8111-111111111111</deviceUuid>
<deviceVar>CurrentElectricityQuantity</deviceVar><deviceSvc>ElectricityQuantityMeter</deviceSvc>
<sampleType>integer</sampleType><rra><binLength>300</binLength><bins>2016</bins>
<consolidator>last</consolidator><name>5minweek</name></rra></rrdLogger>
<rrdLogger><package>hcb_rrd</package><uuid>fixture-export</uuid>
<name>elec_received_</name><internalAddress>elec_received_</internalAddress>
<deviceUuid>bbbbbbbb-2222-4222-8222-222222222222</deviceUuid>
<deviceVar>CurrentElectricityQuantity</deviceVar><deviceSvc>ElectricityQuantityMeter</deviceSvc>
<sampleType>integer</sampleType><rra><binLength>300</binLength><bins>2016</bins>
<consolidator>last</consolidator><name>5minweek</name></rra></rrdLogger></Config>"""
MOCK = r'''#!/usr/bin/env python3
import os, sys, json, pathlib, xml.etree.ElementTree as E
root=pathlib.Path(os.environ["TOON_DATA_ROOT"])
disk=root/"qmf/config/config_hcb_rrd.xml"
live=root/"live.xml"
rrd=root/"qmf/var/hcb_rrd"
args=sys.argv[1:]
assert args[-1].startswith("http://127.0.0.1/hcb_config")
if "action=getPackageConfig.xml" in args[-1]:
    if (root/"change-on-get").exists():
        count=root/"get-count"
        n=int(count.read_text()) if count.exists() else 0
        count.write_text(str(n+1))
        if n==1:
            changed=live.read_text().replace("en_GB","nl_NL")
            live.write_text(changed); disk.write_text(changed)
    print(live.read_text(),end="")
    sys.exit(0)
assert args[args.index("-H")+1]=="Expect:"
assert "action=setPackageConfig" in args and "package=hcb_rrd" in args
candidate=pathlib.Path(next(a[7:] for a in args if a.startswith("config@"))).read_text()
with (root/"posts").open("a") as f: f.write("POST\n")
mode=os.environ.get("MOCK_MODE","")
if mode=="reject":
    print('{"result":"error"}'); sys.exit(0)
if mode=="timeout":
    sys.exit(28)
old={x.findtext("uuid"):x for x in E.fromstring(live.read_text()).findall("rrdLogger")}
new={x.findtext("uuid"):x for x in E.fromstring(candidate).findall("rrdLogger")}
for key,x in old.items():
    if key in new:
        assert E.tostring(x).replace(b"\n",b"").replace(b" ",b"")==E.tostring(new[key]).replace(b"\n",b"").replace(b" ",b"")
    else:
        for p in rrd.glob(key+"*"): p.unlink()
for key,x in new.items():
    if key not in old:
        (rrd/(key+".dat")).write_bytes(b"fixture")
        for a in x.findall("rra"):
            (rrd/(key+"-"+a.findtext("name")+".rra")).write_bytes(b"\xff"*(4*int(a.findtext("bins"))))
live.write_text(candidate); disk.write_text("\n "+candidate)
if mode=="archive-loss": (rrd/"fixture-native-5minweek.rra").unlink()
print('{"result":"ok"}')
'''
class Installer(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root=Path(self.tmp.name)
        self.rrd=self.root/"qmf/var/hcb_rrd"
        self.rrd.mkdir(parents=True)
        self.disk=self.root/"qmf/config/config_hcb_rrd.xml"
        self.disk.parent.mkdir(parents=True)
        self.live=self.root/"live.xml"
        self.set_config(NATIVE)
        self.native=self.rrd/"fixture-native-5minweek.rra"
        self.native.write_bytes(b"historical data!"*3)
        self.original_data=self.native.read_bytes()
        (self.rrd/"fixture-native.dat").write_text("native metadata")
        self.bin=self.root/"bin"
        self.bin.mkdir()
        (self.bin/"curl").write_text(MOCK)
        (self.bin/"curl").chmod(0o755)
        self.env=dict(os.environ,TOON_DATA_ROOT=str(self.root),PATH=str(self.bin)+":"+os.environ["PATH"])
    def set_config(self, value):
        self.live.write_text(value)
        self.disk.write_text("\n "+value)
    def run_installer(self,*args,ok=True,mode=""):
        result=run_shell_fixture(SCRIPT,*args,mock_dir=self.bin,env=dict(self.env,MOCK_MODE=mode),
                                 text=True,capture_output=True)
        self.assertEqual(result.returncode==0,ok,result.stdout+result.stderr)
        return result.stdout+result.stderr
    def posts(self):
        p=self.root/"posts"
        return len(p.read_text().splitlines()) if p.exists() else 0
    def backup(self):
        return next((self.root/"tsc/toon-tibber").glob("install.*"))
    def test_dry(self):
        out=self.run_installer()
        self.assertIn("4217920 bytes",out)
        self.assertEqual(self.posts(),0)
        self.assertFalse((self.root/"tsc").exists())
    def test_apply_idempotency_rollback(self):
        self.run_installer("--apply","--years","1")
        loggers=ET.parse(self.live).getroot().findall("rrdLogger")
        self.assertEqual(len(loggers),7)
        for logger in loggers[1:]:
            a=logger.find("rra")
            future=200 if logger.findtext("name").endswith("_price") else 0
            self.assertEqual(int(a.findtext("futureBins")),future)
            self.assertEqual(int(a.findtext("bins")),366*96+future)
        self.assertEqual(self.native.read_bytes(),self.original_data)
        backup=self.backup()
        self.assertEqual((backup/"archives"/self.native.name).read_bytes(),self.original_data)
        self.run_installer("--apply","--years","1")
        self.assertEqual(self.posts(),1)
        self.run_installer("--apply","--years","2",ok=False)
        self.run_installer("--rollback",str(backup),ok=False)
        self.run_installer("--rollback",str(backup),"--confirm-rollback")
        self.assertEqual(self.posts(),2)
        self.assertEqual(self.native.read_bytes(),self.original_data)
        self.assertEqual(ET.parse(self.live).getroot().findall("rrdLogger")[0].findtext("uuid"),"fixture-native")
        self.run_installer("--rollback",str(backup),"--confirm-rollback")
        self.assertEqual(self.posts(),2)
    def test_collision(self):
        self.set_config(NATIVE.replace("elec_delivered_","tibber_import_energy"))
        self.run_installer("--apply",ok=False)
        self.assertEqual(self.posts(),0)
    def test_orphan(self):
        (self.rrd/"37990087-3dbc-57a9-832f-5a594cfedc2f-15min.rra").touch()
        self.run_installer("--apply",ok=False)
        self.assertEqual(self.posts(),0)
    def test_low_flash(self):
        df=self.bin/"df"
        df.write_text("#!/bin/sh\necho 'Filesystem 1K-blocks Used Available Use% Mounted on'\necho 'fixture 100 99 1 99% /'\n")
        df.chmod(0o755)
        self.assertIn("Insufficient flash",self.run_installer("--apply",ok=False))
        self.assertEqual(self.posts(),0)
    def test_invalid_xml(self):
        self.set_config(NATIVE.replace("</rrdLogger>",""))
        self.run_installer("--apply",ok=False)
        self.assertEqual(self.posts(),0)
    def test_disk_mismatch(self):
        self.disk.write_text(NATIVE.replace("en_GB","nl_NL"))
        self.run_installer("--apply",ok=False)
        self.assertEqual(self.posts(),0)
    def test_concurrent_change(self):
        (self.root/"change-on-get").touch()
        self.run_installer("--apply",ok=False)
        self.assertEqual(self.posts(),0)
    def test_rejection(self):
        self.run_installer("--apply",mode="reject",ok=False)
        self.assertEqual(self.posts(),1)
        self.assertTrue(self.backup().exists())
    def test_timeout(self):
        self.assertIn("outcome uncertain",self.run_installer("--apply",mode="timeout",ok=False))
        self.assertEqual(self.posts(),1)
    def test_native_archive_loss(self):
        self.assertIn("Existing archive missing",self.run_installer("--apply",mode="archive-loss",ok=False))
        self.assertEqual(self.posts(),1)
        self.assertTrue((self.backup()/"archives"/self.native.name).exists())
    def test_rollback_drift(self):
        self.run_installer("--apply","--years","1")
        self.set_config(self.live.read_text().replace("en_GB","nl_NL"))
        self.run_installer("--rollback",str(self.backup()),"--confirm-rollback",ok=False)
        self.assertEqual(self.posts(),1)
    def test_partial_install_preserves_existing_project_archive(self):
        self.run_installer("--apply","--years","1")
        root=ET.parse(self.live).getroot()
        first=root.findall("rrdLogger")[1]
        previous=first.findtext("uuid")
        retained=self.rrd/(previous+"-15min.rra")
        retained.write_bytes(b"\x01"+retained.read_bytes()[1:])
        before=retained.read_bytes()
        for logger in root.findall("rrdLogger")[2:]:
            uid=logger.findtext("uuid")
            root.remove(logger)
            for path in self.rrd.glob(uid+"*"):
                path.unlink()
        self.set_config(ET.tostring(root, encoding="unicode"))
        self.run_installer("--apply","--years","1")
        self.assertEqual(retained.read_bytes(),before)
        self.assertEqual(len(ET.parse(self.live).getroot().findall("rrdLogger")),7)
    def test_duplicate_definition(self):
        self.run_installer("--apply","--years","1")
        root=ET.parse(self.live).getroot()
        root.append(root.findall("rrdLogger")[1])
        self.set_config(ET.tostring(root, encoding="unicode"))
        self.run_installer("--apply","--years","1",ok=False)
        self.assertEqual(self.posts(),1)
    def test_lock(self):
        lock=self.root/"tsc/toon-tibber/rrd-install.lock"
        lock.mkdir(parents=True)
        self.run_installer("--apply",ok=False)
        self.assertTrue(lock.exists())
        self.assertEqual(self.posts(),0)
    def test_native_probe_dry_and_missing_binding(self):
        self.run_installer("--native-probe",ok=False)
        self.set_config(PROBE_NATIVE)
        out=self.run_installer("--native-probe","--dry-run")
        self.assertIn("480 bytes",out)
        self.assertIn("1minprobe",out)
        self.assertEqual(self.posts(),0)
        self.assertFalse((self.root/"tsc").exists())
    def test_native_probe_apply_idempotency_rollback_preserves_production(self):
        self.set_config(PROBE_NATIVE)
        self.run_installer("--apply","--years","1")
        baseline=self.live.read_text()
        # A previously populated production archive must survive the probe.
        energy=self.rrd/"37990087-3dbc-57a9-832f-5a594cfedc2f-15min.rra"
        energy.write_bytes(b"\x01"+energy.read_bytes()[1:])
        before=energy.read_bytes()
        self.run_installer("--native-probe","--apply")
        loggers=ET.parse(self.live).getroot().findall("rrdLogger")
        self.assertEqual(len(loggers),10)
        for logger, native in zip(loggers[-2:],loggers[:2]):
            self.assertEqual(logger.findtext("deviceUuid"),native.findtext("deviceUuid"))
            self.assertEqual(logger.findtext("deviceVar"),native.findtext("deviceVar"))
            a=logger.find("rra")
            self.assertEqual(a.findtext("bins"),"60")
            self.assertEqual(a.findtext("binLength"),"60")
            self.assertEqual(a.findtext("consolidator"),"last")
            self.assertEqual(a.findtext("name"),"1minprobe")
        self.assertEqual(energy.read_bytes(),before)
        self.run_installer("--native-probe","--apply")
        self.assertEqual(self.posts(),2)
        self.run_installer("--apply","--years","1")
        self.assertEqual(self.posts(),2)
        backup=next(p for p in (self.root/"tsc/toon-tibber").glob("install.*") if (p/"profile").read_text().strip()=="native-probe")
        self.run_installer("--rollback",str(backup),"--confirm-rollback")
        self.assertEqual(self.live.read_text(),baseline)
        self.assertEqual(energy.read_bytes(),before)
        self.assertEqual(self.posts(),3)
    def test_native_probe_refuses_shared_source(self):
        self.set_config(PROBE_NATIVE.replace("bbbbbbbb-2222-4222-8222-222222222222","aaaaaaaa-1111-4111-8111-111111111111"))
        self.run_installer("--native-probe","--apply",ok=False)
        self.assertEqual(self.posts(),0)
    def test_native_probe_refuses_bad_source_schema(self):
        self.set_config(PROBE_NATIVE.replace("CurrentElectricityQuantity","UnknownVariable"))
        self.run_installer("--native-probe","--apply",ok=False)
        self.assertEqual(self.posts(),0)
    def test_native_probe_refuses_orphan(self):
        self.set_config(PROBE_NATIVE)
        (self.rrd/"bf4eb7ef-41a8-5f27-abf6-f261079d2c34-1minprobe.rra").touch()
        self.run_installer("--native-probe","--apply",ok=False)
        self.assertEqual(self.posts(),0)
    def test_native_counters_install_and_rollback_preserve_history(self):
        self.set_config(PROBE_NATIVE)
        self.run_installer("--native-counters",ok=False)
        self.run_installer("--apply","--years","1")
        self.run_installer("--native-probe","--apply")
        baseline=self.live.read_text()
        files={p.name:p.read_bytes() for p in self.rrd.iterdir()}
        out=self.run_installer("--native-counters","--years","1")
        self.assertIn("281088 bytes",out)
        self.assertIn("rollback snapshot",out)
        self.assertEqual(self.posts(),2)
        self.run_installer("--native-counters","--years","2",ok=False)
        self.run_installer("--native-counters","--years","1","--apply")
        loggers=ET.parse(self.live).getroot().findall("rrdLogger")
        for logger,native in zip(loggers[-2:],loggers[:2]):
            self.assertEqual(logger.findtext("deviceUuid"),native.findtext("deviceUuid"))
            a=logger.find("rra")
            self.assertEqual(a.findtext("bins"),str(366*96))
            self.assertEqual(a.findtext("binLength"),"900")
            self.assertEqual(a.findtext("consolidator"),"last")
            self.assertEqual(a.findtext("minSamplesPerBin"),"1")
            self.assertEqual(a.findtext("futureBins"),"0")
            self.assertEqual(a.findtext("name"),"15min")
        self.assertEqual(self.posts(),3)
        self.run_installer("--native-counters","--years","1","--apply")
        self.assertEqual(self.posts(),3)
        for name,value in files.items():
            self.assertEqual((self.rrd/name).read_bytes(),value)
        backup=next(p for p in (self.root/"tsc/toon-tibber").glob("install.*") if (p/"profile").read_text().strip()=="native-counters")
        self.run_installer("--rollback",str(backup),"--confirm-rollback")
        self.assertEqual(self.live.read_text(),baseline)
        self.assertEqual(self.posts(),4)
        for name,value in files.items():
            self.assertEqual((self.rrd/name).read_bytes(),value)
    def test_native_counters_conflicting_profiles_and_orphans(self):
        self.set_config(PROBE_NATIVE)
        self.run_installer("--native-counters","--native-probe",ok=False)
        self.run_installer("--apply","--years","1")
        (self.rrd/"cb2a7015-cddf-5b65-a0dc-0547e16b5ca6-15min.rra").touch()
        self.run_installer("--apply","--native-counters","--years","1",ok=False)
        self.assertEqual(self.posts(),1)
    def test_native_counters_flash_check(self):
        self.set_config(PROBE_NATIVE)
        self.run_installer("--apply","--years","1")
        df=self.bin/"df"
        df.write_text("#!/bin/sh\necho 'Filesystem 1K-blocks Used Available Use% Mounted on'\necho 'fixture 100 99 1 99% /'\n")
        df.chmod(0o755)
        self.assertIn("Insufficient flash",self.run_installer("--native-counters","--apply","--years","1",ok=False))
        self.assertEqual(self.posts(),1)
    def test_bad_retention(self):
        self.run_installer("--years","0",ok=False)
        self.assertEqual(self.posts(),0)
    def test_missing_registered_archive(self):
        self.run_installer("--apply","--years","1")
        (self.rrd/"37990087-3dbc-57a9-832f-5a594cfedc2f-15min.rra").unlink()
        self.run_installer("--apply","--years","1",ok=False)
        self.assertEqual(self.posts(),1)
if __name__=="__main__":
    unittest.main()
