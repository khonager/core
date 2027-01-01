# Shadow Strike Arena • 0.6.4 • Linux x86_64 Development • Blade network build 0.6.0-dev3

Install using a compatible Core Development build. For manual installs, unpack into a separate directory. Keep the executable, PCK, shared library, purr folder and notices together. Start ShadowStrikeArena.x86_64. On a Steam Deck you can add this executable to Steam as a non-Steam game. Physical Deck, Windows, macOS, Android and real wireless play have not been tested for this candidate.

The normal game remains available. Every launch starts on Standard LAN. Local Duel shows each returning player's actual shadow to both people sharing the screen. Move left or right along the rail for three seconds. The game reads and saves ordinary loadouts in the existing user profile. The trial ignores those loadouts during its own fights. For a completely separate profile, run from a shell in the extracted folder with `XDG_DATA_HOME="$PWD/playtest-data" ./ShadowStrikeArena.x86_64`.

## Trying the Blade test

Use two copies of this exact build on a trusted local network. Both players open Settings, select LAN, switch to Cheetah (Experimental) and return to the menu. Open LAN duel. One player selects Host Blade test, the second selects Join by IP and enters the host's local IPv4 address. Use UDP 32744. No account, relay, Internet matchmaking or nearby announcements. This mode uses Blade versus Blade on Sunfall Shrine with 5/5/5 stats. Use the game's normal buttons. To play another round, return to the main menu and host again. Use standard LAN in the Blade menu to return to the regular multiplayer mode, which offers all five weapons, custom builds, discovery and rematches on UDP 32742.

Cheetah predicts movement and ordinary impacts and can visibly correct them. A short press can arrive late, especially over a poor link. Scores, knockouts and wins use confirmed results. If updates stop, watch for WAITING FOR LINK, SYNCING and a brief RESUME countdown. The host pauses the fight on a sustained gap. Both players reconnect to the same paused position before control resumes. This covers brief interruptions during a live session. After a timeout, return to the menu and host a new match. A disconnect can still interrupt a match. Prefer Standard for normal play while testing is underway.

## Blade in Training

Try a light attack (X on gamepad, H on keyboard 1) or a heavy attack (Y or J). Leave the stick centered or aim horizontally, up or down. Try the same inputs while jumping. After a hit, watch where the opponent moves and choose the next swing to meet them there. Leave room to defend when you miss.

Standard LAN starts by default. Both players need Standard LAN protocol 11. Use Standard for the new Blade attacks. The separate experimental Cheetah test retains its classic Blade moves and network build 0.6.0-dev3.

## Tap, hold or let go

Tap X or Y for the normal timing. On most attacks, hold the button through startup to wind up. Release when the opponent comes into range or keep holding for automatic release after 0.75 seconds of charge. The timing stays fixed on special combo links and airborne Up + Heavy recovery. Bow still starts drawing when you press. Release to fire early, or let the full draw fire automatically.

With Aegis, charge changes how far the shield travels. The throw pushes opponents less and leaves you without the shield longer. It can strike once on the way out and once on the way back. You can dodge after the throwing motion, but you need the shield back to attack or block.

## Other weapons

Aegis, Bow, Nunchucks and Whip keep their Combo drill. Land both steps shown, release left and right and tap Down + Light to choose a different finish. Wait for both Twin spark hits on Nunchucks.

* Aegis — Rebuff steps back with the shield in hand. A heavy throw can still hit on the way back.
* Bow — Skimmer shot releases a low arrow while stepping back.
* Nunchucks — Switchback turns upward. The opponent can dodge after Twin spark.
* Whip — Sling sends the airborne opponent downward.
