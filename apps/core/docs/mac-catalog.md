# Core for Mac

## Release boundary

The sandboxed client targets macOS 13 or newer. Only Mac Development previews are authorized. A Mac preview must pass the native build, architecture, signature, upgrade and first-frame gates on the public distribution branch. No Developer ID identity or notarization service is configured in Core's release workflow. Ad hoc signatures detect changes to the sealed bundle. The trusted publisher is the reviewed GitHub catalog, so treat write access to its branch as release authority. Do not relax Gatekeeper for development builds.

A signed production release would need Developer ID Application signing for the app and its nested code, the hardened runtime, notarization, stapling and a successful Gatekeeper assessment on a downloaded copy. Set up those credentials separately through the owner's Apple and CI accounts. Never put keys, authentication material or private project data into a feed.

## Update one or several entries

Only publish approved public prerelease assets. Keep private projects in their own authenticated distribution. First run the app's native build and launch checks for its supported CPUs. The Core workflow builds a Universal 2 app, verifies both slices and tests the strict extractor, snapshot replacement and restart confirmation using the packaged ZIP. Review each CI result before catalog promotion.

Use the current macos-v1.json from the catalog/development-v1 branch as the starting file. Bootstrap only the first publication from the empty seed. For each release, save GitHub's release-by-tag JSON, lightweight git/ref/tags response and the exact downloaded ZIP. Run the offline publisher from apps/core on a Mac with Python 3 and the pinned Flutter SDK. It also runs on Linux for archive verification. Code signature verification requires the Mac runner.

```sh
dart tool/publish_macos.dart current.json candidate.json \
  elemental games-release.json games-tag.json Elemental-0.39.0-macOS-universal.zip \
  shadow-strike-arena games-release.json games-tag.json ShadowStrikeArena-0.5.4-macOS-universal.zip
```

The tool uses the release metadata, Apple plist and production ZIP reader to check the candidate. Version and build come from the bundle itself. Increase CFBundleVersion for every update. Keep the executable name, bundle identifier and root stable. Zip just the signed app with `zip -qryX output.zip Product.app`. Preserve internal framework links. TipStroke also has an explicit list of approved license files. Drop AppleDouble payloads at packaging time. After the smoke tests, publish only candidate.json as macos-v1.json with a checked fast-forward from the same feed head. Confirm an anonymous refresh and a conditional HTTP 304 against the client endpoint.

The Mac feed is independent of games.json, extra-v1.json and windows-v3.json. Its cache rejects catalog rollbacks, changed pins at an existing revision, unknown executable policies and stale overlapping writes. New versions of supported applications require no new Core build. A new project identity, archive layout or platform needs a reviewed client policy. New Core builds may include a verified feed snapshot to improve offline startup.
