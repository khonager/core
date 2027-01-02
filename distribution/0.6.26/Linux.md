# Shadow Strike Arena • 0.6.26 • Linux x86_64 Development • Blade network build 0.6.0-dev3

Install using a compatible Core Development build. For manual installs, unpack into a separate directory. Keep the executable, PCK, shared library, purr folder and notices together. Start ShadowStrikeArena.x86_64. On a Steam Deck you can add this executable to Steam as a non-Steam game. Physical Deck, Windows, macOS, Android and real wireless play have not been tested for this candidate.

The normal game remains available. Every launch starts on Standard LAN. Watch the yellow spark for your return point in regular matches. The game reads and saves ordinary loadouts in the existing user profile. The trial ignores those loadouts during its own fights. For a completely separate profile, run from a shell in the extracted folder with `XDG_DATA_HOME="$PWD/playtest-data" ./ShadowStrikeArena.x86_64`.

## Trying the Blade test

Use two copies of this exact build on a trusted local network. Both players open Settings, select LAN, switch to Cheetah (Experimental) and return to the menu. Open LAN duel. One player selects Host Blade test, the second selects Join by IP and enters the host's local IPv4 address. Use UDP 32744. No account, relay, Internet matchmaking or nearby announcements. This mode uses Blade versus Blade on Sunfall Shrine with 5/5/5 stats. Use the game's normal buttons. To play another round, return to the main menu and host again. Use standard LAN in the Blade menu to return to the regular multiplayer mode, which offers all five weapons, custom builds, discovery and rematches on UDP 32742.

Cheetah predicts movement and ordinary impacts and can visibly correct them. A short press can arrive late, especially over a poor link. Scores, knockouts and wins use confirmed results. If updates stop, watch for WAITING FOR LINK, SYNCING and a brief RESUME countdown. The host pauses the fight on a sustained gap. Both players reconnect to the same paused position before control resumes. This covers brief interruptions during a live session. After a timeout, return to the menu and host a new match. A disconnect can still interrupt a match. Prefer Standard for normal play while testing is underway.

## Jade Rapids

Choose Jade Rapids after selecting your fighters. Follow the falls from the pine ridges into the jade pool, then land on the three raised stones and the mossy causeway. Their light edges mark the original surfaces. Turning camera shake off freezes the scenery. Match rules, controls, saves and the other two arenas stay the same.

## Neon Harbor

Choose Neon Harbor for a blue-hour match by the water. Follow the ferry below the bridge, then land on the steel walkways and weathered pier. The light edge marks the exact collision surface. Turning off camera shake also stops the harbor scenery. The two other stages, match rules, controls and saves stay the same.

## Nunchucks handoff

With Nunchucks, tap Light and let the recovery play out. The fighter folds the returning handle into the palm and passes the grip across. Follow the tassel and gold wrap to see which handle leads the next swing. The chain swings farther between strikes. Reach, damage, recovery and follow-up timing stay the same.

## Run and wall recovery

Run, slide and jump back from a wall to see the new footwork. On the ground, the planted boot follows actual distance. Offstage, hold toward the main wall to brace and slide, then tap Jump to push away. The recovery timing and controls are unchanged.

## Bow follow-ups

With Bow, tap toward + light at close range. After Gate hits, tap toward + light again for Turnstile, or aim up for Fork. As the opponent slides away, release the stick and tap light for Snap loose. The quick arrow flies straight ahead and can be guarded, dodged or jumped. Try Close in the position lab.

## Ground dash and platform drop

Tap B or Circle on the ground to dash left or right. Neutral goes forward. You can still be hit. Dodge stays on LB or L1. Start or Options opens Pause, or the Leave prompt on LAN. In menus B still goes back. On a floating platform tap Down + Jump to fall naturally, or keep holding Down for a faster descent. Keyboard dash is I for player one, semicolon or Num 5 for player two. Classic Cheetah retains its original movement.

## Closing strike

A decisive last hit gets a brief slow-motion replay in the K.O. title. Rematch works immediately. Turn Shake + KO replay off to keep the simple title. Local duels, CPU matches and Standard LAN only.

## Split the beat

Nunchucks can now change rhythm. Tap keeps them close. Rush from a step away for a longer stagger. During the first clean hit of Double beat, press Light to change the second strike, or wait for the original hit. Try Beats in the Position lab.

## Switchback

Whip has a grounded throw. Press Down + Heavy on the same floor. Hold back through the catch to toss behind you, or let go to throw forward. A ready Dodge slips the loop. Coil checks up close, Flick reaches inside and a full Thunder steps into a farther snap.

## Return stroke

