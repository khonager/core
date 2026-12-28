# Core Devices on trusted Wi-Fi

## Pair once

1. Open **Devices** on both devices. On Android and Linux choose **Pair phone, tablet or Deck**. After setup this button reads **Trusted devices**.
2. Select **Enable trusted devices** and **Pair a device** on each screen. Choose **Host pairing** on one. Type the address and port displayed there into the other screen once, then select **Join pairing**.
3. Check all five groups of the comparison code in person. Cancel on both screens if they differ. Give each device a local name.
4. On the device where you want to see apps, leave incoming permissions off for controller-only use. On the device with the apps, turn on **Share app status with this device** and select individual apps. Grant install, update and launch requests separately. Each action still needs approval on the target. Use **Codes match • Trust device** on both screens.
5. Leave both Devices screens open. When the name shows **Online • Verified**, choose **View apps** and select an app to review its available actions. The target checks its own current catalog, permissions and installed version. Check the exact app, channel and version on that screen before choosing **Allow once**. The approval window closes after 30 seconds.

Next time, open the same Devices screens on the same trusted LAN. Core discovers the current address and port and verifies the saved identities automatically. Pairing survives closing Core, changing Wi-Fi addresses and restarting the device. There is no countdown on saved trust. Leaving Devices or hiding Core closes the network connections. No background service, wake request, Internet relay, automatic command retries or port forwarding is used.

**Stop** disconnects and saves the off setting. Enabling again starts in controller mode. **Allow incoming sharing** controls incoming access without deleting the app permissions. Choose **Permissions & forget** to edit a peer, or **Manage saved devices offline** while sharing is off. **Forget device** removes local trust and closes the connection. Remove the saved entry at the other end too. A job already handed to the local installer may continue. Check Library before repeating any request with an unknown outcome.

## Supported operations

* Android can share the existing compatible Development targets for TipStroke, Glowferry and OriginGuessr. Android reports the package version. The channel refers to the catalog route. Choose Development and disable automatic updates for an app before requesting an APK. A queued APK requires **Install downloaded APK** in Library and any Android confirmation. Launch retains the existing verified APK identity checks.
* Linux and Steam Deck use the local game channel and the existing managed installer for Element of Survival, ShadowStrikeArena, Odd Shift and Riverfold Currents where present. Busy games, changed files and cross-channel changes are refused. The local installer selects supported deltas and retains its full-download fallback.
* Windows x64 can share Core-managed Odd Shift and ShadowStrikeArena on supported channels. Previews are unsigned. Release metadata, archive and installed file hashes remain subject to the existing Windows checks. Use **Cancel transfer** for a pending Windows download.
* A macOS build with local network permission, the necessary sandbox networking entitlements and a working Keychain can act as a controller. The current trusted protocol offers no macOS install or launch target.

Only approved catalog IDs, channel, version and available actions are exchanged. Names stay local. There is no remote URL, process argument, arbitrary package, file path, uninstall, Core self-update, screen access, shell or input control. A queue receipt indicates a request was handed off. Refresh the app list to verify an installed version. A matching version alone cannot establish which installer changed it.

## Storage and local transport

Secure storage is required. Core stores a per-device signing key, a local mode bound to that identity, and up to eight peers with individually versioned grants. A preference can suppress automatic opening of the vault. It cannot authorize sharing. Core uses Android secure storage in a separate namespace, the system secret service on Linux, protected Windows storage, or the device Keychain. A failed write or readback stops the session. If a change was unconfirmed, unlock the vault and verify the permissions before enabling sharing again. Use one running instance per profile.

On a Mac, Core uses its own service in the macOS login Keychain. The preview has no shared Keychain group or iCloud sync. macOS may ask for permission again after a new ad hoc build. If a write or readback fails, the connection stays closed. Allow local network access for discovery on a trusted network.

On Deck, unlock the system keyring in Desktop Mode if necessary. **Use temporary pairing** is an explicit fallback on Android, Linux and Windows for when secure storage is unavailable. Both screens must choose it. The older EOS-only pairing is separate. Neither fallback imports saved permissions or downgrades a trusted connection. No OpenSSL command or plaintext key file is required.

The discovery packet contains only a protocol marker, version and TCP port. IPv4 multicast stays on the selected private network with a one-hop limit. The source address is only a connection hint. A fresh TLS 1.3 connection must prove the stored Ed25519 signing key against the observed TLS certificate and fresh challenges before the controller identifies itself. Both peers sign direction-specific, versioned messages. Approved actions require a final challenge, current grant and matching target snapshot. A connection lasts at most five minutes, and a presence observation ages out after 16 seconds without verification. Only discovery is retried automatically.

A private IPv4 address cannot establish physical proximity. Use trusted Wi-Fi. Client isolation, VPNs, multiple interfaces, multicast filters, local network permissions or firewalls can prevent discovery. Offline may mean asleep or sharing disabled. Do not open a router port.

## Local verification

From apps/core with Flutter available, use a disposable profile.

```sh
flutter pub get
flutter analyze
profile=$(mktemp -d)
mkdir -p "$profile/core-gamepad-data"
CORE_TEST_TEMP_PROFILE=1 XDG_DATA_HOME="$profile/core-gamepad-data" flutter test --concurrency=2
dart compile exe tool/lan/trusted_node.dart -o "$profile/trusted-node"
python3 tool/lan/trusted_check.py "$profile/trusted-node"
dart compile exe tool/lan/node.dart -o "$profile/node"
python3 tool/lan/check.py "$profile/node"
python3 tool/lan/negative.py "$profile/node"
```

The trusted two-process check uses loopback, deterministic disposable identities, in-memory storage and simulated actions. It never opens a real device vault. Verify native secure storage, discovery after cold start, OS permissions, backgrounding and actual installer confirmation on signed device builds.
