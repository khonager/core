Universal Mac builds for Apple silicon and Intel on macOS 13 or later.

* Element of Survival 0.39.0
* ShadowStrike Arena 0.5.4
* Odd Shift 1.6.0
* Glowferry 0.1.1
* Pocket Parade 0.1.0

These development previews have local ad-hoc signatures. They lack Apple Developer ID signatures and notarization. Gatekeeper may prevent opening them. Keep your Mac security settings enabled.

The game packs match the published desktop releases byte for byte. The Universal executables and signatures were checked for both architectures. The [native Intel macOS launch test](https://github.com/khonager/core/actions/runs/52286243676/job/161698340900) ran every game headless from its extracted ZIP. Launch on Apple silicon has not yet been verified. The checks do not verify graphical performance, hardware controllers or multiplayer on a physical Mac.

Each ZIP contains one app. SHA256SUMS lists the expected hashes. The release inputs and bundle versions are pinned in mac-games/games.json.
