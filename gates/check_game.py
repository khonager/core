"""ADB checks for the seeded 0.2 -> 0.3 upgrade. No app data seeding or bypasses."""

import re
import time


_TRACKS = ("Ember", "Frost", "Moss", "Quartz", "Slate")
_NAME = r"\b(" + "|".join(_TRACKS) + r")\b"
_TAB = r"^\s*(?:Game\b|Tab\s+3\s+of\s+3\b)"
_TUNE = r"Tune your vibration|No vibrator detected"
_CLIP = r"\bClip\s+(\d+)\s*/\s*(\d+)\b"
_PULSES = r"\b(\d+)\s+pulses\s*[·•]\s*(\d+):(\d+)\s*[–-]\s*(\d+):(\d+)"
_CHOICE = r"^\s*([A-D])\s+(?:\d+\s*[·•]\s*)?" + _NAME


def _check(ok, problem):
    if not ok:
        raise AssertionError(problem)


def _uid(d):
    installed = getattr(d, "uid", None)
    if installed and str(installed).isdigit():
        return str(installed)
    packages = d.shell("pm", "list", "packages", "-U", "dev.musicrumble")
    found = re.search(r"package:dev\.musicrumble\s+uid:(\d+)\b", packages)
    if not found:
        found = re.search(r"\buserId=(\d+)\b", d.shell("dumpsys", "package", "dev.musicrumble"))
    _check(found, "Could not identify Music Rumble's Android UID")
    return found[1]


def _active(d, uid):
    # API 27 writes 'ID: ... -- u/pid:' and API 30 writes 'AudioPlaybackConfiguration
    # piid: ... u/pid:'. Ignore historical events, other UIDs and all recording state.
    report = d.shell("dumpsys", "audio")
    block = re.search(
        r"PlaybackActivityMonitor dump.*?^\s*players:\s*$(.*?)^\s*ducked players",
        report, re.I | re.S | re.M,
    )
    _check(block, "Android PlaybackActivityMonitor status is unavailable")
    return any(
        re.search(r"\bu/pid:\s*" + uid + r"/", line, re.I)
        and re.search(r"\bstate:\s*started\b", line, re.I)
        for line in block[1].splitlines()
    )


def _sound(d, uid, playing):
    deadline = time.monotonic() + 4
    while _active(d, uid) != playing:
        _check(time.monotonic() < deadline,
               "No active app audio after explicit play" if playing else "App audio persisted after Stop")
        time.sleep(0.13)


def _page(d, pattern, timeout=40):
    """Reuse the matched hierarchy rather than re-dumping it for nearby controls."""
    deadline = time.monotonic() + timeout
    while True:
        rows = d.screen()
        if any(re.search(pattern, d.label(node) or "", re.I) for node in rows):
            return rows
        _check(time.monotonic() < deadline, "Missing game control " + pattern)
        time.sleep(0.35)


def _labels(d, page):
    return "\n".join(d.label(node) or "" for node in page)


def _button(d, pattern, enabled, page=None):
    if page is None:
        node = d.wait(pattern)
    else:
        node = next((n for n in page if re.search(pattern, d.label(n) or "", re.I)), None)
        _check(node is not None, "Missing game button " + pattern)
    _check(node.get("enabled") == ("true" if enabled else "false"),
           "Unexpected enabled state for " + pattern)
    return node


def _tap_icon(d, page, pattern, x, y):
    # Some API 30 accessibility dumps omit the tooltip for an icon-only button.
    candidates = [n for n in page if re.search(pattern, d.label(n) or "", re.I)]
    if candidates:
        d.touch(candidates[0])
    else:
        d.xy(x, y)


def _game(d):
    d.tap(_TAB)
    d.wait(_TUNE)


