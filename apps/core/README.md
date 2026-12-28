# Core app

An Android-first home for khonager apps and websites, built in Flutter 3.47.0
(the version pinned by the Nix development shell). Core's reference documentation
and templates remain in this repository.

## Run

From the repository root, enter `nix develop` (the committed lock pins Nixpkgs).
The shell provides Flutter 3.47.0, Java 17, and the required Android SDK/NDK.
The root `./core` command runs Flutter inside `apps/core`, so you can stay at the
repository root:

```sh
python3 scripts/sync_catalog.py
./core pub get
./core run
```

For a browser preview: `./core run -d chrome`. The web target is a design and
catalog preview; installing/uninstalling apps and notifications require Android.

### macOS 13 and later

Core for Mac is a **Development test preview** for Apple silicon and Intel.
It has an ad hoc signature and has not been notarized by Apple. Gatekeeper
may block Core or an individual app. Keep your security settings enabled.

1. Extract the [Mac preview](https://github.com/khonager/core/releases/tag/macos-v0.1.0-preview.2)
   once and place Core.app in the Applications folder under your own home
   directory (`~/Applications`). Open it there.
2. In Core, choose **Choose Applications folder** and select that same folder.
   The sandbox remembers this choice with a security-scoped bookmark. If macOS
   revokes access, select it again.
3. Leave **Supported on this device** enabled. Choose **Games** or **Apps**,
   open the project and select **Development**. Choose **Install for macOS**,
   then **Play** or **Open**. Apple silicon-only downloads stay hidden on Intel.
   An app with a web edition may still appear under **Websites**.
4. Refresh the library for new releases. Quit a running game before choosing
   **Update for macOS**. To update the launcher itself, choose **Core →
   Development → Update Core**, quit Core and reopen it at the same location.

Core manages only bundles it installs in `~/Applications/Core Library` and
its own copy in `~/Applications/Core.app`. It leaves manual installations,
saves and profiles alone. Updates keep the previous app under
`~/Applications/.core-managed/<project>/previous/`. If the new Core will not
open, quit it, move the new copy aside and restore the previous Core.app
from `~/Applications/.core-managed/core/previous/`. Finder’s **Go to Folder**
can open hidden folders. Read the [publisher checks](docs/mac-catalog.md)
before adding a release.

### Windows x64

[Download the Windows preview](https://github.com/khonager/core/releases/tag/windows-v0.1.0-preview.14).
Extract the entire ZIP and open `core.exe`. In **Devices**, use the
[temporary LAN pairing flow](docs/devices-lan.md) with an updated phone,
tablet or Deck. Select **Stable** for Odd Shift or **Development** for
ShadowStrikeArena in Library. Game transfers in Devices are verified in Core.
Choose **Library → Games** and leave **Supported on this device** on. Select **Install for Windows**, then **Launch**. For an existing installation, use **Update for Windows**. Core keeps your last explicit channel choice for each game. Odd Shift uses Stable.
ShadowStrikeArena, Element of Survival, Glowferry, Pocket Parade, Gram, Riverfold · Three Currents, Majika, Trans, TypeSync, UNAI and TipStroke use Development. Pocket Parade runs locally for two to six players. Its Android companion has its own release.
On Windows and Linux, use **All**, **Games**, **Apps** or **Websites** and the **Supported on this device** switch. Turn it off to browse other platforms. Use Devices for a paired computer.
The [Windows app catalog](docs/windows-apps.md) can update approved apps independently of the Core program.
Core verifies the ZIP and stages each version under %LOCALAPPDATA%/CoreManagedGames.
Launch works offline. Switch to Devices to request actions on another computer.
For Gram and Riverfold · Three Currents, connect GitHub with read access to the private repository. The verified ZIP stays in Core’s managed storage for offline validation. Core handles extraction, checks each update before switching versions and leaves prior folders and saved games intact. Manually extracted copies are left alone. Element of Survival and ShadowStrikeArena can receive full verified Windows ZIP updates through the public game catalog.
The Windows preview is unsigned. APK installation and notifications require Android.

To build from the repository root with Flutter 3.47.0, Visual Studio 2022 Desktop development with C++ and Windows Developer Mode enabled, use PowerShell 7.

```powershell
./scripts/prepare-windows.ps1
Set-Location apps/core
flutter test
flutter build windows --release
```

Distribute the whole `build/windows/x64/runner/Release` folder. The catalog field `windowsAsset` pins a GitHub release tag and ZIP filename for each verified Windows build.

### Install on x86_64 NixOS

From the repository root, run `python3 scripts/linux/manager.py install core`.
This requires Python 3, Git with access to the relevant repositories, and Nix
with flakes enabled. Launch **Core** from the app menu. In a project, choose
**NixOS → Install for my user** or **Update**. For Core itself use **Update Core**
and reopen it after an update. These actions run only on request. The Android
release selector is independent of the Linux build.

Core builds from GitHub in a temporary directory, using the default branch
except for Riverfold (`unstable`) and TipStroke (Pantheon stable by default,
or unstable when following an installed development package). The library
shows installation activity while you browse. Each successful install adds
a desktop launcher and refreshes the QuickShell app-launcher cache when
available. Git uses its own credentials for private
projects. Only install from repositories you trust, as build scripts run with
your user permissions.

- Core, Trans, Trace, Majika, dreamcord, AdWise, ROID and UNAI use a pinned
  Linux Flutter environment. Trans can use a user-provided
  `$XDG_DATA_HOME/khonager-core/trans/.env` for its app configuration.
- Core detects existing TypeSync and TipStroke Nix packages on PATH and
  can open them or manage a separate copy. TipStroke uses an Android
  emulator and requires KVM access. Core-managed copies have separate menu
  entries and may share app data with existing installations.
- Gram and Riverfold use Godot. Motomeru requires Android. Websites continue
  to open in the browser.

Files live in `$XDG_DATA_HOME/khonager-core` (normally
`~/.local/share/khonager-core`). Each app has a `current` symlink and retains
one previous build. A failed build leaves the current one in place. Desktop
entries live in `$XDG_DATA_HOME/applications/khonager-core-*.desktop`.
System packages, Home Manager and your source checkouts are left alone.
For installer tests run `python3 -B -m unittest discover -s scripts/linux`.

### Linux desktop

On a Linux laptop with a graphical session, run from the repository root:

```sh
nix develop
./core pub get
./core run -d linux
```

#### Steam Deck setup

1. In Desktop Mode, extract a trusted **Core Linux x86_64** archive. Check
   its SHA-256 against the sender's checksum. Open a terminal in the extracted
   `Core-Deck` folder and run `bash install.sh`. Users of the older launcher
   should run this once for a self-updating build. The Steam shortcut stays
   at the same path and installed games, user settings and saves stay in place.
2. Open Steam and choose **Games → Add a Non-Steam Game**. Select **Core Deck**
   or browse to `~/.local/bin/core-deck` (show hidden folders with Ctrl+H).
   Keep the native Linux launcher and the Gamepad layout. Leave Proton off.
3. Skip sign-in for Core updates, public games and included offline packages.
   For a private game, choose **GitHub access → Sign in with phone** if enabled.
   Scan the QR or open [github.com/login/device](https://github.com/login/device).
   Type the short code from Core on your phone. Verify the app and permissions,
   approve on GitHub, then check your account name and choose **Connect account**
   on the Deck. Use only a code from your own device.
4. In Gaming Mode, open **Library → Non-Steam → Core Deck**. Select a game and
   choose **Install** or **Update**, then **Play**. Quit from the game to return
   to Core. Steam's Stop command may close both. **Exit Core** returns to Steam.

For **Element of Survival** and **ShadowStrikeArena**, choose **Development**
and **Refresh** in the game library. Choose **Update** when ready. Routine
game updates arrive through the [public Linux catalog](docs/game-catalog.md)
independently of **Update Core**. No Desktop Mode switch is needed for these
updates. Steam shortcuts and private games keep their existing setup.

Choose **Stable** for Odd Shift 1.6.0 and **Development** for the
[ShadowStrikeArena 0.5.2 desktop preview](https://github.com/khonager/core/releases/tag/shadow-strike-arena-0.5.2).
LAN matches work with 0.5.1. Linux uses a verified delta from 0.5.1 when
available. Windows uses the full unsigned ZIP. Both are public downloads. Mac previews use the separate verified Mac catalog.
Android remains on the private 0.4.0 release. On Android, connect GitHub in Core and choose **Development**
then **Install** on ARM64 or x86_64. This test APK has a temporary signing
key that differs from 0.2 and 0.3. Keep an existing copy to protect its
local progress. Core hides automatic updates and uninstall for this preview. There is no iOS install
until a signed distribution is available.

For **Riverfold · Three Currents** on Linux x86_64, choose **View development
build → Install**. The private 0.1.0 release requires read access to
`khonager/Riverfold`. The game works offline once installed.

For Music Rumble 0.2 on Android 8 or newer, choose **Development → Install**.
This [public preview](https://github.com/khonager/core/releases/tag/music-rumble-0.2.0)
uses the same test certificate as 0.1. It uses your own local music. The
catalog has no desktop game or iOS build for Music Rumble.

Odd Shift is public. After updating Core, choose **Odd Shift → Stable → Install**
or **Update** to play all 30 games, including Custard’s Last Stand.
No GitHub sign-in or file transfer is needed. The Windows x64
download uses the same [release](https://github.com/khonager/core/releases/tag/odd-shift-1.6.0).
Earlier personal packages and the original 1.3.0 archive in `~/Downloads`
still work offline. Core checks those bytes against independent local hashes.

Choose **Element of Survival → Development → Install** or **Update**.
No sign-in or manual transfer is needed. Press Start on each controller to join.
An original v0.3 archive in Downloads still works offline.

Publishers should [update the public catalog](docs/game-catalog.md) after each
verified game release. For EOS prereleases, tag the public distribution commit as
`elemental-X.Y.Z-dev.1`. The release may target that SHA or the matching
`distribution/elemental-X.Y.Z` or `release/elemental-X.Y.Z` branch. The publisher reads
`distribution/elemental-X.Y.Z.json` at the resulting commit. Follow the
[0.5.0 manifest](https://github.com/khonager/core/blob/94ad917cd3332637dfb45688c932f2b9ab0e972e/distribution/elemental-0.5.0.json)
for the name, channel, platform, version, asset, byte size and SHA-256.
Upload one matching `Elemental-Crossing-vX.Y.Z-Linux.tar.gz`, omitting a zero
patch in the filename and folder, e.g. `Elemental-Crossing-v0.5-Linux.tar.gz`.
Preserve the executable, pack and credit filenames. No EOS build is offered on Stable.

Linux and Steam Deck automatically try a smaller update on compatible EOS
installations. Core verifies the installed game, copies unchanged files, and
reconstructs the pack in a fresh directory before switching the launcher.
Keep enough space for both installations. If the patch cannot be verified,
Core downloads the full build. Cancelling stops both paths.

For future updates, include `deltaDigest` (the `sha256:…` digest of the
`.delta.json` asset) in the tagged Linux distribution manifest. Publish that
JSON, the matching `.coredelta` patch and the `-LAB.md` file alongside the
required full archive. Use the 0.23 release's core-delta-1 layout. The original
0.22 → 0.23 transition is pinned in Core by both archive hashes and the
manifest hash. The release tag uniquely identifies the Development version.
Only the managed Linux files are reconstructed. Core never runs launch.sh.

### Optional file deltas for Linux games

A publisher can opt in a catalog-pinned Linux tarball with a fixed runner path.
The same runner and managed file set must exist in both archives. Data files
may change together. A changed runner, a new file set or a patch with no savings
requires the ordinary full release. Never publish private game data in a public
patch. A patch may contain literal bytes from the new build.

Run the publisher on the two exact release archives with Python 3.10 or later.
For example, this command reproduces the ShadowStrikeArena test locally.

```sh
python3 scripts/build_linux_delta.py shadow-strike-arena \
  0.4.1+p2.1 0.4.1+fx.1 shadow-strike-arena-0.4.1-fx.1 \
  p2.tar.gz fx.tar.gz new-assets
```

Use receipt versions, the target GitHub tag and a new output directory.
Development is the default. Use `--channel stable` for a stable release.
After a successful run, test the result before publishing. Attach the generated
`<project>.delta.json` and `<project>-<index>.coredelta` files to the same
release as the full archive. For public Development games use the
[catalog publisher](docs/game-catalog.md). For embedded releases put the printed `deltaDigest` in the corresponding
`linuxX64.distribution`, `publicRevision` or `nativeTar` catalog pin, run
`python3 scripts/sync_catalog.py`, and ship the reviewed catalog. No pin means
the game keeps downloading full archives. The test above does not change an
existing release.

Core checks the pin, release asset identities, exact base archive digest and
version, channel, target archive digest, size and tag, plus each file hash.
The manifest cannot add a path to the installed inventory or replace the runner.
Core limits updates to 64 files, 32 MiB of patches (64 MiB for EOS), 512 MiB per file and
1 GiB total output. Updates use the existing installation lock and atomic
switch. Keep the full installer available for fallback and first installs.

Other games distributed from Core use a versioned `distribution/<project-id>-<version>`
branch and matching `<project-id>-<version>` tag. Pin the release commit,
asset IDs, names, sizes and SHA-256 digests in the catalog before enabling a
game. Core reads only that tag and isolates its builds and commits from Core's
own feeds. A new version ships with a catalog update.

Core checks its own releases and the game catalog each time it opens.
Choose **Update Core** to download a verified update. When it is ready, choose
**Close to update** and open Core again in Steam. The updated catalog appears
on the next launch, including newly supported games. Installed games and
personal offline packages stay on the device. Games are never updated without
approval.

The user-installed launcher tries the staged binary while keeping the previous
build active. A failed checksum, invalid native binary, crash or startup timeout
before the new library is ready restores the old version. Downloaded installer
scripts never run. Core validates the release name, asset size, SHA-256, exact
source ancestry and archive inventory before staging. No server-supplied
catalog is interpreted as a launch command.

Use the D-pad or left stick to move focus, A to select, B to back out, and LB/RB
to cycle controls. From the main action, move left to browse games and
right or A to return to the selected game’s controls. B closes dialogs
or cancels a game transfer. Touch, arrow keys, Enter, Escape and Tab also work. If the
controller isn't detected, map Steam Input to arrow keys, Enter, Escape, Tab and
Shift+Tab. Those bindings also apply to games started from the same shortcut.
For Steam Deck or Steam Controller trackpads, edit the Core shortcut’s Steam Input
layout. Set the right pad to **As Mouse**, its click to **Left Mouse Click**, and
the left pad to **Scroll Wheel**. Keep the D-pad and face buttons as gamepad inputs.

If a game needs a different layout, optionally add its existing
`~/.local/share/khonager-core/games/<game-id>/current/launch` to Steam as a
separate shortcut (use your XDG data directory if customized). For ShadowStrikeArena
the game ID is `shadow-strike-arena`. Core keeps updating the same installation.

**Apps & builds** opens the existing project catalog.

Core checks releases on launch and **Refresh**. Each game's selected **Stable**
or **Development** channel persists. Changing an installed channel requires
confirmation. Download progress, cancellation and retry are in Core. Retry can
resume when the host supports byte ranges. Games launch offline and cannot be
updated through Core while running. **Remove** leaves saves, profiles, unknown
files and modified files alone.

Core uses `~/.local/share/khonager/core-deck` for its own bundles and
`${XDG_DATA_HOME:-$HOME/.local/share}/khonager-core/games/<id>` for games.
Each game has a stable `current/launch` shortcut and a per-user desktop entry.
Staging, validation and an atomic link switch protect the previous build on
failure. This requires x86_64 Linux,
GTK 3, libsecret, GNU coreutils and util-linux flock. Direct controller support
uses the optional SDL2 runtime. Nothing is installed into SteamOS itself.

#### Add installed games to Steam

In Core choose **Steam library** and enable auto-add for your local Steam
account number. Core adds all installed games, including future installs, to
that account. A shortcut points at the same managed launcher across updates.

Steam rewrites its list when it exits. In Gaming Mode the selection is saved
and nothing is written to Steam. For new titles, switch to Desktop Mode, fully
exit Steam and open `~/.local/share/khonager/core-deck/launch` outside Steam.
Wait for sync to finish, then start Steam and check **Non-Steam**. You can
batch several games this way. Ordinary updates need no extra steps.

This supports native Linux Steam at `~/.local/share/Steam`. Core appends only
missing launchers and keeps a backup beside the existing list under
`userdata/<account>/config/.core-*/shortcuts.vdf.original`. Unsupported
lists and redirected accounts are skipped. Turn off auto-add to stop syncing.
If you remove a game, remove its shortcut manually in Steam if desired.

#### Devices on a trusted local network

Open **Devices** in Android Core and in the Linux game sidebar. This first version
supports Element of Survival on the Deck's Development channel. Leave Core in the
foreground on both devices. Use only a private Wi-Fi network you trust.
The Deck needs OpenSSL and an unlocked system keyring.

1. Choose **Manage a Deck** on Android and **Receive on this Deck** on Linux.
   Exchange the two public codes. Compare the full codes on both screens before
   pairing. No GitHub credential or private key should be exchanged.
2. Enable only the permissions you want on the Deck. Sharing the installed EOS
   version, accepting first install requests and accepting update requests are
   separate choices. All start off. Install and update eligibility can also
   indicate whether the game is installed.
3. Choose the private Wi-Fi address, then **Receive one request** on the Deck.
   On Android enter that address and the one-time port within 60 seconds.
   Check the version or request the exact latest Development version.
4. For any install or update, review the target version, size and digest on the
   Deck before approving. The Deck resolves the public release itself and
   verifies the installation. A new connection needs a new receive window.

Use **Stop** on the Deck to cancel before activation. Disconnecting on the phone
alone cannot undo local approval. **Forget device** on the Deck revokes the
controller and retires the Deck pairing key. Forgetting on Android clears
its pairing and controller key. Pair both ends again if the yearly Deck
certificate expires.
No listener starts automatically. A disconnected device may be asleep or
unreachable. Core cannot distinguish those states. Never forward the port.

#### Native game releases

Each approved project in `catalog/projects.json` sets `linuxX64.schema` to 1,
an exact asset filename template, an ELF executable path, any required sibling
files and its private flag. Run `python3 scripts/sync_catalog.py` after edits.
Cut a stable release like `v1.0.0` or a GitHub prerelease like `v1.1.0-dev.1`.
Substitute the tag without its leading v for `{version}` in the asset template.
Use an ordinary gzip-compressed USTAR archive with the exact catalog paths,
no links or special files, at most 512 MiB compressed and 1 GiB expanded.
Use a full source commit SHA as the release target to record it in Core.

Core accepts a single matching GitHub asset with a byte size and SHA-256 digest.
It validates the archive, native x86_64 ELF and required Godot packs. Only
catalog-approved files and text notices are unpacked. The launcher never
executes an archive's shell scripts. Game code itself runs as the current user.
Private content stays in private repositories. A personal bundle can seed a
specific stable release via `linuxX64.bundled` with a pinned filename, version,
size and SHA-256. Preserve older pins in `linuxX64.previous` when upgrading a
personal bundle. The public CI artifact includes no games.

For other platforms, add metadata only after a verified export exists. Existing
Android channels use the official package IDs and compatible signed APKs. For
native games, `gameDelivery.windowsX64` and `gameDelivery.macosUniversal` pin
the release tag, exact asset filename, size and SHA-256 digest. Core shows a
browser download only on the matching platform when the published GitHub asset
agrees with that pin. A private download requires browser access to the same
repository. On iOS, `gameDelivery.testFlight` accepts only an approved Apple
TestFlight invitation. A catalog entry without a verified build or invitation
does not provide an install button. These links do not imply cross-play support.

To package a generic build locally, install Flutter's Linux desktop build
dependencies plus libsecret headers, binutils and patchelf, then run from the
repository root.

```sh
./core pub get
./core build linux --release
scripts/package-core-linux.sh /tmp/core-linux
```

The **Core Linux** workflow builds a standalone archive and checksum on pushes
to `unstable`. A successful current build publishes a separate GitHub prerelease
with a unique tag such as `core-linux-v0.1.0-dev.3`. The matching Linux archive
is `Core-0.1.0-dev.3-Linux-x86_64.tar.gz`. Android signing and tags are separate.
The bundled catalog may pin a game's first `native-vX.Y.Z` ZIP prerelease by
name, ID, SHA-256, size and source commit in `linuxX64.nativeZip`. The Development
tab accepts later versions with the same approved asset name for ZIP-only
publishers. With `linuxX64.nativeTar`, hosted development installs instead
require the exact versioned tarball and source commit in that pin. An optional
local digest identifies separately verified, privately packaged bytes. Local
archives never inherit the remote release's source identity.

#### Desktop build activity

Select **Apps & builds** on Linux x86_64. Choose a project, then use **Build activity → Copy full log** on a completed
workflow run. The app copies all available job logs for that run to the system
clipboard; paste them into an editor or issue. The build card also opens the run
on GitHub. If a log needs access, use **Manage GitHub access** in project details
to connect a fine-grained token with **Actions: read** permission. Linux saves
it in the desktop Secret Service keyring (such as GNOME Keyring or KWallet).
You can disconnect there to remove it. Public logs work without a token.

The Linux target shows the catalog, releases, and build activity. APK downloads
open in a browser. Installing APKs and receiving app notifications require Android.
NixOS controls appear when launched via the installed Core launcher.
`./core build linux` writes a bundle under `apps/core/build/linux/x64/release/bundle/`.

```sh
dart format --output=none --set-exit-if-changed apps/core/lib apps/core/test
./core analyze
./core test
./core build apk --release --split-per-abi --target-platform android-arm64,android-x64
./core build appbundle
./core build web --no-web-resources-cdn
```

Use `apps/core/build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` on modern
Android phones; `app-x86_64-release.apk` is for x86 emulators. The release compiler
reduces size, but this is still a
**development build**, labeled **Core Dev**, with package ID `dev.khonager.core.dev`
and a development signing key. Do not treat it as a production signing identity.
CI uploads these disposable APKs as workflow artifacts. They cannot reliably
update one another because each runner may use a different debug key.

### Publish an installable Core development build

Create and back up a dedicated Android development keystore. Set these GitHub
Actions repository secrets: `CORE_DEV_KEYSTORE_BASE64` (base64 of the keystore
file), `CORE_DEV_STORE_PASSWORD`, `CORE_DEV_KEY_ALIAS`, and
`CORE_DEV_KEY_PASSWORD`. Keep the same key for every Core development release;
losing it prevents updates over existing installations.

Push an annotated tag matching the `pubspec.yaml` version, such as
`v0.1.0-dev.1`. The Core app workflow checks the tag and signing inputs, tests
and builds Core, then publishes the ARM64 and x86_64 APKs as a GitHub
prerelease. Its Android build number comes from the workflow run number, so a
later release can update an earlier one. Core lists this prerelease in its own
project details; choose the APK for your device to install or update Core.
The first CI-signed build cannot update a locally installed debug-signed Core or
one signed by another development key. Download the release APK to your browser's
Downloads folder first, then uninstall Core Dev and install that downloaded APK.
Uninstalling clears Core's saved settings and GitHub sign-in; the APK downloaded
inside Core is also removed with the app. Future builds signed with the same
development key can update in place. Stable Core releases and a production
signing identity have not been configured yet.

## First version

- Searchable curated Library and Project details; releases are inside details.
- A paged recent-commits list at the bottom of each project's details page.
  Entries open on GitHub. Each icon shows the newest run of the device’s
  primary build workflow for the selected channel and exact commit. Core
  searches the 100 most recent repository runs. A question mark means no
  matching result is available.
- On Android, **Not installed ↑** separates newer commits from the installed
  commit. Core checks the installed APK locally against the selected channel’s
  GitHub asset digest and full publisher-provided commit SHA. It remembers a verified
  match if the release rolls over. The line stays hidden when up to date,
  when the source cannot be verified or when the loaded history has no clear
  boundary. Use **Load more commits** to reach older installs.
- Tap an installed app's icon in the library or project details to launch it.
  Details prefer the selected release channel when both copies are installed.
- Warm eggshell surface, large rounded icons, subdued descriptions.
- GitHub stable/prerelease data and Markdown changelogs. Stable releases are
  recovered through the latest endpoint when absent from the recent release feed;
  development releases are found by paging through published releases.
- Latest workflow runs, condensed status separators, links to GitHub Actions.
  Build cards show completed steps separately from estimated progress. The
  bar and percentage compare elapsed time with the previous successful run
  of the same workflow and branch. Queued builds, missing timing data and
  overruns show an indeterminate bar. Only a successful build fills the bar.
  The project summary covers all tracked workflows. Red means a failure,
  orange means a build is pending, and green means all passed. Cancelled or
  unavailable results are neutral.
- Copy every available job log in a build using Copy full log or long-pressing
  its build card. Expired/restricted/incomplete logs show a useful error; partial
  logs are not silently reported as complete.
- Android APK asset selection, resumable transfer progress, cancellation, retry,
  system install/unknown-source permission handoff, installed version detection,
  and system-confirmed uninstall. The download button compares the selected
  release with the installed version to show Install, Upgrade, Downgrade or
  Reinstall. Unclear comparisons show Install this version. Android checks
  the APK's actual version code before installation.
  A blue separator shows transfer state.
  Downloads survive app restarts. APK package IDs are checked against the
  catalog before handing off to Android's signature/compatibility checks.
- Choose an earlier published version in each release channel. On Android,
  automatic updates can be enabled per app and channel. Core checks selected
  apps on launch or refresh and submits one matching APK at a time
  through Android PackageInstaller sessions. Core rechecks size and SHA-256
  while writing. Android confirms the installation without an APK handler
  chooser. Core checks the callback and installed package and version.
  A missing digest requires a new verified release. No silent uninstall.
- Per-project notification switches, persisted on-device. Alerts are emitted
  for new changes detected when opening a project or refreshing the library,
  after an initial baseline. **No background notification polling or server push
  yet.**
- Cached releases and runs; refresh failures preserve saved data and report the
  error in details. Pull to refresh or use the refresh button.
- On Android, website links use Custom Tabs; other platforms use a browser.
- A side-by-side library/detail layout at wide widths. No ratings, Settings page,
  Sandbox, or Gallery in this version.

## Curating

Edit [`../../catalog/projects.json`](../../catalog/projects.json), then run
`python3 scripts/sync_catalog.py`. It validates the data and updates both the
bundled asset and Android's explicit package-visibility queries. CI checks that
these generated outputs agree. Catalog edits ship with a new Core build for now.

`packageId` identifies the stable Android app. Set `devPackageId` when a dev APK
uses a separate ID. Without it, Core checks against the stable package ID. Core
uses APK filenames to match the device's preferred architecture, with universal
APKs as a fallback. When compatibility is unclear, users can download manually
and Core remembers their selection per app and release channel. Android performs
final signing, version, and device-compatibility validation.
Core does not silently replace apps or bypass Android prompts. CI artifacts,
split-APK bundles, and background auto-updates are not supported. Private
GitHub release APKs can be installed on Android after connecting GitHub access.

The catalog includes the owner's apps and verified websites. Riverfold's signed
tag builds publish `riverfold.apk` as a stable GitHub Release; its branch builds
are workflow artifacts and do not appear as installable releases. App entries can
also link to their websites; standalone sites such as Files and Karma Tracker
have their own entries. Some repositories are private, so public browsing may
show unavailable release and build data for those entries.

## Data and limitations

No Core server, Core account, analytics, or rating service. GitHub receives API
requests from the device and applies its rate limits. Public browsing needs no
credentials. Private releases and restricted logs can use a fine-grained
personal access token for selected repositories. Give it **Contents: read** for
releases and **Actions: read** for build activity and logs. Friends need their
own GitHub access to each private repository before a token or sign-in can read
it. Open any project and choose **Connect GitHub token**. Android and Linux
store the token using `flutter_secure_storage`; the web preview holds it only in
memory until reload. Disconnect from Manage GitHub access to delete the token and
clear account-dependent cached metadata. Tokens are never forwarded to signed
log-download storage URLs. Android backup is disabled.

Core shows saved release and build data at launch and refreshes project metadata
on open when its automatic refresh interval has elapsed. Use **Refresh project**
in the project toolbar or pull down to check GitHub immediately for releases,
builds, and commits in the selected channel. Development commits follow the
latest published prerelease tag. A full library refresh stops
early when the anonymous GitHub allowance runs low. Core reserves the final five
anonymous API requests and remembers GitHub's reset time across restarts. The
allowance is shared by devices on the same public IP address. Authenticated
GitHub access has a larger per-user allowance.

While a project page is open, active build steps update every ten minutes
without GitHub access or every two minutes when connected. The build refresh
button checks immediately. Core reuses the previous successful run during
polling. Progress is based on completed GitHub Actions steps, and time estimates
use that previous run of the same workflow. Estimates are unavailable until
that history exists.

### Optional GitHub sign-in

Core never prompts for sign-in during normal browsing. In an Android build with
GitHub sign-in configured, a rate-limit notice can be tapped to start sign-in.
The user copies a short code, approves Core on GitHub, and Core resumes with an
authenticated API allowance. Android stores the access and refresh tokens in
secure storage and refreshes expiring access automatically. Disconnect through
Manage GitHub access in project details. The web preview has no sign-in flow.

On Deck, open **GitHub access → Sign in with phone**. Scan the GitHub
address, enter the displayed short code on your phone before it expires,
then confirm the account on Deck. Linux first checks public releases
anonymously. When GitHub limits those requests, Core can retry Core and
Element of Survival metadata with the approved GitHub App account.
GitHub still enforces its authenticated limits. Downloads stay anonymous.
If the app is not configured, the EOS screen explains the missing setup.

**One-time owner setup for phone sign-in**

1. In [GitHub developer settings](https://github.com/settings/apps), open
   Core's GitHub App or register one owned by your account. Set the homepage
   to `https://github.com/khonager/core`. Enable **Device Flow** in
   **Identifying and authorizing users**. Disable webhooks. Leave expiring
   user tokens enabled. Core requires no callback server or client secret.
2. Grant **Contents → Read-only** and the automatic **Metadata → Read-only**.
   **Actions → Read-only** is optional for private build logs. Restrict installation
   to your account and install on selected repositories such as
   `khonager/ShadowStrikeArena` and `khonager/Riverfold` as needed. GitHub grants access only where both
   the signed-in user and the installation have access.
3. Save the public **Client ID** as `CORE_GITHUB_CLIENT_ID` in
   [Core's Actions variables](https://github.com/khonager/core/settings/variables/actions).
   Push the next normal change to `unstable` to include it in the Android
   and Linux builds. No secrets or private keys belong in this variable.
   Local builds use `--dart-define=GITHUB_CLIENT_ID=<public-client-id>`.

The QR contains only the official verification address. Core never puts
account credentials or a device code into the QR. On Linux, saved access
requires an unlocked Secret Service keyring. Launcher upgrades preserve its
application identity. GitHub App access normally lasts eight hours. Core
[rotates expiring device credentials](https://docs.github.com/en/apps/creating-github-apps/authenticating-with-a-github-app/refreshing-user-access-tokens)
in secure storage. Sign in again if the refresh grant expires or access is
revoked. **GitHub access → Disconnect** forgets access locally. To revoke it
at GitHub, use **Settings → Applications → Authorized GitHub Apps**. A
fine-grained token can instead be removed under **Developer settings → Personal
access tokens**. Without a configured client ID the QR option is unavailable.
**Use a token** remains optional for private releases.

Core stores release/build metadata and notification preferences locally. GitHub
access also allows reading private metadata and downloading private release
APKs. Core requests the APK through GitHub's authenticated API and passes only
a short-lived GitHub asset URL to the Android worker. If that link expires,
reopen Core while signed in to refresh it and keep the saved bytes. Expired logs remain
unavailable even with a token. Large logs are loaded into memory for copying;
web previews may encounter cross-origin limits. No OAuth client registration or
backend is required for the token flow.

Android stores partial downloads in Core's own external-files directory.
WorkManager waits for connectivity and retries network failures with backoff.
There is no time limit on saved progress. Android may delay background work.
Core requests the remaining bytes and checks the file size and GitHub SHA-256
digest when available. If a release changes or the server cannot safely resume,
start a fresh download. Downloads started with older versions still use Android's
DownloadManager.

Cancelling, dismissing or installing an APK clears its saved download. Uninstalling
Core removes its local data. Notification delivery still depends on Android
permission and channel settings. Phone app settings remain the settings surface.

## Design and verification

See [PROJECT.md](PROJECT.md) for the agreed scope and
[docs/verification.md](docs/verification.md) for checks and screenshots.
Project icons in `assets/icons` were copied from the owner's corresponding
local project launchers; see [docs/assets.md](docs/assets.md). Core's temporary
ring mark is a simple vector, pending the user's final branding.

The repository has not selected a license; see the root README.

## Nix Android SDK troubleshooting

After changing `flake.nix`, exit and re-enter `nix develop` so `ANDROID_HOME` and
`ANDROID_SDK_ROOT` point to the new SDK. It includes platforms 35 and 36: the
app uses 36, while `jni_flutter` requests 35. A missing platform otherwise makes
Gradle attempt an installation into the read-only Nix store. Do not run
`sdkmanager` against that store path or try to make it writable.

Use the shell's Flutter 3.47.0 consistently; a system Flutter version may differ.
The existing AGP 8 / Kotlin compatibility flags remain intentional while the
plugin graph uses the legacy Kotlin Gradle plugin. Flutter's deprecation
warnings for those versions are not the missing-SDK build failure.

### Installed and release versions

Library rows and project details compare the Android installed version with
published releases with a matching APK in the stable or development channel.
Core reads the version from a version tag (`v1.2.3`), a `Version: 1.2.3` line in
release notes, or a release title ending in the version (`Trans 1.2.3-dev.4`).
Release history is paginated so older installed versions can be matched. The
count reflects how many compatible versions were published since the installed
version. Saved data is identified when a refresh fails.

For reliable comparisons, publishers should use the APK's exact `versionName`
in that metadata, assign a unique version to every build, and retain releases.
Rolling releases can identify the current build when their notes include its
version, but overwritten or deleted history cannot provide a historical count.
When the installed version is absent from history, Core compares semantic
versions and reports the direction of an update without estimating a count.
An unversioned release or missing channel is identified separately. Installed
versions are available on Android only.

For a single APK with no architecture in its name, `singleApkAbis` in the
catalog lists verified bundled architectures. TipStroke includes Flutter for
arm64-v8a, armeabi-v7a and x86_64. Its Linux channel artifacts are excluded
from Android releases.

### Android development previews

Search for Friend Compass, Glowferry, Gram Witness, OriginGuessr, Pocket Parade,
Rumble Touch or UNAI Preview. Choose **Development → Install**. Core downloads
only the selected signed APK from its public prerelease. No GitHub sign-in,
ZIP or import is needed. Existing installs keep their original package IDs.
Gram Witness and UNAI Preview are separate apps with their own storage.

Each catalog pin identifies a single release and asset on the shared
`distribution/android-previews-1` branch. Verify the APK and its signer before
updating that pin. A shared package ID alone cannot establish compatibility
between channels. Require an explicit data migration contract, matching signing
identity and nondecreasing version code before offering a channel switch
within one installation. Separate installations need distinct package IDs.

Riverfold · Three Currents 0.1.0 also offers its private Windows x64 ZIP
under **Development**. The browser needs access to the private repository.
