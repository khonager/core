# Music Rumble 0.2

A local Android music player with a tactile guessing game. Native Kotlin and Android framework views. Runs on Android 8.0 or newer. The build targets Android 16. This development preview can be installed over 0.1 when the signer matches. Do not uninstall if you want to keep local clips and settings.

## Listen

- In Library, use **Add local files** or **Choose a music folder**. File and folder access comes from Android's document picker. Folder grants include descendants. Pick the same folder again to refresh. The app has no internet or broad media permission. Cloud providers can vary in what they display. Use files already on the device.
- Browse Songs, Albums, Artists or Folders. Search matches title, album, artist and folder. Tap a track to queue the current view and open Now playing. Tap a track menu to play it next, append it to the queue, add it to a saved playlist or forget it.
- The playback bar reopens the player. Use the slider to seek. Previous restarts after three seconds. Next skips even with repeat-one enabled. The queue can be saved as a playlist. Shuffle and repeat apply to the current in-memory session. The displayed queue shows insertion order, even when shuffled.
- Playback uses a media session and foreground service. Android supplies media controls while playing. Unplugging headphones pauses audio. Opening a game releases audio, focus and media controls. Use Play to continue afterward. A process restart can discard the current queue.
- On Now playing, tap **Lyrics**. Choose **Original** and **Translation** separately. Use local LRC or plain text files you have rights to use. Timed lines follow playback. Tap a timed line to seek. Scroll manually to browse without automatic movement. A timed tap resumes following. Two untimed files pair by line number. There is no scraping or automatic translation.

## Play

Open **Game** and select 5–10 familiar local tracks, or use the pulse symbol on an album, artist, folder, playlist or song list. The game checks up to four six-second excerpts per track, favoring different pulse lengths, gaps and accents distributed through the excerpt. It needs usable cues from all five modes. On slow devices it may evaluate fewer candidates. This is a heuristic, with no claim that it will always find a memorable passage.

Try **Tune** first. Start low, then compare a pair of taps and a steady beat. Choose **Play both** to learn a clip. **Feel only** plays the tactile pattern. Audio previews are six-second 16 kHz mono analysis copies. Full-track listening uses the platform decoder and the original file. Haptic output depends on the actuator, Android settings and app focus. There is no gapless or pitch-fidelity guarantee.

- **Quick play** uses the selected mode and two or four choices. A revealed song leaves the pool. Quick scores stay separate from blind results.
- **Blind test** keeps the original five modes, randomized four-choice format and v1 export. Each track is tested once per mode. Chance accuracy is 25%. End early to export partial rows. Learn each example equally before comparing conditions. The hidden question never submits preview audio. Real recognition needs human trials.
- **Original vibration lab** keeps the 0.1 practice clips, comfort and previous blind result. Benchmarks from the full player have a separate saved result. Export before replacing a result with a newer run. Tune also offers a capability export.

## Local data

Song tags, scoped content references, playlist order, attached text and the original practice clips live in app storage. Cover thumbnails and selected-game audio excerpts have bounded caches. Replacing a file without a change to its size or reported modification time can leave an old excerpt. Forget the track and re-add it to refresh. Folder access is retained while another indexed track still needs it. Forgetting a track does not delete the original file or independent clips in the original vibration lab. Android may revoke document grants after moves, provider changes or large numbers of individual file selections. Prefer folders for large libraries.

The player accepts compatible local WAV, MP3 and FLAC files. Format variants, inaccessible providers, protected media and damaged files can fail. No streaming service integration. No user tracks, scores, attached lyrics or signing keys are bundled. The game includes only deterministic, non-musical test signals.

## Source boundaries

- `Dsp.kt`, `Trial.kt`, `Quiz.kt` and `Lyrics.kt` are pure Kotlin. They operate on PCM, pulse lists, track ordinals and text. The original five encoders, motor mapping and trial planner are unchanged.
- `Media.kt` handles Android decoding and short preview audio. `Motor.kt` accepts ordered pulses with millisecond start, duration, strength and relative tone. It selects a supported frequency envelope, amplitude waveform or timing fallback. Requests are limited to six seconds, 35% active time and 30 ms rest between pulses. A fixed-strength motor can only approximate a lighter touch by shortening taps.
- `Playback.kt` owns playback, queue transitions, the media session, audio focus and system controls. `Catalog.kt` owns grants and storage. `Player.kt`, `Chrome.kt`, `Surface.kt` and `GameActivity.kt` are Android presentation and orchestration.
- A future Flutter host can bind playback and transport commands, listen for state changes, and invoke the native clip and pulse APIs through platform channels. Keep file handles, sample buffers, focus and vibration scheduling on the host. iOS would require a separate local player and Core Haptics output. The current project contains no Flutter, desktop or iOS executable.

## Build

Use Android Studio with JDK 17+, Gradle 8.13 and Android platform 36, or run `gradle assembleDebug` with the matching Gradle installation. A fresh debug key cannot upgrade a build signed by a different developer.

For the direct build used for this release use a Linux directory outside the project, referenced by `RUMBLE_SDK`. Put Android 36 `android.jar`, Android Build Tools 36.1.0 under `bt/`, standalone R8 8.9.35 as `r8.jar`, and a Kotlin 2.1.21 compiler under `compiler/`. The example `tools/kotlinc-launcher` goes in the SDK root as `kotlinc`. Its classpath includes the compiler-embeddable, stdlib and script-runtime jars, Kotlin reflect 1.6.10, IntelliJ trove4j 1.0.20200330, kotlinx-coroutines-core-jvm 1.8.0 and JetBrains annotations 13.0. Use Java 21, zip and FFmpeg.

Run `tools/build.sh` for an aligned unsigned APK. For a signed local test, point `RUMBLE_KEYSTORE`, `RUMBLE_KEY_ALIAS` and `RUMBLE_PASSWORD_FILE` at your own private signing configuration, stored outside the checkout. The APK goes to `build/pilot/Music-Rumble.apk`. Verify the certificate with Android Build Tools before distributing an update. A package ID by itself does not prove update compatibility.

Run `tools/check.sh` for deterministic signal, timing, scheduling, queue, language-pairing and resampling checks. The script generates test files from non-musical signals and a standard color bar pattern. Run `tests/motor/run.sh` with an Android 36 SDK for independent fake actuator checks. `tools/check_export.py` accepts a path to an exported JSON file. For UI testing without a real motor, run `tools/simulation.sh` with a private local test signer. The resulting separate simulator app is for testing only. It must never be distributed as the player.
