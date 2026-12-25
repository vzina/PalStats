#!/bin/bash
# macOS 登录会话中运行：Scripts/test_sparkle_update.sh build/PalStats.app
# 只启动临时副本的测试入口，绝不启动 PalStats。由 Sparkle 执行替换与重启。
set -euo pipefail
if [[ $# != 1 || ! -f "$1/Contents/Frameworks/Sparkle.framework/Sparkle" ]]; then
    echo "Usage: $0 /path/to/universal/PalStats.app (with Sparkle.framework)" >&2
    exit 2
fi
scripts=$(cd "$(dirname "$0")" && pwd -P)
exec python3 - "$scripts" "$1" <<'PY'
import http.server
import os
import plistlib
import subprocess
import sys
import tempfile
import threading
import time
import uuid
from pathlib import Path

scripts, source = (Path(arg).resolve() for arg in sys.argv[1:])
identifier = 'test.palstats.sparkle.' + uuid.uuid4().hex


def run(*args, timeout=45, **kwargs):
    return subprocess.run(args, check=True, timeout=timeout, **kwargs)


def require(condition, message):
    if not condition:
        sys.exit(message)


for product in ('MacOS/PalStats', 'MacOS/palstats-helper', 'Frameworks/Sparkle.framework/Sparkle'):
    run('lipo', source / 'Contents' / product, '-verify_arch', 'arm64', 'x86_64')


def make_copy(folder, version):
    folder.mkdir()
    app = folder / 'SparkleFixture.app'
    run('ditto', source, app)
    contents = app / 'Contents'
    plist = contents / 'Info.plist'
    entry = contents / 'MacOS/SparkleFixture'
    require(plist.resolve() == plist and entry.resolve() == entry and not entry.exists(),
            'Unexpected fixture paths')
    info = plistlib.loads(plist.read_bytes())
    info.update(CFBundleIdentifier=identifier, CFBundleName='SparkleFixture',
                CFBundleExecutable=entry.name, CFBundleVersion=str(version),
                CFBundleShortVersionString=f'{version}.0.0', SUEnableAutomaticChecks=False,
                SUFeedURL=base + '/appcast.xml', SUPublicEDKey=public, SURequireSignedFeed=True)
    plist.write_bytes(plistlib.dumps(info))
    run('ditto', root / entry.name, entry)
    # The original main binary is now nested code, not the bundle's entry point.
    for name in ('PalStats', 'palstats-helper'):
        binary = contents / 'MacOS' / name
        require(binary.resolve() == binary, 'Unexpected nested executable path')
        run('codesign', '--force', '--sign', '-', binary)
    run('codesign', '--force', '--sign', '-', app)
    run('codesign', '--verify', '--deep', '--strict', '--all-architectures', app)
    return app


class Feed(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path not in ('/appcast.xml', '/PalStats-2.0.0-Universal.zip'):
            return self.send_error(404)
        body = (output / self.path[1:]).read_bytes()
        self.send_response(200)
        self.send_header('Content-Type', 'application/xml' if self.path.endswith('.xml') else 'application/zip')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)


with tempfile.TemporaryDirectory(prefix='palstats-sparkle-') as tmp, \
        http.server.ThreadingHTTPServer(('127.0.0.1', 0), Feed) as server:
    root = Path(tmp).resolve()
    base = f'http://127.0.0.1:{server.server_port}'
    # 私钥不写磁盘、不经命令行、不访问钥匙串。
    seed, public = run('xcrun', 'swift', '-e', '''
        import Foundation
        import CryptoKit
        let key = Curve25519.Signing.PrivateKey()
        print(key.rawRepresentation.base64EncodedString())
        print(key.publicKey.rawRepresentation.base64EncodedString())
    ''', stdout=subprocess.PIPE, text=True).stdout.splitlines()
    run('xcrun', 'clang', '-fobjc-arc', '-arch', 'arm64', '-arch', 'x86_64',
        '-mmacosx-version-min=13.0', '-F', source / 'Contents/Frameworks', '-framework', 'Cocoa', '-framework', 'Sparkle',
        '-Wl,-rpath,@executable_path/../Frameworks', scripts / 'SparkleFixture.m',
        '-o', root / 'SparkleFixture')
    installed = make_copy(root / 'installed', 1)
    release = make_copy(root / 'release', 2)
    output = root / 'build/release/2.0.0'
    output.mkdir(parents=True)
    archive = output / 'PalStats-2.0.0-Universal.zip'
    run('ditto', '-c', '-k', '--keepParent', release, archive)
    (root / 'Scripts').symlink_to(scripts)
    (root / '.build').symlink_to(scripts.parent / '.build')
    run('swift', 'Scripts/SignFeed.swift', 'v2.0.0', '2', cwd=root,
        input=seed + '\n', text=True, env=dict(os.environ, SPARKLE_PUBLIC_KEY=public,
                                              SPARKLE_DOWNLOAD_BASE_URL=base))
    del seed
    if os.getenv('TEST_INVALID_FEED') == '1':
        path = output / 'appcast.xml'
        path.write_bytes(path.read_bytes().replace(b'<title>PalStats</title>', b'<title>Rejected</title>'))
    receipt = installed.parent / 'relaunched'
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        deadline = time.monotonic() + 40
        run(installed / 'Contents/MacOS/SparkleFixture', timeout=35)
        while not receipt.exists() and time.monotonic() < deadline:
            time.sleep(0.1)
        require(receipt.exists() and receipt.read_text() == identifier, 'No v2 relaunch receipt')
    finally:
        server.shutdown()
    require((installed / 'Contents/Info.plist').read_bytes() == (release / 'Contents/Info.plist').read_bytes(),
            'Installed bundle does not match v2')
    run('codesign', '--verify', '--deep', '--strict', '--all-architectures', installed)
    print(f'PASS Sparkle {identifier}: 1.0 (1) → 2.0 (2), installed and relaunched')
PY
