import hashlib
import json
from io import BytesIO
from pathlib import Path
import runpy
import struct
import tarfile
import tempfile
import unittest
from zipfile import ZipFile


class WindowsMoonlightPackageTest(unittest.TestCase):
    def test_stages_portable_player_and_upstream_source(self):
        for arch in ('x86_64', 'aarch64'):
            with self.subTest(arch=arch):
                build, root = self.fixture(arch)
                build['pack'](root / 'rustdesk', arch, root)
                player = root / 'rustdesk' / 'moonlight'
                self.assertTrue((player / 'Moonlight.exe').is_file())
                self.assertTrue((player / 'platforms' / 'qwindows.dll').is_file())
                self.assertEqual((player / 'LICENSE').read_bytes(), b'GPL fixture')
                self.assertEqual((player / build['SOURCE']).read_bytes(), (root / build['SOURCE']).read_bytes())
                self.assertIn(build['REVISION'], (player / 'UPSTREAM.txt').read_text())

    def test_rejects_a_mismatched_checksum_before_staging(self):
        build, root = self.fixture()
        (root / build['binary_name']('x86_64')).write_bytes(b'corrupt')
        with self.assertRaisesRegex(ValueError, 'SHA-256'):
            build['pack'](root / 'rustdesk', 'x86_64', root)
        self.assertFalse((root / 'rustdesk' / 'moonlight').exists())

    def test_rejects_an_unexpected_portable_archive_layout(self):
        build, root = self.fixture(unsafe_path=True)
        with self.assertRaisesRegex(ValueError, 'Unexpected archive path'):
            build['pack'](root / 'rustdesk', 'x86_64', root)
        self.assertFalse((root / 'rustdesk' / 'moonlight').exists())

    def test_rejects_wrong_machine_even_with_matching_manifest(self):
        build, root = self.fixture(machine=0xAA64)
        with self.assertRaisesRegex(ValueError, 'PE architecture'):
            build['pack'](root / 'rustdesk', 'x86_64', root)

    def test_rejects_unpinned_source_despite_a_refreshed_hash(self):
        build, root = self.fixture()
        source = root / build['SOURCE']
        with tarfile.open(source, 'w:gz') as archive:
            archive.addfile(tarfile.TarInfo('LICENSE'))
        manifest = json.loads((root / 'build.json').read_text())
        manifest['source'] = build['digest'](source)
        (root / 'build.json').write_text(json.dumps(manifest))
        with self.assertRaisesRegex(ValueError, 'source tree'):
            build['pack'](root / 'rustdesk', 'x86_64', root)

    def fixture(self, arch='x86_64', unsafe_path=False, machine=None):
        build = runpy.run_path(str(Path(__file__).with_name('prepare-windows-moonlight.py')))
        platform, expected_machine = build['MACHINES'][arch]
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        root = Path(temporary.name)
        (root / 'rustdesk').mkdir()
        folder = root / 'build' / f'installer-{platform}-release'
        folder.mkdir(parents=True)
        binary = folder / f'MoonlightPortable-{platform}-test.zip'
        executable = bytearray(0x46)
        executable[:2] = b'MZ'
        struct.pack_into('<I4x', executable, 0x3C, 0x40)
        struct.pack_into('<4sH', executable, 0x40, b'PE\0\0', machine or expected_machine)
        with ZipFile(binary, 'w') as archive:
            archive.writestr('Moonlight.exe', executable)
            archive.writestr('Qt6Core.dll', b'Qt fixture')
            archive.writestr('platforms/qwindows.dll', b'window fixture')
            archive.writestr('portable.dat', b'')
            if unsafe_path:
                archive.writestr('../outside.txt', b'outside')

        source = root / build['SOURCE']
        license_text = b'GPL fixture'
        with tarfile.open(source, 'w:gz') as archive:
            member = tarfile.TarInfo('LICENSE')
            member.size = len(license_text)
            archive.addfile(member, BytesIO(license_text))

        tree = hashlib.sha256(b'644\0LICENSE\0' + hashlib.sha256(license_text).digest())
        build['source_license'].__globals__['SOURCE_TREE'] = tree.hexdigest()
        build['collect_build'](root, arch, root)
        return build, root


if __name__ == '__main__':
    unittest.main()
