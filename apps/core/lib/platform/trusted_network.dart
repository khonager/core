import 'dart:async';
import 'dart:io';
import 'catalog_link.dart';
import 'lan_discovery.dart';

Future<List<InternetAddress>> privateInterfaces() async {
  final all = await NetworkInterface.list(type: InternetAddressType.IPv4);
  return all
      .where(
        (i) => !RegExp(
          r'^(tun|tap|utun|wg|docker|br-|veth|rmnet|ccmni|tailscale|vpn|virtualbox|vmware|zerotier)',
          caseSensitive: false,
        ).hasMatch(i.name),
      )
      .expand((i) => i.addresses)
      .where(lan)
      .toSet()
      .toList();
}

/// Lives only while the owner keeps Devices visible. Reconnects authenticated
/// presence, never requests, approvals, installers or previously seen offers.
class TrustedNetwork {
  TrustedNetwork({
    required this.create,
    required this.incoming,
    required this.changed,
    this.interfaces = privateInterfaces,
    this.loopback = false,
  });
  final TrustedTransport Function() create;
  final bool incoming, loopback;
  final void Function() changed;
  final Future<List<InternetAddress>> Function() interfaces;
  final _clock = Stopwatch()..start();
  final _known = <Pairing, ({Endpoint endpoint, int verified})>{};
  final _probing = <Endpoint>{};
  InternetAddress? _local;
  LanDiscovery? _discovery;
  int? _port;
  Timer? _timer;
  TrustedTransport? _wire;
  bool _checking = false, _closed = false;
  int _epoch = 0;
  TrustedTransport get wire => _wire!;
  bool get connected => _wire?.active == true && _discovery?.active == true;
  bool get listening => connected && _port != null;
  Endpoint? endpoint(Pairing peer) {
    final entry = _known[peer];
    if (!connected ||
        entry == null ||
        _clock.elapsedMilliseconds - entry.verified >= 16000) {
      return null;
    }
    return entry.endpoint;
  }

  Future<void> start() async {
    require(!_closed && _timer == null);
    _timer = Timer.periodic(
      const Duration(seconds: 4),
      (_) => unawaited(refresh()),
    );
    await refresh();
  }

  Future<void> refresh() async {
    if (_closed || _checking) return;
    _checking = true;
    try {
      final ips = await interfaces().timeout(const Duration(seconds: 3));
      if (_closed) return;
      final ip = ips.contains(_local) ? _local : ips.firstOrNull;
      if (ip == null) {
        if (_wire != null) {
          _reset();
          changed();
        }
        return;
      }
      if (ip != _local || !connected) {
        _reset();
        final epoch = _epoch;
        _local = ip;
        final transport = _wire = create();
        final discovery = _discovery = LanDiscovery(loopback: loopback);
        if (incoming) {
          final bound = await transport.listen(ip);
          if (_closed || epoch != _epoch) return;
          _port = bound;
        }
        await discovery.start(
          ip,
          (ip, port) => unawaited(_verify(epoch, (ip: ip, port: port))),
        );
        if (_closed || epoch != _epoch) return;
        changed();
      }
      if (_port != null) _discovery?.announce(_port!);
      final size = _known.length;
      _known.removeWhere((peer, e) => endpoint(peer) == null);
      if (size != _known.length) changed();
    } catch (_) {
      if (!_closed) {
        _reset();
        changed();
      }
    } finally {
      _checking = false;
    }
  }

  Future<void> _verify(int epoch, Endpoint address) async {
    if (_closed ||
        epoch != _epoch ||
        _probing.length >= 3 ||
        !_probing.add(address)) {
      return;
    }
    try {
      final p = await wire.probe(address);
      if (_closed || epoch != _epoch) return;
      final old = endpoint(p);
      _known[p] = (endpoint: address, verified: _clock.elapsedMilliseconds);
      if (old != address) changed();
    } catch (_) {
      // A failed or forged hint never changes a verified peer's binding.
    } finally {
      if (epoch == _epoch) _probing.remove(address);
    }
  }

  void _reset() {
    _epoch++;
    _known.clear();
    _probing.clear();
    _wire?.stop();
    _discovery?.stop();
    _wire = null;
    _discovery = null;
    _port = null;
    _local = null;
  }

  void stop() {
    _closed = true;
    _timer?.cancel();
    _reset();
  }
}
