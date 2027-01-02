"""Isolated UI-only demo package and lifecycle fixtures."""
import json
import os
from pathlib import Path
import subprocess
import tarfile
import tempfile
import unittest
from shell_fixture import run_shell_fixture

ROOT=Path(__file__).resolve().parents[1]

class UiDemoTests(unittest.TestCase):
    def test_build_and_lifecycle(self):
        with tempfile.TemporaryDirectory() as d:
            base=Path(d)
            bundle=base/"demo.tar.gz"
            subprocess.run(["python3",str(ROOT/"tools/build-ui-demo.py"),"--output",str(bundle)],check=True,capture_output=True)
            with tarfile.open(bundle) as tar:
                tar.extractall(base,filter="data")
            pkg=base/"toon-tibber-ui-demo"
            app=pkg/"tibber"
            qml=(app/"TibberApp.qml").read_text()
            self.assertNotIn("FileIO",qml)
            self.assertEqual(qml.count("Timer {"),1)
            self.assertIn("onTriggered:root.refreshPicker()",qml)
            self.assertIn('name:"Tibber demo"',(app/"TibberPicker.qml").read_text())
            self.assertEqual(len(list(app.glob("picker-*.png"))),5)
            self.assertEqual((app/"version.txt").read_text().strip(),"0.1.3")
            for name in ("History.js","TibberHistoryChart.qml","TibberSegments.qml"):
                self.assertTrue((app/name).is_file())
            self.assertIn('thumbLabel:pickerCategory === "general" ? "D "+label : label',qml)
            self.assertIn('import "DemoData.js" as Demo',qml)
            data=(app/"DemoData.js").read_text().splitlines()
            raw=json.loads(data[1].split("return ",1)[1][:-3])
            demo=json.loads(raw)
            self.assertEqual(demo["mode"],"demo")
            self.assertEqual(len(demo["days"]),3)
            self.assertIn("DEMO",(app/"TibberSummary.qml").read_text())
            self.assertNotIn("setRrdData",(pkg/"ui-demo.sh").read_text())
            apps=base/"apps"; apps.mkdir()
            other=apps/"ecoFlow"; other.mkdir()
            mock=base/"mock"; mock.mkdir()
            for name,script in {"id":"echo 0","uname":"echo armv5tejl","df":"echo 'ubi0:rootfs 100000 70000 30000 70% /'","sync":"exit 0"}.items():
                p=mock/name;p.write_text("#!/bin/sh\n"+script+"\n");p.chmod(0o755)
            env=dict(os.environ,PATH=str(mock)+":"+os.environ["PATH"],TOON_DEMO_APPS=str(apps))
            def run(mode):
                return run_shell_fixture(pkg/"ui-demo.sh",mode,mock_dir=mock,env=env,text=True,capture_output=True)
            link=apps/"tibber"; target=apps/"tibber-demo-0.1.3"
            r=run("--dry-run");self.assertEqual(r.returncode,0,r.stderr);self.assertFalse(link.exists())
            r=run("--apply");self.assertEqual(r.returncode,0,r.stderr);self.assertEqual(link.resolve(),target)
            self.assertTrue(other.is_dir())
            r=run("--apply");self.assertNotEqual(r.returncode,0);self.assertTrue(link.exists())
            unexpected=target/"unexpected";unexpected.write_text("not shipped")
            r=run("--remove");self.assertNotEqual(r.returncode,0);self.assertTrue(link.exists())
            unexpected.unlink()
            for name in ("DemoData.jsc","TibberApp.qmlc"):
                (target/name).write_bytes(b"native compiled fixture")
            for name in ("Unknown.qmlc",".unexpected","Model.jsc"):
                item=target/name
                if name=="Model.jsc": item.symlink_to(target/"Model.js")
                else: item.write_text("not shipped")
                r=run("--remove");self.assertNotEqual(r.returncode,0);self.assertTrue(link.exists())
                item.unlink()
            original=target/"Model.js"; content=original.read_bytes()
            original.write_text("modified source")
            r=run("--remove");self.assertNotEqual(r.returncode,0);self.assertTrue(link.exists())
            original.write_bytes(content)
            r=run("--remove");self.assertEqual(r.returncode,0,r.stderr)
            self.assertEqual(list(apps.iterdir()),[other])
            link.symlink_to(other)
            r=run("--remove");self.assertNotEqual(r.returncode,0);self.assertTrue(link.is_symlink())
            link.unlink()
            (app/"TibberApp.qml").write_text("tampered")
            r=run("--apply");self.assertNotEqual(r.returncode,0);self.assertFalse(target.exists())

if __name__=="__main__":
    unittest.main()
