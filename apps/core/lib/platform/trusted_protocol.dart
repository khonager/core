part of 'catalog_link.dart';

String _persistentCode(String pub) =>
    pin(utf8.encode('Core.Devices.2\n$pub')) + pub;
bool trustedCode(String code) =>
    codeOK(code) && code == _persistentCode(code.substring(44));

Future<String> _sign(DeviceKeys key, List transcript) async => base64.encode(
  (await Ed25519().sign(
    utf8.encode(jsonEncode(transcript)),
    keyPair: key._signer,
  )).bytes,
);

Future<bool> _proof(String code, List transcript, String sig) async {
  require(trustedCode(code) && sig.length == 88);
  return Ed25519().verify(
    utf8.encode(jsonEncode(transcript)),
    signature: Signature(
      base64.decode(sig),
      publicKey: SimplePublicKey(
        base64Url.decode(code.substring(44)),
        type: KeyPairType.ed25519,
      ),
    ),
  );
}

String _observed(SecureSocket socket) {
  final cert = socket.peerCertificate!, now = DateTime.now();
  require(!now.isBefore(cert.startValidity) && now.isBefore(cert.endValidity));
  return pin(cert.der);
}

// Compare both signing keys, both fresh challenges and this TLS certificate.
// An unattended/legacy endpoint cannot issue a durable grant.
Future<({String code, String match})> _trustedExchange(
  DeviceKeys me,
  SecureSocket s,
  bool host,
  bool Function() live,
) async {
  const tag = 'Core.Devices.Pair.2';
  final mine = [tag, me.code, nonce()];
  final reader = _Reader(s);
  if (host) await _write(s, mine);
  final remote = await reader.next().timeout(const Duration(seconds: 6));
  require(
    live() &&
        remote is List &&
        remote.length == 3 &&
        remote[0] == tag &&
        remote[1] is String &&
        trustedCode(remote[1]) &&
        remote[1] != me.code &&
        validCode(remote[2]),
  );
  if (!host) await _write(s, mine);
  final transcript = [
    tag,
    host ? me._tlsPin : _observed(s),
    host ? mine : remote,
    host ? remote : mine,
  ];
  final localSignature = await _sign(me, [host, ...transcript]);
  if (host) await _write(s, localSignature);
  final signature = await reader.next().timeout(const Duration(seconds: 6));
  require(
    live() &&
        signature is String &&
        await _proof(remote[1], [!host, ...transcript], signature),
  );
  if (!host) await _write(s, localSignature);
  final hash = sha256
      .convert(utf8.encode(jsonEncode(transcript)))
      .toString()
      .toUpperCase();
  await s.close().timeout(const Duration(seconds: 2));
  require(live());
  return (
    code: remote[1] as String,
    match: [for (int i = 0; i < 20; i += 4) hash.substring(i, i + 4)].join(' '),
  );
}

typedef SharedApp = ({Item item, String? version, bool development});
typedef VisibleInventory = ({
  System system,
  List<SharedApp> apps,
  bool canRequest,
});
typedef SharedList = ({System system, List<SharedApp> apps});
typedef Endpoint = ({InternetAddress ip, int port});
typedef Access = ({Pairing pairing, Set<Item> items});
typedef SelectAction = Future<Offer?> Function(System, bool, List<Offer>);

// Match the existing native adapters, never infer capabilities from enum membership.
bool _supports(System system, Item item) => switch (system) {
  System.android => const {
    Item.tipstroke,
    Item.originguessr,
    Item.glowferry,
  }.contains(item),
  System.linux => const {
    Item.elemental,
    Item.shadow,
    Item.odd,
    Item.currents,
  }.contains(item),
  System.windows => const {Item.odd, Item.shadow}.contains(item),
};

List<SharedApp> _apps(List rows) {
  require(rows.length <= Item.values.length);
  final seen = <Item>{};
  return List.unmodifiable(
    rows.map<SharedApp>((r) {
      require(r is List && r.length == 3 && _version(r[1]) && r[2] is bool);
      final item = Item.values.byName(r[0]);
      require(seen.add(item));
      return (item: item, version: r[1] as String?, development: r[2] as bool);
    }),
  );
}

const _hello = 'Core.Devices.Connect.2';
const _wait = Duration(seconds: 5);

