"""Offline checks. Never touch the real keychain, notary service, Git or website."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'Tools'))
import distribution as dist
import release


APP = 'Developer ID Application: Example (ABCDE12345)'
PKG = 'Developer ID Installer: Example (ABCDE12345)'
FORMAL = dict(LENSLATE_DISTRIBUTION='developer-id', SIGNING_IDENTITY=APP,
              INSTALLER_IDENTITY=PKG, LENSLATE_NOTARIZE='1', NOTARY_PROFILE='local-test')
SIGNATURE = f'Authority={APP}\nTeamIdentifier=ABCDE12345\nTimestamp=2026-01-01\nflags=0x10000(runtime)'


class DistributionTests(unittest.TestCase):
    def setUp(self):
        self.calls = []
        self.signature = SIGNATURE
        self.status = 'Accepted'

        def fake(command, **kwargs):
            self.calls.append(command)
            if command[0] == 'security':
                return f'1) "{APP}"\n2) "{PKG}"'
            if command[0] == 'codesign':
                return self.signature
            if command[0] == 'pkgutil':
                return 'Certificate Chain:\n    1. ' + PKG
            if command[:3] == ['xcrun', 'notarytool', 'submit']:
                return '{"id":"example","status":"' + self.status + '"}'
            raise AssertionError(command)

        for stub in (patch.dict(os.environ, FORMAL, clear=True),
                     patch.object(subprocess, 'check_output', side_effect=fake),
                     patch.object(subprocess, 'run', side_effect=lambda args, **kwargs: self.calls.append(args))):
            stub.start()
            self.addCleanup(stub.stop)

    def test_local_default_never_submits(self):
        os.environ.clear()
        dist.preflight('all')
        with self.assertRaises(SystemExit):
            dist.finalize(Path('test.dmg'))
        self.assertEqual(self.calls, [])
        os.environ['SIGNING_IDENTITY'] = APP
        with self.assertRaises(SystemExit):
            dist.profile()

    def test_bad_configuration(self):
        for key, value in [('SIGNING_IDENTITY', ''), ('INSTALLER_IDENTITY', ''),
                           ('INSTALLER_IDENTITY', PKG.replace('ABCDE', 'OTHER')),
                           ('LENSLATE_DISTRIBUTION', 'dev'), ('LENSLATE_NOTARIZE', '0'),
                           ('NOTARY_PROFILE', ' '), ('SIGNING_IDENTITY', APP.replace('Example', 'Missing'))]:
            with self.subTest(key=key), patch.dict(os.environ, {key:value}), self.assertRaises(SystemExit):
                dist.preflight('all')
        self.assertFalse(any('submit' in cmd for cmd in self.calls))

    def test_runtime_authority_and_timestamp(self):
        dist.verify_app(Path('test.app'))
        self.assertEqual(sum('-dv' in command for command in self.calls), 6)
        for token in ('runtime', 'Timestamp=', 'Authority=', 'TeamIdentifier='):
            self.signature = SIGNATURE.replace(token, 'missing')
            with self.subTest(token=token), self.assertRaises(SystemExit):
                dist.verify_app(Path('test.app'))

    def test_only_accepted_may_staple(self):
        for status in ('Invalid', 'In Progress', 'Rejected'):
            self.status = status
            with self.assertRaises(SystemExit):
                dist.finalize(Path('test.dmg'))
        self.assertFalse(any('staple' in command or command[0] == 'spctl' for command in self.calls))

    def test_both_containers_are_independent(self):
        for ext, purpose in [('dmg', 'open'), ('pkg', 'install')]:
            file = Path('test.' + ext)
            self.calls.clear()
            dist.finalize(file)
            operations = [cmd[2] if cmd[0] == 'xcrun' else cmd[3] for cmd in self.calls
                          if cmd[0] == 'spctl' or (cmd[0] == 'xcrun' and cmd[1] != '--find')]
            self.assertEqual(operations, ['submit', 'staple', 'validate', purpose])
            self.assertTrue(all(file in cmd for cmd in self.calls if 'submit' in cmd or 'staple' in cmd))

    def test_failure_stops_packaging(self):
        with patch.object(subprocess, 'check_output', side_effect=subprocess.CalledProcessError(1, 'security')):
            with self.assertRaises(subprocess.CalledProcessError):
                dist.finalize(Path('test.pkg'))
        self.assertEqual(self.calls, [])

    def test_release_pages_match_the_selected_signing_profile(self):
        with tempfile.TemporaryDirectory() as work:
            out = Path(work)
            pages = [out/path.name for path in release.PAGES]
            for path, source in zip(pages[:2],release.PAGES[:2]):
                path.write_text(source.read_text())
            feed = out/'candidate.xml'
            feed.write_text('sample')
            with patch.object(release, 'PAGES', pages), patch.object(release, 'PUBLIC', pages[2]), \
                 patch.object(release, 'FEED', feed):
                release.update_pages()
                self.assertEqual(pages[2].read_text(), 'sample')
                for path in pages[:2]:
                    self.assertIn(release.FORMAL_NOTICE, path.read_text())
                with patch.dict(os.environ, {}, clear=True):
                    release.update_pages()
                    self.assertIn(release.LOCAL_NOTICE, pages[0].read_text())
                    self.assertIn(release.WEB_NOTICE, pages[1].read_text())

    def test_resume_checks_files_and_profile(self):
        import json
        with tempfile.TemporaryDirectory() as work, patch.object(release, 'OUT', Path(work)):
            out = Path(work)
            assets = [out/'test.dmg', out/'test.pkg']
            with patch.object(release, 'FEED', out/'feed'), patch.object(release, 'ASSETS', assets):
                for path in [*assets, release.FEED, out/'notes.md']:
                    path.write_text('candidate')
                (out/'distribution.json').write_text(json.dumps(release.manifest()))
                release.verify_prepared()
                with patch.dict(os.environ, {}, clear=True), self.assertRaises(SystemExit):
                    release.verify_prepared()
                assets[1].write_text('changed')
                with self.assertRaises(SystemExit):
                    release.verify_prepared()


if __name__ == '__main__':
    unittest.main()
