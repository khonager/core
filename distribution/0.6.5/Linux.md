# Shadow Strike Arena • 0.6.5 • Linux x86_64 Development • Blade network build 0.6.0-dev3

Install using a compatible Core Development build. For manual installs, unpack into a separate directory. Keep the executable, PCK, shared library, purr folder and notices together. Start ShadowStrikeArena.x86_64. On a Steam Deck you can add this executable to Steam as a non-Steam game. Physical Deck, Windows, macOS, Android and real wireless play have not been tested for this candidate.

The normal game remains available. Every launch starts on Standard LAN. Local Duel shows each returning player's actual shadow to both people sharing the screen. Move left or right along the rail for three seconds. The game reads and saves ordinary loadouts in the existing user profile. The trial ignores those loadouts during its own fights. For a completely separate profile, run from a shell in the extracted folder with `XDG_DATA_HOME="$PWD/playtest-data" ./ShadowStrikeArena.x86_64`.

## Trying the Blade test

Use two copies of this exact build on a trusted local network. Both players open Settings, select LAN, switch to Cheetah (Experimental) and return to the menu. Open LAN duel. One player selects Host Blade test, the second selects Join by IP and enters the host's local IPv4 address. Use UDP 32744. No account, relay, Internet matchmaking or nearby announcements. This mode uses Blade versus Blade on Sunfall Shrine with 5/5/5 stats. Use the game's normal buttons. To play another round, return to the main menu and host again. Use standard LAN in the Blade menu to return to the regular multiplayer mode, which offers all five weapons, custom builds, discovery and rematches on UDP 32742.

Cheetah predicts movement and ordinary impacts and can visibly correct them. A short press can arrive late, especially over a poor link. Scores, knockouts and wins use confirmed results. If updates stop, watch for WAITING FOR LINK, SYNCING and a brief RESUME countdown. The host pauses the fight on a sustained gap. Both players reconnect to the same paused position before control resumes. This covers brief interruptions during a live session. After a timeout, return to the menu and host a new match. A disconnect can still interrupt a match. Prefer Standard for normal play while testing is underway.

## Position lab in Training

Pick Aegis or Blade. Each has 16 moves. Try Light (X on gamepad, H on keyboard 1) or Heavy (Y or J) with the stick centered, left or right, up or down. Repeat in the air. Watch where the opponent goes after contact and aim your next attack there.

Standard LAN starts by default. Both players need Standard LAN protocol 12. Use Standard for positional Aegis and Blade moves. The separate experimental Cheetah test retains its classic Blade moves and network build 0.6.0-dev3.

## Aegis heavy attacks

* Center the stick and press Y for Orbit. Charge to extend the throw. The shield can hit once on the way out and once on the way back.
* Press Left or Right + Y for Bastion. Commit to a close bash while keeping the shield in hand.
* Press Down + Y on the ground for Rail. The shield skips low along the ground.
* Press Up + Y in the air to recover with the shield in hand.

After a throw, you can dodge once the throwing motion ends. You must catch the shield before you can attack or block again.

## Tap, hold or let go

Tap X or Y for the normal timing. On most attacks, hold the button through startup to wind up. Release when the opponent comes into range or keep holding for automatic release after 0.75 seconds of charge. The timing stays fixed on special combo links and airborne Up + Heavy recovery. Bow still starts drawing when you press. Release to fire early, or let the full draw fire automatically.

## Other weapons

Bow, Nunchucks and Whip keep their Combo drill. Land both steps shown, release left and right and tap Down + Light to choose a different finish. Wait for both Twin spark hits on Nunchucks.

* Bow — Skimmer shot releases a low arrow while stepping back.
* Nunchucks — Switchback turns upward. The opponent can dodge after Twin spark.
* Whip — Sling sends the airborne opponent downward.
