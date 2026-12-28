import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../data/github.dart';
import '../data/paired_catalog.dart';
import '../data/linux_download.dart';
import '../data/peer_target.dart';
import '../domain/project.dart';
import '../platform/direct_peer.dart';
import '../platform/linux_store.dart';

class PairedDevices extends StatefulWidget {
  const PairedDevices({
    super.key,
    required this.project,
    this.receiveOnly = false,
    this.manageOnly = false,
    this.store,
    this.cache,
    this.session,
    this.temporarySession,
    this.savedDevices,
    this.legacyAvailable = true,
  });
  final bool receiveOnly, manageOnly;
  final LinuxStore? store;
  final Directory? cache;
  final Project project;
  final WidgetBuilder? session, temporarySession;
  final bool Function()? savedDevices;
  final bool legacyAvailable;
  @override
  State<PairedDevices> createState() => _PairedDevicesState();
}

class _PairedDevicesState extends State<PairedDevices>
    with WidgetsBindingObserver {
  static const vault = FlutterSecureStorage();
  static const vaultWait = Duration(seconds: 6);
  bool savedUnavailable = false;
  String failureMessage(String message) {
    savedUnavailable = true;
    identity = null;
    own = peer = savedGrant = null;
    inventory = install = update = false;
    return widget.session == null
        ? message
        : '$message Choose temporary pairing on both devices. Saved permissions will not carry over.';
  }

  final code = TextEditingController(),
      host = TextEditingController(),
      port = TextEditingController(),
      version = TextEditingController();
  PeerIdentity? identity;
  DirectPeer? wire;
  PeerTarget? target;
  GitHub? github;
  String? own, peer;
  String? savedGrant;
  String message =
      'Pair with a device on your trusted Wi-Fi. Sharing is off by default.';
  bool install = false;
  bool deck = false, loading = false, inventory = false, update = false;
  List<InternetAddress> addresses = [];
  InternetAddress? address;
  Completer<bool>? decision;
  String get grantKey => deck ? 'core.peer.in.v1' : 'core.peer.out.v1';
  bool validVersion(Object? v) =>
      v is String && RegExp(r'^\d{1,6}\.\d{1,6}\.\d{1,6}$').hasMatch(v);
  void tell(String text) {
    if (mounted) setState(() => message = text);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && wire != null) stop();
  }

  void release() {
    target?.stop();
    wire?.stop();
    github?.client.close();
    if (decision?.isCompleted == false) decision!.complete(false);
    decision = null;
    target = null;
    wire = null;
    github = null;
  }

  void stop() {
    release();
    tell(
      deck
          ? 'Stopped. Check the local library for the current version.'
          : 'Disconnected. To cancel an approved action, use Stop on the Deck.',
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    release();
    for (final c in [code, host, port, version]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> setup(bool receive) async {
    if (loading) return;
    savedUnavailable = false;
    deck = receive;
    savedGrant = null;
    install = false;
    inventory = false;
    update = false;
    peer = null;
    setState(() => loading = true);
    try {
      final key = deck
          ? 'core.deck.identity.v1'
          : 'core.controller.identity.v1';
      final id = await PeerIdentity.load(
        deck: deck,
        read: () => vault.read(key: key).timeout(vaultWait),
        save: (v) => vault.write(key: key, value: v).timeout(vaultWait),
      );
      final local = deck ? id.deckCode : await id.controllerCode();
      final saved = await vault.read(key: grantKey).timeout(vaultWait);
      savedGrant = saved;
      if (saved != null) {
        final row = jsonDecode(saved);
        if (row['local'] != local || !validCode(row['peer'])) {
          throw const FormatException();
        }
        inventory = row['inventory'] == true;
        install = row['install'] == true;
        update = row['update'] == true;
        peer = row['peer'];
      }
      if (deck) {
        try {
          addresses = (await NetworkInterface.list(
            type: InternetAddressType.IPv4,
          )).expand((i) => i.addresses).where(lan).toList();
        } on SocketException {
          addresses = [];
        }
        address = addresses.firstOrNull;
      }
      identity = id;
      own = local;
      tell('Offline • no active connection');
    } catch (_) {
      tell(
        failureMessage(
          deck
              ? 'Saved Deck identity unavailable. Sharing is off.'
              : 'Saved controller identity unavailable. Sharing is off.',
        ),
      );
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> save({bool forget = false}) async {
    if (loading || wire != null) return;
    final other = peer ?? code.text.trim();
    if (!forget && (!validCode(other) || other == own)) {
      tell('Enter the complete public code from the other device.');
      return;
    }
    setState(() => loading = true);
    try {
      final value = forget
          ? null
          : jsonEncode({
              'local': own,
              'peer': other,
              'inventory': inventory,
              'install': install,
              'revision': PairedCatalog.challenge(),
              'update': update,
            });
      if (forget) {
        await vault.delete(key: grantKey).timeout(vaultWait);
        final key = deck
            ? 'core.deck.identity.v1'
            : 'core.controller.identity.v1';
        await vault.delete(key: key).timeout(vaultWait);
        if (await vault.read(key: key).timeout(vaultWait) != null) {
          throw StateError('Identity removal failed');
        }
      } else {
        await vault.write(key: grantKey, value: value).timeout(vaultWait);
      }
      if (await vault.read(key: grantKey).timeout(vaultWait) != value) {
        throw StateError('Storage unavailable');
      }
      if (!mounted) return;
      savedGrant = value;
      peer = forget ? null : other;
      code.clear();
      if (forget) {
        identity = null;
        own = null;
        install = false;
        inventory = false;
        update = false;
      }
      tell(
        forget
            ? (deck
                  ? 'Device forgotten.'
                  : 'Destination removed. Revoke this controller on the Deck too.')
            : 'Paired • offline',
      );
    } catch (_) {
      tell(
        failureMessage(
          'Storage failed. Pairing changes unconfirmed. Access stopped.',
        ),
      );
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<bool> review(String old, LinuxBuild offer) async {
    if (!mounted || wire == null || ModalRoute.of(context)?.isCurrent != true) {
      return false;
    }
    final result = decision = Completer<bool>();
    final transfer = old == 'Not installed'
        ? 'Full download • ${offer.size} bytes'
        : 'Patch only • no automatic full download';
    tell(
      'Element of Survival • Development\n$old → ${offer.version} • $transfer\n${offer.digest}\nApprove this ${old == 'Not installed' ? 'install' : 'update'} on this Deck within 60 seconds.',
    );
    final allow = await result.future.timeout(
      const Duration(seconds: 60),
      onTimeout: () => false,
    );
    if (decision == result) {
      decision = null;
      tell(allow ? 'Approved' : 'Declined or expired');
    }
    return allow;
  }

  Future<void> run({bool request = false, bool firstInstall = false}) async {
    if (wire != null || loading || peer == null) return;
    final link = wire = DirectPeer(identity!);
    void progress(String s) {
      if (wire == link) tell(s);
    }

    progress('Connecting…');
    try {
      final stored = await vault.read(key: grantKey).timeout(vaultWait);
      if (wire != link) return;
      if (savedGrant == null || stored != savedGrant) {
        progress('Pairing changed. Reopen Paired devices.');
        return;
      }
      late Map reply;
      if (deck) {
        final client = github = GitHub();
        final cache =
            widget.cache ??
            Directory(
              '${Platform.environment['XDG_CACHE_HOME'] ?? "${Platform.environment['HOME']}/.cache"}/khonager-core-downloads',
            );
        final receiver = target = PeerTarget(
          widget.project,
          widget.store ?? LinuxStore(),
          cache,
          client,
        );
        reply = await receiver.run(
          link,
          address!,
          peer!,
          {
            if (inventory) 'inventory',
            if (update) 'update',
            if (install) 'install',
          },
          (p) => progress(
            'Ready for one request at ${address!.address}:$p • 60 seconds',
          ),
          (old, offer) async =>
              await review(old, offer) &&
              await vault.read(key: grantKey).timeout(vaultWait) ==
                  savedGrant &&
              wire == link,
          progress,
          stillPaired: () async =>
              wire == link &&
              await vault.read(key: grantKey).timeout(vaultWait) == savedGrant,
        );
      } else {
        final ip = InternetAddress.tryParse(host.text.trim());
        final n = int.tryParse(port.text);
        if (ip == null ||
            !lan(ip) ||
            n == null ||
            n < 1024 ||
            n > 65535 ||
            request &&
                !RegExp(
                  r'^\d{1,6}\.\d{1,6}\.\d{1,6}$',
                ).hasMatch(version.text.trim())) {
          progress(
            'Enter a private IPv4 address, port and a valid version for updates.',
          );
          return;
        }
        port.clear();
        progress(
          request
              ? 'Waiting for local approval and verification…'
              : 'Checking EOS version…',
        );
        reply = await link.ask(
          ip,
          n,
          peer!,
          install: firstInstall,
          version: request ? version.text.trim() : null,
        );
      }
      if (!deck && request && reply['state'] == 'online') {
        throw const FormatException();
      }
      final rows = reply['installed'];
      if (rows != null &&
          (rows is! List ||
              rows.length > 1 ||
              (rows.isNotEmpty &&
                  (rows.single['project'] != 'elemental' ||
                      rows.single['channel'] != 'Development' ||
                      !validVersion(rows.single['version']))))) {
        throw const FormatException();
      }
      final v = reply['version'];
      if (reply['state'] == 'online' && rows is List) {
        progress(
          deck
              ? 'Inventory shared • disconnected'
              : rows.isEmpty
              ? 'EOS is not installed • disconnected'
              : 'EOS ${rows.single["version"]} • Development • disconnected',
        );
      } else if (reply['state'] == 'installed' &&
          reply['project'] == 'elemental' &&
          reply['channel'] == 'Development' &&
          validVersion(v) &&
          (deck || (request && v == version.text.trim()))) {
        progress('Installed EOS $v • disconnected');
      } else if (target?.updateProblem case final message?) {
        progress(message);
      } else {
        progress(
          github?.rateLimited == true
              ? 'GitHub is rate limiting EOS. Retry after the allowance resets.'
              : 'Request declined, expired or unavailable. Check the Deck.',
        );
      }
    } catch (_) {
      progress(
        'Disconnected or unverified. Sleep state unknown. Check the Deck before retrying.',
      );
    } finally {
      if (wire == link) {
        release();
        if (mounted) setState(() {});
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = wire != null;
    return PopScope(
      onPopInvokedWithResult: (popped, result) {
        if (popped) release();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Devices')),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.session != null && !loading && !busy) ...[
                      FilledButton.icon(
                        autofocus: true,
                        onPressed: () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: savedUnavailable
                                  ? widget.temporarySession ?? widget.session!
                                  : widget.session!,
                            ),
                          );
                          if (mounted) setState(() {});
                        },
                        icon: const Icon(Icons.devices),
                        label: Text(
                          savedUnavailable
                              ? 'Use temporary pairing'
                              : widget.savedDevices?.call() == true
                              ? 'Trusted devices'
                              : 'Pair phone, tablet or Deck',
                        ),
                      ),
                      const Text(
                        'Pair once in secure storage. A temporary session is also available without a keyring.',
                      ),
                      const Divider(height: 32),
                    ],
                    Text(
                      'Element of Survival',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const Text(
                      'Development • saved pairing requires secure storage',
                    ),
                    const SizedBox(height: 12),
                    Text(
                      message,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (loading)
                      const LinearProgressIndicator()
                    else if (busy) ...[
                      OutlinedButton(
                        autofocus: true,
                        onPressed: stop,
                        child: const Text('Stop'),
                      ),
                      if (decision != null) ...[
                        OutlinedButton(
                          onPressed: () {
                            if (decision?.isCompleted == false) {
                              decision!.complete(false);
                            }
                          },
                          child: const Text('Decline'),
                        ),
                        FilledButton(
                          onPressed: () {
                            if (decision?.isCompleted == false) {
                              decision!.complete(true);
                            }
                          },
                          child: const Text('Approve on this Deck'),
                        ),
                      ],
                    ] else if (identity == null) ...[
                      if (!widget.legacyAvailable)
                        const Text(
                          "Select EOS Development and wait for local activity to finish.",
                        )
                      else if (!widget.manageOnly && LinuxStore.supported)
                        FilledButton(
                          onPressed: () => setup(true),
                          child: const Text('Receive on this Deck'),
                        ),

                      if (!widget.receiveOnly)
                        OutlinedButton(
                          onPressed: () => setup(false),
                          child: const Text('Manage a Deck'),
                        ),
                    ] else ...[
                      const SizedBox(height: 16),
                      Text(
                        deck
                            ? 'This Deck’s public fingerprint'
                            : 'This controller’s public key',
                      ),
                      SelectableText(own!),
                      if (peer == null) ...[
                        const Text(
                          'Compare both public codes directly on the two screens before pairing.',
                        ),
                        TextField(
                          controller: code,
                          autocorrect: false,
                          enableSuggestions: false,
                          decoration: InputDecoration(
                            labelText: deck
                                ? 'Controller public key'
                                : 'Deck fingerprint',
                          ),
                        ),
                      ] else ...[
                        Text(deck ? 'Paired controller' : 'Paired Deck'),
                        SelectableText(peer!),
                      ],
                      if (deck) ...[
                        const Text(
                          'Install and update requests can reveal whether EOS is present. Each action needs approval here.',
                        ),
                        SwitchListTile(
                          title: const Text('Share installed EOS version'),
                          value: inventory,
                          onChanged: (v) {
                            setState(() => inventory = v);
                            if (peer != null) save();
                          },
                        ),
                        SwitchListTile(
                          title: const Text('Allow first install requests'),

                          value: install,
                          onChanged: (v) {
                            setState(() => install = v);
                            if (peer != null) save();
                          },
                        ),
                        SwitchListTile(
                          title: const Text('Allow update requests'),

                          value: update,
                          onChanged: (v) {
                            setState(() => update = v);
                            if (peer != null) save();
                          },
                        ),
                      ],
                      if (peer == null)
                        FilledButton(
                          onPressed: () => save(),
                          child: const Text('Pair after comparing codes'),
                        )
                      else ...[
                        if (deck) ...[
                          if (address == null)
                            const Text(
                              'No private IPv4 interface. Reopen after joining Wi-Fi.',
                            )
                          else
                            DropdownButton<InternetAddress>(
                              value: address,
                              items: [
                                for (final ip in addresses)
                                  DropdownMenuItem(
                                    value: ip,
                                    child: Text(ip.address),
                                  ),
                              ],
                              onChanged: (v) => setState(() => address = v),
                            ),
                          FilledButton(
                            onPressed:
                                address != null &&
                                    (inventory || install || update)
                                ? run
                                : null,
                            child: const Text('Receive one request'),
                          ),
                        ] else ...[
                          const Text(
                            'Choose Receive one request on the Deck each time. Enter its Wi-Fi address and the new port below.',
                          ),
                          TextField(
                            controller: host,
                            decoration: const InputDecoration(
                              labelText: 'Deck LAN address',
                            ),
                          ),
                          TextField(
                            controller: port,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'One-time port',
                            ),
                          ),
                          FilledButton(
                            onPressed: () => run(),
                            child: const Text('Check installed version'),
                          ),
                          TextField(
                            controller: version,
                            decoration: const InputDecoration(
                              labelText: 'Exact EOS version',
                            ),
                          ),
                          OutlinedButton(
                            onPressed: () =>
                                run(request: true, firstInstall: true),
                            child: const Text('Request first install'),
                          ),
                          OutlinedButton(
                            onPressed: () => run(request: true),
                            child: const Text('Request update'),
                          ),
                        ],
                        TextButton(
                          onPressed: () => save(forget: true),
                          child: const Text('Forget device'),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
