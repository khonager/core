import 'dart:io';
import 'dart:convert';
import 'package:core_app/platform/catalog_link.dart';

void main() async {
  final db = <String, String>{};
  Future<String?> read(String k) async => db[k];
  Future<void> save(String k, String? v) async {
    if (v == null) {
      db.remove(k);
    } else {
      db[k] = v;
    }
  }

  final keys = await DeviceKeys.ephemeral();
  stdout.writeln(keys.code);
  Pairing? pair;
  late ({String code, String match}) exchange;
  final loop = InternetAddress.loopbackIPv4;
  await for (final line
      in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
    final a = line.split(' ');
    int actions = 0;
    try {
      switch (a.first) {
        case 'exchange':
          exchange = await Exchange(keys, loop: true).run(
            loop,
            a.length == 1 ? null : int.parse(a[1]),
            (port) => stdout.writeln('port $port'),
          );
          stdout.writeln(exchange.match);
        case 'verify':
          pair = Pairing(keys, exchange.code, read, save);
          await pair.enable(
            Permission.values.toSet(),
            (own, remote, rights) async =>
                a.skip(1).join(' ') == exchange.match,
          );
          stdout.writeln('paired');
        case 'pair':
          pair = Pairing(keys, a[1], read, save);
          await pair.enable(
            a[2] == 'all' ? Permission.values.toSet() : {Permission.status},
            (x, y, g) async => x == keys.code && y == a[1] && a[2] != 'deny',
          );
          stdout.writeln('paired');
        case 'disable':
          await pair!.disable();
          stdout.writeln('disabled');
        case 'audit':
          stdout.writeln(
            jsonDecode(
              db.entries.firstWhere((e) => e.key.endsWith('.audit')).value,
            ).length,
          );
        case 'receive':
          if (pair == null) throw StateError('No session');
          final platform = System.values.byName(a[1]);
          final mode = a[2];
          int checks = 0;
          final item = mode == 'other'
              ? Item.odd
              : switch (platform) {
                  System.android => Item.tipstroke,
                  System.windows => Item.shadow,
                  System.linux => Item.elemental,
                };
          final target = Target(
            platform,
            {item: Permission.values.toSet()},
            (i) async {
              require(i == item);
              checks++;
              return Snapshot(
                mode == 'change' ? 'revision$checks' : 'local digest',
                installed: switch (mode) {
                  'empty' => null,
                  'complete' => '1.1.0',
                  'newer' => '1.2.0',
                  _ => '1.0.0',
                },
                upgrade: '1.1.0',
                launchable: true,
              );
            },
            (p, i, s, current) async {
              require(await current() && item == i);
              actions++;
              if (mode == 'lost') throw StateError('Result unavailable');
              if (p == Permission.launch) return Receipt.launchRequested;
              return platform == System.android
                  ? Receipt.confirmOnTarget
                  : Receipt.queued;
            },
            (id, p, i, v) async {
              if (mode == 'revoke') await pair!.disable();
              return mode != 'deny';
            },
            development: mode != 'stable',
          );
          final receiver = Link(pair, loopback: true);
          try {
            await receiver.receive(
              loop,
              target,
              (p) => stdout.writeln('port $p'),
            );
          } catch (_) {
            if (mode == 'lost' && !receiver.transferAttempted) {
              stdout.writeln('missing dispatch indicator');
              continue;
            }
            rethrow;
          }
          stdout.writeln('done $actions');
        case 'pending':
          final pending = pair!.pending;
          stdout.writeln(
            pending == null
                ? 'none'
                : '${pending.system.name} ${pending.offer.action.name} ${pending.offer.item.name} ${pending.offer.version} ${pending.development}',
          );
        case 'dismiss':
          pair!.dismissPending();
          stdout.writeln('dismissed');
        case 'check':
          final v = await Link(
            pair!,
            loopback: true,
          ).checkPending(loop, int.parse(a[1]));
          stdout.writeln('observed ${v ?? "absent"}');
        case 'ask':
          if (pair == null) throw StateError('No session');
          final result = await Link(pair, loopback: true).request(
            loop,
            int.parse(a[1]),
            (system, dev, options) async {
              require(system.name == a[2]);
              if (a[3] == 'wrong-version') {
                return (
                  action: Permission.update,
                  item: options.first.item,
                  version: '8.0.0',
                );
              }
              return options.where((o) => o.action.name == a[3]).firstOrNull;
            },
          );
          stdout.writeln('${result.name} 0');
        case 'quit':
          return;
      }
    } catch (e) {
      stdout.writeln('refused $actions');
      stderr.writeln(e.runtimeType);
    }
  }
}
