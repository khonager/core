import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:core_app/platform/local_certificate.dart';

part 'trusted_protocol.dart';

String pin(List<int> der) => base64Url.encode(sha256.convert(der).bytes);
bool validCode(String s) {
  try {
    return s.length == 44 &&
        base64Url.decode(s).length == 32 &&
        base64Url.encode(base64Url.decode(s)) == s;
  } catch (_) {
    return false;
  }
}

bool lan(InternetAddress ip) {
  final b = ip.rawAddress;
  return b.length == 4 &&
      (b[0] == 10 ||
          b[0] == 172 && b[1] >= 16 && b[1] < 32 ||
          b[0] == 192 && b[1] == 168);
}

Future<void> _write(SecureSocket s, Object o) async {
  final b = utf8.encode(jsonEncode(o));
  if (b.length > 2048) throw const FormatException();
  s.add([b.length >> 8, b.length & 255, ...b]);
  await s.flush().timeout(const Duration(seconds: 3));
}

class _Reader {
  _Reader(SecureSocket s) : it = StreamIterator(s);
  final StreamIterator<List<int>> it;
  Future<dynamic> next() async {
    final b = <int>[];
    while (await it.moveNext()) {
      if (b.length + it.current.length > 2050) throw const FormatException();
      b.addAll(it.current);
      if (b.length < 2) continue;
      final n = b[0] * 256 + b[1];
      if (n == 0 || n > 2048 || b.length > n + 2) throw const FormatException();
      if (b.length == n + 2) return jsonDecode(utf8.decode(b.sublist(2)));
    }
    throw StateError('Peer disconnected');
  }
}

void require(bool ok) {
  if (!ok) throw StateError('Request refused');
}

String nonce() {
  final rng = Random.secure();
  return base64Url.encode(List.generate(32, (_) => rng.nextInt(256)));
}

bool codeOK(String s) =>
    s.length == 88 &&
    validCode(s.substring(0, 44)) &&
    validCode(s.substring(44));

enum System { android, linux, windows }

enum Permission { status, install, update, launch }

enum Item {
  gram,
  majika,
  typesync,
  trans,
  unai,
  tipstroke,
  elemental,
  shadow,
  odd,
  currents,
  glowferry,
  originguessr,
  pocket,
}

enum Receipt {
  online,
  declined,
  queued,
  confirmOnTarget,
  launchRequested,
  failed,
}

typedef Read = Future<String?> Function(String);
typedef Save = Future<void> Function(String, String?);

class DeviceKeys {
  final String _cert, _key, code;
  final SimpleKeyPair _signer;
  final bool durable;
  DeviceKeys._(
    this._cert,
    this._key,
    this._signer,
    this.code, {
    this.durable = false,
  });

  // A durable signing key authenticates each fresh in-memory TLS certificate.
  // The private key is never exported outside the secure-storage callback.
  static Future<DeviceKeys> load(Read read, Save save) async {
    const slot = 'core.lan.identity.2';
    final existing = await read(slot);
    final seed = existing ?? nonce();
    require(validCode(seed));
    if (existing == null) {
      await save(slot, seed);
      require(await read(slot) == seed);
    }
    final signer = await Ed25519().newKeyPairFromSeed(base64Url.decode(seed));
    final pub = base64Url.encode((await signer.extractPublicKey()).bytes);
    final cert = newLocalCertificate();
    return DeviceKeys._(
      cert.certificate,
      cert.privateKey,
      signer,
      _persistentCode(pub),
      durable: true,
    );
  }

  String get _tlsPin =>
      pin(base64.decode(_cert.split('-----')[2].replaceAll(RegExp(r'\s'), '')));

  /// Fresh on every enable, with no vault, file or serialized private seed.
  static Future<DeviceKeys> ephemeral() async {
    final pair = newLocalCertificate();
    final key = await Ed25519().newKeyPair();
    final code =
        pin(
          base64.decode(
            pair.certificate.split('-----')[2].replaceAll(RegExp(r'\s'), ''),
          ),
        ) +
        base64Url.encode((await key.extractPublicKey()).bytes);
    return DeviceKeys._(pair.certificate, pair.privateKey, key, code);
  }

  SecurityContext _context() => SecurityContext()
    ..minimumTlsProtocolVersion = TlsProtocolVersion.tls1_3
    ..useCertificateChainBytes(utf8.encode(_cert))
    ..usePrivateKeyBytes(utf8.encode(_key));
}

