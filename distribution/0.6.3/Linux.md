# Shadow Strike Arena • 0.6.3 • Linux x86_64 Development • Blade network build 0.6.0-dev3

Install using a compatible Core Development build. For manual installs, unpack into a separate directory. Keep the executable, PCK, shared library, purr folder and notices together. Start ShadowStrikeArena.x86_64. On a Steam Deck you can add this executable to Steam as a non-Steam game. Physical Deck, Windows, macOS, Android and real wireless play have not been tested for this candidate.

The normal game remains available. Every launch starts on Standard LAN. Local Duel shows each returning player's actual shadow to both people sharing the screen. Move left or right along the rail for three seconds. The game reads and saves ordinary loadouts in the existing user profile. The trial ignores those loadouts during its own fights. For a completely separate profile, run from a shell in the extracted folder with `XDG_DATA_HOME="$PWD/playtest-data" ./ShadowStrikeArena.x86_64`.

## Trying the Blade test

Use two copies of this exact build on a trusted local network. Both players open Settings, select LAN, switch to Cheetah (Experimental) and return to the menu. Open LAN duel. One player selects Host Blade test, the second selects Join by IP and enters the host's local IPv4 address. Use UDP 32744. No account, relay, Internet matchmaking or nearby announcements. This mode uses Blade versus Blade on Sunfall Shrine with 5/5/5 stats. Use the game's normal buttons. To play another round, return to the main menu and host again. Use standard LAN in the Blade menu to return to the regular multiplayer mode, which offers all five weapons, custom builds, discovery and rematches on UDP 32742.

Cheetah predicts movement and ordinary impacts and can visibly correct them. A short press can arrive late, especially over a poor link. Scores, knockouts and wins use confirmed results. If updates stop, watch for WAITING FOR LINK, SYNCING and a brief RESUME countdown. The host pauses the fight on a sustained gap. Both players reconnect to the same paused position before control resumes. This covers brief interruptions during a live session. After a timeout, return to the menu and host a new match. A disconnect can still interrupt a match. Prefer Standard for normal play while testing is underway.

## Spacing and counters

Development 0.6.2 keeps the pixel fighter, defense and movement. The CPU reads visible speed to intercept a run or punish a missed swing. Try approaching, then reversing before the first active frame.

* Whip — Grounded Snap and Reel connect from 60 units. Only the bright length of the lash strikes. Use Brush (down + light) to push away from a close opponent.
* Bow — Tap down + light to land Grassline at 96 units or farther, then light and heavy on contact. A closer hit launches the opponent away instead.
* Training — Open the combo drill for gap feedback. The familiar routes, including the Aegis return hit, keep their existing timing.

## Attack animation and branching finishers

Development 0.6.3 brings individual throws, pulls, pivots, sweeps and shooting stances to all five weapons. The original editable Draw cut and personalized pixel body remain intact. In Training, open Combo drill. Land the first two steps shown, release the horizontal direction and tap DOWN + LIGHT for a different finish. For Nunchucks, wait for both hits of Twin spark. On a controller use down + X, on keyboard S + H. Blocked hits and misses never unlock a branch.

* Blade — Slipcut exits sideways instead of launching upward.
* Aegis — Rebuff slides back and keeps the shield in hand. The heavy throw still hits on return.
* Bow — Skimmer shot releases a low arrow and steps back.
* Nunchucks — Switchback turns upward. The opponent can dodge after Twin spark.
* Whip — Sling sends airborne opponents on a shallow downward path.

Both players need Standard LAN protocol 10. Standard is the default. Cheetah is still the experimental classic Blade 0.6.0-dev3 network test. It uses the new poses for existing attacks and keeps the classic moveset without branching finishers.
