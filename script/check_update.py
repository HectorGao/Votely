#!/usr/bin/env python3
"""Test Sparkle locally against two disposable debug bundles, never the installed app."""

import base64
import functools
import http.server
import os
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import threading
import time
import uuid

ROOT = Path(__file__).resolve().parent.parent
BASE = ROOT / ".build/Checks/Votely.app"
SIGN = ROOT / ".build/artifacts/sparkle/Sparkle/bin/sign_update"


def run(*args, data=None):
    result = subprocess.run(args, input=data, check=True, stdout=subprocess.PIPE, cwd=ROOT)
    return result.stdout.decode().strip()


def fixture(mode):
    root = Path(tempfile.mkdtemp(prefix="VotelyUpdate."))
    public = root / "feed"
    public.mkdir()
    log = []

    class Handler(http.server.SimpleHTTPRequestHandler):
        def log_message(self, fmt, *args):
            log.append(self.path)

    handler = functools.partial(Handler, directory=public)
    with http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler) as server:
        url = f"http://127.0.0.1:{server.server_port}"
        identifier = "io.github.HectorGao.Votely.UpdateChecks.a" + uuid.uuid4().hex
        # Use a throwaway test key and the upstream signing tool. No keychain
        # access, private key files or production signing identity are needed.
        seed = os.urandom(32)
        key = run("swift", "-e", """
            import CryptoKit
            import Foundation
            let key = try Curve25519.Signing.PrivateKey(rawRepresentation: FileHandle.standardInput.readDataToEndOfFile())
            print(key.publicKey.rawRepresentation.base64EncodedString())
        """, data=seed)

        def make_app(subdir, updated):
            path = root / subdir / "Votely.app"
            path.parent.mkdir()
            run("ditto", BASE, path)
            plist = path / "Contents/Info.plist"
            info = plistlib.loads(plist.read_bytes())
            info.update(CFBundleIdentifier=identifier, CFBundleVersion="2" if updated else "1",
                        CFBundleShortVersionString="0.0.2" if updated else "0.0.1",
                        VotelyUpdated=updated, VotelyCheckMode=mode,
                        SUFeedURL=url + "/appcast.xml", SUPublicEDKey=key,
                        NSAppTransportSecurity={"NSAllowsLocalNetworking": True})
            plist.write_bytes(plistlib.dumps(info))
            run("codesign", "--force", "--sign", "-", "--timestamp=none", path)
            run("codesign", "--verify", "--strict", "--deep", path)
            return path

        installed = make_app("installed", False)
        upcoming = make_app("new", True)
        archive = public / "Votely.zip"
        feed = public / "appcast.xml"
        run("ditto", "-c", "-k", "--keepParent", "--norsrc", "--noextattr", upcoming, archive)
        sign = (SIGN, "--ed-key-file", "-")
        signature = run(*sign, "-p", archive, data=base64.b64encode(seed) + b"\n")
        feed.write_text(f"""<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
<channel><title>Votely</title><item><title>Votely 0.0.2</title>
<sparkle:version>2</sparkle:version><sparkle:shortVersionString>0.0.2</sparkle:shortVersionString>
<sparkle:minimumSystemVersion>26.0</sparkle:minimumSystemVersion>
<enclosure url="{url}/Votely.zip" type="application/octet-stream" length="{archive.stat().st_size}" sparkle:edSignature="{signature}"/>
</item></channel></rss>
""")
        run(*sign, feed, data=base64.b64encode(seed) + b"\n")
        if mode == "bad-feed":
            feed.write_text(feed.read_text().replace("Votely 0.0.2", "Votely 0.0.3"))
        elif mode == "bad-zip":
            with archive.open("ab") as stream:
                stream.write(b"corrupt")
        threading.Thread(target=server.serve_forever, daemon=True).start()
        print(f"Testing {mode}: {root}", flush=True)
        try:
            run("open", "-n", "-g", installed)
            start = time.monotonic()
            report = installed.parent / "progress.txt"
            prior = ""
            while time.monotonic() - start < 70:
                time.sleep(.2)
                if not report.exists():
                    continue
                current = report.read_text()
                if current != prior:
                    print(current, flush=True)
                    prior = current
                if current.startswith(("PASS", "FAIL", "REJECT")):
                    break
            print("Local requests:", log, flush=True)
            info = plistlib.loads((installed / "Contents/Info.plist").read_bytes())
            assert info["CFBundleIdentifier"] == identifier
            if mode == "disabled":
                assert not log and prior.startswith("PASS") and info["CFBundleVersion"] == "1"
                return
            assert "/appcast.xml" in log
            if mode == "offer":
                assert prior.startswith("PASS") and info["CFBundleVersion"] == "1"
                assert "/Votely.zip" not in log
            elif mode == "valid":
                assert prior.startswith("PASS") and info["CFBundleVersion"] == "2"
                run("codesign", "--verify", "--strict", "--deep", installed)
            else:
                expected = "1000" if mode == "bad-feed" else "4005"
                assert prior.startswith(f"REJECT SUSparkleErrorDomain {expected} ") and info["CFBundleVersion"] == "1"
                assert ("/Votely.zip" in log) == (mode == "bad-zip")
        finally:
            server.shutdown()


if __name__ == "__main__":
    subprocess.run([ROOT / "script/build_and_run.sh", "--build-checks"], cwd=ROOT, check=True)
    for name in sys.argv[1:] or ["valid", "bad-feed", "bad-zip", "disabled", "offer"]:
        if name not in ("valid", "bad-feed", "bad-zip", "disabled", "offer"):
            raise SystemExit("Expected valid, bad-feed, bad-zip, disabled or offer")
        fixture(name)
