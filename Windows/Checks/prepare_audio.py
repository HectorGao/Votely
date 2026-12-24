"""Decode optional, synthetic acceptance recordings in the temporary CI directory.

Never send private recordings in a workflow dispatch. Only the fixed public
Votely examples belong here. No audio is included in a report or an EXE.
"""
import base64
import json
import os
from pathlib import Path
import subprocess
import sys

event = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text(encoding="utf-8"))
encoded = event.get("inputs", {}).get("examples")
if not encoded:
    sys.exit(0)
clips = json.loads(encoded)
if set(clips) != {"minute", "list", "meeting", "before"}:
    raise ValueError("Expected the four Votely example recordings")
folder = Path(sys.argv[1])
requirements = folder / "decoder.txt"
requirements.write_text("imageio-ffmpeg==0.6.0 --hash=sha256:02fa47c83703c37df6bfe4896aab339013f62bf02c5ebf2dce6da56af04ffc0a\n")
subprocess.run([sys.executable, "-m", "pip", "install", "--only-binary=:all:", "--no-deps", "--require-hashes",
                "--disable-pip-version-check", "--target", str(folder / "tools"), "-r", str(requirements)], check=True)
ffmpeg = next((folder / "tools" / "imageio_ffmpeg" / "binaries").glob("ffmpeg*.exe"))
for name, clip in clips.items():
    subprocess.run([str(ffmpeg), "-loglevel", "error", "-f", "mp3", "-i", "pipe:0", "-map_metadata", "-1",
                    "-ac", "1", "-ar", "16000", "-t", "15", str(folder / (name + ".wav"))],
                   input=base64.b64decode(clip, validate=True), timeout=20, check=True)
