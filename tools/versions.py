#!/usr/bin/env python3
"""List what pkg.cgull.org serves, from the live indexes.

    tools/versions.py [--url URL]

Fetches the apt, dnf and FreeBSD indexes the way a client would, checks
the apt and dnf signatures against keys/cgull.gpg and every index file
against the checksums the signed files give, and prints one line per
package: repository, architecture or ABI, name, version. Exits non-zero
if anything doesn't check out. Needs Python 3, gpgv and tar
(with zstd for FreeBSD's catalogues).
"""

import argparse
import gzip
import hashlib
import io
import json
import lzma
import os
import re
import subprocess
import sys
import tarfile
import tempfile
import urllib.error
import urllib.request
import xml.etree.ElementTree as ET

HERE = os.path.dirname(os.path.abspath(__file__))
KEYRING = os.path.join(HERE, "..", "keys", "cgull.gpg")
APT_ARCHES = ["amd64", "arm64"]
RPM_ARCHES = ["x86_64", "aarch64"]
FREEBSD_ABIS = ["FreeBSD:14:amd64", "FreeBSD:15:amd64"]


def get(url, missing_ok=False):
    req = urllib.request.Request(url, headers={"User-Agent": "cgull-packages-check", "Cache-Control": "no-cache"})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            return r.read()
    except urllib.error.HTTPError as e:
        if missing_ok and e.code == 404:
            return None
        raise SystemExit(f"{url}: HTTP {e.code}")


def gpgv(data, sig=None):
    with tempfile.TemporaryDirectory() as d:
        f = os.path.join(d, "data")
        open(f, "wb").write(data)
        args = ["gpgv", "--keyring", os.path.abspath(KEYRING)]
        if sig is not None:
            s = os.path.join(d, "data.asc")
            open(s, "wb").write(sig)
            args += [s, f]
        else:
            args += [f]
        r = subprocess.run(args, capture_output=True)
        if r.returncode != 0:
            raise SystemExit("bad signature:\n" + r.stderr.decode())


def apt(base, out):
    inrelease = get(f"{base}/deb/dists/stable/InRelease")
    gpgv(inrelease)
    text = inrelease.decode()
    sums = {}
    section = None
    for line in text.splitlines():
        if re.match(r"^\S", line):
            section = line.rstrip(":")
        elif section == "SHA256" and line.strip():
            h, size, name = line.split()
            sums[name] = h
    for arch in APT_ARCHES:
        name = f"main/binary-{arch}/Packages.gz"
        h = sums.get(name)
        if not h:
            raise SystemExit(f"InRelease lists no {name}")
        data = get(f"{base}/deb/dists/stable/main/binary-{arch}/by-hash/SHA256/{h}")
        if hashlib.sha256(data).hexdigest() != h:
            raise SystemExit(f"{name}: checksum mismatch")
        for para in gzip.decompress(data).decode().split("\n\n"):
            f = dict(re.findall(r"^(\S+): (.*)$", para, re.M))
            if "Package" in f:
                get_head(f"{base}/deb/{f['Filename']}", int(f["Size"]))
                out.append(("apt", arch, f["Package"], f["Version"]))


def get_head(url, size):
    req = urllib.request.Request(url, method="HEAD", headers={"User-Agent": "cgull-packages-check"})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            n = int(r.headers.get("Content-Length", -1))
    except urllib.error.HTTPError as e:
        raise SystemExit(f"{url}: HTTP {e.code}")
    if n != size:
        raise SystemExit(f"{url}: {n} bytes, the index says {size}")


def rpm(base, out):
    ns = {"r": "http://linux.duke.edu/metadata/repo", "c": "http://linux.duke.edu/metadata/common"}
    for arch in RPM_ARCHES:
        root = f"{base}/rpm/{arch}"
        repomd = get(f"{root}/repodata/repomd.xml")
        gpgv(repomd, get(f"{root}/repodata/repomd.xml.asc"))
        primary = ET.fromstring(repomd).find("r:data[@type='primary']", ns)
        href = primary.find("r:location", ns).get("href")
        want = primary.find("r:checksum", ns).text
        data = get(f"{root}/{href}")
        if hashlib.sha256(data).hexdigest() != want:
            raise SystemExit(f"{root}/{href}: checksum mismatch")
        if href.endswith(".gz"):
            data = gzip.decompress(data)
        elif href.endswith(".xz"):
            data = lzma.decompress(data)
        elif href.endswith(".zst"):
            data = subprocess.run(["zstd", "-dc"], input=data, capture_output=True, check=True).stdout
        for p in ET.fromstring(data).findall("c:package", ns):
            v = p.find("c:version", ns)
            loc = p.find("c:location", ns).get("href")
            get_head(f"{root}/{loc}", int(p.find("c:size", ns).get("package")))
            out.append(("dnf", arch, p.find("c:name", ns).text, f"{v.get('ver')}-{v.get('rel')}"))


def freebsd(base, out):
    for abi in FREEBSD_ABIS:
        root = f"{base}/freebsd/{abi}"
        if get(f"{root}/meta.conf", missing_ok=True) is None:
            out.append(("pkg", abi, "-", "-"))
            continue
        data = get(f"{root}/packagesite.pkg")
        with tempfile.TemporaryDirectory() as d:
            f = os.path.join(d, "packagesite.pkg")
            open(f, "wb").write(data)
            r = subprocess.run(["tar", "-xOf", f, "packagesite.yaml"], capture_output=True)
            if r.returncode != 0:
                raise SystemExit(f"{root}/packagesite.pkg: {r.stderr.decode()}")
            members = subprocess.run(["tar", "-tf", f], capture_output=True, text=True).stdout.split()
        if not any(m.startswith("signature") for m in members):
            raise SystemExit(f"{root}/packagesite.pkg isn't signed")
        for line in r.stdout.decode().splitlines():
            if line.strip():
                p = json.loads(line)
                get_head(f"{root}/{p['repopath']}", int(p["pkgsize"]))
                out.append(("pkg", abi, p["name"], p["version"]))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--url", default=os.environ.get("PKG_URL", "https://pkg.cgull.org"))
    a = ap.parse_args()
    out = []
    apt(a.url, out)
    rpm(a.url, out)
    freebsd(a.url, out)
    for row in out:
        print("  ".join(row))


if __name__ == "__main__":
    main()