class Pairing {
  final DeviceKeys keys;
  final String remote;
  final Read read;
  final Save save;
  final Set<Link> _live = {};
  bool _blocked = false;
  PendingInstall? _pending;
  PendingInstall? get pending => _pending;

  // Forget the local observation only. No network command or remote cancellation.
  void dismissPending() {
    require(_live.every((l) => l._probe));
    _pending = null;
  }

  Pairing(this.keys, this.remote, this.read, this.save) {
    require(
      codeOK(remote) &&
          remote != keys.code &&
          keys.durable == trustedCode(remote),
    );
  }
  String get _id => 'core.lan.grant.1.${pin(utf8.encode(keys.code + remote))}';
  Future<Set<Permission>> permissions() async =>
      (jsonDecode(await _grant()) as List)
          .skip(1)
          .cast<String>()
          .map(Permission.values.byName)
          .toSet();
  Future<List> history() async => jsonDecode(await read('$_id.audit') ?? '[]');
  Future<void> audit(String event) async {
    final name = '$_id.audit';
    final entries = (jsonDecode(await read(name) ?? '[]') as List);
    await save(
      name,
      jsonEncode([
        [DateTime.now().toUtc().toIso8601String(), event],
        ...entries.take(31),
      ]),
    );
  }

  Future<void> enable(
    Set<Permission> grants,
    Future<bool> Function(String own, String other, Set<Permission> rights)
    compare,
  ) async {
    final rights = Set<Permission>.unmodifiable(grants);
    require(await compare(keys.code, remote, rights));
    await disable();
    final s = jsonEncode([nonce(), for (final p in rights) p.name]);
    await save(_id, s);
    require(await read(_id) == s);
    _blocked = false;
    await audit('enabled');
  }

  void disconnect() {
    for (final link in _live.toList()) {
      link.stop();
    }
  }

  Future<void> disable() async {
    _blocked = true;
    _pending = null;
    disconnect();
    await save(_id, null);
    require(await read(_id) == null);
    await audit('revoked');
  }

  Future<String> _grant() async {
    final s = await read(_id);
    require(!_blocked && s != null);
    return s!;
  }
}

bool _version(String? v) =>
    v == null ||
    RegExp(
      r'^\d{1,9}\.\d{1,9}\.\d{1,9}((-dev|\+p2|\+fx)\.\d{1,10})?$',
    ).hasMatch(v);

class Snapshot {
  final String? installed, upgrade;
  // Opaque local identity includes the installed package identity, channel and
  // verified release digest. Never sent. upgrade must already exclude downgrades.
  final String binding;
  final bool launchable;
  Snapshot(
    this.binding, {
    this.installed,
    this.upgrade,
    this.launchable = false,
  }) {
    require(binding.isNotEmpty && _version(installed) && _version(upgrade));
  }
}

typedef Inspect = Future<Snapshot> Function(Item);
typedef Execute =
    Future<Receipt> Function(
      Permission,
      Item,
      Snapshot,
      Future<bool> Function(),
    );
typedef Confirm = Future<bool> Function(String, Permission, Item, String?);

class Target {
  final System system;
  final Map<Item, Set<Permission>> supported;
  final Inspect inspect;
  final Execute execute;
  final Confirm approve;
  final bool development;
  Target(
    this.system,
    this.supported,
    this.inspect,
    this.execute,
    this.approve, {
    this.development = true,
  });
}

typedef Offer = ({Permission action, Item item, String? version});
List _row(Offer o) => [o.action.name, o.item.name, o.version];
Offer _parse(List a) {
  require(a.length == 3 && _version(a[2]));
  final p = Permission.values.byName(a[0]);
  require(a[2] != null || p == Permission.status);
  return (action: p, item: Item.values.byName(a[1]), version: a[2] as String?);
}

/// One local, in-memory observation per grant. Never a retryable command.
class PendingInstall {
  PendingInstall._(this._revision, this.system, this.development, this.offer);
  final String _revision;
  final System system;
  final bool development;
  final Offer offer;
}

