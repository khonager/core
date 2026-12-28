import 'dart:async';
import 'dart:convert';
import 'dart:io'
    show
        InternetAddress,
        SecureSocket,
        SecurityContext,
        SocketException,
        TlsException,
        TlsProtocolVersion;
import 'package:cryptography/cryptography.dart';
import 'package:core_app/platform/catalog_link.dart';
import 'package:core_app/platform/trusted_vault.dart';
import 'package:flutter_test/flutter_test.dart';

TrustedVault _vault([String? testSeed]) {
  final db = <String, String>{'core.lan.identity.2': ?testSeed};
  return TrustedVault((key) async => db[key], (key, value) async {
    if (value == null) {
      db.remove(key);
    } else {
      db[key] = value;
    }
  });
}

List<Access> _grants(TrustedVault vault) => [
  for (final peer in vault.peers) (pairing: peer.pairing, items: peer.items),
];

final _refused = throwsA(
  anyOf(isA<StateError>(), isA<SocketException>(), isA<TlsException>()),
);

// Real loopback TLS and signed messages. Only the vault and target effects
// are simulated. No external interfaces, files, packages or accounts.
class _Pair {
  final testSeed = nonce();
  late final controller = _vault(testSeed);
  final receiver = _vault();
  late final DeviceKeys phone, pc;
  late final Pairing peer;
  late final TrustedTransport client, host;
  late final Endpoint endpoint;
  final grants = Permission.values.toSet();
  final effects = <Permission>[];
  final reviews = <Offer>[];
  final selected = <Offer>[];
  int reads = 0, resolutions = 0;
  String? installed = '0.5.0';
  String binding = 'verified-local-release';
  bool leakOtherItem = false;
  Future<bool> Function() decide = () async => true;

  Future<void> start({Duration lifetime = const Duration(seconds: 20)}) async {
    phone = await controller.open();
    pc = await receiver.open();
    addTearDown(controller.close);
    addTearDown(receiver.close);
    peer = (await controller.remember(pc.code, 'Laptop', {}, {})).pairing;
    await receiver.remember(phone.code, 'Phone', grants, {Item.shadow});
    client = TrustedTransport(
      phone,
      loopback: true,
      access: () => _grants(controller),
      inventory: (_, _, _) async => throw StateError('Controller only'),
      resolve: (_, _, _) async => throw StateError('Controller only'),
    );
    addTearDown(client.stop);
    host = TrustedTransport(
      pc,
      loopback: true,
      lifetime: lifetime,
      access: () => _grants(receiver),
      inventory: (pair, items, live) async {
        require(live() && pair.remote == phone.code);
        require(items.length == 1 && items.contains(Item.shadow));
        reads++;
        return (
          system: System.windows,
          apps: <SharedApp>[
            (item: Item.shadow, version: installed, development: true),
            if (leakOtherItem)
              (item: Item.odd, version: '1.0.0', development: false),
          ],
        );
      },
      resolve: (pair, item, live) async {
        resolutions++;
        require(live() && item == Item.shadow && pair.remote == phone.code);
        return Target(
          System.windows,
          {item: Permission.values.toSet()},
          (i) async => Snapshot(
            binding,
            installed: installed,
            upgrade: '0.5.1',
            launchable: installed != null,
          ),
          (action, i, snapshot, valid) async {
            require(live() && await valid() && i == item);
            effects.add(action);
            return action == Permission.launch
                ? Receipt.launchRequested
                : Receipt.queued;
          },
          (id, action, i, version) async {
            require(id == phone.code && i == item);
            reviews.add((action: action, item: i, version: version));
            return decide();
          },
        );
      },
    );
    addTearDown(host.stop);
    final ip = InternetAddress.loopbackIPv4;
    endpoint = (ip: ip, port: await host.listen(ip));
  }

  Future<Receipt> request(
    Permission action, {
    System system = System.windows,
    bool development = true,
  }) => client.request(
    peer,
    endpoint,
    Item.shadow,
    (system, dev, offers) async {
      selected.addAll(offers);
      return offers.singleWhere((o) => o.action == action);
    },
    expectedSystem: system,
    expectedDevelopment: development,
  );
}

// Independent synthetic client for negative hello cases. This helper cannot
// connect to a non-loopback endpoint or issue any operation except inventory.
enum _Trial { baseline, replay, wrongSigner, oldDomain }

class _Hello {
  _Hello(this.pair);
  final _Pair pair;
  final clientNonce = nonce();
  final challenges = <String>{};
  late List<String> firstFrame;

