import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'tools'))
sys.path.insert(0, HERE)

import cspres  # noqa: E402
import fixture  # noqa: E402


class ResourceFormat(unittest.TestCase):
    def test_round_trip_is_byte_identical(self):
        data = fixture.source()
        tree, rest = cspres.loads(data)
        self.assertEqual(cspres.dumps(tree, rest), data)

    def test_blobs_are_not_read_as_strings(self):
        tree, _ = cspres.loads(fixture.source())
        strings = [s for _, s in cspres.walk(tree)]
        self.assertEqual(len(strings), 7)
        self.assertEqual(len(list(cspres.blobs(tree))), 2)

    def test_translation_keeps_shape_and_other_sections(self):
        out = fixture.expected()
        tree, rest = cspres.loads(out)
        src_tree, src_rest = cspres.loads(fixture.source())
        self.assertEqual([p for p, _ in cspres.walk(tree)], [p for p, _ in cspres.walk(src_tree)])
        self.assertEqual(rest, src_rest)
        got = {p: s.decode() for p, s in cspres.walk(tree)}
        self.assertEqual(got[(1, 1)], 'Файл')
        self.assertEqual(got[(1, 3)], 'Привет, %s, файлов: %d')
        self.assertEqual(got[(2, 2)], 'ファイル')
        self.assertEqual(got[(2, 5)], 'Untranslated text')


class Translations(unittest.TestCase):
    def test_ru_json_placeholders_match(self):
        from common import PLACEHOLDER, load_ru
        bad = [k for k, v in load_ru().items() if PLACEHOLDER.findall(k) != PLACEHOLDER.findall(v)]
        self.assertEqual(bad, [])


if __name__ == '__main__':
    unittest.main()