def _calibrate(d, seed, uid):
    d.tap(_TUNE)
    report = _labels(d, _page(d, r"Device report"))
    supported = not re.search("No vibrator detected", report, re.I)
    _check(not supported or re.search(r"Output\s*[·•]\s*(?:Timing only|Frequency|Amplitude)", report, re.I),
           "Missing Android vibration capability report")
    _check(re.search(r"(?<!\d)" + str(int(seed["strength"])) + r"\s*%", report),
           "Saved strength did not survive the upgrade")
    _check(re.search(r"\b100\s*ms\b", report, re.I) and re.search(r"\b110\s*bpm\b", report, re.I),
           "The calibration gap or tempo is missing")
    d.snap("game-calibration")
    # Keep the migrated strength unchanged. Exercise only bounded test taps.
    d.scroll(r"^Sweep$")
    controls = _page(d, r"^Sweep$")
    stop = _button(d, r"^Stop$", True, controls)
    for label in ("Tap pair", "Beat", "Sweep"):
        button = _button(d, "^" + label + "$", supported, controls)
        if supported:
            d.touch(button)
            d.touch(stop)
    _check(not _active(d, uid), "Calibration should be haptics only")
    d.back()
    d.wait(_TUNE)
    return supported


def _excerpt(d, ordinal, *, library=False):
    expected = r"\bClip\s+" + str(ordinal) + r"\s*/\s*\d+\b"
    page = _page(d, expected + r"|Your practice clips|^Retry$", timeout=125 if library else 45)
    text = _labels(d, page)
    hit = re.search(_CLIP, text, re.I)
    _check(hit and int(hit[2]) == 5,
           "Expected five selected playlist clips" if library else
           "Upgraded Original lab must already contain exactly five imported clips")
    if not library:
        _check(re.search(r"\bOriginal lab\b", text, re.I), "Lab carousel replaced by test signals")
    names = {name.lower() for name in re.findall(_NAME, text, re.I)}
    _check(len(names) == 1, "Expected exactly one seeded excerpt title")
    cue = re.search(_PULSES, text, re.I)
    _check(cue, "Practice did not expose a pulse count and excerpt times")
    pulses, m0, s0, m1, s1 = map(int, cue.groups())
    _check(pulses > 0 and 60 * (m1 - m0) + s1 - s0 == 6, "Invalid six-second pattern")
    return (names.pop(), pulses, m0 * 60 + s0), page


def _lab(d, uid, supported):
    d.touch(d.scroll(r"^Original lab\b"))
    seen = set()
    page = []
    for ordinal in range(1, 6):
        if ordinal > 1:
            _tap_icon(d, page, r"^Next clip$", 640, 224)
        (title, _, _), page = _excerpt(d, ordinal)
        seen.add(title)
        if ordinal == 1:
            d.snap("game-upgraded-lab")
    _check(seen == {s.lower() for s in _TRACKS}, "The original five lab clips did not all survive")
    _button(d, r"^Feel only$", supported, page)
    _button(d, r"^Blind test$", supported, page)
    _button(d, r"^Quick play$", supported, page)
    _check(not _active(d, uid), "Browsing practice clips started audio")
    d.touch(_button(d, r"^Play both$" if supported else r"^Play audio$", True, page))
    _sound(d, uid, True)
    _tap_icon(d, page, r"^Stop$", 644, 1414)
    _sound(d, uid, False)
    d.back()


def _playlist(d, playlist):
    d.touch(d.scroll(r"^\s*" + re.escape(playlist) + r"\b"))
    d.wait(r"Pick 5.10 tracks")
    choice = d.wait(r"^Practice\s*[·•]\s*\d+")
    _check(re.search(r"\b5\b",d.label(choice)), "Unexpected playlist count after another import")
    d.tap(r"^Practice\s*[·•]\s*5\b")
    return _excerpt(d, 1, library=True)[0]


def _partial(d):
    text = _labels(d, _page(d, r"Blind results"))
    for pattern in (r"\b[01]\s*/\s*1\s+correct", r"25%\s+chance", r"Partial test"):
        _check(re.search(pattern, text, re.I), "Incomplete partial benchmark result")