class Link {
  final Pairing peer;
  final bool loopback;
  Link(this.peer, {this.loopback = false});
  SecureSocket? _socket;
  SecureServerSocket? _listener;
  bool _used = false, _stopped = false;
  bool _transferAttempted = false;
  bool get transferAttempted => _transferAttempted;
  Timer? _timer;
  String? _revision;
  final _age = Stopwatch();
  bool _private(InternetAddress address) =>
      loopback ? address.isLoopback : lan(address);
  bool _probe = false;
  Future<void> _start(InternetAddress address, {bool probe = false}) async {
    _probe = probe;
    require(
      !_used &&
          !_stopped &&
          _private(address) &&
          (probe || peer._live.every((l) => l._probe)),
    );
    _used = true;
    peer._live.add(this);
    _timer = Timer(const Duration(minutes: 5), stop);
    _revision = await peer._grant();
    require(!_stopped);
  }

  Future<bool> _valid() async {
    try {
      return !_stopped && await peer._grant() == _revision && !_stopped;
    } catch (_) {
      return false;
    }
  }

  void stop() {
    _stopped = true;
    _socket?.destroy();
    _listener?.close();
    _timer?.cancel();
    peer._live.remove(this);
  }

  String get _domain => peer.keys.durable ? 'Core.Devices.2' : 'Core.Devices.1';
  Future<void> _send(String stage, List body) async {
    final raw = jsonEncode([_domain, stage, peer.keys.code, peer.remote, body]);
    final sig = await Ed25519().sign(
      utf8.encode(raw),
      keyPair: peer.keys._signer,
    );
    require(await _valid());
    await _write(_socket!, [raw, base64.encode(sig.bytes)]);
  }

  Future<List> _get(_Reader reader, String stage, [int seconds = 8]) async {
    final frame = await reader.next().timeout(Duration(seconds: seconds));
    require(
      frame is List &&
          frame.length == 2 &&
          frame[0] is String &&
          frame[1] is String,
    );
    return _verify(frame, stage);
  }

  Future<List> _verify(dynamic frame, String stage) async {
    final key = SimplePublicKey(
      base64Url.decode(peer.remote.substring(44)),
      type: KeyPairType.ed25519,
    );
    require(
      await Ed25519().verify(
        utf8.encode(frame[0]),
        signature: Signature(base64.decode(frame[1]), publicKey: key),
      ),
    );
    final a = jsonDecode(frame[0]);
    require(
      a is List &&
          a.length == 5 &&
          a[0] == _domain &&
          a[1] == stage &&
          a[2] == peer.remote &&
          a[3] == peer.keys.code &&
          a[4] is List &&
          await _valid(),
    );
    return a[4];
  }

  /// Read only the originally requested item on this same authenticated grant.
  /// A matching version is an observation, not proof that our request installed it.
  Future<String?> checkPending(InternetAddress ip, int port) async {
    final pending = peer.pending!;
    String? observed;
    final reply = await _request(ip, port, (system, dev, offers) async {
      require(
        _revision == pending._revision &&
            identical(pending, peer.pending) &&
            system == pending.system &&
            dev == pending.development &&
            offers.length <= 4 &&
            offers.every((o) => o.item == pending.offer.item),
      );
      final status = offers.where((o) => o.action == Permission.status).single;
      observed = status.version;
      return status;
    });
    require(reply == Receipt.online && identical(pending, peer.pending));
    if (observed == pending.offer.version) peer.dismissPending();
    return observed;
  }

  Future<Receipt> request(
    InternetAddress ip,
    int port,
    Future<Offer?> Function(System, bool, List<Offer>) choose,
  ) async {
    require(peer.pending == null);
    return _request(ip, port, choose);
  }

  Future<Receipt> _request(
    InternetAddress ip,
    int port,
    Future<Offer?> Function(System, bool, List<Offer>) choose,
  ) async {
    try {
      require(!peer.keys.durable);
      await _start(ip);
      require(port >= 1024 && port <= 65535);
      final fingerprint = peer.remote.substring(0, 44);
      final s = _socket = await SecureSocket.connect(
        ip,
        port,
        context: SecurityContext()
          ..minimumTlsProtocolVersion = TlsProtocolVersion.tls1_3,
        onBadCertificate: (c) => pin(c.der) == fingerprint,
        timeout: const Duration(seconds: 6),
      );
      final cert = s.peerCertificate!, now = DateTime.now();
      require(
        pin(cert.der) == fingerprint &&
            !now.isBefore(cert.startValidity) &&
            now.isBefore(cert.endValidity) &&
            await _valid(),
      );
      final reader = _Reader(s);
      final n = await reader.next().timeout(const Duration(seconds: 6));
      require(n is String && validCode(n));
      final c = nonce();
      await _send('hello', [n, c]);
      return await _choose(reader, n, c, choose);
    } finally {
      stop();
    }
  }

