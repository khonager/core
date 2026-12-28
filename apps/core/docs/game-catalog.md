# Public desktop game releases

Core on Linux, Steam Deck and Windows x64 checks a [small public feed](https://github.com/khonager/core/blob/catalog/development-v1/games.json) when the library opens and on Refresh. The branch is `catalog/development-v1`. The file `games.json` determines the current release. Linux may also request `eos-history-v1.json` for a skipped update. This is separate from the Core Development branch, Android distribution, private repositories and Steam's store or shortcut list.

## Publish an update

First publish a public prerelease in khonager/core. Verify the release, assets, permissions to redistribute them and actual Linux gameplay. Use a fresh version tag pointing to the tested commit. Keep previous tags available. Include the complete Linux archive. Optional patches use the formats in the [Linux release guide](../README.md#optional-file-deltas-for-linux-games).

From `apps/core` with the project's Dart dependencies installed, pass the project ID, semantic version and exact local Linux archive to the helper. These examples verify the initial releases.

```sh
dart tool/publish_games.dart elemental 0.31.0 /path/to/Elemental-Crossing-v0.31-Linux.tar.gz
dart tool/publish_games.dart shadow-strike-arena 0.5.2 /path/to/ShadowStrikeArena-0.5.2-Linux-x86_64.tar.gz
```

For EOS and ShadowStrikeArena, set the environment variable CORE_WINDOWS_ARCHIVE to the verified matching ZIP to include a Windows update. Core downloads complete ZIPs on Windows. The optional windows list is append-only so older installed versions remain verifiable offline. Windows uses a fixed engine hash and file layout. The publisher checks the executable, required documents and game pack against the same release. Never remove or overwrite a prior record.

The helper checks the public release and tag, validates the proposed JSON with the same parser as Core, verifies the archive and checks the Linux engine hash. For EOS it also reads the tag-pinned distribution JSON. The default is a read-only preview. Review the resulting JSON. Append `--publish` to the same command to commit only the catalog data via an authorized GitHub CLI session. If a concurrent change conflicts, rerun the preview against the new revision. An already published version is a no-op. The publisher uses the GitHub REST API. The Deck needs no API quota for this feed or the game downloads.

Verify that the [served file](https://raw.githubusercontent.com/khonager/core/refs/heads/catalog/development-v1/games.json) contains the expected revision, then use Refresh in Core and test an upgrade from the previous release. GitHub's CDN may cache the previous response for five minutes. No Core tag or binary build is needed. Publication of the game alone does not edit this file.

## Compatibility

* The channel is `development` and the schema is 1. Increase the revision. Preserve all entries and never replace assets for an existing version. A correction needs a higher version.
* EOS uses `elemental-X.Y.Z-dev.1`, the established Linux folder and a tag-pinned `distribution/elemental-X.Y.Z.json`. ShadowStrikeArena uses `shadow-strike-arena-X.Y.Z` and its existing Linux bundle. Only Linux assets go into this feed.
* New public games can use a lowercase ID like `game-example`. Pass a fourth argument such as `"Example Game"` for the initial title. Use the tag `game-example-1.0.0`, archive `game-example-1.0.0-Linux-x86_64.tar.gz` and files `game-example-Linux/game-example.x86_64` and `game-example-Linux/game-example.pck`. Use the same unmodified Linux x86_64 Godot runner as ShadowStrikeArena. Test through the installed client before announcing availability.
* The app fixes the release repository, archive layouts and runner hashes in code. A new engine, new archive format, new download origin or new platform needs a reviewed client change. The game pack itself is executable content. Publish only reviewed games.
* Trust comes from HTTPS to the fixed GitHub repository and its write controls. The catalog has no independent digital signature. The cache checksum detects corruption. Release pins, the runner allowlist and the existing installer check downloads and staging. No publisher credentials are shipped.
* One conditional request serves all supported games. The app uses a five-minute freshness interval and an explicit Refresh can revalidate earlier. A failed check keeps the last valid data or bundled fallback. Existing installs remain playable offline. There is no automatic installation.

Run `flutter test test/game_catalog_test.dart` for discovery, offline and rejection tests. On Linux, `flutter test test/game_catalog_live.dart` exercises the public fighter download and full fallback. To reuse a verified baseline, set `CORE_TEST_FIGHT_LINUX_BASE` to the 0.5.1 Linux tarball. This test needs network access and writes only to a temporary game profile.

### EOS on Linux

The feed can pin an additional Elemental-Crossing-vBASE-to-vTARGET.delta.json and the matching .coredelta file beside the standard manifest. Core derives the file names from the installed and offered versions. It checks the exact Linux archive digests, manifest digest, package contents and final file inventory. The only replaceable external credits are Asset Credits.txt and Audio-Credits.txt. The combined EOS patch budget is 64 MiB. If a patch fails, Core keeps the current version and offers a retry. Downloading a full replacement requires separate confirmation.

When no direct patch matches, the Deck can use the [release history](https://raw.githubusercontent.com/khonager/core/refs/heads/catalog/development-v1/eos-history-v1.json) to find a route of up to four verified patches. The history retains eight EOS records with the same fields and asset restrictions as the main feed. The installed version and archive digest must match. All intermediate files remain in staging until the final verification. The combined route must cost less than half a full download and at most 64 MiB, including documents.

Publish with the helper above. It records the verified EOS row in history before advancing the main feed. A retry reuses an identical history record. When publishing a catalog change separately, preserve all other feeds and append the same verified EOS row to history, bump its revision and drop only the oldest entry above the eight-record limit. Verify both a direct upgrade and a skipped upgrade with full downloads blocked.
