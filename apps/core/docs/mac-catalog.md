# Core for Mac

## Release boundary

The sandboxed client targets macOS 13 or newer. Only Mac Development previews are authorized. A Mac preview must pass the native build, architecture, signature, upgrade and first-frame gates on the public distribution branch. No Developer ID identity or notarization service is configured in Core's release workflow. Ad hoc signatures detect changes to the sealed bundle. The trusted publisher is the reviewed GitHub catalog, so treat write access to its branch as release authority. Do not relax Gatekeeper for development builds.

A signed production release would need Developer ID Application signing for the app and its nested code, the hardened runtime, notarization, stapling and a successful Gatekeeper assessment on a downloaded copy. Set up those credentials separately through the owner's Apple and CI accounts. Never put keys, authentication material or private project data into a feed.

## Update one or several entries

Only publish approved public prerelease assets. Keep private projects in their own authenticated distribution. First run the app's native build and launch checks for its supported CPUs. The Core workflow builds a Universal 2 app, verifies both slices and tests the strict extractor, snapshot replacement and restart confirmation using the packaged ZIP. Review each CI result before catalog promotion.

Start with the exact current file from the `catalog/development-v1` branch. The client maintains two separate sets of approved projects.

* `macos-v2.json` carries Core, the original five Mac games, Apple silicon Trans and Universal TipStroke for preview.4 and newer. It also recognizes Gram Witness and OriginGuessr after each passes its Mac release checks. Only publish Gram Witness under `gram-witness` in this file. It uses `GramWitness.app` and is independent of Gram. OriginGuessr uses a separate sandbox under the approved org.khonager.originguessr identity. This installer understands TipStroke’s corrected macOS 13 minimum. The bundled seed retains its old filename so that the app can verify upgrades from preview.3.
* `macos-v1.json` serves previews 1–3. Publish each new Core build here too, so that older copies can update themselves. Keep the TipStroke pin at 220582538 in this file. Earlier clients require that release’s old 12.0 notice. Core itself requires macOS 13 on every build.
* `macos-apps-v1.json` is the compatibility feed for preview.2. Keep it limited to TypeSync, Majika and Trace.
* `macos-apps-v2.json` adds Universal 2 UNAI to the same approved list beginning with preview.3. Keep both feeds current for the overlapping apps. It has its own revision counter, ETag, disk cache and lock. The first publication can start from the empty seed in assets. An empty seed makes no install offers.

Publish each project only in its assigned file. The publisher enforces these assignments and prints the target filename. An approved app ID means the installer recognizes its layout. Only a fully qualified public archive may appear in the catalog. Keep each app's CPU format fixed once published. A migration between thin and Universal binaries needs new receipt and upgrade tests. For each release, save GitHub's release-by-tag JSON, lightweight git/ref/tags response and the exact downloaded ZIP. Run the offline publisher from apps/core on a Mac with Python 3 and the pinned Flutter SDK. It also runs on Linux for archive verification. Code signature verification requires the Mac runner.

```sh
dart tool/publish_macos.dart current.json candidate.json \
  elemental games-release.json games-tag.json Elemental-0.39.0-macOS-universal.zip \
  shadow-strike-arena games-release.json games-tag.json ShadowStrikeArena-0.5.4-macOS-universal.zip
```

The tool uses the release metadata, Apple plist and production ZIP reader to check the candidate. Version and build come from the bundle itself. Increase CFBundleVersion for every update. Keep the executable name, bundle identifier and root stable. Zip just the signed app with `zip -qryX output.zip Product.app`. Preserve internal framework links. TipStroke also has an explicit list of approved license files. Drop AppleDouble payloads at packaging time. After the smoke tests, publish only candidate.json under the filename printed by the tool with a checked fast-forward from the same feed head. Confirm an anonymous refresh and a conditional HTTP 304 against the client endpoint.

The Mac feeds are independent of games.json, extra-v1.json and windows-v3.json. Each cache rejects catalog rollbacks, changed pins at an existing revision, unknown executable policies and stale overlapping writes. New versions of supported applications require no new Core build. A new project identity, archive layout or platform needs a reviewed client policy. New Core builds may include a verified feed snapshot to improve offline startup.

## Installing Core and choosing a library

The drag installer and updater ZIP contain the same app. Eject the disk after copying Core. Open the installed copy. For self-updates, choose the same Applications folder that contains Core.app. The system Applications folder must be writable and your copy of Core must belong to your account. For a personal install, press ⇧⌘H in Finder and open or create Applications there.

Core stores a sandbox bookmark for the chosen folder. A failed or cancelled change leaves the current library intact. If access expires, choose the folder again. Core storage is a private alternative for apps and games. It uses Core’s application container without a folder grant. Changing locations preserves the previous library. Select the original location to see those installs again. Core itself can only update from its selected Applications folder.

The development workflow checks the DMG against the ZIP, tests copies launched through LaunchServices on Intel and Apple silicon, and checks an actual TipStroke install across two runs in a separate sandboxed test build. Apple’s consent panel still needs a manual test. Check both writable destinations, cancel, a read-only destination, a full quit and a fresh launch. Never grant Full Disk Access for this.
