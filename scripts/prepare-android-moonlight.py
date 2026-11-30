#!/usr/bin/env python3
"""Prepare the pinned Moonlight Android source for the Match ALL Desk Gradle library."""

import argparse
from pathlib import Path
import subprocess


UPSTREAM = 'https://github.com/moonlight-stream/moonlight-android.git'
REVISION = 'b48494cb96bff23d8886c4775cc4f39a1075495d'  # v12.2
PATCH = Path(__file__).with_name('moonlight-android.patch').resolve()


def git(directory, *command, capture=False, check=True):
    return subprocess.run(
        ['git', '-C', str(directory), '-c', 'core.autocrlf=false', *command],
        check=check,
        capture_output=capture,
        text=True,
    )


def prepare(directory):
    if not directory.exists():
        directory.mkdir(parents=True)
        git(directory, 'init', '--quiet')
        git(directory, 'fetch', '--depth=1', UPSTREAM, REVISION)
        git(directory, 'checkout', '--quiet', '--detach', 'FETCH_HEAD')
    if not (directory / '.git').is_dir():
        raise SystemExit(f'{directory} must be a dedicated Moonlight Android checkout.')
    if git(directory, 'rev-parse', 'HEAD', capture=True).stdout.strip() != REVISION:
        raise SystemExit(f'{directory} must be pinned to {REVISION}.')
    git(directory, 'submodule', 'update', '--init', '--recursive', '--depth=1')
    git(directory, 'diff', '--cached', '--quiet')
    if git(directory, 'ls-files', '--others', '--exclude-standard', capture=True).stdout:
        raise SystemExit(f'{directory} contains unexpected files.')
    if git(directory, 'apply', '--reverse', '--check', str(PATCH), capture=True, check=False).returncode:
        git(directory, 'apply', '--whitespace=error', str(PATCH))
    actual = git(directory, 'diff', '--full-index', '--no-ext-diff', '--no-color',
                 '--ignore-submodules=none', '--src-prefix=a/', '--dst-prefix=b/', capture=True).stdout
    if actual != PATCH.read_text(encoding='utf-8'):
        raise SystemExit(f'{directory} contains changes beyond the pinned Match ALL Desk patch.')
    print(directory)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', type=Path, help='Moonlight Android source checkout directory')
    prepare(parser.parse_args().directory.resolve())
