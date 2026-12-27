"""Offline, temporary macOS checks for the real viewer and updater. No real login items."""
import hashlib
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
LABEL = 'io.github.ljtdsjtw.plash-bing'
BING = 'https://www.bing.com'
API = BING + '/HPImageArchive.aspx?format=js&idx=0&n=1'
CURL = r'''#!/bin/zsh -f
set -eu
while (( $# > 1 )); do
	if [[ "$1" == -o ]]; then out="$2"; fi
	shift
done
print -r -- "$1" >> "$MOCK/calls"
if [[ "$1" == *HPImageArchive* ]]; then
	if [[ "$CASE" == offline ]]; then exit 7; fi
	if [[ "$CASE" == held ]]; then
		touch "$MOCK/started"
		for i in {1..120}; do [[ -f "$MOCK/resume" ]] && break; sleep 0.05;done
	fi
	cp "$MOCK/meta" "$out"
	if [[ "$CASE" == redirect ]]; then print -n 301; exit 0; fi
else
	if [[ "$CASE" == timeout ]]; then exit 28; fi
	cp "$MOCK/photo" "$out"
	if [[ "$CASE" == error ]]; then print -n 503; exit 0; fi
fi
print -n 200
'''
LAUNCH = r'''#!/bin/zsh -f
set -eu
[[ "$2" == "gui/$UID"* ]] || exit 3
case "$1" in
	print) [[ -f "$MOCK/running" ]] ;;
	bootstrap)
		[[ "$CASE" != refused && -f "$3" ]] || exit 5
		touch "$MOCK/running" ;;
	bootout)
		[[ -f "$MOCK/running" ]] || exit 3
		rm "$MOCK/running" ;;
	*) exit 64 ;;
esac
'''


