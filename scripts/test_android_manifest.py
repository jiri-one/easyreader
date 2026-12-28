#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
from pathlib import Path
import unittest
import xml.etree.ElementTree as ET


MANIFEST = Path(__file__).resolve().parents[1] / 'app/android/app/src/main/AndroidManifest.xml'
ANDROID = '{http://schemas.android.com/apk/res/android}'


class ManifestTests(unittest.TestCase):
    def test_epub_paths_on_android_11_with_and_without_mime_type(self):
        patterns = {}
        for intent in ET.parse(MANIFEST).findall('.//activity/intent-filter'):
            def values(name):
                return {v for d in intent.findall('data') if (v := d.get(ANDROID + name))}

            if intent.find('action').get(ANDROID + 'name') != 'android.intent.action.VIEW':
                continue
            if '*' in values('host'):
                for scheme in values('scheme'):
                    for mime in values('mimeType') or {None}:
                        patterns[scheme, mime] = values('pathPattern')
        expected = {r'.*\\.' * n + ext for n in range(1, 9) for ext in ('epub', 'EPUB')}
        for scheme in ('file', 'content'):
            for mime in (None, '*/*'):
                self.assertEqual(patterns[scheme, mime], expected)


if __name__ == '__main__':
    unittest.main()