def _trial(d, uid):
    d.tap(r"^Blind test$")
    d.wait(r"25 silent questions")
    d.tap(r"^Begin$")
    before = _page(d, r"Which track is it")
    options = [node for node in before if re.search(_CHOICE, d.label(node) or "", re.I)]
    _check(len(options) == 4 and all(node.get("enabled") == "false" for node in options),
           "Four answers should be disabled before the first vibration")
    _check(len({re.search(_CHOICE, d.label(n), re.I)[2].lower() for n in options}) == 4,
           "Blind choices must have distinct titles")
    _check(not any(re.search(r"Replay with audio|Play both|pulses|Vibration mode",
                             d.label(node) or "", re.I) for node in before),
           "Practice UI or reveal controls leaked into blind guessing")
    _check(not _active(d, uid), "Audio active before the blind cue")
    issued = time.monotonic()
    d.touch(_button(d, r"^Feel pattern$", True, before))
    # Probe promptly while the six-second cue is still underway. Never allow
    # the eventual end of playback to count as evidence that the cue was silent.
    for probe in range(3):
        time.sleep(0.18)
        _check(not _active(d, uid), "The blind cue started app audio")
        if probe == 0:
            _check(time.monotonic() - issued < 6, "ADB was too slow to sample the blind cue")
    ready = _page(d, r"^Feel again$")
    d.snap("game-silent-trial")
    # This is an automated tap, not a human recognition result.
    d.touch(_button(d, r"^\s*A\s+(?:\d+\s*[·•]\s*)?" + _NAME, True, ready))
    after = _page(d, r"Correct|The answer was")
    replay = _button(d, r"^Replay with audio$", True, after)
    stop = _button(d, r"^Stop$", True, after)
    _check(not _active(d, uid), "The answer reveal played audio without an explicit request")
    d.snap("game-reveal")
    d.touch(replay)
    _sound(d, uid, True)
    d.touch(stop)
    _sound(d, uid, False)
    d.back()
    d.wait(r"End this test")
    buttons = d.nodes(r"^End$")
    _check(buttons, "Missing End confirmation button")
    d.touch(max(buttons, key=lambda n: d.point(n)[1]))
    _partial(d)
    d.snap("game-partial-result")
    d.touch(d.scroll(r"Export anonymous JSON"))
    data = d.verifyExport()
    _check(data is not False, "Export verification failed")
    if isinstance(data, dict):
        _check(len(data["trials"]) == 1 and data["trials"][0]["plays"] == 1,
               "Expected exactly one trial and one silent cue in the export")


def check_game(d, seed):
    """Return True only for a saved, exported trial. False means no reported motor."""
    uid = _uid(d)
    _game(d)
    supported = _calibrate(d, seed, uid)
    _lab(d, uid, supported)
    d.mark("five original lab clips and saved calibration")
    # A launcher restart resets the home scroll position and retains the private catalog.
    d.reopen()
    _game(d)
    first = _playlist(d, seed["playlist"])
    d.snap("game-playlist-practice")
    d.back()
    again = _playlist(d, seed["playlist"])
    _check(first == again, "Reopening the same playlist changed its first excerpt")
    d.mark("all five original documents readable on cold start, repeatable playlist practice")
    if not supported:
        _button(d, r"^Feel only$", False)
        _button(d, r"^Quick play$", False)
        d.touch(_button(d, r"^Blind test$", False))
        d.wait(r"^Play audio$")
        _check(not d.nodes(r"silent questions|Feel pattern|Replay with audio"),
               "Blind test accessible on a device with no motor")
        d.scroll(r"No vibrator detected")
        d.snap("game-no-vibrator")
        _check(not _active(d, uid), "Unexpected audio on unsupported device")
        return False
    _trial(d, uid)
    d.reopen()
    _game(d)
    d.touch(d.scroll(r"^Library results\b"))
    _partial(d)
    return True

