"""Seed a clean Music Rumble 0.2 install through its native UI before upgrading."""

import re


_NAMES = {"ember", "frost", "moss", "quartz", "slate"}
_COUNT = r"^5\s+tracks$"
_TUNE = r"^Tune(?: vibration)?$"
_CLIP_LIBRARY = r"^Library\s*[›>]?\s*$"
_LOCAL_FIVE = r"^My\s+songs.*\b5\s*/\s*10\s*$"


def _need(condition, reason):
    if not condition:
        raise AssertionError("Music Rumble 0.2 setup: " + reason)


def _track_rows(d, where):
    # Both the five-row source and queue fit the specified portrait phone.
    d.wait(_COUNT, timeout=60)
    labels = {d.label(n).strip().lower() for n in d.screen() if d.label(n)}
    missing = _NAMES - labels
    _need(not missing, where + " missing fixture titles: " + ", ".join(sorted(missing)))


def _playlist(d):
    d.tap(r"^Playlists$")
    d.wait(r"^Signals$")
    d.wait(_COUNT)


def _lab(d, restored):
    d.tap(r"^Game$")
    d.tap(r"^Original vibration lab$")
    # The activity displays the toolbar before its background vault load finishes.
    d.wait(r"^My songs$" if restored else r"^Test signals$", timeout=180)
    d.wait(r"^1\s*/\s*5$")


def _local_clips(d):
    # Demos share the five fixture titles. Only imported rows have Remove,
    # and only the local header counts them. Never accept the demo section.
    node = d.wait(_LOCAL_FIVE + r"|^\d+\s+skipped\b|^Room for\b", timeout=180)
    _need(re.search(_LOCAL_FIVE, d.label(node), re.I),
          "the original lab did not import all five selected files")
    rows = d.screen()
    seen = set()
    for row in rows:
        label = (d.label(row) or "").strip().lower()
        if label.startswith("test signals"):
            break
        if label in _NAMES:
            seen.add(label)
        _need(not label.startswith("missing "), "an imported clip lacks a vibration mode")
    # The last row may be below the navigation bar on API 30. A partial set
    # will be checked against the local-only practice carousel after backing out.
    return seen


def _leave_clips(d, seen):
    d.back()
    d.wait(r"^My songs$")
    d.wait(r"^1\s*/\s*5$")
    if seen == _NAMES:
        return
    seen = set()
    for i in range(1, 6):
        d.wait(rf"^{i}\s*/\s*5$")
        names = {d.label(n).strip().lower() for n in d.screen() if d.label(n)} & _NAMES
        _need(len(names) == 1, "could not identify local clip " + str(i))
        seen.update(names)
        if i < 5:
            d.tap(r"^(?:Next clip|›)$")
    _need(seen == _NAMES, "the five imported clips do not match the five source files")


def _set_strength(d):
    d.tap(_TUNE)
    d.wait(r"^Comfort$")
    d.wait(r"^55\s*%$")
    # Strength labels both a static TextView and a SeekBar. Tap the actual
    # control in its left third. Bounds are already in physical screen pixels.
    bars = [n for n in d.screen() if n.get("class", "").endswith("SeekBar")]
    bar = next((n for n in bars if n.get("content-desc", "").lower() == "strength"), None)
    if bar is None and bars:
        bar = bars[0]  # Strength precedes Silent gap and Tempo in the native UI.
    _need(bar is not None, "no native Strength slider")
    bounds = list(map(int, re.findall(r"-?\d+", bar.get("bounds", ""))))
    _need(len(bounds) == 4, "unreadable Strength slider bounds")
    left, top, right, bottom = bounds
    _need(right - left > 100 and bottom > top, "Strength slider is off screen")
    x, y = left + (right - left) // 4, (top + bottom) // 2
    d.shell("input", "tap", str(x), str(y))
    value = d.wait(r"^(?!55\s*%)\d{1,3}\s*%$", timeout=15)
    strength = int(re.search(r"\d+", d.label(value)).group())
    _need(5 <= strength < 55, "Strength did not move below its default")
    d.tap(r"^Done$")
    d.wait(r"^My songs$")
    return strength


def seed(d):
    """Use only the five synthetic files already present in Downloads."""
    d.tap(r"^Add local files$")
    d.pickFive()
    _track_rows(d, "library")
    d.mark("native library imports")
    d.snap("seed-02-library")

    # A track row starts the entire sorted list. The header's Play songs
    # button would leave us on Library instead of opening Now playing.
    d.tap(r"^Ember$")
    d.wait(r"^Now playing$")
    d.wait(r"^1\s+of\s+5$")
    control = d.wait(r"^(?:Pause|Play)$")
    if d.label(control).strip().lower() == "pause":
        d.touch(control)
        d.wait(r"^Play$")
    d.touch(d.scroll(r"^Queue$"))
    d.wait(r"^Up next$")
    _track_rows(d, "queue")
    d.tap(r"^Save playlist$")
    d.wait(r"^New playlist$")
    inputs = [n for n in d.screen() if n.get("class", "").endswith("EditText")]
    _need(len(inputs) == 1, "expected the playlist name field")
    d.touch(inputs[0])
    d.text("Signals")
    d.wait(r"^Signals$")
    d.tap(r"^Create$")
    d.wait(r"^Up next$")
    d.back()
    d.wait(r"^Now playing$")
    d.back()
    d.wait(_COUNT)
    _playlist(d)
    d.mark("native queue and saved playlist")
    d.snap("seed-02-playlist")

    _lab(d, restored=False)
    d.tap(_CLIP_LIBRARY)
    d.wait(r"^My\s+songs.*\b0\s*/\s*10\s*$")
    d.tap(r"^Choose WAV,\s*MP3 or FLAC")
    d.pickFive()
    seen = _local_clips(d)
    d.snap("seed-02-clips")
    _leave_clips(d, seen)
    strength = _set_strength(d)
    d.back()
    d.wait(r"^Original vibration lab$")

    # Reopen only after leaving the lab, allowing asynchronous vault writes
    # and SharedPreferences.apply() to complete. Confirm durable UI state.
    d.reopen()
    _track_rows(d, "reopened library")
    _playlist(d)
    _lab(d, restored=True)
    d.tap(_CLIP_LIBRARY)
    _leave_clips(d, _local_clips(d))
    d.tap(_TUNE)
    d.wait(r"^Comfort$")
    d.wait(rf"^{strength}\s*%$", timeout=20)
    d.snap("seed-02-strength")
    return {"strength": strength, "playlist": "Signals"}

