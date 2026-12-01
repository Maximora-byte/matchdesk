import hashlib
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
        pack, root = self.fixture()
        pack(root / 'rustdesk', 'x86_64', root)
        player = root / 'rustdesk' / 'moonlight'
        self.assertTrue((player / 'Moonlight.exe').is_file())
        self.assertTrue((player / 'platforms' / 'qwindows.dll').is_file())
        self.assertEqual((player / 'LICENSE').read_bytes(), b'GPL fixture')
        self.assertTrue((player / 'MoonlightSrc-6.2.0.tar.gz').is_file())

    def test_rejects_a_mismatched_checksum_before_staging(self):
        pack, root = self.fixture()
        (root / 'MoonlightPortable-x64-6.2.0.zip').write_bytes(b'corrupt')
        with self.assertRaisesRegex(ValueError, 'SHA-256'):
            pack(root / 'rustdesk', 'x86_64', root)
        self.assertFalse((root / 'rustdesk' / 'moonlight').exists())

    def test_rejects_an_unexpected_portable_archive_layout(self):
        pack, root = self.fixture(unsafe_path=True)
        with self.assertRaisesRegex(ValueError, 'Unexpected archive path'):
            pack(root / 'rustdesk', 'x86_64', root)
        self.assertFalse((root / 'rustdesk' / 'moonlight').exists())

    def fixture(self, unsafe_path=False):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        root = Path(temporary.name)
        (root / 'rustdesk').mkdir()
        binary = root / 'MoonlightPortable-x64-6.2.0.zip'
        executable = bytearray(0x46)
        executable[:2] = b'MZ'
        struct.pack_into('<I4x', executable, 0x3C, 0x40)
        struct.pack_into('<4sH', executable, 0x40, b'PE\0\0', 0x8664)
        with ZipFile(binary, 'w') as archive:
            archive.writestr('Moonlight.exe', executable)
            archive.writestr('Qt6Core.dll', b'Qt fixture')
            archive.writestr('platforms/qwindows.dll', b'window fixture')
            archive.writestr('portable.dat', b'')
            if unsafe_path:
                archive.writestr('../outside.txt', b'outside')

        source = root / 'MoonlightSrc-6.2.0.tar.gz'
        license_text = b'GPL fixture'
        with tarfile.open(source, 'w:gz') as archive:
            member = tarfile.TarInfo('LICENSE')
            member.size = len(license_text)
            archive.addfile(member, BytesIO(license_text))

        pack = runpy.run_path(str(Path(__file__).with_name('prepare-windows-moonlight.py')))['pack']
        for artifact in (binary, source):
            pack.__globals__['DIGESTS'][artifact.name] = hashlib.sha256(artifact.read_bytes()).hexdigest()
        return pack, root


if __name__ == '__main__':
    unittest.main()
