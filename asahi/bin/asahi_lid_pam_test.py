# asahi-lid-pam against fixture stacks. Never touches the live system-auth.
import importlib.machinery
import importlib.util
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent
# The patcher has no .py suffix, so spec_from_file_location returns None.
loader = importlib.machinery.SourceFileLoader("lid_pam", str(ROOT / "asahi-lid-pam"))
spec = importlib.util.spec_from_loader(loader.name, loader)
pam = importlib.util.module_from_spec(spec)
loader.exec_module(pam)

GATE = pam.GATE

AURORA = """\
auth        required                                     pam_env.so
auth        [success=1 default=ignore]                   pam_succeed_if.so service notin sudo:sudo-i:polkit-1 quiet
auth        sufficient                                   pam_fprintd.so
auth        [success=ok new_authtok_reqd=ok default=2]   pam_unix.so nullok
"""

STOCK = """\
auth        sufficient                                   pam_fprintd.so
auth        sufficient                                   pam_unix.so nullok
"""


def check(cond, msg):
  if not cond:
    raise SystemExit("FAIL " + msg)
  print("ok  " + msg)


def test_aurora():
  text, status = pam.patch(AURORA)
  check(status == "patched", "aurora stack patches")
  lines = [ln for ln in text.splitlines() if "pam_fprintd" in ln or "asahi-lid-closed" in ln or "pam_succeed_if" in ln]
  check(len(lines) == 3, "three auth lines")
  check("success=2" in lines[0] and "success=1" not in lines[0], "other services still skip fingerprint")
  check("pam_exec.so quiet quiet_log " + GATE in lines[1] and "success=1" in lines[1], "gate skips one module")
  check(lines[2].strip().startswith("auth") and "pam_fprintd.so" in lines[2], "fprintd stays the next module")
  again, st = pam.patch(text)
  check(st == "present" and again == text, "second pass is a no-op")


def test_stock():
  text, status = pam.patch(STOCK)
  check(status == "patched", "stock stack patches")
  lines = text.splitlines()
  check("asahi-lid-closed" in lines[0] and "pam_fprintd.so" in lines[1], "gate sits on top of fprintd")
  check("success=2" not in text, "no succeed_if to retarget")


def test_move():
  # Installed 2026-12-18 with the checkout's own file: PAM ran a user-writable script as root.
  text, _ = pam.patch(AURORA)
  old = text.replace("quiet quiet_log " + GATE, "quiet /home/ada/.dotfiles/asahi/bin/asahi-lid-closed")
  new, status = pam.patch(old)
  check(status == "updated" and new == text, "a gate in the checkout moves to the root-owned copy")


def test_trust():
  check(GATE.startswith("/usr/local/libexec/"), "gate lives outside the checkout")
  check(not pam.trusted(ROOT / "asahi-lid-closed"), "a user-owned gate is refused")
  check(pam.trusted(Path("/usr/bin/true")), "a root-owned file passes")


def test_write():
  with tempfile.TemporaryDirectory() as d:
    f = Path(d) / "system-auth"
    f.write_text("old\n")
    f.chmod(0o640)
    pam.write_atomic(f, "new\n")
    check(f.read_text() == "new\n" and f.stat().st_mode & 0o777 == 0o640, "replaced in one step, mode kept")
    check([p.name for p in Path(d).iterdir()] == ["system-auth"], "no temp file left")


def test_absent():
  text, status = pam.patch("auth required pam_unix.so\n")
  check(status == "no-fprintd" and "asahi-lid-closed" not in text, "no fingerprint line, file unchanged")


def test_odd_skip():
  odd = AURORA.replace("success=1", "success=3", 1)
  text, status = pam.patch(odd)
  check(status == "skip-unrecognised" and text == odd, "an unknown skip is left alone")


test_aurora()
test_stock()
test_move()
test_trust()
test_write()
test_absent()
test_odd_skip()
print("asahi_lid_pam_test.py: all ok")
