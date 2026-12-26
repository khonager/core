# Music Rumble 0.2 playback checks

## JVM verification

From the project directory, with RUMBLE_SDK pointing at the Kotlin launcher, android.jar and compiler dependencies, run

```sh
mkdir -p build
"$RUMBLE_SDK/kotlinc" src/dev/musicrumble/Song.kt src/dev/musicrumble/Playback.kt tests/player/QueueTest.kt -d build/queue.jar
java -cp "build/queue.jar:$RUMBLE_SDK/android.jar:$RUMBLE_SDK/compiler/kotlin-stdlib-2.1.21.jar" dev.musicrumble.QueueTestKt
```

This checks the same TrackQueue used by the service. It covers duplicate insertions and removals, explicit next during repeat one, end of queue, repeat all, edits while shuffled, 200 seeded shuffle cycles and 100,000 mixed operations. The JVM run passed. Android service behavior needs separate device testing.

## Integration

- Bind from the launcher and interact through Playback.Local.service on the main thread. Clear changed before unbinding. Position and duration use milliseconds. Poll position for progress. The callback reports state changes.
- Pressing Play starts the foreground media session. Playing includes preparation so a second tap can cancel the request. Sources must be content URIs with valid read access. The service opens file descriptors on a worker and never accepts network URLs. It requests focus only after foreground promotion. [Android audio focus](https://developer.android.com/media/optimize/audio-focus)
- Android receives the current title, artist, album, duration and a small cached cover when available. That information may appear on the lock screen. File locations stay out of session metadata. [Android media controls](https://developer.android.com/media/implement/surfaces/mobile)
- Pause abandons focus. A transient focus interruption can resume on gain unless the listener pauses, unplugs, or enters a game. Paused controls retire after two minutes. Explicit Stop in the notification releases the session immediately. Foreground playback continues with the screen locked or launcher backgrounded.
- Call silenceForGame() before opening the game. It releases the player and focus and invalidates queued callbacks and notification actions. Only an explicit user action can start the player again. Keep the launcher bound during the game to retain the in-memory queue and position. stopPlayback() also clears the queue. Process death discards the queue. The service does not auto-restart.

## Device checks to run

1. Play a local file longer than a minute. Seek, pause, resume, navigate to the home screen and lock the phone. Check the notification, headset transport controls, cover and elapsed time.
2. Start a phone call or another transient interruption and end it. Test permanent audio focus loss separately. Unplug headphones during playback and again during transient interruption. Playback should stay paused after unplug.
3. Enter a quiz while playing, during file preparation and during a temporary focus loss. Verify silence, no active notification, no headset restart, and manual resume from the prior position after leaving the game.
4. Skip several songs rapidly and remove the current item. Ensure stale callbacks do not advance the playlist. Revoke a file's access and verify that playback fails visibly and permits another selection.
