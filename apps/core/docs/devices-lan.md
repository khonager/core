# Devices on Android, Linux and Windows

Open Devices → Pair phone, tablet or Deck. Both ends must use this flow. The older EOS-only workflow and its stored pairings remain separate. On Windows, open **Devices** directly. Both ends need a build that understands Windows targets.

### Windows x64

Use the native Core desktop app. Select **Stable** for Odd Shift or **Development** for ShadowStrikeArena in Library before receiving. Only these two Windows games are eligible. As on other platforms, launching, installing or updating requires a local review of each request. Use **Cancel transfer** to interrupt a download or extraction. Leaving Devices stops the session and cancels unfinished work. Pairing never starts with Windows.

These are unsigned portable game previews. The target checks GitHub's release against the bundled asset ID, name, size and SHA-256. It extracts in a new directory, checks the pinned executable and game data, then renames the complete version into `%LOCALAPPDATA%\CoreManagedGames`. It checks the exact local file set and hashes before launch. Core does not import arbitrary installations, replace browser downloads, remove old versions or manage game saves. To play locally, open the matching version folder and run the game executable. No elevation is required.

### Steam Deck Gaming Mode

Choose Pair phone, tablet or Deck directly. If the older Receive on this Deck flow reports a saved identity error, select Use temporary pairing. On the phone use Pair phone, tablet or Deck. Both devices need the new Core version. This route never calls the keyring, writes a private key to disk or runs an OpenSSL command. It has no standing grants and requires a new comparison after a restart. No existing EOS trust is copied. The separate saved EOS pairing still uses the secure vault. New saved certificates are generated in process. Secure storage failure does not enable a listener or authorize a peer.

### Pairing

1. Use two devices on the same trusted private IPv4 network. Keep Core visible. Enable for ten minutes on each device.
2. Choose Host pairing on one device. On the other enter the displayed IPv4 address including port and choose Join pairing. Compare all five fingerprint groups in person on the two screens. Stop on any mismatch.
3. Choose incoming grants independently on each device. Leave all off for a controller. Any action includes status for the app you share. Confirm the comparison on both screens.
4. On the target choose one app, then Receive once. This checks local catalog metadata. Enter its new address and port on the controller, choose View available actions, and select one. The target reviews the exact operation, app, release channel and version. A decision expires after 30 seconds. Repeat for another request. Reverse the roles if desired.
5. Check progress in Library. Queued and launch requested are acknowledgments only. An interrupted response leaves the outcome unknown. Check the target before trying again. Stop & forget closes pending connections and forgets the session, as do expiry, leaving the screen and app backgrounding. A job already handed to the local installer is managed in Library.

## Scope

Only the selected app's enumerated ID, installed version, channel, available actions and target versions are shared with the paired device. The peer cannot set the channel, URL, package, path or process arguments. No Core self-update, uninstall, cross-channel replacement, remote input, remote screen, telemetry, background service, benchmark execution or public relay. Catalog resolution and downloads use the target's existing release sources and local account context.

Linux supports Element of Survival, ShadowStrikeArena, Odd Shift and Riverfold Currents on the target's selected game channel. The normal game store verifies installed files. Channel changes, busy games and stale snapshots fail closed. The game installer chooses verified deltas from the current base and retains its normal full-download fallback.

Android supports Development releases of TipStroke, Glowferry and OriginGuessr subject to the bundled catalog, release metadata, device compatibility and exact asset checks. Automatic update jobs and pending jobs block remote APK preparation. Android queues a download only. Open the selected project's Development details and use Install downloaded APK. Normal PackageInstaller and system consent rules apply. Launch requires a match to the currently verified APK digest. Older installations can have Update available without Launch.

## Review boundaries

The new flow has no persistent trust. It pins the peer's TLS certificate and Ed25519 key for one memory-only session. Initial TLS accepts a self-signed certificate for exchange of public identities only. Check the certificate pin against the received identity and compare the 80-bit visual fingerprint over both identities before granting access. Authenticated messages bind both identities, direction, stage and fresh challenges. The target rechecks live authorization and the local release snapshot after consent. Stop invalidates pending work. Logs are bounded and memory-only.

Use trusted Wi-Fi. Only explicit Host pairing and Receive once listen on a selected RFC1918 address for up to 60 seconds. The IP filter cannot prove physical LAN proximity on routed private networks. Client isolation, VPNs or local firewalls can block the connection. Do not enable port forwarding. A nearby client can interrupt a one-shot connection. Re-pair after a failure.

## Local verification

From apps/core with Flutter available, use a disposable data directory.

```sh
flutter pub get
flutter analyze
profile=$(mktemp -d)
mkdir -p "$profile/core-gamepad-data"
CORE_TEST_TEMP_PROFILE=1 XDG_DATA_HOME="$profile/core-gamepad-data" flutter test --concurrency=2
dart compile exe tool/lan/node.dart -o "$profile/node"
python3 tool/lan/check.py "$profile/node"
python3 tool/lan/negative.py "$profile/node"
```

The two-process checks use loopback and synthetic target effects. The Linux installer tests use disposable files, local generated archives and mocked release responses. The phone tests use a fake platform channel. Before shipping, verify normal CI and real-device pairing, backgrounding, expiry, approval, APK confirmation and reconnect.
