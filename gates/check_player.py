"""Upgrade gate for the fixture-only AOSP test emulator. No app data dumps or logging."""

import re
import time

_PACKAGE = "dev.musicrumble"
_ORIGINAL = ("Ember", "Frost", "Moss", "Quartz", "Slate")
_PLAYING, _PAUSED = 3, 2


def _title(name):
    # A Flutter ListTile often merges title, artist and duration into one label.
    # An anchored title cannot accidentally tap the adjacent "Options for ..." button.
    return r"(?m)^\s*" + re.escape(name) + r"\b"


def _titles(d, names):
    labels = [d.label(n) or "" for n in d.screen()]
    for name in names:
        if not any(re.search(_title(name), text, re.I) for text in labels):
            node = d.scroll(_title(name), timeout=18)
            assert node is not None, f"Missing generated track {name}"


def _until(predicate, failure, timeout=15):
    deadline = time.monotonic() + timeout
    while True:
        if predicate():
            return
        if time.monotonic() >= deadline:
            raise AssertionError(failure)
        time.sleep(0.25)


def _session(d, title, state, low=0, high=110000, timeout=18):
    """Match this app's own session and title, never just a system-wide state."""
    deadline = time.monotonic() + timeout
    while True:
        dump = d.shell("dumpsys", "media_session")
        rows = list(re.finditer(r"(?im)^[ \t]*state\s*=\s*PlaybackState\s*\{([^\n]*)", dump))
        for i, row in enumerate(rows):
            before = dump[rows[i-1].end() if i else 0:row.start()]
            owners = re.findall(r"(?im)^\s*package(?:Name)?\s*=\s*([^\s,]+)", before)
            if owners:
                if owners[-1] != _PACKAGE:
                    continue
            elif _PACKAGE + "/Music Rumble" not in before:
                continue
            after = dump[row.end():rows[i+1].start() if i+1 < len(rows) else len(dump)]
            # Android 8 and 11 put the current track in the metadata description.
            if not re.search(r"(?im)^.*(?:metadata|description).*\b" + re.escape(title) + r"\b", after):
                continue
            fields = row.group(1)
            status = re.search(r"\bstate\s*=\s*(?:\w+\s*\()?\s*(\d+)", fields, re.I)
            pos = re.search(r"\bposition\s*=\s*(-?\d+)", fields, re.I)
            if status and pos and int(status[1]) == state and low <= int(pos[1]) <= high:
                return int(pos[1])
        if time.monotonic() >= deadline:
            print("Music session detected:",_PACKAGE in dump,"playback states:", len(rows),
                  "expected metadata:",title in dump,
                  "state numbers:",re.findall(r'PlaybackState\s*\{state=(\d+)',dump)[:3])
            label = "playing" if state == _PLAYING else "paused"
            raise AssertionError(f"Music Rumble did not publish {title} {label} at {low}–{high} ms")
        time.sleep(0.25)


def _transport(d, label, index):
    # API 30 hierarchy dumps can omit tooltip-only controls. The 360dp Now
    # layout puts Play/Pause on the centerline, 58dp below the queue count.
    nodes = d.screen()
    for node in nodes:
        if d.label(node).casefold() == label.casefold():
            d.touch(node)
            return
    marker = rf"\b{index} of 5\b"
    row = next((node for node in nodes if re.search(marker, d.label(node), re.I)), None)
    if row is None:
        row = d.wait(marker, timeout=16)
    x, y = d.point(row)
    d.shell("input", "tap", str(x), str(round(y + 2 * x * 58 / 360)))


