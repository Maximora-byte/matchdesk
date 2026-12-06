import contextlib
import importlib.util
import io
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).with_name("check-matchdesk.py")
SPEC = importlib.util.spec_from_file_location("check_matchdesk", SCRIPT)
CHECKER = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(CHECKER)
HEADER = "diff --git a/Limelight/Stream/MatchDeskLabels.h b/Limelight/Stream/MatchDeskLabels.h\n"


class MatchDeskNativeLabelsTest(unittest.TestCase):
    def check(self, filename, line):
        with tempfile.TemporaryDirectory() as temporary:
            patch = Path(temporary) / "MoonlightEmbedded.patch"
            patch.write_text(HEADER + f"+++ b/{filename}\n+{line}\n", encoding="utf-8")
            with contextlib.redirect_stdout(io.StringIO()):
                return CHECKER.check_moonlight_labels(patch)

    def test_legacy_titles_are_rejected(self):
        self.assertFalse(self.check(
            "Limelight/ViewControllers/MainFrameViewController.m",
            '    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Could Not Reach Sunshine"',
        ))

    def test_unknown_native_keys_are_rejected(self):
        self.assertFalse(self.check(
            "Limelight/ViewControllers/StreamFrameViewController.m",
            '    self.title = MatchDeskLabel(@"unknownKey", @"X");',
        ))

    def test_pairing_fallback_literal_is_rejected(self):
        self.assertFalse(self.check(
            "Limelight/Network/PairManager.m",
            '    [self finishPairing:task forResponse:reply withFallbackError:@"Incorrect PIN"];',
        ))

    def test_performance_measurement_literal_is_accepted(self):
        self.assertTrue(self.check(
            "Limelight/Stream/StreamManager.m",
            '    statusMessage = @"%.2f received FPS";',
        ))
