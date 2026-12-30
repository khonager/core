import 'dart:async';
import 'dart:io' hide Link;
import 'package:material_ui/material_ui.dart';
import 'paired_actions.dart';
import '../platform/catalog_link.dart';
import '../data/lan_target.dart';
import '../data/windows_games.dart';
import '../data/library.dart';
import '../data/linux_game.dart';

String verb(Permission p) => switch (p) {
  Permission.install => 'Install',
  Permission.update => 'Update',
  Permission.launch => 'Launch',
  Permission.status => 'Check status',
};

class CatalogSession extends StatefulWidget {
  const CatalogSession(this.library, {super.key, this.games = const []});
  final Library library;
  final List<LinuxGame> games;
  @override
  State<CatalogSession> createState() => _CatalogSessionState();
}

class _CatalogSessionState extends State<CatalogSession>
    with WidgetsBindingObserver {
  late final WindowsGames? windows = widget.library.device.windows
      ? WindowsGames(widget.library)
      : null;
  System get localSystem => windows != null
      ? System.windows
      : widget.library.device.android
      ? System.android
      : System.linux;
  final endpoint = TextEditingController();
  Item? selected;
  String title(Item i) =>
      widget.library.projects
          .where((p) => p.id == sharedProjects[i])
          .firstOrNull
          ?.name ??
      sharedProjects[i]!;
  List<Item> get available => [
    for (final i in Item.values)
      if (windows != null
          ? widget.library.device.windowsX64 &&
                windowsTitles.containsKey(i) &&
                widget.library.projects.any((p) => p.id == sharedProjects[i])
          : widget.library.device.android
          ? androidItems.contains(i) &&
                widget.library.projects.any((p) => p.id == sharedProjects[i])
          : widget.games.any((g) => g.project.id == sharedProjects[i]))
        i,
  ];
  String channel(bool dev) => dev ? 'Development' : 'Stable';
  String platformName(System system) => switch (system) {
    System.android => 'Android',
    System.windows => 'Windows',
    System.linux => 'Linux',
  };
  String action(Permission p, System system) =>
      system == System.android &&
          p != Permission.launch &&
          p != Permission.status
      ? 'Download APK · ${verb(p)}'
      : verb(p);

  String status = 'Off • No connections',
      address = '',
      match = '',
      remote = '',
      host = '';
  var db = <String, String>{};
  DeviceKeys? keys;
  Pairing? peer;
  Exchange? exchange;
  Link? link;
  int generation = 0;
  bool busy = false;
  List<String> addresses = [];
  final rights = <Permission>{};
  Timer? expiry;
  Completer<Object?>? answer;
  List<(String, Object)> options = [];
  String question = '';
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    clear();
    windows?.dispose();
    endpoint.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      stop();
    }
  }

  void clear() {
    generation++;
    windows?.cancel();
    expiry?.cancel();
    exchange?.stop();
    link?.stop();
    if (answer?.isCompleted == false) answer!.complete(null);
    answer = null;
    options = [];
    question = '';
    unawaited(peer?.disable());
    peer = null;
    keys = null;
    rights.clear();
    db = {};
    selected = null;
    endpoint.clear();
    busy = false;
    host = match = remote = address = '';
    addresses = [];
  }

  void stop([String msg = 'Off • Session forgotten']) {
    setState(() {
      clear();
      status = msg;
    });
  }

  void run(Future<String> Function(int) task, {bool sending = false}) async {
    if (busy) return;
    final n = generation;
    setState(() {
      busy = true;
      status = 'Working…';
      host = '';
    });
    try {
      final msg = await task(n);
      if (n == generation) setState(() => status = msg);
    } catch (_) {
      if (n == generation && sending && peer?.pending != null) {
        endpoint.clear();
        link?.stop();
        setState(
          () => status =
              'No verified reply • Outcome unknown. Check on the target. No automatic retry.',
        );
      } else if (n == generation) {
        stop(
          status == 'Checking local catalog…'
              ? 'Stopped • Check the local channel, activity and release access in Library before retrying.'
              : 'Stopped • Connection failed, expired or refused. Check the target before retrying.',
        );
      }
    } finally {
      if (n == generation) {
        setState(() {
          busy = false;
          host = '';
        });
      }
    }
  }

  void check(int n) => require(n == generation && mounted);
  Future<Object?> ask(
    int n,
    String text,
    List<(String, Object)> choices,
  ) async {
    check(n);
    final c = Completer<Object?>();
    setState(() {
      answer = c;
      question = text;
      options = choices;
      status = 'Local decision required • 30 seconds';
    });
    try {
      return await c.future.timeout(
        const Duration(seconds: 30),
        onTimeout: () => null,
      );
    } finally {
      if (n == generation) {
        setState(() {
          answer = null;
          question = '';
          options = [];
          status = 'Waiting for peer…';
        });
      }
    }
  }

  Future<String> enable(int n) async {
    final ips = (await NetworkInterface.list(type: InternetAddressType.IPv4))
        .where(
          (i) => !RegExp(
            '^(tun|tap|wg|docker|br-|veth|rmnet|ccmni|tailscale)',
          ).hasMatch(i.name),
        )
        .expand((e) => e.addresses)
        .where(lan)
        .map((a) => a.address)
        .toSet()
        .toList();
    check(n);
    if (ips.isEmpty) {
      return 'No private IPv4 address. Join trusted Wi-Fi and retry.';
    }
    final k = await DeviceKeys.ephemeral();
    check(n);
    keys = k;
    addresses = ips;
    address = ips.first;
    expiry = Timer(
      const Duration(minutes: 10),
      () => stop('Off • Ten minutes elapsed'),
    );
    return 'Ready • Host on one device and join on the other';
  }

  (InternetAddress, int) destination() {
    final parts = endpoint.text.trim().split(':');
    require(parts.length == 2);
    final ip = InternetAddress(parts.first);
    final p = int.parse(parts.last);
    require(
      lan(ip) && !addresses.contains(ip.address) && p >= 1024 && p <= 65535,
    );
    return (ip, p);
  }

  void ready(int n, int port) {
    check(n);
    setState(() {
      host = '$address:$port';
      status =
          'Waiting • Enter this address on the other device within 60 seconds';
    });
  }

  void pair(bool listen) => run((n) async {
    final x = exchange = Exchange(keys!);
    final dest = listen ? null : destination();
    final r = await x.run(
      dest?.$1 ?? InternetAddress(address),
      dest?.$2,
      (p) => ready(n, p),
    );
    check(n);
    match = r.match;
    remote = r.code;
    endpoint.clear();
    return 'Check all five groups on both screens';
  });
  void approve() => run((n) async {
    final local = db;
    final p = Pairing(keys!, remote, (s) async => local[s], (s, v) async {
      if (v == null) {
        local.remove(s);
      } else {
        local[s] = v;
      }
    });
    await p.enable({...rights}, (a, b, c) async => n == generation);
    check(n);
    peer = p;
    return 'Paired locally • Confirm on both screens before continuing';
  });
  void receive() => run((n) async {
    final l = link = Link(peer!);
    final item = selected!;
    final lib = widget.library;
    final system = localSystem;
    late Target t;
    Future<bool> confirm(String who, Permission a, Item i, String? v) async {
      check(n);
      final warning = system == System.android && a != Permission.launch
          ? 'Finish installation locally in Library.'
          : system == System.windows
          ? 'Unsigned preview. Core checks the release and game file hashes. Managed separately in Local AppData.'
          : '';
      return await ask(
            n,
            '${action(a, system)} ${title(i)} $v · ${channel(t.development)} here? $warning',
            [('Decline', false), ('Allow once', true)],
          ) ==
          true;
    }

    setState(() => status = 'Checking local catalog…');
    if (system == System.windows) {
      t = await windows!.target(item, confirm);
    } else if (system == System.android) {
      final p = lib.projects.singleWhere((p) => p.id == sharedProjects[item]);
      await lib.refreshProject(p, force: true, prepareUpdates: false);
      check(n);
      require(
        !lib.states[p.id]!.loading && lib.states[p.id]!.releaseError == null,
      );
      t = androidTarget(lib, confirm, item: item);
    } else {
      final g = widget.games.singleWhere(
        (g) => g.project.id == sharedProjects[item],
      );
      await g.refresh(force: false);
      check(n);
      t = deckTarget(g, confirm);
    }
    // Do not ask a remote device to wait for network discovery.
    // Link verifies the local installation before advertising, then again
    // after approval. No third full-file hash is needed here.
    check(n);
    try {
      await l.receive(InternetAddress(address), t, (p) => ready(n, p));
    } catch (_) {
      // A missed receipt must not cancel an approved Windows transfer or
      // silently reopen a listener. The owner can explicitly receive again.
      if (!l.transferAttempted) rethrow;
      check(n);
      return 'Reply interrupted • Check this device before approving another request.';
    }
    final log = await peer!.history();
    check(n);
    return 'Last request • ${log.first[1]}';
  });
  void send() => run((n) async {
    final (ip, p) = destination();
    final l = link = Link(peer!);
    final pending = peer!.pending;
    if (pending != null) {
      final version = await l.checkPending(ip, p);
      check(n);
      endpoint.clear();
      return version == pending.offer.version
          ? 'Target reports ${title(pending.offer.item)} $version • Requested version present'
          : 'Target reports ${version ?? "absent"} • Check progress or cancellation on the target.';
    }
    final r = await l.request(ip, p, (sys, dev, menu) async {
      require(
        menu.isNotEmpty &&
            menu.length <= 4 &&
            menu.every(
              (o) =>
                  o.item == menu.first.item &&
                  androidItems.contains(o.item) == (sys == System.android) &&
                  (sys != System.windows || windowsTitles.containsKey(o.item)),
            ),
      );
      final selected = await ask(
        n,
        'On paired ${platformName(sys)} · ${title(menu.first.item)} · ${channel(dev)}',
        [
          for (final o in menu)
            ('${action(o.action, sys)} · ${o.version ?? "absent"}', o),
          ('Cancel', false),
        ],
      );
      return selected is Offer ? selected : null;
    });
    check(n);
    endpoint.clear();
    return switch (r) {
      Receipt.queued || Receipt.confirmOnTarget =>
        'Queued • Check progress and confirm on target',
      Receipt.failed =>
        'Target reported failure • Check the target before retrying',
      _ => 'Peer replied • ${r.name}',
    };
  }, sending: true);
  Widget button(String label, VoidCallback fn) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: FilledButton(onPressed: fn, child: Text(label)),
  );
  Widget code(String s) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        s,
        style: const TextStyle(
          fontFamily: 'monospace',
          fontSize: 24,
          color: Colors.tealAccent,
        ),
      ),
    ),
  );
  @override
  Widget build(BuildContext context) => PopScope(
    onPopInvokedWithResult: (popped, value) {
      if (popped) clear();
    },
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Devices'),
        actions: [
          if (keys != null || busy)
            TextButton(
              onPressed: () => stop(),
              child: const Text('Stop & forget'),
            ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  keys == null ? 'LAN off' : 'LAN enabled · 10 minute session',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: 12),
                Text(status, style: Theme.of(context).textTheme.titleLarge),
                Text(
                  'This device · ${platformName(localSystem)}. Choose Receive once on the device to update.',
                ),
                if (windows case final transfer?)
                  ListenableBuilder(
                    listenable: transfer,
                    builder: (context, _) => Column(
                      children: [
                        if (transfer.status.isNotEmpty) Text(transfer.status),
                        if (transfer.busy)
                          button('Cancel transfer', transfer.cancel),
                      ],
                    ),
                  ),
                if (answer != null) ...[
                  Text(question),
                  PairedActions(
                    stack: true,
                    children: [
                      for (final o in options)
                        button(o.$1, () {
                          final a = answer;
                          if (a != null && !a.isCompleted) a.complete(o.$2);
                        }),
                    ],
                  ),
                ] else if (host.isNotEmpty)
                  code(host)
                else if (busy)
                  const LinearProgressIndicator()
                else if (keys == null) ...[
                  if (windows != null)
                    const Text(
                      'Verify all five groups in person on trusted Wi-Fi. Each request needs Receive once. Leaving this tab stops the session and cancels pending transfers. Windows previews are unsigned. Core verifies their hashes.',
                    )
                  else
                    const Text(
                      'Temporary pairing uses no keyring. Compare the code in person on trusted Wi-Fi. Pair again after restarting. Choose actions for one app at a time. No sharing until you select Receive once. Leave this screen or stop to forget the connection. Approved downloads continue in Library.',
                    ),
                  button('Enable for 10 minutes', () => run(enable)),
                ] else if (match.isNotEmpty && peer == null) ...[
                  code(match),
                  const Text(
                    'Compare all groups on both screens. Leave all off for controller only. Any grant shares the selected app’s version when you receive. Each change or launch needs your approval.',
                  ),
                  for (final p in [
                    Permission.status,
                    Permission.install,
                    Permission.update,
                    Permission.launch,
                  ])
                    CheckboxListTile(
                      title: Text(action(p, localSystem)),
                      value: rights.contains(p),
                      onChanged: (v) => setState(() {
                        if (v == true) {
                          rights.addAll({p, Permission.status});
                        } else {
                          if (p == Permission.status) {
                            rights.clear();
                          } else {
                            rights.remove(p);
                          }
                        }
                      }),
                    ),
                  button('All groups match • Confirm', approve),
                  button('Mismatch • Stop', () => stop()),
                ] else ...[
                  if (peer != null) ...[
                    code(match),
                    if (rights.isNotEmpty) ...[
                      Text('Allowed here • ${rights.map(verb).join(", ")}'),
                      DropdownButton<Item>(
                        isExpanded: true,
                        value: selected,
                        hint: const Text('Select one local app'),
                        items: [
                          for (final i in available)
                            DropdownMenuItem(value: i, child: Text(title(i))),
                        ],
                        onChanged: (i) => setState(() => selected = i),
                      ),
                      if (windows != null)
                        const Text(
                          'Choose Odd Shift on Stable or ShadowStrikeArena on Development in Library. Only Core-managed Windows copies are detected.',
                        )
                      else
                        const Text(
                          'Linux uses the selected game channel. On Android, choose Development in Library and turn off automatic updates for the app. Finish installation in Library.',
                        ),
                    ] else
                      const Text('Controller only • No incoming requests'),
                    const Text(
                      'Receive once on the target. Enter its new address below on the controller for each request.',
                    ),
                  ],
                  if (addresses.length > 1)
                    DropdownButton<String>(
                      value: address,
                      items: [
                        for (final ip in addresses)
                          DropdownMenuItem(value: ip, child: Text(ip)),
                      ],
                      onChanged: (s) => setState(() => address = s!),
                    )
                  else
                    Text('Local • $address'),
                  if (peer == null || selected != null)
                    button(
                      peer == null ? 'Host pairing' : 'Receive once',
                      peer == null ? () => pair(true) : receive,
                    ),
                  const Divider(height: 36),
                  if (peer?.pending case final pending?) ...[
                    Text(
                      'Tracking ${verb(pending.offer.action)} · ${title(pending.offer.item)} ${pending.offer.version} · ${platformName(pending.system)} · ${channel(pending.development)}',
                    ),
                    const Text(
                      'Select the same app and channel on the target and use Receive once. A version check never resends the request. Cancel downloads on the target. Leaving Devices ends tracking. If Android needs Library, pair again to check the installed version.',
                    ),
                    button(
                      'Dismiss tracking',
                      () => setState(() {
                        peer!.dismissPending();
                        endpoint.clear();
                        status = 'Tracking dismissed • No cancellation sent';
                      }),
                    ),
                  ],
                  TextField(
                    controller: endpoint,
                    keyboardType: TextInputType.text,
                    autocorrect: false,
                    enableSuggestions: false,
                    maxLength: 21,
                    decoration: const InputDecoration(
                      labelText: 'Other device • IPv4:port',
                      hintText: '192.168.1.5:43210',
                    ),
                  ),
                  button(
                    peer == null
                        ? 'Join pairing'
                        : peer!.pending != null
                        ? 'Check requested version'
                        : 'View available actions',
                    () {
                      FocusScope.of(context).unfocus();
                      peer == null ? pair(false) : send();
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