  Future<bool> inventory(_Trial trial) async {
    final endpoint = pair.endpoint;
    require(endpoint.ip == InternetAddress.loopbackIPv4);
    final socket = await SecureSocket.connect(
      InternetAddress.loopbackIPv4,
      endpoint.port,
      context: SecurityContext()
        ..minimumTlsProtocolVersion = TlsProtocolVersion.tls1_3,
      onBadCertificate: (_) => true, // Verify this test host's proof below.
      timeout: const Duration(seconds: 4),
    );
    final stream = StreamIterator<List<int>>(socket);
    Future<void> send(List<String> frame) async {
      final bytes = utf8.encode(jsonEncode(frame));
      require(bytes.length <= 2048);
      socket.add([bytes.length >> 8, bytes.length & 255, ...bytes]);
      await socket.flush();
    }

    Future<List?> read() async {
      final bytes = <int>[];
      while (await stream.moveNext().timeout(const Duration(seconds: 4))) {
        bytes.addAll(stream.current);
        require(bytes.length <= 2050);
        if (bytes.length < 2) continue;
        final n = bytes[0] * 256 + bytes[1];
        if (bytes.length == n + 2) {
          return jsonDecode(utf8.decode(bytes.sublist(2))) as List;
        }
      }
      require(bytes.isEmpty);
      return null;
    }

    try {
      const hello = 'Core.Devices.Connect.2';
      await send([hello, clientNonce]);
      final challenge = (await read())!;
      final serverNonce = challenge[0] as String;
      require(validCode(serverNonce) && challenges.add(serverNonce));
      final server = pair.pc.code;
      final proof = [
        hello,
        server,
        pin(socket.peerCertificate!.der),
        clientNonce,
        serverNonce,
      ];
      require(
        await Ed25519().verify(
          utf8.encode(jsonEncode(proof)),
          signature: Signature(
            base64.decode(challenge[1]),
            publicKey: SimplePublicKey(
              base64Url.decode(server.substring(44)),
              type: KeyPairType.ed25519,
            ),
          ),
        ),
      );
      if (trial == _Trial.replay) {
        await send(firstFrame);
      } else {
        final body = jsonEncode([
          trial == _Trial.oldDomain ? 'Core.Devices.1' : 'Core.Devices.2',
          'hello',
          pair.phone.code,
          server,
          [serverNonce, clientNonce, 'inventory'],
        ]);
        final key = trial == _Trial.wrongSigner
            ? await Ed25519().newKeyPair()
            : await Ed25519().newKeyPairFromSeed(
                base64Url.decode(pair.testSeed),
              );
        final signature = await Ed25519().sign(utf8.encode(body), keyPair: key);
        final frame = [body, base64.encode(signature.bytes)];
        if (trial == _Trial.baseline) firstFrame = frame;
        await send(frame);
      }
      try {
        final result = await read();
        if (result == null) return false;
        require((jsonDecode(result.first) as List)[1] == 'inventory');
        return true;
      } on SocketException {
        return false;
      } on TlsException {
        return false;
      }
    } finally {
      socket.destroy();
      await stream.cancel();
    }
  }
}

