"""Scheduler fixtures; no real meter or HTTP calls."""
import os
from pathlib import Path
import tempfile
import unittest
from shell_fixture import run_shell_fixture

ROOT=Path(__file__).resolve().parents[1]
START=1800000000

class ServiceTests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root=Path(self.temp.name)
        self.base=self.root/"tsc/toon-tibber"
        self.base.mkdir(parents=True)
        self.state=self.base/"energy.checkpoint"
        self.service=self.root/"energy-service.sh"
        self.service.write_bytes((ROOT/"scripts/energy-service.sh").read_bytes())
        # Test-only service lock; never touch a host-wide or live service lock.
        self.service.write_text(self.service.read_text().replace("/tmp/toon-tibber-energy-service.lock",str(self.root/"lock")))
        mock=self.root/"bin"
        mock.mkdir()
        date=mock/"date"
        date.write_text('#!/bin/sh\necho "$MOCK_NOW"\n')
        date.chmod(0o755)
        (self.root/"collect-energy.sh").write_text("""#!/bin/sh
echo "$*" >> "$TOON_DATA_ROOT/calls"
if [ "$MOCK_FAIL" = yes ]; then exit 1; fi
echo "Verified through epoch $(((MOCK_NOW - 120) / 900 * 900))"
""")
        self.env=dict(os.environ,PATH=str(mock)+":"+os.environ["PATH"],TOON_DATA_ROOT=str(self.root),MOCK_NOW=str(START+1020),MOCK_FAIL="no")
    def run_service(self,*args,ok=True,**env):
        r=run_shell_fixture(self.service,*args,mock_dir=self.root/"bin",env=dict(self.env,**env),capture_output=True,text=True)
        self.assertEqual(r.returncode==0,ok,r.stdout+r.stderr)
        return r
    def calls(self):
        return (self.root/"calls").read_text().splitlines()
    def test_dry(self):
        self.run_service()
        self.assertFalse(self.state.exists())
        self.assertIn("--dry-run",self.calls()[0])
    def test_initial_and_noop(self):
        self.run_service("--apply")
        self.assertEqual(self.state.read_text().strip(),str(START+900))
        self.run_service("--apply")
        self.assertEqual(len(self.calls()),1)
    def test_overlap_and_missed_quarters(self):
        self.state.write_text(str(START-900))
        self.run_service("--apply")
        self.assertIn("--since "+str(START-4500),self.calls()[0])
        self.assertEqual(self.state.read_text().strip(),str(START+900))
    def test_failure_retains_checkpoint(self):
        self.state.write_text(str(START-900))
        self.run_service("--apply",ok=False,MOCK_FAIL="yes")
        self.assertEqual(self.state.read_text(),str(START-900))
        self.run_service("--apply")
        self.assertEqual(len(self.calls()),2)
    def test_backwards_clock(self):
        self.state.write_text(str(START+1800))
        self.run_service("--apply",ok=False)
        self.assertFalse((self.root/"calls").exists())
    def test_corrupt_state(self):
        self.state.write_text("invalid")
        self.run_service("--apply",ok=False)
        self.assertFalse((self.root/"calls").exists())
    def test_downtime_beyond_window(self):
        self.state.write_text(str(START-8*86400))
        result=self.run_service("--apply")
        self.assertIn("older gaps cannot be recovered",result.stderr)

if __name__=="__main__":
    unittest.main()
