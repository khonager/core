import 'dart:async';
import 'dart:io' hide Link;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import '../data/library.dart';
import '../data/linux_game.dart';
import '../data/trusted_targets.dart';
import '../platform/catalog_link.dart';
import '../platform/device.dart';
import '../platform/trusted_network.dart';
import '../platform/trusted_vault.dart';
import 'catalog_session.dart';

class TrustedDevices extends StatefulWidget {
  static const optIn = 'devices.openVault.v2';
  const TrustedDevices(this.library, {super.key, this.games = const []});
  final Library library;
  final List<LinuxGame> games;
  @override
  State<TrustedDevices> createState() => _TrustedDevicesState();
}

class _TrustedDevicesState extends State<TrustedDevices>
    with WidgetsBindingObserver {
  static const storage = FlutterSecureStorage(
    aOptions: AndroidOptions(
      storageNamespace: 'coredevicesv2',
      resetOnError: false,
    ),
    // Ad hoc Mac previews have no provisioning profile or shared Keychain
    // group. Use the OS login Keychain for this app alone, never a disk file.
    mOptions: MacOsOptions(
      accountName: 'dev.khonager.core.devices.v2',
      usesDataProtectionKeychain: false,
      synchronizable: false,
      accessibility: KeychainAccessibility.unlocked_this_device,
    ),
  );
  // A non-secret opt-in hint only. It cannot grant access. The separate
  // secure setting is bound to this device's signing key and checked again.
  static const _hint = TrustedDevices.optIn;
  static const modeKey = 'core.devices.foreground.v2';
  static const wait = Duration(seconds: 6);
  Future<String?> read(String key) => storage.read(key: key).timeout(wait);
  Future<void> save(String key, String? value) =>
      storage.write(key: key, value: value).timeout(wait);
  late final targets = TrustedTargets(widget.library, widget.games);
  TrustedVault? vault;
  DeviceKeys? keys;
  TrustedNetwork? network;
  Exchange? pairing;
  final endpoint = TextEditingController(), label = TextEditingController();
  final scroll = ScrollController();
  final rights = <Permission>{};
  final items = <Item>{};
  String? editing, match, selected;
  VisibleInventory? inventory;
  String status =
      'Pair once on trusted Wi-Fi. Keep Devices open on both screens.';
  bool enabled = false,
      incoming = false,
      busy = false,
      visible = true,
      adding = false,
      temporary = false;
  bool get mac => widget.library.device.host == TargetPlatform.macOS;
  int epoch = 0;
  int? port;
  List<InternetAddress> addresses = [];
  InternetAddress? local;
  Completer<Object?>? answer;
  List<(String, Object)> options = [];
  String question = '';
  String get platform => mac
      ? 'macOS'
      : widget.library.device.windows
      ? 'Windows'
      : widget.library.device.android
      ? 'Android'
      : 'Linux';
  String channel(bool dev) => dev ? 'Development' : 'Stable';
  List<TrustedPeer> get peers => vault?.peers ?? [];
  bool current(int n) => mounted && visible && n == epoch;
  void repaint() {
    if (mounted) setState(() {});
  }

  void top() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && scroll.hasClients) scroll.jumpTo(0);
    });
  }

  void report(String text) {
    status = text;
    repaint();
  }

  Future<void> multicast(bool value) async {
    if (!Platform.isAndroid) return;
    try {
      final ok = await Device.channel
          .invokeMethod<bool>('lanMulticast', {'enabled': value})
          .timeout(wait);
      if (value && ok != true) throw StateError('Multicast unavailable');
    } catch (_) {
      if (value) rethrow;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(restore());
  }

  void interrupt() {
    epoch++;
    network?.stop();
    network = null;
    pairing?.stop();
    pairing = null;
    targets.cancel();
    unawaited(multicast(false));
    if (answer?.isCompleted == false) answer!.complete(null);
    answer = null;
    options = [];
    adding = false;
    port = null;
    editing = null;
    match = null;
    rights.clear();
    items.clear();
    label.clear();
    endpoint.clear();
    inventory = null;
    selected = null;
    busy = false;
  }

  void lock() {
    interrupt();
    vault?.close();
    vault = null;
    keys = null;
    incoming = enabled = false;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    lock();
    targets.dispose();
    label.dispose();
    endpoint.dispose();
    scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (temporary) return;
    if (state == AppLifecycleState.resumed) {
      if (!visible) {
        visible = true;
        unawaited(restore());
      }
    } else if (state != AppLifecycleState.inactive || Platform.isAndroid) {
      visible = false;
      lock();
      report('Paused • Trusted devices are saved');
    }
  }

  Future<void> open(int n) async {
    if (keys != null) return;
    final store = TrustedVault(read, save);
    vault = store;
    final device = await store.open();
    require(current(n));
    keys = device;
  }

  void storageError() {
    lock();
    report(
      mac
          ? 'Could not confirm the change in Keychain. Sharing stopped. Unlock your login keychain and reopen Devices, then check permissions.'
          : 'Secure storage unavailable or change unconfirmed. Sharing stopped. Unlock your system keyring and reopen Devices. Verify permissions before sharing again.',
    );
  }

  Future<void> restore() async {
    if (widget.library.preferences.get(_hint) != true) return;
    final n = epoch;
    busy = true;
    repaint();
    try {
      final value = await read(modeKey);
      if (!current(n) || value == null) return;
      await open(n);
      final id = keys!.code;
      require(value == 'off:$id' || value == 'out:$id' || value == 'in:$id');
      enabled = value != 'off:$id';
      incoming = value == 'in:$id' && !mac;
      report(
        enabled
            ? 'Trusted devices • Keep both Devices screens open'
            : 'Off • Trusted devices saved',
      );
      if (enabled) await connect(n);
    } catch (_) {
      if (current(n)) storageError();
    } finally {
      if (current(n)) {
        busy = false;
        repaint();
      }
    }
  }

  Future<void> manageOffline() async {
    final n = epoch;
    busy = true;
    repaint();
    try {
      await open(n);
      if (current(n)) {
        report(
          peers.isEmpty ? 'No saved devices' : 'Offline • Manage saved devices',
        );
      }
    } catch (_) {
      if (current(n)) storageError();
    } finally {
      if (current(n)) {
        busy = false;
        repaint();
      }
    }
  }

  Future<void> configure(bool on, bool receive) async {
    interrupt();
    final n = epoch;
    enabled = incoming = false;
    busy = true;
    report(on ? 'Opening secure storage…' : 'Stopping sharing…');
    try {
      if (!on) {
        await widget.library.preferences.setBool(_hint, false);
      }
      await open(n);
      require(current(n));
      final mode = !on
          ? 'off'
          : receive && !mac
          ? 'in'
          : 'out';
      final record = '$mode:${keys!.code}';
      await save(modeKey, record);
      require(await read(modeKey) == record && current(n));
      if (on) {
        require(
          await widget.library.preferences.setBool(_hint, true) && current(n),
        );
      }
      enabled = on;
      incoming = mode == 'in';
      report(
        !enabled
            ? 'Off • Pairings saved'
            : incoming
            ? 'Only approved devices can send requests.'
            : 'Trusted devices enabled • Incoming sharing is off',
      );
      if (on) await connect(n);
    } catch (_) {
      if (current(n)) storageError();
    } finally {
      if (current(n)) {
        busy = false;
        repaint();
      }
    }
  }

  Future<Object?> ask(
    int n,
    String text,
    List<(String, Object)> choices,
  ) async {
    require(
      current(n) && answer == null && ModalRoute.of(context)?.isCurrent == true,
    );
    final result = answer = Completer<Object?>();
    question = text;
    options = choices;
    repaint();
    top();
    try {
      return await result.future.timeout(
        const Duration(seconds: 30),
        onTimeout: () => null,
      );
    } finally {
      if (current(n) && answer == result) {
        answer = null;
        options = [];
        repaint();
      }
    }
  }

  Future<void> connect(int n) async {
    if (!enabled || peers.isEmpty || !current(n)) return;
    try {
      await multicast(true);
      if (!current(n)) return;
      final listen =
          incoming &&
          peers.any((p) => p.rights.contains(Permission.status)) &&
          targets.available.isNotEmpty;
      final lan = network = TrustedNetwork(
        incoming: listen,
        changed: () {
          if (!current(n)) return;
          if (!peers.any(
            (p) => p.code == selected && network?.endpoint(p.pairing) != null,
          )) {
            inventory = null;
            selected = null;
          }
          repaint();
        },
        create: () => TrustedTransport(
          keys!,
          access: () => [
            for (final p in peers) (pairing: p.pairing, items: p.items),
          ],
          inventory: (pair, scope, live) async {
            require(current(n) && incoming && live());
            return (
              system: targets.system,
              apps: await targets.inventory(scope, live),
            );
          },
          resolve: (pair, item, live) async {
            require(
              current(n) && incoming && live() && !busy && answer == null,
            );
            final owner = peers.singleWhere((p) => p.pairing == pair);
            late Target target;
            target = await targets.resolve(item, (id, p, i, v) async {
              require(
                current(n) &&
                    !busy &&
                    live() &&
                    id == owner.code &&
                    i == item &&
                    owner.rights.contains(p) &&
                    owner.items.contains(i),
              );
              final warning =
                  target.system == System.android && p != Permission.launch
                  ? ' Download only. Finish installation in Library.'
                  : target.system == System.windows
                  ? ' Unsigned Windows preview.'
                  : '';
              final response = await ask(
                n,
                '${owner.name} asks to ${verb(p).toLowerCase()} ${targets.title(i)} $v · ${channel(target.development)} on this device.$warning',
                [('Decline', false), ('Allow once', true)],
              );
              final allowed =
                  response == true &&
                  current(n) &&
                  live() &&
                  incoming &&
                  await vault!.valid(owner);
              if (current(n)) {
                report(
                  allowed
                      ? 'Approved once • Check progress in Library'
                      : 'Declined or expired',
                );
              }
              return allowed;
            }, live);
            return target;
          },
        ),
      );
      await lan.start();
    } catch (_) {
      if (current(n)) {
        network?.stop();
        network = null;
        unawaited(multicast(false));
        report(
          'Local discovery unavailable. Check Wi-Fi permissions and retry.',
        );
      }
    }
  }

  Future<void> add() async {
    interrupt();
    final n = epoch;
    busy = true;
    report('Looking for private Wi-Fi…');
    try {
      final ips = await privateInterfaces();
      require(current(n) && ips.isNotEmpty);
      addresses = ips;
      local = ips.first;
      adding = true;
      report('Host on one screen. Enter its address once on the other.');
      top();
    } catch (_) {
      if (current(n)) {
        report('No local IPv4 interface. Join trusted Wi-Fi and retry.');
        await connect(n);
      }
    } finally {
      if (current(n)) {
        busy = false;
        repaint();
      }
    }
  }

  Future<void> pair(bool host) async {
    final n = epoch;
    busy = true;
    report('Connecting…');
    try {
      final x = pairing = Exchange(keys!);
      var ip = local!;
      int? dest;
      if (!host) {
        final fields = endpoint.text.trim().split(':');
        require(fields.length == 2);
        ip = InternetAddress(fields[0]);
        dest = int.parse(fields[1]);
        require(
          lan(ip) && !addresses.contains(ip) && dest >= 1024 && dest <= 65535,
        );
      }
      final result = await x.run(ip, dest, (p) {
        require(current(n));
        port = p;
        report('Waiting for the other device • 60 seconds');
      });
      require(current(n) && !peers.any((p) => p.code == result.code));
      match = result.match;
      editing = result.code;
      label.text = 'Device ${match!.split(' ').first}';
      report('Compare all five groups on both screens before saving.');
      top();
    } catch (_) {
      if (current(n)) {
        report(
          'Pairing failed, expired or already saved. Check the address and try again.',
        );
      }
    } finally {
      if (current(n)) {
        port = null;
        busy = false;
        repaint();
      }
    }
  }

  void edit(TrustedPeer p) {
    interrupt();
    editing = p.code;
    label.text = p.name;
    rights.addAll(p.rights);
    items.addAll(p.items.where(targets.available.contains));
    report('Change only what ${p.name} may request here.');
    top();
  }

  Future<void> finish({bool forget = false, bool cancel = false}) async {
    final n = epoch;
    busy = true;
    repaint();
    try {
      if (!cancel) {
        if (forget) {
          await vault!.forget(editing!);
        } else {
          final name = label.text.trim();
          if (!TrustedVault.validName(name) ||
              peers.any(
                (p) =>
                    p.code != editing &&
                    p.name.toLowerCase() == name.toLowerCase(),
              )) {
            report('Choose a unique device name using letters or numbers.');
            return;
          }
          require(
            rights.isEmpty ||
                rights.contains(Permission.status) && items.isNotEmpty,
          );
          await vault!.remember(
            editing!,
            name,
            rights,
            rights.isEmpty ? {} : items,
          );
        }
      }
      if (!current(n)) return;
      if (!enabled) {
        interrupt();
        report(
          cancel
              ? 'Changes discarded'
              : forget
              ? 'Forgotten here • Sharing remains off'
              : 'Changes saved • Sharing remains off',
        );
        top();
        return;
      }
      final receive =
          match != null &&
              !forget &&
              !cancel &&
              rights.isNotEmpty &&
              !peers.any((p) => p.code != editing && p.rights.isNotEmpty)
          ? true
          : incoming;
      final alreadyPaired = match == null;
      await configure(true, receive && peers.any((p) => p.rights.isNotEmpty));
      if (mounted && visible && enabled && (peers.isEmpty || network != null)) {
        report(
          cancel
              ? 'Changes discarded'
              : forget
              ? 'Removed here • Forget this device on the other screen too.'
              : alreadyPaired
              ? 'Permissions saved'
              : 'Saved • Both screens must confirm before connecting.',
        );
        top();
      }
    } catch (_) {
      if (current(n)) storageError();
    } finally {
      if (current(n)) {
        busy = false;
        repaint();
      }
    }
  }

  Future<void> query(TrustedPeer p, [SharedApp? app]) async {
    final n = epoch;
    final peer = p.pairing;
    busy = true;
    report(app == null ? 'Reading shared apps…' : 'Checking target catalog…');
    top();
    try {
      final ep = network!.endpoint(peer)!;
      if (app == null) {
        final old = peer.pending;
        final data = await network!.wire.list(peer, ep);
        require(current(n) && network!.endpoint(peer) != null);
        selected = p.code;
        inventory = data;
        report(
          old != null && peer.pending == null
              ? 'Requested version is present'
              : '${p.name} • ${data.system.name}',
        );
        return;
      }
      final result = await network!.wire.request(
        peer,
        ep,
        app.item,
        (system, dev, offers) async {
          require(
            current(n) &&
                offers
                        .singleWhere((o) => o.action == Permission.status)
                        .version ==
                    app.version,
          );
          final choice = await ask(
            n,
            '${p.name} • ${targets.title(app.item)} · ${channel(dev)}',
            [
              for (final o in offers)
                if (o.action != Permission.status)
                  (
                    '${system == System.android && o.action != Permission.launch ? "Download APK" : verb(o.action)} · ${o.version}',
                    o,
                  ),
              (
                'Close',
                offers.singleWhere((o) => o.action == Permission.status),
              ),
            ],
          );
          if (current(n)) report('Waiting for target…');
          return choice is Offer ? choice : null;
        },
        expectedSystem: inventory!.system,
        expectedDevelopment: app.development,
      );
      if (current(n)) {
        report(switch (result) {
          Receipt.online => 'Version confirmed',
          Receipt.declined => 'Declined on target',
          Receipt.confirmOnTarget =>
            'APK queued • Complete installation on the target',
          Receipt.queued => 'Queued • Check progress on the target',
          Receipt.launchRequested => 'Launch requested',
          Receipt.failed => 'Target reported a failure',
        });
      }
    } catch (_) {
      if (current(n)) {
        report(
          app == null
              ? 'Unavailable • Check the other Devices screen.'
              : 'No verified result • Check the target and refresh. No automatic retry.',
        );
      }
    } finally {
      if (current(n)) {
        busy = false;
        repaint();
        top();
      }
    }
  }

  Future<void> fallback() async {
    temporary = true;
    lock();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CatalogSession(widget.library, games: widget.games),
      ),
    );
    if (!mounted) return;
    temporary = false;
    await restore();
  }

  Widget button(String title, VoidCallback? onTap, {bool focus = false}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: FilledButton(
          autofocus: focus,
          onPressed: onTap,
          child: Text(title),
        ),
      );
  Widget code(String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 16),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        value,
        style: const TextStyle(fontFamily: 'monospace', fontSize: 24),
      ),
    ),
  );
  List<Widget> grants() => [
    if (match != null) code(match!),
    TextField(
      controller: label,
      maxLength: 32,
      decoration: const InputDecoration(
        labelText: 'Device name on this screen',
      ),
    ),
    if (targets.available.isNotEmpty) ...[
      SwitchListTile(
        title: const Text('Share app status with this device'),
        subtitle: const Text(
          'Only selected apps. Every install, update and launch still needs approval here.',
        ),
        value: rights.contains(Permission.status),
        onChanged: busy
            ? null
            : (v) => setState(() {
                if (v) {
                  rights.add(Permission.status);
                } else {
                  rights.clear();
                  items.clear();
                }
              }),
      ),
      if (rights.contains(Permission.status)) ...[
        for (final i in targets.available)
          CheckboxListTile(
            title: Text(targets.title(i)),
            value: items.contains(i),
            onChanged: busy
                ? null
                : (v) => setState(() {
                    if (v == true) {
                      items.add(i);
                    } else {
                      items.remove(i);
                    }
                  }),
          ),
        const Divider(),
        for (final p in [
          Permission.install,
          Permission.update,
          Permission.launch,
        ])
          SwitchListTile(
            title: Text('Allow ${verb(p).toLowerCase()} requests'),
            value: rights.contains(p),
            onChanged: busy
                ? null
                : (v) => setState(() {
                    if (v) {
                      rights.add(p);
                    } else {
                      rights.remove(p);
                    }
                  }),
          ),
        if (match != null &&
            !incoming &&
            !peers.any((p) => p.rights.isNotEmpty))
          const Text('Saving enables incoming sharing while Devices is open.'),
      ],
    ],
    if (rights.isEmpty) const Text('Controller only • No incoming access'),
    button(
      match == null ? 'Save permissions' : 'Codes match • Trust device',
      busy || rights.isNotEmpty && items.isEmpty ? null : () => finish(),
    ),
    OutlinedButton(
      onPressed: busy ? null : () => finish(cancel: true),
      child: Text(match == null ? 'Cancel' : 'Mismatch • Cancel'),
    ),
    if (match == null)
      TextButton(
        onPressed: busy ? null : () => finish(forget: true),
        child: const Text('Forget device'),
      ),
  ];
  List<Widget> card(TrustedPeer p) {
    final online = network?.endpoint(p.pairing) != null;
    final pending = p.pairing.pending;
    return [
      const Divider(height: 24),
      Text(p.name, style: Theme.of(context).textTheme.titleLarge),
      Text(online ? 'Online • Verified' : 'Offline or not sharing'),
      Text(
        p.rights.isEmpty
            ? 'Controller only'
            : 'Allowed here • ${p.rights.map(verb).join(", ")}',
      ),
      Wrap(
        spacing: 8,
        children: [
          FilledButton(
            onPressed: !online || busy ? null : () => query(p),
            child: Text(selected == p.code ? 'Refresh apps' : 'View apps'),
          ),
          TextButton(
            onPressed: busy ? null : () => edit(p),
            child: const Text('Permissions & forget'),
          ),
        ],
      ),
      if (pending != null) ...[
        Text(
          'Awaiting verification • ${targets.title(pending.offer.item)} ${pending.offer.version}',
        ),
        TextButton(
          onPressed: busy
              ? null
              : () {
                  p.pairing.dismissPending();
                  report('Tracking dismissed • No cancellation sent');
                },
          child: const Text('Dismiss tracking'),
        ),
      ],
      if (online && selected == p.code && inventory != null) ...[
        if (!inventory!.canRequest)
          const Text('Status only • Actions are disabled on this device.'),
        if (inventory!.apps.isEmpty) const Text('No compatible shared apps'),
        for (final a in inventory!.apps)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(targets.title(a.item)),
            subtitle: Text(
              '${a.version ?? "Not installed"} · ${channel(a.development)}',
            ),
            trailing: inventory!.canRequest
                ? const Icon(Icons.chevron_right)
                : null,
            enabled: inventory!.canRequest && !busy && pending == null,
            onTap: () => query(p, a),
          ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Devices'),
      actions: [
        if (enabled)
          TextButton(
            onPressed: () => configure(false, false),
            child: const Text('Stop'),
          ),
      ],
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            controller: scroll,
            padding: const EdgeInsets.all(18),
            children: [
              Text(
                !enabled
                    ? 'LAN off'
                    : network?.listening == true
                    ? 'LAN on • Incoming sharing enabled'
                    : network?.connected == true
                    ? 'LAN on • Controller'
                    : 'LAN on • Waiting for Wi-Fi or pairing',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(height: 8),
              Text(status, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              if (answer != null) ...[
                Text(question),
                const Text('Decide within 30 seconds.'),
                for (final o in options)
                  button(o.$1, () {
                    if (answer?.isCompleted == false) answer!.complete(o.$2);
                  }),
              ] else if (editing != null)
                ...grants()
              else if (adding) ...[
                if (port != null) code('${local!.address}:$port'),
                if (!busy) ...[
                  if (addresses.length > 1)
                    DropdownButton<InternetAddress>(
                      value: local,
                      items: [
                        for (final ip in addresses)
                          DropdownMenuItem(value: ip, child: Text(ip.address)),
                      ],
                      onChanged: (ip) => setState(() => local = ip),
                    ),
                  button('Host pairing', () => pair(true), focus: true),
                  const Divider(height: 28),
                  TextField(
                    controller: endpoint,
                    maxLength: 21,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: const InputDecoration(
                      labelText: 'Host address · first pairing only',
                      hintText: '192.168.1.5:43210',
                    ),
                  ),
                  button('Join pairing', () => pair(false)),
                ],
                OutlinedButton(
                  onPressed: () => finish(cancel: true),
                  child: const Text('Cancel pairing'),
                ),
              ] else ...[
                Text(
                  'This device · $platform${mac ? " · Controller only" : ""}',
                ),
                if (!enabled) ...[
                  button(
                    'Enable trusted devices',
                    busy ? null : () => configure(true, false),
                    focus: true,
                  ),
                  const Text(
                    'Your choices are saved securely. Opening Devices reconnects on the same LAN. Stop closes access without removing trusted devices.',
                  ),
                  if (keys == null)
                    TextButton(
                      onPressed: busy ? null : manageOffline,
                      child: const Text('Manage saved devices offline'),
                    ),
                  for (final p in peers)
                    ListTile(
                      title: Text(p.name),
                      subtitle: const Text('Permissions & forget'),
                      onTap: busy ? null : () => edit(p),
                    ),
                  if (!mac)
                    TextButton(
                      onPressed: busy ? null : fallback,
                      child: const Text('Use temporary pairing'),
                    ),
                  if (widget.library.device.windows)
                    const Text(
                      'Windows previews are unsigned. Core checks each release before installation.',
                    ),
                ] else ...[
                  if (!mac && peers.any((p) => p.rights.isNotEmpty))
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Allow incoming sharing'),
                      value: incoming,
                      onChanged: busy ? null : (v) => configure(true, v),
                    ),
                  if (targets.windows case final windows?)
                    ListenableBuilder(
                      listenable: windows,
                      builder: (_, _) => Column(
                        children: [
                          if (windows.status.isNotEmpty) Text(windows.status),
                          if (windows.busy)
                            button('Cancel transfer', windows.cancel),
                        ],
                      ),
                    ),
                  for (final p in peers) ...card(p),
                  if (peers.length < TrustedVault.maxPeers)
                    button(
                      'Pair a device',
                      busy ? null : add,
                      focus: peers.isEmpty,
                    ),
                  if (peers.isNotEmpty)
                    const Text(
                      'Keep Devices open on both screens. Offline can also mean asleep or blocked by Wi-Fi settings.',
                    ),
                ],
              ],
            ],
          ),
        ),
      ),
    ),
  );
}
