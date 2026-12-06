#!/usr/bin/env python3
"""Tests for packaging/pmos/apk-verify-sig.py with packages signed here by a throwaway key,
laid out like abuild makes them (signature, control and data gzip streams)."""
import io
import os
import subprocess
import sys
import tarfile
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
TOOL = os.path.join(HERE, "..", "apk-verify-sig.py")


def tar_gz(files):
    raw = io.BytesIO()
    with tarfile.open(fileobj=raw, mode="w") as t:
        for name, data in files.items():
            info = tarfile.TarInfo(name)
            info.size = len(data)
            t.addfile(info, io.BytesIO(data))
    p = subprocess.run(["gzip", "-n", "-c"], input=raw.getvalue(), capture_output=True, check=True)
    return p.stdout


class ApkVerifySig(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.dir = tempfile.TemporaryDirectory()
        d = cls.dir.name
        for name in ("good", "other"):
            subprocess.run(["openssl", "genrsa", "-out", f"{d}/{name}.rsa", "2048"], check=True, capture_output=True)
            os.makedirs(f"{d}/{name}", exist_ok=True)
            subprocess.run(["openssl", "rsa", "-in", f"{d}/{name}.rsa", "-pubout",
                            "-out", f"{d}/{name}/vera-release.rsa.pub"], check=True, capture_output=True)
        cls.pub = f"{d}/good/vera-release.rsa.pub"

    @classmethod
    def tearDownClass(cls):
        cls.dir.cleanup()

    def make(self, name, key="good", digest="sha1", sig_name="vera-release.rsa.pub", tamper=False):
        d = self.dir.name
        control = tar_gz({".PKGINFO": b"pkgname = %s\npkgver = 1-r0\n" % name.encode()})
        data = tar_gz({"usr/share/x": b"hello"})
        with open(f"{d}/ctl", "wb") as f:
            f.write(control)
        sig = subprocess.run(["openssl", "dgst", "-" + digest, "-sign", f"{d}/{key}.rsa", f"{d}/ctl"],
                             capture_output=True, check=True).stdout
        kind = {"sha1": "RSA", "sha256": "RSA256"}[digest]
        signature = tar_gz({f".SIGN.{kind}.{sig_name}": sig})
        if tamper:
            control = tar_gz({".PKGINFO": b"pkgname = evil\npkgver = 1-r0\n"})
        path = f"{d}/{name}.apk"
        with open(path, "wb") as f:
            f.write(signature + control + data)
        return path

    def run_tool(self, *apks):
        return subprocess.run([sys.executable, TOOL, self.pub, *apks], capture_output=True, text=True)

    def test_signed_packages_pass(self):
        r = self.run_tool(self.make("a"), self.make("b", digest="sha256"))
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("2 of 2", r.stdout)

    def test_other_key_fails(self):
        r = self.run_tool(self.make("a"), self.make("c", key="other"))
        self.assertEqual(r.returncode, 1)
        self.assertIn("c.apk: signature by vera-release.rsa.pub does not verify", r.stderr)
        self.assertIn("1 of 2", r.stdout)

    def test_tampered_control_fails(self):
        r = self.run_tool(self.make("t", tamper=True))
        self.assertEqual(r.returncode, 1)
        self.assertIn("does not verify", r.stderr)

    def test_signature_named_for_another_key_fails(self):
        r = self.run_tool(self.make("n", sig_name="pmos@local-1.rsa.pub"))
        self.assertEqual(r.returncode, 1)
        self.assertIn("not signed by vera-release.rsa.pub (signatures: .SIGN.RSA.pmos@local-1.rsa.pub)", r.stderr)

    def test_garbage_fails(self):
        path = os.path.join(self.dir.name, "junk.apk")
        with open(path, "wb") as f:
            f.write(b"not a package")
        r = self.run_tool(path)
        self.assertEqual(r.returncode, 1)
        self.assertIn("junk.apk: unreadable", r.stderr)


if __name__ == "__main__":
    unittest.main()
