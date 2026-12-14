#!/usr/bin/env python3
"""Build inputs and verified staging for MatchDesk's source-built Windows player."""

import argparse
import hashlib
import json
from pathlib import Path
import shutil
import stat
import subprocess
import tarfile
import tempfile
from zipfile import ZipFile


REVISION = 'c8b3e89113a08457ca3ec0d17a8dbc822f3d581e'
SOURCE = f'MoonlightSrc-{REVISION[:12]}.tar.gz'
# Sorted path, Git permissions and bytes of all files, including nested submodules.
SOURCE_TREE = '8bc94ea17c86d634fd475e714aaac1dc90d96013927384500eab79b45a7df6ee'
MACHINES = {'x86_64': ('x64', 0x8664), 'aarch64': ('arm64', 0xAA64)}
DEPS = {
    'x86_64': ('Windows-x64.zip', 'abadd31151b56b9e3c41744bb9257010b74858fe4aeb046aacffb795151581e3'),
    'aarch64': ('Windows-ARM64.zip', '3ea6f5a6163d4e98169d13fcccdf65ea8f0bdd65cf32483e0c2f00ffe420c74c'),
}
DEPS_REPO = 'https://github.com/moonlight-stream/moonlight-qt-deps'
DEPS_TAG = 'v23'


def digest(path):
    with path.open('rb') as f:
        return hashlib.file_digest(f, 'sha256').hexdigest()


def source_license(source):
    tree = hashlib.sha256()
    with tarfile.open(source, 'r:gz') as archive:
        for entry in archive:
            if not entry.isfile():
                raise ValueError(f'Unexpected source entry: {entry.name}')
            with archive.extractfile(entry) as f:
                tree.update(f'{entry.mode:o}\0{entry.name}\0'.encode())
                tree.update(hashlib.file_digest(f, 'sha256').digest())
        if tree.hexdigest() != SOURCE_TREE:
            raise ValueError('Moonlight source tree SHA-256 mismatch')
        with archive.extractfile('LICENSE') as license_file:
            return license_file.read()


def prepare_source(root, arch, checkout):
    def git(*args):
        return subprocess.check_output(['git', '-C', str(checkout), *args])

    if git('rev-parse', 'HEAD').decode().strip() != REVISION or git('status', '--porcelain'):
        raise ValueError('Expected a clean, pinned Moonlight Qt source checkout')
    files = git('ls-files', '--stage', '--recurse-submodules', '-z').split(b'\0')[:-1]
    with tarfile.open(root / SOURCE, 'w:gz') as archive:
        for row in sorted(files, key=lambda item: item.split(b'\t', 1)[1]):
            header, name = row.decode().split('\t', 1)
            path = checkout / name
            entry = archive.gettarinfo(str(path), arcname=name)
            entry.mode = int(header.split()[0], 8) & 0o777
            entry.mtime = 0
            with path.open('rb') as contents:
                archive.addfile(entry, contents)
    source_license(root / SOURCE)

    name, expected = DEPS[arch]
    with tempfile.TemporaryDirectory() as tmp:
        asset = Path(tmp) / name
        subprocess.run(['curl.exe', '-fsSL', '--retry', '3', '--max-time', '200',
                        f'{DEPS_REPO}/releases/download/{DEPS_TAG}/{name}', '-o', str(asset)], check=True)
        if digest(asset) != expected:
            raise ValueError(f'SHA-256 mismatch for {name}')
        with ZipFile(asset) as archive:
            archive.extractall(checkout / 'libs' / 'windows')


def binary_name(arch):
    return f'MoonlightPortable-{MACHINES[arch][0]}-{REVISION[:12]}.zip'


