# Shadow Strike Arena • 0.6.1 • Linux x86_64 Development • Blade network build 0.6.0-dev3

Install using a compatible Core Development build. For manual installs, unpack into a separate directory. Keep the executable, PCK, shared library, purr folder and notices together. Start ShadowStrikeArena.x86_64. On a Steam Deck you can add this executable to Steam as a non-Steam game. Physical Deck, Windows, macOS, Android and real wireless play have not been tested for this candidate.

The normal game remains available. Every launch starts on Standard LAN. Local Duel shows each returning player's actual shadow to both people sharing the screen. Move left or right along the rail for three seconds. The game reads and saves ordinary loadouts in the existing user profile. The trial ignores those loadouts during its own fights. For a completely separate profile, run from a shell in the extracted folder with `XDG_DATA_HOME="$PWD/playtest-data" ./ShadowStrikeArena.x86_64`.

## Trying the Blade test

Use two copies of this exact build on a trusted local network. Both players open Settings, select LAN, switch to Cheetah (Experimental) and return to the menu. Open LAN duel. One player selects Host Blade test, the second selects Join by IP and enters the host's local IPv4 address. Use UDP 32744. No account, relay, Internet matchmaking or nearby announcements. This mode uses Blade versus Blade on Sunfall Shrine with 5/5/5 stats. Use the game's normal buttons. To play another round, return to the main menu and host again. Use standard LAN in the Blade menu to return to the regular multiplayer mode, which offers all five weapons, custom builds, discovery and rematches on UDP 32742.

Cheetah predicts movement and ordinary impacts and can visibly correct them. A short press can arrive late, especially over a poor link. Scores, knockouts and wins use confirmed results. If updates stop, watch for WAITING FOR LINK, SYNCING and a brief RESUME countdown. The host pauses the fight on a sustained gap. Both players reconnect to the same paused position before control resumes. This covers brief interruptions during a live session. After a timeout, return to the menu and host a new match. A disconnect can still interrupt a match. Prefer Standard for normal play while testing is underway.

## Ribbon update

Development 0.6.1 shows the new pixel fighter for every build. Strength affects shoulders and hips. Speed affects leg length and inversely affects arm length. The visual ranges stop at 9 while stat 10 still receives full gameplay scaling. The simulation, controls and network modes are unchanged. Both platforms retain Blade network build 0.6.0-dev3.