/// UDP endpoints are untrusted hints. Before revealing the initiator's
/// identity, the responder must prove its pin against the observed TLS leaf.
/// Presence checks cannot execute, request or repeat a catalog operation.
class TrustedTransport {
  final DeviceKeys keys;
  final bool loopback;
  final Duration lifetime;
  final List<Access> Function() access;
  final Future<SharedList> Function(Pairing, Set<Item>, bool Function())
  inventory;
  final Future<Target> Function(Pairing, Item, bool Function()) resolve;
  final Set<Socket> _sockets = {};
  final Set<Link> _links = {};
  ServerSocket? _server;
  bool _closed = false, _processing = false;
  bool get active => !_closed;
  bool _allowed(InternetAddress ip) => loopback ? ip.isLoopback : lan(ip);
  TrustedTransport(
    this.keys, {
    required this.access,
    required this.inventory,
    required this.resolve,
    this.loopback = false,
    this.lifetime = const Duration(minutes: 5),
  }) {
    require(
      keys.durable &&
          lifetime > Duration.zero &&
          lifetime <= const Duration(minutes: 5),
    );
  }
  void stop() {
    _closed = true;
    _server?.close();
    for (final link in _links.toList()) {
      link.stop();
    }
    for (final socket in _sockets.toList()) {
      socket.destroy();
    }
    _sockets.clear();
  }

  Future<int> listen(InternetAddress ip) async {
    require(_allowed(ip) && active && _server == null);
    final server = await ServerSocket.bind(ip, 0, backlog: 4);
    if (!active) {
      await server.close();
      throw StateError('Stopped');
    }
    _server = server;
    final ctx = keys._context();
    final clock = Stopwatch()..start();
    int count = 0;
    server.listen(
      (tcp) {
        if (clock.elapsedMilliseconds > 1000) {
          clock.reset();
          count = 0;
        }
        if (!active ||
            !_allowed(tcp.remoteAddress) ||
            _sockets.length >= 6 ||
            ++count > 8) {
          tcp.destroy();
          return;
        }
        unawaited(_accept(tcp, ctx));
      },
      onError: (Object e) {
        stop();
      },
      onDone: stop,
    );
    return server.port;
  }

  void _attach(Link link) {
    require(identical(link.peer.keys, keys) && active);
    _links.add(link);
  }

  Future<void> _accept(Socket tcp, SecurityContext ctx) async {
    _sockets.add(tcp);
    SecureSocket? tls;
    Link? session;
    bool acquired = false;
    final timer = Timer(lifetime, () {
      session?.stop();
      (tls ?? tcp).destroy();
    });
    try {
      final s = tls = await SecureSocket.secureServer(tcp, ctx).timeout(_wait);
      _sockets.remove(tcp);
      _sockets.add(s);
      require(active && timer.isActive);
      final reader = _Reader(s);
      final init = await reader.next().timeout(_wait);
      require(
        init is List &&
            init.length == 2 &&
            init[0] == _hello &&
            validCode(init[1]),
      );
      final c = init[1] as String, n = nonce();
      await _write(s, [
        n,
        await _sign(keys, [_hello, keys.code, keys._tlsPin, c, n]),
      ]);
      final frame = await reader.next().timeout(_wait);
      require(
        active &&
            frame is List &&
            frame.length == 2 &&
            frame[0] is String &&
            frame[1] is String,
      );
      // Look up only; use no request fields before Ed25519 verification.
      final raw = jsonDecode(frame[0]);
      require(
        raw is List &&
            raw.length == 5 &&
            raw[0] == 'Core.Devices.2' &&
            raw[1] == 'hello',
      );
      final grant = access().singleWhere((p) => p.pairing.remote == raw[2]);
      final pair = grant.pairing;
      final link = session = Link(pair, loopback: loopback);
      _attach(link);
      link._socket = s;
      await link._start(
        s.remoteAddress,
        probe: raw[4] is List && raw[4].length == 3 && raw[4][2] == 'presence',
      );
      final hello = await link._verify(frame, 'hello');
      require(
        hello.length == 3 &&
            hello[0] == n &&
            hello[1] == c &&
            hello[2] is String,
      );
      final rights = await pair.permissions();
      require(
        rights.contains(Permission.status) &&
            grant.items.isNotEmpty &&
            await link._valid(),
      );
      final op = hello[2] as String;
      bool live() => active && !link._stopped;
      if (op == 'presence') {
        await link._send('presence', [n, c]);
      } else {
        require(!_processing);
        _processing = acquired = true;
        if (op == 'inventory') {
          final data = await inventory(
            pair,
            grant.items,
            live,
          ).timeout(const Duration(seconds: 20));
          final rows = [
            for (final a in data.apps) [a.item.name, a.version, a.development],
          ];
          require(
            _apps(rows).every(
              (a) =>
                  grant.items.contains(a.item) &&
                  _supports(data.system, a.item),
            ),
          );
          await link._send('inventory', [
            n,
            c,
            data.system.name,
            rows,
            rights.any((p) => p != Permission.status),
          ]);
          await pair.audit('shared approved inventory');
        } else {
          final item = Item.values.byName(op);
          require(
            grant.items.contains(item) &&
                rights.any((p) => p != Permission.status),
          );
          final target = await resolve(
            pair,
            item,
            live,
          ).timeout(const Duration(seconds: 25));
          require(
            target.supported.length == 1 &&
                target.supported.containsKey(item) &&
                await link._valid(),
          );
          require(_supports(target.system, item));
          link._age.start();
          await link._offer(s, reader, n, c, target);
          return;
        }
      }
      await s.close().timeout(_wait);
    } catch (_) {
      // Connection refusal is local. Do not leak labels, inventory or errors.
    } finally {
      if (acquired) _processing = false;
      timer.cancel();
      session?.stop();
      _links.remove(session);
      (tls ?? tcp).destroy();
      _sockets.remove(tcp);
      _sockets.remove(tls);
    }
  }