def run_checks(tmp):
    home = tmp / 'Home & 本机'
    home.mkdir()
    work = tmp / 'package'
    work.mkdir()
    script = work / 'Wallpaper.command'
    page = ROOT / 'macos/index.html'
    shutil.copy2(page, work)
    source = (ROOT / 'macos/Wallpaper.command').read_text()
    # Redirect only the two external effects. No service registration or network.
    for binary, code in (('/usr/bin/curl', CURL), ('/bin/launchctl', LAUNCH)):
        fake = tmp / Path(binary).name
        fake.write_text(code)
        fake.chmod(0o700)
        assert binary in source
        source = source.replace(binary, '"$MOCK/' + fake.name + '"')
        assert binary not in source
    script.write_text(source)
    env = dict(os.environ, HOME=str(home), MOCK=str(tmp))
    app = home / 'Library/Application Support' / LABEL
    site = app / 'Site'
    agent = home / 'Library/LaunchAgents' / (LABEL + '.plist')
    binary = tmp / 'test'
    subprocess.run(['xcrun', 'swiftc', '-parse-as-library', ROOT / 'tests/Offline.swift',
                    '-o', binary], check=True)
    subprocess.run([binary, 'fixtures', tmp], check=True)
    subprocess.run([binary, 'check', tmp, page, ROOT / 'index.html'], check=True, timeout=45)
    photos = {name: (tmp / (name+'.jpg')).read_bytes() for name in 'abc'}

    def update(action='update', case='ok', success=True, program=script):
        result = subprocess.run(['/bin/zsh', '-f', program, action], env=dict(env, CASE=case),
                                capture_output=True, timeout=15)
        if (result.returncode == 0) != success:
            raise AssertionError((action, case, result.returncode, result.stderr.decode()[:300]))
        assert not list(app.glob('.update.*'))
        return result.stdout.decode()

    def select(key):
        path = '/th?id=OHR.Example_' + key + '_1920x1080.jpg&rf=Day.jpg&pid=hp'
        (tmp / 'meta').write_text(json.dumps(dict(images=[dict(url=path)])))
        (tmp / 'photo').write_bytes(photos[key])
        return BING+path

    def calls():
        return (tmp / 'calls').read_text().splitlines()

    def snapshot():
        return {p.name: p.read_bytes() for p in site.iterdir()}

    def verify(photo, backup=None):
        key = hashlib.sha256(photos[photo]).hexdigest()
        item = site / (key+'.jpg')
        assert item.read_bytes() == photos[photo]
        prior = hashlib.sha256(photos[backup]).hexdigest() if backup else 'none'
        text = (site / 'frames.css').read_text()
        assert f'--current: p{key}; --backup: p{prior};' in text
        assert len(list(site.glob('*.jpg'))) == (2 if backup else 1)
        subprocess.run([binary, 'site', site, key, photo], check=True, timeout=15)
        return item

    assert '未开启' in update('status') and not agent.exists()
    update(case='offline', success=False)
    assert (site / 'index.html').read_bytes() == page.read_bytes() and not list(site.glob('*.jpg'))
    url = select('a')
    update()
    assert calls() == [API, API, url]
    file = verify('a')
    ino = file.stat().st_ino
    original = snapshot()
    update()
    assert len(calls()) == 4 and calls()[-1] == API and snapshot() == original and file.stat().st_ino == ino
    update('due')
    assert len(calls()) == 4
    # A future timestamp after a clock correction must not suppress every refresh.
    future = time.time() + 5000
    os.utime(app / 'checked', (future, future))
    update('due')
    assert len(calls()) == 5
    print('PASS manual update, same photo, six-hour throttle and clock rollback', flush=True)

    select('b')
    for case in ('redirect', 'error', 'timeout', 'offline'):
        update(case=case, success=False)
        assert snapshot() == original
    for metadata in ('no JSON', '{}', '{"images":[]}', '{"images":[{"url":"//other.example/b"}]}',
                     '{"images":[{"url":"/th?id=bad#fragment"}]}', '{"images":[{"url":15}]}'):
        before = len(calls())
        (tmp / 'meta').write_text(metadata)
        update(success=False)
        assert snapshot() == original and calls()[before:] == [API]
    select('b')
    for data in (b'invalid', b'garbage\xff\xd9', photos['b'][:-120], photos['b'][:31]+b'\xff\xd9',
                 (ROOT / 'icon-64.png').read_bytes()):
        (tmp / 'photo').write_bytes(data)
        update(success=False)
        assert snapshot() == original
    print('PASS 15 network, metadata, origin, format and truncated-image failures', flush=True)

    select('b')
    update()
    current = verify('b', 'a')
    current.write_bytes(b'corrupted')
    update()
    verify('b', 'a')
    untouched = site / 'untouched.txt'
    untouched.write_text('example')
    select('c')

    def compete(interrupt):
        for marker in ['started', 'resume']:
            (tmp / marker).unlink(missing_ok=True)
        pending = subprocess.Popen(['/bin/zsh', '-f', script, 'update'], env=dict(env, CASE='held'),
                                   stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        try:
            for _ in range(100):
                if (tmp / 'started').exists():
                    break
                time.sleep(0.04)
            assert (tmp / 'started').exists()
            before = len(calls())
            result = subprocess.run(['/bin/zsh', '-f', script, 'due'], env=dict(env, CASE='ok'), timeout=5)
            assert result.returncode == 0 and len(calls()) == before
            if interrupt:
                pending.terminate()
        finally:
            (tmp / 'resume').touch()
            pending.communicate(timeout=8)
        assert (pending.returncode != 0) == interrupt
        assert not list(app.glob('.update.*'))

    previous = snapshot()
    compete(interrupt=True)
    assert snapshot() == previous
    print('PASS interrupted transfer, original site retained and lock reusable', flush=True)
    compete(interrupt=False)
    verify('c', 'b')
    assert untouched.read_text() == 'example'
    print('PASS repair, overlapping writers, two retained frames and unrelated files', flush=True)

    latest = snapshot()
    update('enable', case='refused', success=False)
    assert not agent.exists()
    agent.write_bytes(b'unrelated')
    update('enable', success=False)
    update('disable', success=False)
    assert agent.read_bytes() == b'unrelated'
    agent.unlink()
    update('enable')
    conf = plistlib.loads(agent.read_bytes())
    program = app / 'Wallpaper.command'
    assert conf['Label'] == LABEL and conf['StartInterval'] == 900 and conf['RunAtLoad']
    assert conf['ProgramArguments'] == ['/bin/zsh', '-f', str(program), 'due']
    assert '已开启' in update('status')
    # Simulate a prior registration file left on disk with no running service.
    (tmp / 'running').unlink()
    previous_config = agent.read_bytes()
    update('enable', case='refused', success=False)
    assert agent.read_bytes() == previous_config and '未开启' in update('status')
    update('enable')
    update('enable')
    before = len(calls())
    update('due', program=program)
    assert len(calls()) == before
    earlier = time.time() - 21610
    os.utime(app / 'checked', (earlier, earlier))
    update('due', program=program, case='offline', success=False)
    update('due', program=program)
    assert calls()[before:] == [API, API]
    update('disable')
    update('disable')
    assert not agent.exists() and not (tmp / 'running').exists() and snapshot() == latest
    print('PASS simulated launch registration, rejection, repeated enable/disable and offline retry')


if __name__ == '__main__':
    if not __debug__:
        raise SystemExit('Assertions must be enabled')
    with tempfile.TemporaryDirectory() as scratch:
        run_checks(Path(scratch))
