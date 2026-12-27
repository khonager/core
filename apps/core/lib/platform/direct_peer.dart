import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import '../data/paired_catalog.dart';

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

class PeerIdentity {
  PeerIdentity._(this._seed, this._pem);
  final List<int> _seed;
  final String? _pem;
  static Future<PeerIdentity> load({
    required Future<String?> Function() read,
    required Future<void> Function(String) save,
    required bool deck,
  }) async {
    var value = await read();
    if (value == null) {
      final seed = await (await Ed25519().newKeyPair())
          .extractPrivateKeyBytes();
      String? pem;
      if (deck) {
        // Fixed local OpenSSL invocation. Both outputs stay in process pipes.
        final p = await Process.run('/usr/bin/openssl', [
          'req',
          '-x509',
          '-nodes',
          '-newkey',
          'ec',
          '-pkeyopt',
          'ec_paramgen_curve:prime256v1',
          '-days',
          '365',
          '-subj',
          '/CN=Core local',
          '-keyout',
          '/dev/stdout',
          '-out',
          '/dev/stdout',
        ], includeParentEnvironment: false);
        if (p.exitCode != 0) throw StateError('Identity generation failed');
        pem = p.stdout as String;
        if (!pem.contains('BEGIN PRIVATE KEY') ||
            !pem.contains('BEGIN CERTIFICATE')) {
          throw StateError('Invalid identity');
        }
      }
      value = jsonEncode([base64.encode(seed), pem]);
      await save(value);
      if (await read() != value) throw StateError('Secure storage unavailable');
    }
    final fields = jsonDecode(value);
    return PeerIdentity._(base64.decode(fields[0]), fields[1]);
  }

  String get _cert =>
      '-----BEGIN CERTIFICATE-----${_pem!.split('-----BEGIN CERTIFICATE-----').last}';
  String get deckCode =>
      pin(base64.decode(_cert.split('-----')[2].replaceAll(RegExp(r'\s'), '')));
  Future<SimpleKeyPair> _key() => Ed25519().newKeyPairFromSeed(_seed);
  Future<String> controllerCode() async =>
      base64Url.encode((await (await _key()).extractPublicKey()).bytes);
  SecurityContext _context() => SecurityContext()
    ..minimumTlsProtocolVersion = TlsProtocolVersion.tls1_3
    ..useCertificateChainBytes(utf8.encode(_cert))
    ..usePrivateKeyBytes(utf8.encode(_pem!));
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

List<int> _signed(String deck, String body) =>
    utf8.encode('Core.EOS.request.v1\n$deck\n$body');

class DirectPeer {
  DirectPeer(this.identity, {this.localTest = false});
  final PeerIdentity identity;
  final bool localTest;
  bool _used = false, stopped = false;
  SecureServerSocket? _listener;
  SecureSocket? _socket;
  PairedCatalog? _catalog;
  void stop() {
    stopped = true;
    _catalog?.stop();
    _socket?.destroy();
    _listener?.close();
  }

  void _start(InternetAddress address) {
    if (_used ||
        stopped ||
        !(localTest ? address.address == '127.0.0.1' : lan(address))) {
      throw StateError('Invalid endpoint');
    }
    _used = true;
  }

  Future<Map> ask(
    InternetAddress address,
    int port,
    String deck, {
    String? version,
    bool install = false,
  }) async {
    _start(address);
    if (!validCode(deck) || port < 1024 || port > 65535) {
      throw const FormatException();
    }
    try {
      final ctx = SecurityContext()
        ..minimumTlsProtocolVersion = TlsProtocolVersion.tls1_3;
      final s = _socket = await SecureSocket.connect(
        address,
        port,
        context: ctx,
        onBadCertificate: (cert) => pin(cert.der) == deck,
        timeout: const Duration(seconds: 6),
      );
      final cert = s.peerCertificate!;
      final now = DateTime.now();
      if (stopped ||
          pin(cert.der) != deck ||
          now.isBefore(cert.startValidity) ||
          !now.isBefore(cert.endValidity)) {
        throw const FormatException();
      }
      final reader = _Reader(s);
      final nonce = await reader.next().timeout(const Duration(seconds: 6));
      if (nonce is! String || !validCode(nonce)) throw const FormatException();
      final body = jsonEncode({
        'nonce': nonce,
        'op': version == null
            ? 'inventory'
            : install
            ? 'install'
            : 'update',
        if (version != null) ...{
          'project': 'elemental',
          'channel': 'Development',
          'version': version,
        },
      });
      final sig = await Ed25519().sign(
        _signed(deck, body),
        keyPair: await identity._key(),
      );
      if (stopped) throw StateError('Stopped');
      await _write(s, [body, base64.encode(sig.bytes)]);
      return await reader.next().timeout(const Duration(minutes: 6)) as Map;
    } finally {
      stop();
    }
  }

  Future<Map> serve({
    required InternetAddress address,
    required String controller,
    required PairedCatalog catalog,
    required void Function(int) ready,
    required Future<Map> Function() confirm,
    required Future<bool> Function() stillPaired,
  }) async {
    _start(address);
    _catalog = catalog;
    if (!validCode(controller)) throw const FormatException();
    try {
      final server = _listener = await SecureServerSocket.bind(
        address,
        0,
        identity._context(),
        backlog: 1,
      );
      if (stopped) throw StateError('Stopped');
      ready(server.port);
      final s = _socket = await server.first.timeout(
        const Duration(seconds: 60),
      );
      await server.close();
      if (stopped ||
          !(localTest ? s.remoteAddress.isLoopback : lan(s.remoteAddress))) {
        throw const FormatException();
      }
      catalog.begin();
      await _write(s, catalog.nonce);
      final frame = await _Reader(s).next().timeout(const Duration(seconds: 5));
      if (frame is! List ||
          frame.length != 2 ||
          frame[0] is! String ||
          frame[1] is! String) {
        throw const FormatException();
      }
      final key = SimplePublicKey(
        base64Url.decode(controller),
        type: KeyPairType.ed25519,
      );
      final ok = await Ed25519().verify(
        _signed(identity.deckCode, frame[0]),
        signature: Signature(base64.decode(frame[1]), publicKey: key),
      );
      if (!ok || stopped || !await stillPaired() || stopped) {
        throw const FormatException();
      }
      Map result = await catalog.handle(jsonDecode(frame[0]));
      if (!stopped &&
          result['state'] == 'eligible-for-local-review' &&
          const {'install', 'update'}.contains(result['op'])) {
        result = await confirm();
      }
      if (!stopped && await stillPaired() && !stopped) {
        await _write(s, result);
        await s.close().timeout(const Duration(seconds: 3));
      }
      return result;
    } finally {
      stop();
    }
  }
}