  Future<T> _connect<T>(
    Endpoint endpoint,
    List<Pairing> pairs,
    String op,
    Future<T> Function(Link, _Reader, String, String) finish,
  ) async {
    require(
      active &&
          _allowed(endpoint.ip) &&
          endpoint.port >= 1024 &&
          endpoint.port <= 65535 &&
          pairs.isNotEmpty &&
          pairs.length <= 8 &&
          _sockets.length < 8,
    );
    SecureSocket? tls;
    Link? session;
    final timer = Timer(lifetime, () {
      session?.stop();
      tls?.destroy();
    });
    try {
      final s = tls = await SecureSocket.connect(
        endpoint.ip,
        endpoint.port,
        context: SecurityContext()
          ..minimumTlsProtocolVersion = TlsProtocolVersion.tls1_3,
        onBadCertificate: (_) => true,
        timeout: _wait,
      );
      _sockets.add(s);
      require(active && timer.isActive);
      final cert = _observed(s), c = nonce();
      final reader = _Reader(s);
      await _write(s, [_hello, c]);
      final proof = await reader.next().timeout(_wait);
      require(
        proof is List &&
            proof.length == 2 &&
            validCode(proof[0]) &&
            proof[1] is String,
      );
      final n = proof[0] as String;
      Pairing? found;
      for (final p in pairs) {
        if (await _proof(p.remote, [_hello, p.remote, cert, c, n], proof[1])) {
          found = p;
          break;
        }
      }
      require(found != null && timer.isActive && active);
      final link = session = Link(found!, loopback: loopback);
      _attach(link);
      link._socket = s;
      await link._start(endpoint.ip, probe: op == 'presence');
      await link._send('hello', [n, c, op]);
      return await finish(link, reader, n, c);
    } finally {
      timer.cancel();
      session?.stop();
      _links.remove(session);
      tls?.destroy();
      _sockets.remove(tls);
    }
  }

  Future<Pairing> probe(Endpoint address) => _connect(
    address,
    [for (final a in access()) a.pairing],
    'presence',
    (link, r, n, c) async {
      final reply = await link._get(r, 'presence', 5);
      require(reply.length == 2 && reply[0] == n && reply[1] == c);
      return link.peer;
    },
  );
  Future<VisibleInventory> list(Pairing peer, Endpoint address) =>
      _connect(address, [peer], 'inventory', (link, r, n, c) async {
        final reply = await link._get(r, 'inventory', 25);
        require(
          reply.length == 5 &&
              reply[0] == n &&
              reply[1] == c &&
              reply[3] is List &&
              reply[4] is bool,
        );
        final apps = _apps(reply[3]);
        final system = System.values.byName(reply[2]);
        require(apps.every((a) => _supports(system, a.item)));
        final pending = peer.pending;
        if (pending != null &&
            pending.system == system &&
            pending._revision == link._revision &&
            apps.any(
              (a) =>
                  a.item == pending.offer.item &&
                  a.development == pending.development &&
                  a.version == pending.offer.version,
            )) {
          peer._pending = null;
        }
        return (system: system, apps: apps, canRequest: reply[4] as bool);
      });
  Future<Receipt> request(
    Pairing peer,
    Endpoint address,
    Item item,
    SelectAction choose, {
    System? expectedSystem,
    bool? expectedDevelopment,
  }) {
    require(peer.pending == null);
    return _connect(
      address,
      [peer],
      item.name,
      (link, r, n, c) => link._choose(r, n, c, (system, dev, offers) {
        require(
          _supports(system, item) &&
              (expectedSystem == null || system == expectedSystem) &&
              (expectedDevelopment == null || dev == expectedDevelopment) &&
              offers.isNotEmpty &&
              offers.length <= 4 &&
              offers.every((o) => o.item == item) &&
              offers.map((o) => o.action).toSet().length == offers.length,
        );
        return choose(system, dev, offers);
      }),
    );
  }
}
