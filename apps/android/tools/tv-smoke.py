"""Run on a disposable English Android 11 TV emulator with Yorin installed and startup prompts dismissed."""

import argparse
import re
import shlex
import subprocess
import time
import xml.etree.ElementTree as ET


parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('serial', help='emulator-NNNN')
parser.add_argument('--player', action='store_true', help='exercise the debug build’s bundled three-episode clip')
parser.add_argument('--pip', action='store_true', help='exercise Android 11 TV PiP actions on the debug clip')
parser.add_argument('--reader', nargs=4, metavar=('LOCAL_TITLE', 'LAST_CHAPTER', 'WIDE_PAGE', 'TOTAL'),
                    help='use a previously opened local manga, e.g. DpadTest2 "Chapter 4" 5 8; changes reading history')
args = parser.parse_args()
if not re.fullmatch(r'emulator-\d+', args.serial):
    parser.error('use a disposable emulator, not a physical device')


def shell(*command):
    return subprocess.check_output(['adb', '-s', args.serial, 'shell', shlex.join(command)], text=True, timeout=20)


def wait(label, probe, matches, timeout=25):
    deadline = time.monotonic() + timeout
    while True:
        result = probe()
        if matches(result):
            print('PASS:', label, flush=True)
            return result
        if time.monotonic() >= deadline:
            raise RuntimeError(f'{label}: last observation {result!r}')
        time.sleep(0.3)


def labels(package='app.yorin'):
    path = '/data/local/tmp/yorin-tv-smoke.xml'
    if 'dumped to:' not in shell('uiautomator', 'dump', '--compressed', path):
        return []
    tree = ET.fromstring(shell('cat', path))
    return [node.get(attr) for node in tree.iter('node') if node.get('package') == package
            for attr in ('text', 'content-desc') if node.get(attr)]


def key(*codes):
    shell('input', 'keyevent', *codes)


def watch_next(item, chapter, *extras):
    shell('am', 'start', '-n', 'app.yorin/eu.kanade.tachiyomi.ui.main.DeepLinkRouterActivity',
          '-a', 'app.yorin.WATCH_NEXT', '--es', 'wn_kind', 'MANGA',
          '--es', 'wn_item_key', item, '--es', 'wn_unit_key', 'ch:' + chapter, *extras)


def reader(title, chapter, page, total):
    watch_next('manga:0:' + title, title + '/' + chapter, '--el', 'wn_position', str(int(page) - 1))
    indicator = f'{page} / {total}'
    wait('resume at wide page', labels, lambda ui: indicator in ui)
    for code in ('CHANNEL_UP', 'MEDIA_NEXT', 'BUTTON_R2'):
        key(code)
        wait(code + ' does not rewind the last chapter', labels, lambda ui: indicator in ui)
    key('DPAD_CENTER')
    wait('reader menu', labels, lambda ui: title in ui and 'Reading mode' in ui)
    key('BACK')
    wait('one Back hides only the menu', labels, lambda ui: indicator in ui and title not in ui)
    key('BACK')


def session():
    dump = shell('dumpsys', 'media_session')
    # The TV launcher can route global media commands to YouTube instead of the foreground app.
    block = re.search(r'package=app\.yorin\n(.*?)(?:queueTitle=|\Z)', dump, re.S)
    if not block:
        return None
    state = re.search(r'PlaybackState \{state=(\d+), .*?actions=(\d+),', block[1])
    episode = re.search(r'description=E(\d+) · Test episode', block[1])
    if state and episode:
        return int(episode[1]), int(state[1]), int(state[2]) & (16 | 32)
    return block[1]


START_CLIP = ('am', 'start', '-n', 'app.yorin/eu.kanade.tachiyomi.ui.player.PlayerDebugActivity')


def paused_clip():
    shell('am', 'force-stop', 'app.yorin')
    shell(*START_CLIP)
    wait('episode 1: playing, next only', session, lambda s: s == (1, 3, 32))
    key('MEDIA_PAUSE')
    wait('explicit pause', session, lambda s: s == (1, 2, 32))


def player():
    paused_clip()
    key('MEDIA_PLAY')
    wait('explicit play', session, lambda s: s == (1, 3, 32))
    for trigger, episode, actions in [('BUTTON_R2', 2, 48), ('BUTTON_R2', 3, 16), ('BUTTON_L2', 2, 48)]:
        key(trigger)
        wait(f'{trigger}: E{episode} and available neighbors', session, lambda s: s == (episode, 3, actions))
    wait('Up next countdown', labels, lambda ui: any(s.startswith('Up next in ') for s in ui), timeout=60)
    key('HOME')
    wait('Home releases the media session', session, lambda s: s is None)
    time.sleep(6)  # Outlast the five-second countdown before resuming the same task.
    # A fresh debug task would start on E1. Media3 reports STOPPED at the end of E2.
    shell(*START_CLIP)
    wait('no background advancement or autoplay', session, lambda s: s == (2, 1, 48))


def picture_in_picture():
    paused_clip()
    key('MENU')
    wait('player settings', labels, lambda ui: 'Picture in picture' in ui)
    key('DPAD_DOWN', 'DPAD_DOWN', 'DPAD_CENTER')
    wait('pinned player', lambda: shell('dumpsys', 'activity', 'activities'), lambda dump: 'mode=pinned' in dump)
    key('WINDOW')
    wait('PiP actions', lambda: labels('com.android.systemui'),
         lambda ui: {'Play', 'Next episode', 'Close PIP'} <= set(ui) and 'Previous episode' not in ui)
    key('DPAD_RIGHT', 'DPAD_RIGHT', 'DPAD_CENTER')
    wait('PiP play', session, lambda s: s == (1, 3, 32))
    key('DPAD_RIGHT', 'DPAD_CENTER')
    wait('PiP next', session, lambda s: s == (2, 3, 48))
    key('DPAD_CENTER')
    wait('PiP pause', session, lambda s: s == (2, 2, 48))
    key('DPAD_LEFT', 'DPAD_CENTER')
    wait('PiP previous', session, lambda s: s == (1, 3, 32))
    key('DPAD_LEFT', 'DPAD_CENTER')
    wait('closing PiP releases the session', session, lambda s: s is None)


if shell('getprop', 'ro.kernel.qemu').strip() != '1' or 'android.software.leanback' not in shell('pm', 'list', 'features'):
    parser.error('expected an Android TV emulator')
shell('am', 'force-stop', 'app.yorin')
watch_next('manga:93912941:TvQa', 'TvQa', '--es', 'wn_title', 'TvQa', '--es', 'wn_source_name', 'QaSource')
wait('missing-source choices', labels, lambda ui: {'Find on another source', 'Install QaSource'} <= set(ui))
key('DPAD_DOWN')
key('DPAD_CENTER')
wait('TV search retains title', labels, lambda ui: 'TvQa' in ui and 'Has results' not in ui and 'Reset' not in ui)
if args.reader:
    reader(*args.reader)
if args.player:
    player()
if args.pip:
    picture_in_picture()
