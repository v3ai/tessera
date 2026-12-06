#!/usr/bin/env python3
"""Check that apk (v2) packages are signed by a given RSA public key.

    packaging/pmos/apk-verify-sig.py PUBKEY APK...

An apk v2 package is three concatenated gzip streams: a signature tar holding
.SIGN.RSA[256].<keyname>.pub, the control tar (.PKGINFO), and the data. The signature
covers the control stream as it is stored (compressed). This checks it with openssl,
the way apk does, and requires <keyname> to be the public key's file name, because that
is how a phone finds the key in /etc/apk/keys.

Used by publish-repo.sh instead of `apk verify`, whose results depend on the apk-tools
version of the container it runs in (apk-tools 3 on alpine:edge rejected valid
signatures as UNTRUSTED with --keys-dir). Needs python3 and openssl. Exit 0 when every
package is signed by the key, 1 otherwise.
"""
import io
import os
import subprocess
import sys
import tarfile
import tempfile
import zlib


def gzip_members(data, count):
    out, pos = [], 0
    while pos < len(data) and len(out) < count:
        d = zlib.decompressobj(16 + zlib.MAX_WBITS)
        d.decompress(data[pos:])
        if not d.eof:
            raise ValueError("truncated gzip stream")
        end = len(data) - len(d.unused_data)
        out.append(data[pos:end])
        pos = end
    if len(out) < count:
        raise ValueError("not an apk v2 package")
    return out


def check(apk, pubkey):
    keyname = os.path.basename(pubkey)
    with open(apk, "rb") as f:
        sig_gz, ctl_gz = gzip_members(f.read(), 2)
    with tarfile.open(fileobj=io.BytesIO(zlib.decompress(sig_gz, 16 + zlib.MAX_WBITS))) as t:
        sigs = [m for m in t.getmembers() if m.name.startswith(".SIGN.")]
        for m in sigs:
            kind, _, name = m.name[len(".SIGN."):].partition(".")
            if name != keyname:
                continue
            digest = {"RSA": "sha1", "RSA256": "sha256", "RSA512": "sha512"}.get(kind)
            if not digest:
                continue
            with tempfile.TemporaryDirectory() as td:
                with open(os.path.join(td, "sig"), "wb") as f:
                    f.write(t.extractfile(m).read())
                with open(os.path.join(td, "ctl"), "wb") as f:
                    f.write(ctl_gz)
                r = subprocess.run(["openssl", "dgst", "-" + digest, "-verify", pubkey,
                                    "-signature", os.path.join(td, "sig"), os.path.join(td, "ctl")],
                                   capture_output=True, text=True)
            if r.returncode == 0:
                return None
            return f"signature by {keyname} does not verify"
        names = ", ".join(m.name for m in sigs) or "none"
        return f"not signed by {keyname} (signatures: {names})"


def main():
    if len(sys.argv) < 3:
        print(__doc__.strip().splitlines()[2].strip(), file=sys.stderr)
        return 2
    pubkey, apks = sys.argv[1], sys.argv[2:]
    bad = 0
    for apk in apks:
        try:
            err = check(apk, pubkey)
        except (OSError, ValueError, tarfile.TarError, zlib.error) as e:
            err = f"unreadable: {e}"
        if err:
            print(f"{os.path.basename(apk)}: {err}", file=sys.stderr)
            bad += 1
    print(f"apk-verify-sig: {len(apks) - bad} of {len(apks)} signed by {os.path.basename(pubkey)}")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
