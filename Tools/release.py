"""Prepare verified macOS downloads, then publish the release before the Pages feed."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import time
import xml.etree.ElementTree as ET

import distribution
from appcast import make_feed, sparkle, verify_signatures

ROOT = Path(__file__).resolve().parents[1]
os.chdir(ROOT)
REPO = 'r8c1/Lenslate'
WEB = 'https://r8c1.github.io/Lenslate/'
GITHUB = 'https://github.com/' + REPO
BUNDLE = 'local.zero.InPlaceTranslate'
INFO = plistlib.loads(Path('Resources/Info.plist').read_bytes())
VERSION = INFO['CFBundleShortVersionString']
BUILD = INFO['CFBundleVersion']
TAG = 'v' + VERSION
OUT = Path('.build') / ('release-' + TAG)
FEED = OUT / 'appcast.xml'
PUBLIC = Path('docs/appcast.xml')
PAGES = [Path('README.md'), Path('docs/index.html'), PUBLIC]
ASSETS = [OUT / f'Lenslate-{VERSION}-arm64.{ext}' for ext in ('dmg', 'pkg')]
DOWNLOAD = GITHUB + '/releases/download/' + TAG + '/'
LOCAL_NOTICE = '包内应用采用本机签名，未通过 Apple 公证，macOS 可能会拦截。'
WEB_NOTICE = '包内应用仅使用本机签名，尚未通过 Apple 公证，macOS 可能会拦截。'
FORMAL_NOTICE = 'DMG 和 PKG 均已使用 Developer ID 签名并通过 Apple 公证。'


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def run(*command, **kwargs):
    subprocess.run(command, check=True, **kwargs)


def output(*command):
    return subprocess.check_output(command, text=True).strip()


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def clean():
    require(not output('git', 'status', '--porcelain'), '请先提交待发布的源码和更新说明，保留干净的工作区。')


def preflight():
    require(platform.machine() == 'arm64', '公开更新通道仅支持 Apple 芯片。')
    require(re.fullmatch(r'\d+\.\d+\.\d+', VERSION) and BUILD.isdecimal(), '请检查版本号与构建号。')
    require(INFO['CFBundleIdentifier'] == BUNDLE and INFO['SUFeedURL'] == WEB + 'appcast.xml',
            '应用标识或正式更新地址不匹配。')
    if PUBLIC.exists():
        item = ET.parse(PUBLIC).find('channel/item')
        previous = item.findtext(sparkle('shortVersionString'))
        require(int(BUILD) > int(item.findtext(sparkle('version'))) and
                tuple(map(int, VERSION.split('.'))) > tuple(map(int, previous.split('.'))),
                '发布新版本时需同时递增版本号和构建号。')
    notes = Path(f'Releases/{VERSION}.md').read_text().strip()
    require(notes, '请填写本版更新说明。')
    return notes


def requirement(app):
    # codesign may write requirements to stdout and diagnostics to stderr.
    data = subprocess.check_output(['codesign', '-d', '-r-', app], stderr=subprocess.STDOUT, text=True)
    req = re.search(r'^(?:# )?designated => (.+)$', data, re.M)
    require(req and not req[1].startswith('cdhash'), f'无法确认签名身份 {app}')
    return req[1]


def verify_upgrade(previous, app, version=None):
    run('codesign', '--verify', '--deep', '--strict', previous)
    if version:
        old = plistlib.loads((previous / 'Contents/Info.plist').read_bytes())
        require(old['CFBundleShortVersionString'] == version and int(old['CFBundleVersion']) < int(BUILD)
                and all(old.get(key) == INFO[key] for key in ('CFBundleIdentifier', 'SUPublicEDKey', 'SUFeedURL')),
                f'{version} 旧版应用或更新配置不匹配。')
    run('codesign', '--verify', '--strict', '-R=' + requirement(previous), app)
    run('codesign', '--verify', '--strict', '-R=' + requirement(app), previous)


def verify_previous_release(app, temp):
    version = ET.parse(PUBLIC).findtext('channel/item/' + sparkle('shortVersionString'))
    previous = os.getenv('LENSLATE_PREVIOUS_APP')
    if previous:
        verify_upgrade(Path(previous), app, version)
        return
    archive = Path('.build') / f'release-v{version}' / f'public-Lenslate-{version}-arm64.pkg'
    if archive.is_file():
        folder = Path(temp) / 'previous'
        run('pkgutil', '--expand-full', archive, folder)
        verify_upgrade(folder / 'Lenslate.pkg/Payload/译镜.app', app, version)
    else:
        require(distribution.profile() == 'local', '正式签名迁移需要上版已发布应用，请设置 LENSLATE_PREVIOUS_APP。')


def prepare(sdk, reuse):
    notes = preflight()
    distribution.preflight('all')
    require(output(sdk / 'bin/generate_keys', '--account', BUNDLE, '-p') == INFO['SUPublicEDKey'],
            '钥匙串与应用公钥不一致，已停止发布。')
    print('运行应用回归和隔离升级测试', flush=True)
    run('./test.sh')
    run(sys.executable, '-B', 'Tests/update_cycle.py', '--from-043')
    run(sys.executable, '-B', 'Tests/update_cycle.py')
    OUT.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=ROOT / '.build', prefix='ship.') as temp:
        if reuse:
            app = reuse.resolve()
            require(app.name == '译镜.app' and (ROOT / '.build') in app.parents,
                    '复用构建必须来自本项目 .build 目录。')
            built = (app / 'Contents/MacOS/InPlace').stat().st_mtime_ns
            require(all(p.stat().st_mtime_ns <= built for directory in ('Resources', 'Sources')
                        for p in Path(directory).glob('*') if p.is_file()),
                    '应用源码或资源有改动，请重新构建。')
        else:
            app = Path(temp) / '译镜.app'
            run('./build.sh', env=dict(os.environ, LENSLATE_BUILD_DIR=temp))
        distribution.verify_app(app)
        require(plistlib.loads((app/'Contents/Info.plist').read_bytes()) == INFO, '签名应用版本或更新配置不一致。')
        require(output('lipo', '-archs', app/'Contents/MacOS/InPlace') == 'arm64', '发布架构不匹配。')
        require((app/'Contents/Frameworks/Sparkle.framework/Sparkle').is_file(), '缺少 Sparkle。')
        requirement(app)
        if PUBLIC.is_file():
            verify_previous_release(app, temp)
        installed = Path('/Applications/译镜.app')
        if installed.is_dir():
            verify_upgrade(installed, app)
        run('./package.sh', env=dict(os.environ, LENSLATE_BUILD_DIR=str(app.parent)))
        for asset in ASSETS:
            shutil.copyfile(Path('dist') / f'译镜-{VERSION}-arm64{asset.suffix}', asset)
    make_feed(INFO, ASSETS[0], DOWNLOAD, notes, FEED, sdk)
    verify_feed(FEED, ASSETS[0])
    write_notes(notes)
    (OUT / 'distribution.json').write_text(json.dumps(manifest(), sort_keys=True))


def manifest():
    return {'profile': distribution.profile(), 'files': {
        file.name: sha(file) for file in [*ASSETS, FEED, OUT / 'notes.md']
    }}


def verify_prepared():
    require(json.loads((OUT / 'distribution.json').read_text()) == manifest(),
            '分发模式、安装包、清单或发行说明已变化，请重新核实发布目录。')
    if distribution.profile() == 'developer-id':
        for asset in ASSETS:
            distribution.validate(asset)


def write_notes(notes):
    dmg, pkg = ASSETS
    checksums = '\n'.join(sha(asset) + '  ' + asset.name for asset in ASSETS)
    (OUT / 'notes.md').write_text(f'''## 译镜 {TAG}

{notes}

## 安装与升级

适用于 Apple 芯片的 Mac，需 macOS {INFO["LSMinimumSystemVersion"]} 或更高版本。两个安装包内的应用相同，任选一个即可。

- [DMG 拖放安装]({DOWNLOAD}{dmg.name})
- [PKG 向导安装]({DOWNLOAD}{pkg.name})

0.4.2 及更早版本请先从菜单栏退出旧版，再手动安装。自 0.4.3 起，可点击菜单栏中的译镜图标，选择「检查更新…」。更新会重启应用，请先保存需要保留的译文。从 0.6.0 及更早版本升级时，需重新填写一次外部引擎配置。

{FORMAL_NOTICE if distribution.profile() == 'developer-id' else LOCAL_NOTICE}[Apple 安全说明](https://support.apple.com/zh-cn/102445) · [官网与使用演示]({WEB})

## SHA-256

```text
{checksums}
```
''')
    print(checksums, flush=True)


def update_pages():
    for page in PAGES[:2]:
        text = page.read_text()
        local = LOCAL_NOTICE if page == PAGES[0] else WEB_NOTICE
        require(local in text or FORMAL_NOTICE in text, f'{page} 缺少安装包签名提示。')
        text = text.replace(local, FORMAL_NOTICE) if distribution.profile() == 'developer-id' else text.replace(FORMAL_NOTICE, local)
        text = re.sub(r'(?<=v)\d+\.\d+\.\d+|(?<=Lenslate-)\d+\.\d+\.\d+(?=-arm64)', VERSION, text)
        require(all(DOWNLOAD + file.name in text for file in ASSETS) and
                GITHUB + '/releases/tag/' + TAG in text, f'{page} 缺少版本链接。')
        page.write_text(text)
    shutil.copyfile(FEED, PUBLIC)


def remote():
    require(output('git', 'branch', '--show-current') == 'main', '请从 main 发布。')
    url = output('git', 'remote', 'get-url', '--push', 'origin').removesuffix('.git')
    require(url in [GITHUB, 'git@github.com:' + REPO, 'ssh://git@github.com/' + REPO],
            'origin 与正式仓库不匹配。')
    run('gh', 'api', 'repos/' + REPO, '--silent')
    run('git', 'fetch', 'origin', 'main', '--no-tags')
    run('git', 'merge-base', '--is-ancestor', 'FETCH_HEAD', 'HEAD')
    return output('git','ls-remote','origin', 'refs/tags/' + TAG).split()


def verify_release():
    data = json.loads(output('gh','api',f'repos/{REPO}/releases/tags/{TAG}'))
    require(not data['draft'] and not data['prerelease'], 'Release 尚未正式发布。')
    assets = {item['name']:item for item in data['assets']}
    for path in ASSETS:
        item = assets.get(path.name, {})
        require(item.get('state') == 'uploaded' and item.get('digest') == 'sha256:' + sha(path)
                and item.get('browser_download_url') == DOWNLOAD + path.name,
                '远程安装包不匹配，已停止切换官网。')
    print(data['html_url'], flush=True)


def publish(resume):
    verify_prepared()
    clean()
    tags = remote()
    if not resume:
        require(not tags, '远程版本标签已存在，拒绝覆盖。')
        update_pages()
        run('git','add','--', *PAGES)
        run('git','diff','--cached','--check')
        run('git','commit','-m',f'发布译镜 {TAG} 的签名更新清单与官网入口','--',*PAGES)
    else:
        require(output('git','log','-1','--format=%H','--',PUBLIC) == output('git','rev-parse','HEAD'),
                '请从本次签名清单的提交恢复。')
    commit = output('git','rev-parse','HEAD')
    require(not tags or tags[0] == commit, '远程标签与本次提交不一致。')
    require(FEED.read_bytes() == PUBLIC.read_bytes(), '本地签名清单不一致。')
    verify_feed(FEED, ASSETS[0])
    if not tags:
        run('git','push','origin',commit + ':refs/tags/' + TAG)
    releases = json.loads(output('gh','release','list','--repo',REPO,'--limit','100','--json','tagName,isDraft'))
    existing = next((r for r in releases if r['tagName'] == TAG), None)
    if not existing:
        run('gh','release','create',TAG,'--repo',REPO,'--verify-tag','--latest',
            '--title',f'译镜 {TAG} · macOS 原位翻译','--notes-file',OUT/'notes.md',*ASSETS)
    else:
        require(not existing['isDraft'], 'GitHub 上已有同名草稿，请先核对草稿和资产。')
    verify_release()
    run('git','push','origin','HEAD:refs/heads/main')
    # Wait for the published bytes, not just acceptance of the push.
    for _ in range(36):
        result = subprocess.run(['curl','-q','-fsSL','--max-time','12','--proto','=https',
                                 WEB + 'appcast.xml'], capture_output=True)
        if result.returncode == 0 and result.stdout == PUBLIC.read_bytes():
            html = subprocess.check_output(['curl','-q','-fsSL','--max-time','20','--proto','=https',WEB])
            if html == Path('docs/index.html').read_bytes():
                print('GitHub Pages 与本地签名清单完全一致。')
                return
        time.sleep(5)
    raise SystemExit('GitHub 已发布，Pages 尚未同步。请检查部署状态，可用 --resume 复核。')


def verify_feed(xml, dmg):
    verify_signatures(INFO, xml, dmg)
    channel = ET.parse(xml).find('channel')
    item = channel.find('item')
    enclosure = item.find('enclosure')
    require(channel.findtext(sparkle('bundleIdentifier')) == BUNDLE
            and item.findtext(sparkle('version')) == BUILD
            and item.findtext(sparkle('shortVersionString')) == VERSION
            and item.findtext(sparkle('minimumSystemVersion')) == INFO['LSMinimumSystemVersion']
            and item.findtext(sparkle('hardwareRequirements')) == 'arm64'
            and item.findtext('description', '').strip() == Path(f'Releases/{VERSION}.md').read_text().strip()
            and enclosure.get('url') == DOWNLOAD + dmg.name
            and enclosure.get('length') == str(dmg.stat().st_size), '更新清单与构建不一致。')


def main():
    parser = argparse.ArgumentParser(description='译镜发布工具。默认只运行测试、打包并在本地生成签名清单。')
    action = parser.add_mutually_exclusive_group()
    action.add_argument('--publish', action='store_true', help='发布到 GitHub 并更新 Pages')
    action.add_argument('--resume', action='store_true', help='从已提交清单继续中断的发布，不重新签名')
    parser.add_argument('--reuse-app', type=Path, help='复用已知由当前源码生成的签名应用，仍需重新测试和打包')
    args = parser.parse_args()
    require(__debug__, '发布测试不支持关闭断言。')
    if args.publish:
        clean()
        require(not remote(), '远程版本标签已存在，拒绝覆盖。')
    if not args.resume:
        prepare(Path(output('./Tools/sparkle.sh')), args.reuse_app)
    if args.publish or args.resume:
        publish(args.resume)
    else:
        print('本地准备完成，未推送。', OUT)


if __name__ == '__main__':
    main()