  Future<Receipt> _choose(
    _Reader reader,
    String n,
    String c,
    Future<Offer?> Function(System, bool, List<Offer>) choose,
  ) async {
    final menu = await _get(reader, 'menu', peer.keys.durable ? 50 : 25);
    require(
      menu.length == 5 &&
          menu[4] is bool &&
          menu[0] == n &&
          menu[1] == c &&
          menu[3] is List &&
          menu[3].length <= 10,
    );
    final options = List<Offer>.unmodifiable(
      (menu[3] as List).cast<List>().map(_parse),
    );
    final system = System.values.byName(menu[2]);
    final selection = await choose(
      system,
      menu[4],
      options,
    ).timeout(const Duration(seconds: 35));
    require(selection != null && options.contains(selection));
    await _send('request', [n, c, _row(selection!)]);
    var committed = false;
    var r = await _get(reader, 'result', 60);
    if (r.length == 4 &&
        r[0] == n &&
        r[1] == c &&
        r[2] == 'check' &&
        validCode(r[3])) {
      require(selection.action != Permission.status);
      if (selection.action == Permission.install ||
          selection.action == Permission.update) {
        // The target has approved. A lost commit/reply is ambiguous.
        require(await _valid() && !_stopped && peer.pending == null);
        peer._pending = PendingInstall._(
          _revision!,
          system,
          menu[4],
          selection,
        );
      }
      await _send('commit', [n, c, r[3]]);
      committed = true;
      r = await _get(reader, 'result', 195);
    }
    require(r.length == 4 && r[0] == n && r[1] == c);
    final state = Receipt.values.byName(r[2]);
    require(r[3] == null);
    require(
      state == Receipt.failed ||
          (state == Receipt.declined && !committed) ||
          switch (selection.action) {
            Permission.status => state == Receipt.online,
            Permission.launch => committed && state == Receipt.launchRequested,
            _ =>
              committed &&
                  (state == Receipt.queued || state == Receipt.confirmOnTarget),
          },
    );
    await peer.audit(
      'sent ${selection.action.name} ${selection.item.name} ${state.name}',
    );
    return state;
  }

  Future<void> receive(
    InternetAddress ip,
    Target target,
    void Function(int) ready,
  ) async {
    try {
      require(!peer.keys.durable);
      await _start(ip);
      final server = _listener = await SecureServerSocket.bind(
        ip,
        0,
        peer.keys._context(),
        backlog: 1,
      );
      require(await _valid());
      ready(server.port);
      final s = _socket = await server.first.timeout(
        const Duration(seconds: 60),
      );
      await server.close();
      require(_private(s.remoteAddress) && await _valid());
      _age.start();
      final n = nonce();
      await _write(s, n);
      final reader = _Reader(s);
      final h = await _get(reader, 'hello');
      require(h.length == 2 && h[0] == n && validCode(h[1]));
      final c = h[1];
      await _offer(s, reader, n, c, target);
    } catch (_) {
      stop();
      await peer.audit('interrupted or rejected');
      rethrow;
    } finally {
      stop();
    }
  }