def collect_build(root, arch, checkout):
    platform, _ = MACHINES[arch]
    folder = checkout / 'build' / f'installer-{platform}-release'
    binary, = folder.glob(f'MoonlightPortable-{platform}-*.zip')
    shutil.copyfile(binary, root / binary_name(arch))
    manifest = {
        'revision': REVISION, 'arch': arch,
        'binary': digest(root / binary_name(arch)), 'source': digest(root / SOURCE),
    }
    (root / 'build.json').write_text(json.dumps(manifest, indent=2), encoding='utf-8')


def unpack_player(binary, destination, machine):
    with ZipFile(binary) as archive:
        paths = set()
        for entry in archive.infolist():
            name = entry.filename.rstrip('/')
            if ('\\' in name or ':' in name or any(part in ('', '.', '..') for part in name.split('/'))
                    or stat.S_ISLNK(entry.external_attr >> 16) or name.casefold() in paths):
                raise ValueError(f'Unexpected archive path: {entry.filename}')
            paths.add(name.casefold())

        for filename in ('Moonlight.exe', 'Qt6Core.dll', 'platforms/qwindows.dll', 'portable.dat'):
            if filename not in archive.namelist() or archive.getinfo(filename).is_dir():
                raise ValueError(f'Player archive is missing {filename}')

        with archive.open('Moonlight.exe') as executable:
            dos_header = executable.read(64)
            if len(dos_header) != 64 or dos_header[:2] != b'MZ':
                raise ValueError('Moonlight.exe has no DOS header')
            executable.seek(int.from_bytes(dos_header[60:64], 'little'))
            pe_header = executable.read(6)
            if pe_header != b'PE\0\0' + machine.to_bytes(2, 'little'):
                raise ValueError('Moonlight.exe has an unexpected PE architecture')

        archive.extractall(destination)


def pack(output_root, arch, assets_dir):
    platform, machine = MACHINES[arch]
    binary = assets_dir / binary_name(arch)
    source = assets_dir / SOURCE
    manifest = json.loads((assets_dir / 'build.json').read_text(encoding='utf-8'))
    if manifest != {'revision': REVISION, 'arch': arch, 'binary': digest(binary), 'source': digest(source)}:
        raise ValueError('Moonlight build identity or SHA-256 mismatch')
    license_text = source_license(source)
    destination = output_root / 'moonlight'
    if destination.exists() or destination.is_symlink():
        raise ValueError(f'Player destination already exists: {destination}')
    with tempfile.TemporaryDirectory(prefix='moonlight-stage-', dir=output_root) as folder:
        player = Path(folder) / 'player'
        unpack_player(binary, player, machine)
        (player / 'LICENSE').write_bytes(license_text)
        shutil.copyfile(source, player / SOURCE)
        (player / 'UPSTREAM.txt').write_text(
            f'Moonlight PC built from source by MatchDesk ({platform})\n'
            f'https://github.com/moonlight-stream/moonlight-qt/tree/{REVISION}\n'
            f'Portable archive SHA-256: {manifest["binary"]}\n'
            f'Source: {SOURCE} (includes recursive submodules)\n'
            f'Source SHA-256: {manifest["source"]}\n'
            f'Dependency build sources: {DEPS_REPO}/tree/{DEPS_TAG}\n'
            f'Dependency SHA-256: {DEPS[arch][1]}\n'
            'Moonlight is distributed under GNU GPL v3. See LICENSE and the included source.\n',
            encoding='utf-8',
        )
        player.rename(destination)
    print(f'Staged Moonlight PC {REVISION[:12]} {platform} in {destination}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('arch', choices=MACHINES)
    parser.add_argument('output_root', type=Path)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument('--prepare-source', type=Path)
    mode.add_argument('--collect-build', type=Path)
    mode.add_argument('--assets-dir', type=Path)
    args = parser.parse_args()
    args.output_root.mkdir(exist_ok=True, parents=True)
    if args.prepare_source:
        prepare_source(args.output_root, args.arch, args.prepare_source)
    elif args.collect_build:
        collect_build(args.output_root, args.arch, args.collect_build)
    else:
        pack(args.output_root, args.arch, args.assets_dir)
