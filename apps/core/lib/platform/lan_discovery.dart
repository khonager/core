import 'dart:io';
import 'dart:typed_data';

/// Local presence hints only. A hint is NOT an identity, grants no authority
/// and may be spoofed. Authenticate the pinned TLS peer and signed challenge
/// before marking it online, sharing anything, or accepting a request.
class LanDiscovery {
  LanDiscovery({this.loopback = false});

  final bool loopback;
  static const _port = 46582;
  static final _group = InternetAddress('239.255.79.82');
  // "CORE" + discovery version + a big-endian TCP port. No IDs or metadata.
  static const _prefix = [67, 79, 82, 69, 2];
  final _clock = Stopwatch()..start();
  final _seen = <(String, int), int>{};
  RawDatagramSocket? _input, _output;
  int _epoch = 0;
  bool get active => _output != null;

  bool _private(InternetAddress address) {
    final b = address.rawAddress;
    if (b.length != 4) return false;
    if (loopback) return address.isLoopback;
    return b[0] == 10 ||
        b[0] == 172 && b[1] >= 16 && b[1] < 32 ||
        b[0] == 192 && b[1] == 168;
  }

  Future<void> start(
    InternetAddress address,
    void Function(InternetAddress, int) found,
  ) async {
    stop();
    if (!_private(address)) throw ArgumentError('Invalid discovery interface');
    final epoch = _epoch;
    RawDatagramSocket? input, output;
    void lost() {
      if (_epoch == epoch) stop();
    }

    try {
      // Winsock binds the interface address. Unix can restrict reception to
      // the multicast group address itself. Never listen on a wildcard.
      final rx = input = await RawDatagramSocket.bind(
        Platform.isWindows ? address : _group,
        _port,
        reusePort: Platform.isMacOS,
      );
      if (_epoch != epoch) return;
      rx.writeEventsEnabled = false;
      if (Platform.isLinux || Platform.isAndroid) {
        // Linux IP_MULTICAST_ALL. Ignore memberships on other interfaces.
        rx.setRawOption(
          RawSocketOption.fromInt(RawSocketOption.levelIPv4, 49, 0),
        );
        // Linux IP_ADD_MEMBERSHIP (ip_mreq). Use only the selected
        // interface, including for loopback tests in restricted environments.
        rx.setRawOption(
          RawSocketOption(
            RawSocketOption.levelIPv4,
            35,
            Uint8List.fromList([..._group.rawAddress, ...address.rawAddress]),
          ),
        );
      } else {
        final interfaces = await NetworkInterface.list(
          type: InternetAddressType.IPv4,
          includeLoopback: loopback,
        );
        if (_epoch != epoch) return;
        final network = interfaces.firstWhere(
          (i) => i.addresses.contains(address),
        );
        rx.joinMulticast(_group, network);
      }
      final tx = output = await RawDatagramSocket.bind(address, 0);
      if (_epoch != epoch) return;
      tx
        ..writeEventsEnabled = false
        ..multicastHops = loopback ? 0 : 1
        ..multicastLoopback = loopback
        ..setRawOption(
          RawSocketOption(
            RawSocketOption.levelIPv4,
            RawSocketOption.IPv4MulticastInterface,
            address.rawAddress,
          ),
        );
      _input = rx;
      _output = tx;
      tx.listen(
        (event) {
          if (_epoch == epoch && event == RawSocketEvent.read) tx.receive();
        },
        onError: (_) => lost(),
        onDone: lost,
      );
      rx.listen(
        (event) {
          if (_epoch != epoch || event != RawSocketEvent.read) return;
          final packet = rx.receive();
          if (packet == null || !_private(packet.address)) return;
          if (loopback
              ? packet.address == address && packet.port == tx.port
              : packet.address == address) {
            return;
          }
          final bytes = packet.data;
          if (bytes.length != _prefix.length + 2) return;
          for (var i = 0; i < _prefix.length; i++) {
            if (bytes[i] != _prefix[i]) return;
          }
          final port = bytes[bytes.length - 2] * 256 + bytes.last;
          if (port < 1024) return;
          // No untrusted address fields, DNS, callbacks to arbitrary destinations,
          // or unbounded probe fan-out. Let changed ports be discovered promptly.
          final key = (packet.address.address, port);
          final now = _clock.elapsedMilliseconds;
          _seen.removeWhere((_, time) => now - time >= 2000);
          if (_seen.containsKey(key) ||
              _seen.length >= 12 ||
              _seen.keys.where((p) => p.$1 == key.$1).length >= 3) {
            return;
          }
          _seen[key] = now;
          found(packet.address, port);
        },
        onError: (_) => lost(),
        onDone: lost,
      );
    } catch (_) {
      lost();
      rethrow;
    } finally {
      if (!identical(input, _input)) input?.close();
      if (!identical(output, _output)) output?.close();
    }
  }

  /// Call periodically only while foreground sharing is enabled.
  void announce(int port) {
    if (port < 1024 || port > 65535) throw RangeError.range(port, 1024, 65535);
    try {
      _output?.send([..._prefix, port >> 8, port & 255], _group, _port);
    } on SocketException {
      stop();
    }
  }

  void stop() {
    _epoch++;
    _input?.close();
    _output?.close();
    _input = _output = null;
    _seen.clear();
  }
}
