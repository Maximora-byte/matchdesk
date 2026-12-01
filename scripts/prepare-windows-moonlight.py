#!/usr/bin/env python3
"""Stage an upstream Moonlight Qt player inside a Match ALL Desk Windows preview."""

import argparse
import hashlib
from pathlib import Path
import shutil
import stat
import tarfile
import tempfile
from urllib.request import urlopen
from zipfile import ZipFile


VERSION = '6.2.0'
RELEASE = f'https://github.com/moonlight-stream/moonlight-qt/releases/download/v{VERSION}'
SOURCE = f'MoonlightSrc-{VERSION}.tar.gz'
MACHINES = {'x86_64': ('x64', 0x8664), 'aarch64': ('arm64', 0xAA64)}
DIGESTS = {
    'MoonlightPortable-x64-6.2.0.zip': '6f91d268b41ed5ca8066d9d7578dc403b8db190991ff48f00b1700465f8f7ebf',
    'MoonlightPortable-arm64-6.2.0.zip': '8f7f24fc0bc54871c01484387c3e480d6f21c599a86632b14dc65a8439182c6a',
    SOURCE: '217afac54e4f8734f3d97b32cb8c8b46b677e87f25b77c945343dd06f359e189',
}


def verified_asset(name, destination, assets_dir):
    if assets_dir is None:
        asset = destination / name
        with urlopen(f'{RELEASE}/{name}', timeout=60) as response, asset.open('wb') as output:
            shutil.copyfileobj(response, output)
    else:
        asset = assets_dir / name
    with asset.open('rb') as contents:
        actual = hashlib.file_digest(contents, 'sha256').hexdigest()
    if actual != DIGESTS[name]:
        raise ValueError(f'SHA-256 mismatch for {name}')
    return asset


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


def pack(output_root, arch, assets_dir=None):
    platform, machine = MACHINES[arch]
    archive_name = f'MoonlightPortable-{platform}-{VERSION}.zip'
    destination = output_root / 'moonlight'
    if destination.exists() or destination.is_symlink():
        raise ValueError(f'Player destination already exists: {destination}')
    with tempfile.TemporaryDirectory(prefix='moonlight-stage-', dir=output_root) as folder:
        workspace = Path(folder)
        binary = verified_asset(archive_name, workspace, assets_dir)
        source = verified_asset(SOURCE, workspace, assets_dir)
        player = workspace / 'player'
        unpack_player(binary, player, machine)
        with tarfile.open(source, 'r:gz') as source_archive:
            license_entry = source_archive.getmember('LICENSE')
            if not license_entry.isfile():
                raise ValueError('Moonlight source does not include a regular LICENSE file')
            with source_archive.extractfile(license_entry) as license_file:
                (player / 'LICENSE').write_bytes(license_file.read())
        shutil.copyfile(source, player / SOURCE)
        (player / 'UPSTREAM.txt').write_text(
            f'Moonlight PC v{VERSION} ({platform})\n'
            f'Official binary: {RELEASE}/{archive_name}\n'
            f'Binary SHA-256: {DIGESTS[archive_name]}\n'
            f'Official source: {RELEASE}/{SOURCE}\n'
            f'Source SHA-256: {DIGESTS[SOURCE]}\n'
            'Dependency build sources: https://github.com/moonlight-stream/moonlight-qt-deps\n'
            'Moonlight is distributed under GNU GPL v3. See LICENSE and the included source.\n',
            encoding='utf-8',
        )
        player.rename(destination)
    print(f'Staged Moonlight PC v{VERSION} {platform} in {destination}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('arch', choices=MACHINES)
    parser.add_argument('output_root', type=Path, help='Directory containing the Match ALL Desk preview executable')
    parser.add_argument('--assets-dir', type=Path, help='Read pinned assets from a local directory')
    args = parser.parse_args()
    pack(args.output_root, args.arch, args.assets_dir)
