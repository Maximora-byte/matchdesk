"""Prepare and compare the payload for the iPad file transfer acceptance run."""

import argparse
import hashlib
import random
from pathlib import Path

MIB = 1024 * 1024
LARGE_NAME = "large.bin"
SMALL_DIR = "小文件"


def generate(root: Path, large_mib: int, small_count: int) -> None:
    root.mkdir(parents=True)
    small = root / SMALL_DIR
    small.mkdir()
    data = random.Random(42)
    with (root / LARGE_NAME).open("xb") as stream:
        for _ in range(large_mib):
            stream.write(data.randbytes(MIB))
    for index in range(small_count):
        (small / f"第 {index + 1:04d} 个文件.bin").write_bytes(data.randbytes(4096))


def inventory(root: Path) -> dict[str, str]:
    if not root.is_dir() or root.is_symlink():
        raise ValueError(f"Expected a local directory: {root}")
    hashes = {}
    for path in sorted(root.rglob("*")):
        if path.is_symlink():
            raise ValueError(f"Unexpected symbolic link: {path.relative_to(root)}")
        if path.is_dir():
            continue
        if not path.is_file():
            raise ValueError(f"Unexpected non-file: {path.relative_to(root)}")
        with path.open("rb") as stream:
            hashes[path.relative_to(root).as_posix()] = hashlib.file_digest(
                stream, "sha256"
            ).hexdigest()
    return hashes


def verify(source: Path, destination: Path) -> bool:
    if source.resolve() == destination.resolve():
        raise ValueError("Source and destination must be separate directories.")
    expected = inventory(source)
    if not expected:
        raise ValueError("Source contains no files.")
    actual = inventory(destination)
    differences = [
        *(f"Missing: {name}" for name in sorted(expected.keys() - actual.keys())),
        *(f"Unexpected: {name}" for name in sorted(actual.keys() - expected.keys())),
        *(
            f"SHA-256 mismatch: {name}"
            for name in sorted(expected.keys() & actual.keys())
            if expected[name] != actual[name]
        ),
    ]
    if differences:
        print("\n".join(differences))
        return False
    print(f"All {len(expected)} files match by relative path and SHA-256.")
    return True


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    create = commands.add_parser("generate", help="Create a new fixture directory")
    create.add_argument("directory", type=Path)
    create.add_argument("--large-mib", type=int, default=1024)
    create.add_argument("--small-count", type=int, default=1000)
    compare = commands.add_parser("verify", help="Compare a received copy with the fixture")
    compare.add_argument("source", type=Path)
    compare.add_argument("destination", type=Path)
    args = parser.parse_args()
    try:
        if args.command == "verify":
            return 0 if verify(args.source, args.destination) else 1
        if args.large_mib < 1 or args.small_count < 1:
            parser.error("The size and small-file count must both be positive.")
        generate(args.directory, args.large_mib, args.small_count)
        print(f"Created a {args.large_mib} MiB file and {args.small_count} small files.")
        return 0
    except (OSError, ValueError) as exc:
        parser.exit(2, f"{exc}\n")


if __name__ == "__main__":
    raise SystemExit(main())