  Future<void> _offer(
    SecureSocket s,
    _Reader reader,
    String n,
    String c,
    Target target,
  ) async {
    final granted = jsonDecode(_revision!) as List;
    final offers = <Offer, Snapshot>{};
    for (final entry in target.supported.entries) {
      final item = entry.key;
      final actions = entry.value
          .where((a) => granted.skip(1).contains(a.name))
          .toList();
      if (actions.isEmpty) continue;
      final snap = await target
          .inspect(item)
          .timeout(const Duration(seconds: 20));
      for (final p in actions) {
        final version = switch (p) {
          Permission.status => snap.installed,
          Permission.launch => snap.launchable ? snap.installed : null,
          Permission.install => snap.installed == null ? snap.upgrade : null,
          Permission.update =>
            snap.installed != null && snap.upgrade != snap.installed
                ? snap.upgrade
                : null,
        };
        if (p == Permission.status || version != null) {
          offers[(action: p, item: item, version: version)] = snap;
        }
      }
    }
    await _send('menu', [
      n,
      c,
      target.system.name,
      offers.keys.map(_row).toList(),
      target.development,
    ]);
    final req = await _get(reader, 'request', 40);
    require(req.length == 3 && req[0] == n && req[1] == c);
    final op = _parse(req[2]);
    final snap = offers[op];
    require(snap != null);
    final label = '${op.action.name} ${op.item.name}';
    await peer.audit('requested $label');
    var state = Receipt.declined;

    if (op.action == Permission.status) {
      // The menu may have been on screen while the local installer finished.
      final now = await target
          .inspect(op.item)
          .timeout(const Duration(seconds: 20));
      require(now.installed == snap!.installed && now.binding == snap.binding);
      state = Receipt.online;
    } else if (await target
        .approve(peer.remote, op.action, op.item, op.version)
        .timeout(const Duration(seconds: 35))) {
      final challenge = nonce();
      await _send('result', [n, c, 'check', challenge]);
      final reply = await _get(reader, 'commit');
      require(
        reply.length == 3 &&
            reply[0] == n &&
            reply[1] == c &&
            reply[2] == challenge,
      );
      final fresh = await target
          .inspect(op.item)
          .timeout(const Duration(seconds: 20));
      require(
        fresh.binding == snap!.binding &&
            fresh.installed == snap.installed &&
            fresh.upgrade == snap.upgrade &&
            fresh.launchable == snap.launchable,
      );
      require(_age.elapsed.inSeconds < 100 && await _valid());
      await peer.audit('approved $label');
      require(await _valid());
      _transferAttempted =
          op.action == Permission.install || op.action == Permission.update;
      state = await target.execute(op.action, op.item, fresh, _valid);
      require(
        state == Receipt.failed ||
            (op.action == Permission.launch
                ? state == Receipt.launchRequested
                : state == Receipt.queued || state == Receipt.confirmOnTarget),
      );
    }
    await peer.audit('$label ${state.name}');
    await _send('result', [n, c, state.name, null]);
    await s.close().timeout(const Duration(seconds: 3));
  }
}

class Exchange {
  final DeviceKeys me;
  final bool loop;
  Exchange(this.me, {this.loop = false});
  SecureServerSocket? server;
  SecureSocket? io;
  bool stopped = false;
  void stop() {
    stopped = true;
    server?.close();
    io?.destroy();
  }

  bool ok(InternetAddress ip) => loop ? ip.isLoopback : lan(ip);
  Future<({String code, String match})> run(
    InternetAddress ip,
    int? port,
    void Function(int) ready,
  ) async {
    final timer = Timer(const Duration(seconds: 65), stop);
    try {
      require(!stopped && ok(ip));
      final SecureSocket s;
      if (port == null) {
        final listener = server = await SecureServerSocket.bind(
          ip,
          0,
          me._context(),
          backlog: 1,
        );
        require(!stopped);
        ready(listener.port);
        s = io = await listener.first.timeout(const Duration(seconds: 60));
        await listener.close();
      } else {
        require(port >= 1024 && port <= 65535);
        s = io = await SecureSocket.connect(
          ip,
          port,
          context: SecurityContext()
            ..minimumTlsProtocolVersion = TlsProtocolVersion.tls1_3,
          onBadCertificate: (_) => true,
          timeout: const Duration(seconds: 5),
        );
      }
      require(!stopped && ok(s.remoteAddress));
      if (me.durable) {
        return await _trustedExchange(me, s, port == null, () => !stopped);
      }
      // Only one-use public identities are exchanged before visual verification.
      await _write(s, ['Core.Devices.Pair.1', me.code]);
      final row = await _Reader(s).next().timeout(const Duration(seconds: 5));
      require(
        !stopped &&
            row is List &&
            row.length == 2 &&
            row[0] == 'Core.Devices.Pair.1' &&
            row[1] is String &&
            codeOK(row[1]) &&
            row[1] != me.code,
      );
      final other = row[1] as String;
      if (port != null) {
        require(pin(s.peerCertificate!.der) == other.substring(0, 44));
      }
      final ids = port == null ? [me.code, other] : [other, me.code];
      final hash = sha256
          .convert(utf8.encode(jsonEncode(['Core.Devices.Pair.1', ...ids])))
          .toString()
          .toUpperCase();
      await s.close().timeout(const Duration(seconds: 2));
      return (
        code: other,
        match: [
          for (int i = 0; i < 20; i += 4) hash.substring(i, i + 4),
        ].join(' '),
      );
    } finally {
      timer.cancel();
      stop();
    }
  }
}
