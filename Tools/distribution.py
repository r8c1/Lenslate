"""Validate the selected signing profile before build, packaging and publication."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def output(*command):
    return subprocess.check_output(command, text=True, stderr=subprocess.STDOUT)


def run(*command):
    subprocess.run(command, check=True)


def profile():
    mode = os.getenv('LENSLATE_DISTRIBUTION', 'local')
    require(mode in ('local', 'developer-id'), 'LENSLATE_DISTRIBUTION 仅支持 local 或 developer-id。')
    opt_in = os.getenv('LENSLATE_NOTARIZE', '0')
    require(opt_in in ('0', '1'), 'LENSLATE_NOTARIZE 仅支持 0 或 1。')
    if mode == 'local':
        require(opt_in == '0' and not os.getenv('SIGNING_IDENTITY', '').startswith('Developer ID'),
                '本机配置不支持 Developer ID 或公证。请显式选择 developer-id。')
    return mode


def identity(kind):
    var = 'SIGNING_IDENTITY' if kind == 'Application' else 'INSTALLER_IDENTITY'
    name = os.getenv(var, '')
    match = re.fullmatch(r'Developer ID ' + kind + r': .+ \(([A-Z0-9]{10})\)', name)
    require(match, f'请给 {var} 指定完整的 Developer ID {kind} 身份。')
    return name, match[1]


def preflight(kind='app'):
    if profile() == 'local':
        return
    name, team = identity('Application')
    identities = [(name, 'codesigning')]
    if kind in ('all', 'pkg'):
        installer, installer_team = identity('Installer')
        require(team == installer_team, '应用与安装器的 Developer ID 必须属于同一团队。')
        identities.append((installer, 'basic'))
    for signer, policy in identities:
        available = output('security', 'find-identity', '-v', '-p', policy)
        require(f'"{signer}"' in available, f'钥匙串缺少有效的 {signer} 身份及私钥，已停止。')
    if kind != 'app':
        require(os.getenv('LENSLATE_NOTARIZE') == '1' and os.getenv('NOTARY_PROFILE', '').strip(),
                '正式打包会提交 Apple 公证。请显式设置 LENSLATE_NOTARIZE=1 和 NOTARY_PROFILE。')
        for tool in ('notarytool', 'stapler'):
            run('xcrun', '--find', tool)


def verify_code(path, runtime=True):
    details = output('codesign', '-dv', '--verbose=4', path)
    if profile() == 'local':
        require('Authority=Developer ID Application:' not in details,
                '发现 Developer ID 构建，请选择 developer-id。')
        return
    name, team = identity('Application')
    lines = details.splitlines()
    require('Authority=' + name in lines and 'TeamIdentifier=' + team in lines and
            any(line.startswith('Timestamp=') and line[10:].strip() not in ('', 'none') for line in lines),
            f'签名身份或安全时间戳不匹配 {path}')
    if runtime:
        require(re.search(r'flags=.*\([^)]*\bruntime\b', details), f'未启用加固运行时 {path}')


def verify_app(app):
    run('codesign', '--verify', '--deep', '--strict', app)
    verify_code(app)
    if profile() == 'developer-id':
        framework = app / 'Contents/Frameworks/Sparkle.framework'
        verify_code(framework)
        for helper in ('Autoupdate', 'Updater.app', 'XPCServices/Installer.xpc', 'XPCServices/Downloader.xpc'):
            verify_code(framework / 'Versions/B' / helper)


def verify_container(path):
    require(profile() == 'developer-id', '仅正式配置可校验公证安装包。')
    if path.suffix == '.dmg':
        run('hdiutil', 'verify', '-quiet', path)
        run('codesign', '--verify', '--strict', path)
        verify_code(path, runtime=False)
    elif path.suffix == '.pkg':
        signer, team = identity('Installer')
        require(team == identity('Application')[1], '安装器签名团队不一致。')
        signature = output('pkgutil', '--check-signature', path)
        require(any(line.strip() == '1. ' + signer for line in signature.splitlines()), '安装器签名身份不匹配。')
    else:
        raise SystemExit('只支持 DMG 和 PKG。')


def validate(path):
    verify_container(path)
    run('xcrun', 'stapler', 'validate', path)
    if path.suffix == '.dmg':
        run('spctl', '-a', '-t', 'open', '--context', 'context:primary-signature', '-v', path)
    else:
        run('spctl', '-a', '-t', 'install', '-v', path)


def finalize(path):
    require(path.suffix in ('.dmg', '.pkg') and profile() == 'developer-id', '拒绝提交非正式安装包。')
    preflight(path.suffix[1:])
    verify_container(path)
    submission = json.loads(subprocess.check_output([
        'xcrun', 'notarytool', 'submit', path, '--wait', '--keychain-profile',
        os.environ['NOTARY_PROFILE'], '--output-format', 'json'], text=True))
    require(submission.get('status') == 'Accepted',
            f'公证未通过，已停止。提交编号 {submission.get("id", "未知")}，状态 {submission.get("status")}')
    run('xcrun', 'stapler', 'staple', path)
    validate(path)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('action', choices=['preflight', 'app', 'finalize', 'validate'])
    parser.add_argument('target')
    args = parser.parse_args()
    if args.action == 'preflight':
        require(args.target in ('app', 'all', 'dmg', 'pkg'), '未知打包类型。')
        preflight(args.target)
    else:
        {'app': verify_app, 'finalize': finalize, 'validate': validate}[args.action](Path(args.target))
