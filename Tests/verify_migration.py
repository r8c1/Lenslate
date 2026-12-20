"""Check archived public PKGs against a signed candidate without installing anything."""
from pathlib import Path
import plistlib
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'Tools'))
from release import INFO, require, run, sha, verify_upgrade
from distribution import verify_app


def verify_archive(candidate, version, build):
    folder = ROOT / '.build' / ('release-v' + version)
    name = f'Lenslate-{version}-arm64.pkg'
    source = folder / ('public-' + name)
    notes = folder / 'public-notes.md'
    if not notes.exists():
        notes = folder / 'notes.md'
    require(sha(source) + '  ' + name in notes.read_text().splitlines(), f'旧版 PKG 校验值不符 {version}')
    with tempfile.TemporaryDirectory(dir=ROOT / '.build') as work:
        unpacked = Path(work) / 'unpacked'
        run('pkgutil', '--expand-full', source, unpacked)
        old = unpacked / 'Lenslate.pkg/Payload/译镜.app'
        info = plistlib.loads((old / 'Contents/Info.plist').read_bytes())
        require(info['CFBundleVersion'] == build, f'旧版构建号不符 {version}')
        verify_upgrade(old, candidate, version)
        print(f'{version} ({build}) → {INFO["CFBundleShortVersionString"]} ({INFO["CFBundleVersion"]}) '
              'PKG SHA-256, bundle ID, Sparkle key/feed, bidirectional signing requirements passed.')


if __name__ == '__main__':
    candidate = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / 'dist/译镜.app'
    verify_app(candidate)
    require(plistlib.loads((candidate / 'Contents/Info.plist').read_bytes()) == INFO, '候选版元数据不匹配。')
    verify_archive(candidate, '0.4.3', '7')
    verify_archive(candidate, '0.5.0', '9')
