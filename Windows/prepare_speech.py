"""Build the offline Mandarin resource, on the build host only (Python 3.10+)."""
import argparse
import hashlib
from pathlib import Path
import shutil
import tarfile
import urllib.request
import zipfile

ROOT = Path(__file__).resolve().parent / ".speech"
MODEL = "sherpa-onnx-streaming-zipformer-multi-zh-hans-2023-12-12"
NATIVE = "sherpa-onnx-v2.0.4-win-x64-shared-MT-Release-no-tts-lib"
RELEASES = "https://github.com/k2-fsa/sherpa-onnx/releases/download/"
ORT = "https://raw.githubusercontent.com/microsoft/onnxruntime/v1.28.2/"
SOURCES = {
    MODEL + ".tar.bz2": (
        RELEASES + "asr-models/" + MODEL + ".tar.bz2",
        "865308b30fba262182225f7e55ebb02a092566fe25dd6a78ec9dfeb7425dc7ba"),
    NATIVE + ".tar.bz2": (
        RELEASES + "v2.0.4/" + NATIVE + ".tar.bz2",
        "cb82aa455d4058ab68b64ba0db79f35aabc407c93b679608116555ea1b6a18ae"),
    "LICENSE.sherpa": (
        "https://raw.githubusercontent.com/k2-fsa/sherpa-onnx/v2.0.4/LICENSE",
        "cfc7749b96f63bd31c3c42b5c471bf756814053e847c10f3eb003417bc523d30"),
    "ort-license": (ORT + "LICENSE", "2f07c72751aed99790b8a4869cf2311df85a860b22ded05fa22803587a48922c"),
    "ort-notices": (ORT + "ThirdPartyNotices.txt", "0e07b95f3a8d6230037707c5c4a2b554d12c4cb67369669ac255635528ffcee2"),
}


def digest(path):
    sha = hashlib.sha256()
    with path.open("rb") as f:
        for part in iter(lambda: f.read(1024 * 1024), b""):
            sha.update(part)
    return sha.hexdigest()


def get(cache, name):
    url, checksum = SOURCES[name]
    path = cache / name
    if path.is_file() and digest(path) == checksum:
        return path
    print("Fetching", name, flush=True)
    partial = path.with_suffix(path.suffix + ".part")
    for attempt in range(3):
        try:
            with urllib.request.urlopen(url, timeout=90) as src, partial.open("wb") as dest:
                shutil.copyfileobj(src, dest, 1024 * 1024)
            if digest(partial) != checksum:
                raise ValueError("Unexpected digest for " + name)
            partial.replace(path)
            return path
        except OSError:
            if attempt == 2:
                raise


def members(path, names):
    # Only read explicitly named regular files. Never extract archive paths.
    with tarfile.open(path, "r|bz2") as archive:
        for entry in archive:
            if entry.name in names and entry.isfile():
                yield names.pop(entry.name), archive.extractfile(entry).read()
                if not names:
                    return
    raise ValueError("Missing " + str(names))


def main():
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument("--cache", type=Path, default=ROOT / "downloads")
    args.add_argument("--samples", type=Path, help="write upstream Mandarin test WAVs outside the application")
    args.add_argument("--model-dir", type=Path, help="also export model files for portable decoder checks")
    options = args.parse_args()
    options.cache.mkdir(parents=True, exist_ok=True)
    ROOT.mkdir(parents=True, exist_ok=True)
    sources = {name: get(options.cache, name) for name in SOURCES}
    model = {f"{MODEL}/{part}-epoch-20-avg-1-chunk-16-left-128.int8.onnx": part + ".onnx"
             for part in ("encoder", "decoder", "joiner")}
    model[MODEL + "/tokens.txt"] = "tokens.txt"
    if options.samples:
        options.samples.mkdir(parents=True, exist_ok=True)
        for sample in ("DEV_T0000000000.wav", "TEST_MEETING_T0000000351.wav"):
            model[f"{MODEL}/test_wavs/{sample}"] = sample
    runtime = {f"{NATIVE}/lib/{part}.dll": part + ".dll"
               for part in ("sherpa-onnx-c-api", "onnxruntime", "onnxruntime_providers_shared")}
    notices = (Path(__file__).parent / "SpeechNotices.txt").read_bytes()
    for name in ("LICENSE.sherpa", "ort-license", "ort-notices"):
        notices += b"\n\n" + sources[name].read_bytes()

    records = []
    target = ROOT / "mandarin.zip"
    with zipfile.ZipFile(target.with_suffix(".tmp"), "w") as bundle:
        def add(name, data):
            records.append(hashlib.sha256(data).hexdigest() + " " + name)
            item = zipfile.ZipInfo(name)
            item.create_system = 0
            bundle.writestr(item, data, compress_type=zipfile.ZIP_DEFLATED, compresslevel=5)

        for name, data in members(sources[MODEL + ".tar.bz2"], model):
            if name.endswith(".wav"):
                (options.samples / name).write_bytes(data)
                continue
            if options.model_dir:
                options.model_dir.mkdir(parents=True, exist_ok=True)
                (options.model_dir / name).write_bytes(data)
            add(name, data)
        for name, data in members(sources[NATIVE + ".tar.bz2"], runtime):
            add(name, data)
        add("Notices.txt", notices)
        bundle.writestr(zipfile.ZipInfo("SHA256SUMS"), "\n".join(sorted(records)) + "\n")
    target.with_suffix(".tmp").replace(target)
    print(target.name, target.stat().st_size, digest(target))


if __name__ == "__main__":
    main()
