"""Generate the same signed Sparkle feed for release and isolated upgrade tests."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import xml.etree.ElementTree as ET


def sparkle(name):
    return "{http://www.andymatuschak.org/xml-namespaces/sparkle}" + name


def make_feed(info, archive, prefix, notes, output, sdk, *, test_key=None):
    # Keep a single full DMG and its notes separate from PKGs and previous feeds.
    identity = (['--account', info['CFBundleIdentifier']] if test_key is None
                else ['--ed-key-file', '-'])
    with tempfile.TemporaryDirectory(dir=output.resolve().parent, prefix='feed.') as directory:
        target = Path(directory) / archive.name
        shutil.copyfile(archive, target)
        target.with_suffix('.md').write_text(notes.strip() + '\n', encoding='utf-8')
        subprocess.run([sdk / 'bin/generate_appcast', *identity, '--download-url-prefix', prefix,
                        '--embed-release-notes', '--maximum-deltas', '0', directory],
                       input=test_key, check=True)
        shutil.copyfile(Path(directory) / 'appcast.xml', output)


def verify_signatures(info, xml, archive):
    signature = ET.parse(xml).find('channel/item/enclosure').attrib[sparkle('edSignature')]
    subprocess.run(['swift', '-module-cache-path', '.build/cache', 'Tools/VerifyUpdate.swift',
                    info['SUPublicEDKey'], xml, archive, signature], check=True)