void main() {
  test(
    'Fresh proof succeeds, replay, wrong signer and v1 domain disclose nothing',
    () async {
      final pair = _Pair();
      await pair.start();
      final client = _Hello(pair);
      expect(await client.inventory(_Trial.baseline), isTrue);
      expect(pair.reads, 1);
      for (final invalid in [
        _Trial.replay,
        _Trial.wrongSigner,
        _Trial.oldDomain,
      ]) {
        expect(await client.inventory(invalid), isFalse, reason: invalid.name);
        expect(pair.reads, 1);
        expect(pair.resolutions, 0);
      }
      expect(await pair.client.probe(pair.endpoint), same(pair.peer));
      expect(pair.effects, isEmpty);
    },
  );

  test(
    'Status-only access returns the selected item without resolving any action',
    () async {
      final pair = _Pair()..grants.removeWhere((p) => p != Permission.status);
      await pair.start();
      expect(await pair.client.probe(pair.endpoint), same(pair.peer));
      expect(pair.reads, 0);
      final status = await pair.client.list(pair.peer, pair.endpoint);
      expect(status.system, System.windows);
      expect(status.canRequest, isFalse);
      expect(status.apps.single, (
        item: Item.shadow,
        version: '0.5.0',
        development: true,
      ));
      await expectLater(pair.request(Permission.update), _refused);
      expect(pair.reads, 1);
      expect(pair.resolutions, 0);
      expect(pair.reviews, isEmpty);
      expect(pair.effects, isEmpty);
    },
  );

  test('Unshared inventory, project and action all fail closed', () async {
    final pair = _Pair()..grants.remove(Permission.launch);
    await pair.start();
    pair.leakOtherItem = true;
    await expectLater(pair.client.list(pair.peer, pair.endpoint), _refused);
    await expectLater(
      pair.client.request(
        pair.peer,
        pair.endpoint,
        Item.odd,
        (_, _, _) async => null,
      ),
      _refused,
    );
    expect(pair.resolutions, 0);
    await expectLater(pair.request(Permission.launch), _refused);
    expect(
      pair.selected.map((o) => o.action),
      unorderedEquals([Permission.update, Permission.status]),
    );
    expect(pair.reviews, isEmpty);
    expect(pair.effects, isEmpty);
  });

  test(
    'An unexpected platform or channel cannot present a selectable action',
    () async {
      final pair = _Pair();
      await pair.start();
      await expectLater(
        pair.request(Permission.launch, system: System.linux),
        _refused,
      );
      await expectLater(
        pair.request(Permission.launch, development: false),
        _refused,
      );
      expect(pair.selected, isEmpty);
      expect(pair.reviews, isEmpty);
      expect(pair.effects, isEmpty);
    },
  );

  test(
    'Launch is denied or approved locally for this exact installed version',
    () async {
      final pair = _Pair();
      await pair.start();
      pair.decide = () async => false;
      expect(await pair.request(Permission.launch), Receipt.declined);
      expect(pair.effects, isEmpty);
      pair.decide = () async => true;
      expect(await pair.request(Permission.launch), Receipt.launchRequested);
      expect(
        pair.reviews,
        List.filled(2, (
          action: Permission.launch,
          item: Item.shadow,
          version: '0.5.0',
        )),
      );
      expect(pair.effects, [Permission.launch]);
      expect(pair.peer.pending, isNull);
    },
  );

  for (final op in [Permission.install, Permission.update]) {
    test(
      '$op remains pending until exact inventory confirmation without a retry',
      () async {
        final pair = _Pair();
        if (op == Permission.install) pair.installed = null;
        await pair.start();
        expect(await pair.request(op), Receipt.queued);
        expect(pair.reviews.single, (
          action: op,
          item: Item.shadow,
          version: '0.5.1',
        ));
        final pending = pair.peer.pending;
        expect(pending?.offer, pair.reviews.single);
        expect(() => pair.request(op), throwsStateError);
        await pair.client.list(pair.peer, pair.endpoint);
        expect(pair.peer.pending, same(pending));
        pair.installed = '0.5.1';
        await pair.client.list(pair.peer, pair.endpoint);
        expect(pair.peer.pending, isNull);
        expect(pair.effects, [op]);
      },
    );
  }

  test('A different local release after consent never dispatches', () async {
    final pair = _Pair();
    await pair.start();
    pair.decide = () async {
      pair.binding = 'replacement-digest';
      return true;
    };
    await expectLater(pair.request(Permission.update), _refused);
    expect(pair.reviews, hasLength(1));
    expect(pair.effects, isEmpty);
    expect(pair.peer.pending, isNotNull);
  });

  for (final revoke in [true, false]) {
    final reason = revoke ? 'revocation' : 'transport expiry';
    test('Late local approval is inert after $reason', () async {
      final pair = _Pair();
      await pair.start(lifetime: Duration(seconds: revoke ? 10 : 2));
      final waiting = Completer<void>();
      final decision = Completer<bool>();
      pair.decide = () {
        waiting.complete();
        return decision.future;
      };
      final refused = expectLater(pair.request(Permission.launch), _refused);
      await waiting.future.timeout(const Duration(seconds: 6));
      if (revoke) await pair.receiver.forget(pair.phone.code);
      await refused.timeout(const Duration(seconds: 6));
      decision.complete(true);
      if (revoke) {
        await expectLater(pair.client.probe(pair.endpoint), _refused);
        expect(pair.receiver.peers, isEmpty);
      } else {
        expect(await pair.client.probe(pair.endpoint), same(pair.peer));
        expect(pair.receiver.peers, hasLength(1));
      }
      expect(pair.reviews, hasLength(1));
      expect(pair.effects, isEmpty);
    });
  }
}