The return strike has a brighter yellow core, two short branches and a deeper crack. The smoke and scorch fade on the spot as you move. Disable Shake + KO replay for a softer flash. Control timing, protection and combat stay the same.

## Launch and recovery

In regular duels, heavy opening blows launch into follow-ups. Build damage before going for a knockout. Low-damage spikes give you more time to recover. At 120% before contact, finishing force is unchanged.

## Lightning return

Local, CPU and Standard LAN now bring you back in a yellow lightning strike 0.60 seconds after a knockout. Move or jump under the gold sparks for half a second. Attacking, guarding or dodging ends this protection. The lightning deals no damage.

## Sunfall landing

Sunfall Shrine has a timber landing and stone supports. The fighter wears shaded indigo cloth, and Blade is centered on the grip with a double edge.

## Nunchucks and Whip

Nunchucks and Whip have new pixel sprites. Try Double beat to see both strikes, or hold Reel and watch the cord catch and release. Combat timing and controls are unchanged.

## Blade and Bow

Blade and Bow have new pixel art. Watch the light cross the steel during Draw cut. Hold Longshot to light up the limbs and release to see the string rebound. Combat timing and controls are unchanged.

## Sunfall Shrine

Fight at Sunfall Shrine at sunset. Watch the new pixel weapons, moving trails and projectiles across all three arenas. Combat rules and controls are unchanged. Disable screen shake for still scenery.

## Confirming an exit

Quit and LAN Disconnect start selected. Release the opening button and press A or Enter again to confirm. B or Escape cancels.

## Position lab in Training

Pick any of the five weapons. Press View or C to start Position lab and cycle through the situations. Click the left stick or press R to retry. Each weapon has 16 moves you can use in any order. Try Light (X on gamepad, H on keyboard 1) or Heavy (Y or J) with the stick centered, left or right, up or down. Repeat in the air. Watch where the opponent goes after contact and aim your next attack there.

Time a guard just before impact to recover sooner and answer pressure. An early guard still protects you and gives the opponent time to step away.

Standard LAN starts by default. Both players need Standard LAN protocol 22. Use Standard for all five positional movesets. The separate experimental Cheetah test retains its classic Blade moves, three-second shadow and network build 0.6.0-dev3.

## Nunchucks attacks

* On the ground, center the stick and press X for Tap up close. Press Left or Right + X to step in with Rush. Up + X lifts with Pop. Down + X retreats with Slip.
* Center the stick and press Y for Double beat. The two swings have a gap between them. Watch whether the opponent stays in range for the second hit.
* Hold Left or Right + Y to charge Drive, a longer lunge. Use Up + Y for Windmill against an opponent overhead. Down + Y starts Pivot behind you and finishes in front.
* In the air, Down + X can bounce you back up on a hit. Bounce spends your aerial recovery when available. Save that recovery for Up + Y if you need Spiral to return to the stage.

## Whip attacks

Long casts can miss up close. Pick your attack based on the gap. Aim and stance lock when you press the button.

* On the ground, tap X with the stick centered for Coil at close range. Press Left or Right + X for Flick at midrange. Up + X sends Arch overhead, while Down + X sweeps low with Rake.
* Center the stick and press Y for Reel. Watch where the pull leaves your opponent before choosing a follow-up. Press Left or Right + Y for Thunder and hold to reach farther.
* On the ground, try Up + Y for an overhead slam or Down + Y to attack low while retreating.
* In the air, center the stick and press Y for Tow to pull an opponent from below. Up + Y recovers with Skylift. Down + Y spikes with Plummet.

## Bow attacks

* Center the stick and press X for Quickshot. Press Left or Right + X for Gate, a close strike with the bow limb. Down + X fires Grassline as you step back.
* On the ground, press Y with the stick centered for a long draw. Up + Y sends an arrow in a high arc. Down + Y skips it along the ground.
* Press Up + Y in the air to vault with the bow.

Aim locks when you press the button. Watch where your opponent is moving before you start a draw.

## Aegis heavy attacks

* Center the stick and press Y for Orbit. Charge to extend the throw. The shield can hit once on the way out and once on the way back.
* Press Left or Right + Y for Bastion. Commit to a close bash while keeping the shield in hand.
* Press Down + Y on the ground for Rail. The shield skips low along the ground.
* Press Up + Y in the air to recover with the shield in hand.

After a throw, you can dodge once the throwing motion ends. You must catch the shield before you can attack or block again.

## Tap, hold or let go

Tap X or Y for the normal timing. On most attacks, hold the button through startup to charge for up to 45 extra ticks (0.75 seconds). Release when the opponent comes into range or hold until the attack releases automatically. Airborne Up + Heavy recovery keeps its fixed timing.
