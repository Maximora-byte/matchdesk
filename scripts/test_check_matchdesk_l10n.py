import importlib.util
import unittest
from pathlib import Path


SCRIPT = Path(__file__).with_name("check-matchdesk-l10n.py")


class MatchDeskL10nTest(unittest.TestCase):
    def setUp(self):
        self.assertTrue(SCRIPT.is_file(), "MatchDesk l10n checker is missing")
        spec = importlib.util.spec_from_file_location("check_matchdesk_l10n", SCRIPT)
        self.checker = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(self.checker)

    def test_reports_literal_line_and_ignores_comments(self):
        dart = "// 注释\nText('启动')\nText('Open') // 中文注释\n/* 备用字串 '说明' */\n"

        self.assertEqual(self.checker.cjk_literal_lines(dart), [2])

    def test_reports_cjk_in_raw_and_multiline_literals(self):
        dart = 'Text(r"显示")\nText(""" heading\n次行\n正文 """)\n'

        self.assertEqual(self.checker.cjk_literal_lines(dart), [1, 3, 4])

    def test_collects_translation_calls_and_ignores_comments(self):
        dart = (
            "// TODO: translate('Line comment')\n"
            "/* TODO: tr('Block comment') */\n"
            "Text(widget.translate('https://example.com')); // translate('Trailing comment')\n"
            "Text(translate(/* label */ 'Open'));\n"
        )

        self.assertEqual(self.checker.collect_call_keys(dart), {"Open", "https://example.com"})

    def test_collects_double_quoted_english_with_apostrophes(self):
        dart = '''tr("Reset this game's controls"); tr("Dynamic $value")'''

        self.assertEqual(self.checker.collect_call_keys(dart), {"Reset this game's controls"})

    def test_reports_missing_translation_key(self):
        rust = '        ("Stream", "串流"),\n'

        self.assertEqual(self.checker.missing_keys(["Stream", "Files"], rust), ["Files"])

    def test_reports_empty_translation_as_missing(self):
        rust = '        ("Stream", ""),\n'

        self.assertEqual(self.checker.missing_keys(["Stream"], rust), ["Stream"])
