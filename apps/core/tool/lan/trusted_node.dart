import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:core_app/platform/catalog_link.dart';
import 'package:core_app/platform/trusted_network.dart';
import 'package:core_app/platform/trusted_vault.dart';

// Loopback fixture only. Deterministic synthetic test identities do not touch
// platform storage. The parent retains only the public grant across restarts.
Future<void> main(List<String> args) async {
  final role = args.single;
  final fake = <String, String>{
    'core.lan.identity.2': pin(utf8.encode('Core fixture only $role')),
  };
  final vault = TrustedVault((k) async => fake[k], (k, v) async {
    if (v == null) {
      fake.remove(k);
    } else {
      fake[k] = v;
    }
  });
  late DeviceKeys keys;
  late ({String code, String match}) exchange;
  TrustedNetwork? net;
  var ip = InternetAddress.loopbackIPv4;
  var allow = false, actions = 0, decisions = 0;
  var version = '1.0.0';
  TrustedTransport transport() => TrustedTransport(
    keys,
    loopback: true,
    access: () => [
      for (final p in vault.peers) (pairing: p.pairing, items: p.items),
    ],
    inventory: (p, items, live) async => (
      system: System.linux,
      apps: [(item: Item.elemental, version: version, development: true)],
    ),
    resolve: (p, item, live) async => Target(
      System.linux,
      {Item.elemental: Permission.values.toSet()},
      (i) async => Snapshot(
        version,
        installed: version,
        upgrade: '1.1.0',
        launchable: true,
      ),
      (op, i, s, valid) async {
        require(await valid() && live());
        actions++;
        if (op == Permission.launch) return Receipt.launchRequested;
        version = '1.1.0';
        return Receipt.queued;
      },
      (id, op, i, v) async {
        decisions++;
        return allow;
      },
    ),
  );
  await for (final line
      in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
    final a = line.split(' ');
    try {
      switch (a[0]) {
        case 'open':
          if (a.length > 1) {
            fake['core.devices.trust.v1'] = utf8.decode(base64.decode(a[1]));
          }
          keys = await vault.open();
          stdout.writeln('opened ${vault.peers.length}');
        case 'pair':
          exchange = await Exchange(keys, loop: true).run(
            ip,
            a.length > 1 ? int.parse(a[1]) : null,
            (p) => stdout.writeln('port $p'),
          );
          stdout.writeln(exchange.match);
        case 'confirm':
          require(exchange.match == a.skip(1).join(' '));
          await vault.remember(
            exchange.code,
            'Fixture',
            role == 'host' ? Permission.values.toSet() : {},
            role == 'host' ? {Item.elemental} : {},
          );
          stdout.writeln('confirmed');
        case 'grant':
          stdout.writeln(
            base64.encode(utf8.encode(fake['core.devices.trust.v1']!)),
          );
        case 'listen':
          net?.stop();
          ip = InternetAddress(a[1]);
          require(ip.isLoopback);
          net = TrustedNetwork(
            create: transport,
            incoming: role == 'host',
            changed: () {},
            loopback: true,
            interfaces: () async => [ip],
          );
          await net.start();
          require(net.connected);
          stdout.writeln('ready');
        case 'announce':
          await net!.refresh();
          stdout.writeln('announced');
        case 'found':
          final p = vault.peers.single.pairing;
          final found = net!.endpoint(p);
          stdout.writeln(
            found == null ? 'offline' : '${found.ip.address}:${found.port}',
          );
        case 'list':
          final p = vault.peers.single.pairing;
          final r = await net!.wire.list(p, net.endpoint(p)!);
          stdout.writeln(
            '${r.apps.single.version} ${p.pending == null ? "idle" : "pending"}',
          );
        case 'request':
          final p = vault.peers.single.pairing;
          final r = await net!.wire.request(
            p,
            net.endpoint(p)!,
            Item.values.byName(a[1]),
            (s, d, o) async => o.singleWhere((v) => v.action.name == a[2]),
          );
          stdout.writeln(r.name);
        case 'approve':
          allow = true;
          stdout.writeln('approved');
        case 'count':
          stdout.writeln('$decisions $actions');
        case 'forget':
          await vault.forget(vault.peers.single.code);
          stdout.writeln('forgotten');
        case 'stop':
          net?.stop();
          stdout.writeln('stopped');
        case 'exit':
          net?.stop();
          vault.close();
          return;
      }
    } catch (_) {
      stdout.writeln('refused');
    }
  }
}