def _seek_middle(d):
    # All gate tracks are nine repeats of a twelve-second signal. Seek while
    # paused so metadata, UI and playhead refer to the same stable instant.
    nodes = d.screen()
    sliders = [n for n in nodes if n.get("class", "").endswith("SeekBar")]
    if not sliders:
        # Flutter also exposes a generic adjustable element whose formatted
        # timestamp spans the track. Don't confuse it with the short time label.
        sliders=[n for n in nodes if re.fullmatch(r"\d+:\d\d",d.label(n))
                 and d.bounds(n)[2]-d.bounds(n)[0]>d.w//2]
    assert len(sliders)==1, "Expected one visible seek control"
    bar=sliders[0]
    left,top,right,bottom=d.bounds(bar)
    x,y=d.point(bar)
    print('Playback slider',bar.get('class'),d.bounds(bar),flush=True)
    # Flutter reports a 48dp thumb hit box, not the whole slider track.
    # The full-width track is symmetric around the centered queue marker.
    middle=d.point(d.wait(r"\b3 of 5\b"))[0]
    assert abs(middle-d.w/2)<d.w*.06
    d.shell("input","swipe",x,y,middle,y,650)
    try:
        _session(d,"Moss",_PAUSED,50500,57500,timeout=5)
    except AssertionError:
        print("Position after drag:",_session(d,"Moss",_PAUSED))
        d.raw(middle,y)
        _session(d,"Moss",_PAUSED,50500,57500,timeout=5)
    d.wait(r"\b0:5[0-7]\b", timeout=12)


def _lyrics(d):
    d.touch(d.scroll(r"\bLyrics\b"))
    for label, file, expected in (
        ("Original", "Original.lrc", "Low pulse"),
        ("Translation", "Translation.lrc", "Impuls tief"),
    ):
        d.tap(r"^" + label + r"\b")
        d.tap(r"Choose LRC or text file")
        d.pickOne(file)
        d.wait(expected, timeout=35)
    d.wait(r"Return to center")
    d.wait(r"Zur Mitte")
    first = d.wait(r"Twin taps")
    second = d.wait(r"Doppelimpuls")
    assert abs(d.point(first)[1] - d.point(second)[1]) < 40, "Timed lyric translations are on different rows"
    d.snap("player-lyrics")
    # Accessibility may merge both text columns into a single actionable row.
    # Tap its translated half, or the translated text node itself if separate.
    if "twin taps" in d.label(second).lower():
        bounds = [int(n) for n in re.findall(r"\d+", second.get("bounds", ""))]
        assert len(bounds) == 4, "Missing bounds on the paired lyric row"
        left, top, right, bottom = bounds
        d.shell("input", "tap", str((left + 3 * right) // 4), str((top + bottom) // 2))
    else:
        d.touch(second)
    _session(d, "Moss", _PAUSED, 3650, 4350)
    d.wait(r"\b0:0[34]\b", timeout=12)
    d.back()
    d.wait(r"Now playing")


def _background(d):
    # Only the disposable AOSP emulator with no secure lock is used here.
    start = _session(d, "Slate", _PLAYING)
    d.shell("input", "keyevent", "KEYCODE_HOME")

    def home_is_foreground():
        activities = d.shell("dumpsys", "activity", "activities")
        lines = re.findall(r"(?im)^.*\b(?:mResumedActivity|topResumedActivity|mFocusedActivity)\b.*$", activities)
        return any("ActivityRecord{" in line and _PACKAGE not in line for line in lines)

    _until(home_is_foreground, "The launcher did not replace Music Rumble in the foreground")
    _session(d, "Slate", _PLAYING)
    d.mark("playback remained active after leaving Music Rumble")
    sdk = int(d.shell("getprop", "ro.build.version.sdk").strip())
    try:
        d.shell("input", "keyevent", "KEYCODE_SLEEP")
        _until(lambda: re.search(r"mWakefulness=(?:Asleep|Dozing)\b|mInteractive=false\b",
                                 d.shell("dumpsys", "power"), re.I),
               "The display did not sleep")
        time.sleep(1.25)
        _session(d, "Slate", _PLAYING)
        # Dispatch an explicit Pause through Android's media controller.
        command = ("cmd", "media_session") if sdk >= 30 else ("media",)
        d.shell(*command, "dispatch", "pause")
        paused = _session(d, "Slate", _PAUSED, start + 750)
        d.mark("playback advanced with the display off and paused via Android media controls")
    finally:
        d.shell("input", "keyevent", "KEYCODE_WAKEUP")
        d.shell("wm", "dismiss-keyguard")

    # Do not force-stop here. We need to verify the existing route and session.
    d.shell("am", "start", "-W", "-a", "android.intent.action.MAIN",
            "-c", "android.intent.category.LAUNCHER", "-n", _PACKAGE + "/.MainActivity")
    d.wait(r"Now playing")
    d.wait(r"\b5 of 5\b")
    _session(d, "Slate", _PAUSED, paused - 350, paused + 350)
    _transport(d, "Play", 5)
    _session(d, "Slate", _PLAYING)
    time.sleep(0.35)
    _transport(d, "Pause", 5)
    _session(d, "Slate", _PAUSED, paused + 100)


def check_player(d):
    """Start in the upgraded Flutter library, finish with a clean launcher run."""
    d.wait(r"\b5 tracks\b")
    _titles(d, _ORIGINAL)
    d.snap("player-upgrade")
    d.tap(r"^(?:Playlists\b|Tab\s+2\s+of\s+3\b)")
    d.tap(_title("Signals"))
    d.wait(_title("Moss"))
    d.wait(r"\b5 tracks\b")
    _titles(d, _ORIGINAL)
    ordered=sorted((d.point(n)[1],name) for n in d.screen() for name in _ORIGINAL
                   if re.search(_title(name),d.label(n),re.I))
    assert tuple(name for y,name in ordered)==_ORIGINAL, "Migrated playlist order changed"
    d.snap("player-playlist")
    d.back()
    d.tap(r"^(?:Library\b|Tab\s+1\s+of\s+3\b)")
    d.wait(r"\b5 tracks\b")

    # The library sorts these five fixture titles alphabetically.
    d.tap(_title("Moss"))
    _session(d, "Moss", _PLAYING)
    time.sleep(0.5)
    # A first play may expose the library mini-player while the native
    # service and the explicit Flutter refresh are completing together.
    page=d.screen()
    if not any(d.label(n).lower()=='now playing' for n in page):
        mini=[n for n in page if re.match(_title("Moss"),d.label(n),re.I)
              and d.point(n)[1] > d.h*.77 and n.get("clickable")=="true"]
        if mini:
            d.touch(max(mini,key=lambda n:d.point(n)[1]))
            d.mark("expanded active track from the library mini-player")
    d.wait(r"Now playing")
    _transport(d, "Pause", 3)
    _session(d, "Moss", _PAUSED, 100)
    d.wait(r"Now playing")
    d.wait(r"\b3 of 5\b")
    seek_error=None
    try:
        _seek_middle(d)
        d.mark("upgraded playlist, playback, pause and seek")
    except AssertionError as err:
        seek_error=err
        print("Seek check failed:",str(err)[:120])
        print("Time labels:", [(d.label(n),d.bounds(n)) for n in d.screen() if re.fullmatch(r"\d+:\d\d",d.label(n))])
        # Run the independent lyrics and media control checks before failing.
    d.snap("player-seek")

    d.stageExtra()
    lyrics_error=None
    try:
        _lyrics(d)
        d.mark("paired lyrics and lyric-based seek")
    except AssertionError as err:
        lyrics_error=err
        print("Lyric check failed:",str(err)[:120])
        # Unwind the picker and lyric view. Always exercise the separate queue
        # and screen-off controls, but still fail if either text file failed.
        for _ in range(4):
            if d.nodes(r"Now playing"):
                break
            d.back()
        d.wait(r"Now playing",timeout=8)
    d.touch(d.scroll(r"^Queue\b"))
    d.wait(r"Save playlist")
    _titles(d, _ORIGINAL)
    d.snap("player-queue")
    d.tap(_title("Slate"))
    _session(d, "Slate", _PLAYING)
    d.mark("selected the last entry in the five-track queue")
    d.back()
    _background(d)
    d.mark("queue jump, background and screen-off media controls")

    d.back()
    d.wait(r"\b5 tracks\b")
    add = d.nodes(r"\bAdd music\b")
    if add:
        d.touch(add[0])
    else:
        d.xy(652, 104)  # Top-right Library action on API 30.
    d.tap(r"\bSelect files\b")
    d.pickOne("Silver.wav")
    d.wait(r"\b6 tracks\b", timeout=40)
    d.scroll(_title("Silver"))
    d.snap("player-import")
    d.reopen()
    d.wait(r"\b6 tracks\b")
    d.scroll(_title("Silver"))
    d.reopen()
    d.mark("sixth file imported through Flutter and retained after restart")
    if lyrics_error is not None:
        raise lyrics_error
    if seek_error is not None:
        raise seek_error
