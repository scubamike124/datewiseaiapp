"""Offline tests for the production guard, using the existing verified pack."""
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
import json
import os
from verify_accepted import ROOT,check

class TestRelease(unittest.TestCase):
    def setUp(self):
        self.tmp=TemporaryDirectory(dir=ROOT)
        self.addCleanup(self.tmp.cleanup)
        self.folder=Path(self.tmp.name)
        self.voices=self.folder/'assets/voices'
        for prefix,group in [(self.folder,'source'),(self.voices,'model')]:
            for name in json.loads((ROOT/'tool/voices/accepted_55405.json').read_text())[group]:
                dest=prefix/name
                dest.parent.mkdir(parents=True,exist_ok=True)
                os.link(ROOT/dest.relative_to(self.folder),dest)
        self.voice=self.voices/'supertonic-3/voice.bin'

    def test_accepted(self):
        check(self.voices,self.folder)

    def test_retired_model(self):
        (self.voices/'other.onnx').touch()
        with self.assertRaises(ValueError):check(self.voices,self.folder)

    def test_substitution(self):
        self.voice.unlink()
        self.voice.write_bytes(b'invalid')
        with self.assertRaises(ValueError):check(self.voices,self.folder)

    def test_missing_license(self):
        (self.folder/'NOTICE').unlink()
        with self.assertRaises(ValueError):check(self.voices,self.folder)

    def test_missing_voice(self):
        self.voice.unlink()
        with self.assertRaises(ValueError):check(self.voices,self.folder)

    def test_link(self):
        self.voice.unlink()
        self.voice.symlink_to(ROOT/'assets/voices/supertonic-3/voice.bin')
        with self.assertRaises(ValueError):check(self.voices,self.folder)

if __name__=='__main__':
    unittest.main()
