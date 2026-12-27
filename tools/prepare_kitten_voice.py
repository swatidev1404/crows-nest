#!/usr/bin/env python3
"""Prepare a separate optional voice-enabled Lab checkout; never run in a shared worktree."""
import argparse
import hashlib
from pathlib import Path
import tarfile
import tempfile
from urllib.request import urlretrieve

URL = "https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/kitten-nano-en-v0_8-int8.tar.bz2"
SHA256 = "6fa5be852612ce761094ba74ee6123b4fc4acfefa79bf64dc63acae4a83af2fd"
PREFIX = "kitten-nano-en-v0_8-int8/"
FILES = ("model.int8.onnx", "voices.bin", "tokens.txt", "LICENSE", "README.md")

def prepare(root, archive):
    pubspec = root / "pubspec.yaml"
    gradle = root / "android/app/build.gradle.kts"
    template = root / "tools/kitten_voice.dart.template"
    service = root / "lib/services/kitten_voice.dart"
    pub = pubspec.read_text()
    grad = gradle.read_text()
    if "sherpa_onnx:" in pub or "assets/kitten_voice/" in pub:
        raise SystemExit("Already voice-enabled. Start with a clean separate checkout.")
    if "  audioplayers: ^6.1.1" not in pub or "    - assets/audio/" not in pub:
        raise SystemExit("Unexpected pubspec; review before preparing the voice variant.")
    old_id = 'applicationId = "com.example.crows_nest.lab"'
    old_name = 'resValue("string", "app_name", "Crows Nest Lab")'
    if old_id not in grad or old_name not in grad:
        raise SystemExit("Unexpected Lab application identity. Review before building.")
    expected = hashlib.sha256(archive.read_bytes()).hexdigest()
    if expected != SHA256:
        raise SystemExit(f"Voice model archive checksum mismatch: {expected}")
    destination = root / "assets/kitten_voice"
    with tarfile.open(archive, "r:bz2") as tar:
        entries = {}
        for file in FILES:
            member = tar.getmember(PREFIX + file)
            if not member.isfile():
                raise SystemExit("Unexpected voice archive member.")
            entries[file] = tar.extractfile(member).read()
    destination.mkdir(parents=True, exist_ok=True)
    for name, data in entries.items():
        (destination / name).write_bytes(data)
    pub = pub.replace("  audioplayers: ^6.1.1", "  audioplayers: ^6.1.1\n  sherpa_onnx: 2.0.4\n  phonemize: 1.0.0", 1)
    pub = pub.replace("    - assets/audio/", "    - assets/audio/\n    - assets/kitten_voice/", 1)
    service.write_text(template.read_text())
    pubspec.write_text(pub)
    gradle.write_text(grad.replace(old_id, 'applicationId = "com.example.crows_nest.lab.voice"', 1)
                           .replace(old_name, 'resValue("string", "app_name", "Crows Nest Voice Lab")', 1))
    print(f"Prepared {sum(len(x) for x in entries.values()):,} bytes of voice assets; separate Lab application ID.")

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--archive", type=Path, help="Optional previously downloaded archive")
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[1])
    args = parser.parse_args()
    if args.archive:
        prepare(args.root, args.archive)
    else:
        with tempfile.TemporaryDirectory() as temp:
            archive = Path(temp) / "kitten.tar.bz2"
            urlretrieve(URL, archive)
            prepare(args.root, archive)
