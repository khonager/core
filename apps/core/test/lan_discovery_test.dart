import 'dart:async';
import 'dart:io';

import 'package:core_app/platform/lan_discovery.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'rejects public, loopback and wildcard interfaces before binding',
    () async {
      final prod = LanDiscovery();
      final test = LanDiscovery(loopback: true);
      for (final ip in [
        '127.0.0.1',
        '0.0.0.0',
        '169.254.0.1',
        '203.0.113.4',
        '::1',
      ]) {
        await expectLater(
          prod.start(InternetAddress(ip), (_, _) {}),
          throwsArgumentError,
        );
      }
      await expectLater(
        test.start(InternetAddress('192.168.1.2'), (_, _) {}),
        throwsArgumentError,
      );
      expect(prod.active, isFalse);
      expect(test.active, isFalse);
      expect(() => prod.announce(1023), throwsRangeError);
      expect(() => prod.announce(65536), throwsRangeError);
    },
  );

  test(
    'loopback discovery follows changed addresses and ports without stale events',
    () async {
      final observer = LanDiscovery(loopback: true);
      final publisher = LanDiscovery(loopback: true);
      addTearDown(observer.stop);
      addTearDown(publisher.stop);
      final events = <(String, int)>[];
      final ready = Completer<void>();
      final loop = InternetAddress.loopbackIPv4;
      final second = InternetAddress('127.0.0.2');
      await observer.start(loop, (ip, port) {
        events.add((ip.address, port));
        if (events.length == 3) ready.complete();
      });
      expect(observer.active, isTrue);
      observer.announce(1234);
      await publisher.start(second, (_, _) {});
      publisher.announce(12345);
      publisher.announce(12345);
      publisher.announce(12346);
      await publisher.start(loop, (_, _) {});
      publisher.announce(65535);
      await ready.future.timeout(const Duration(seconds: 2));
      observer.stop();
      publisher.announce(22222);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(observer.active, isFalse);
      expect(events, [
        ('127.0.0.2', 12345),
        ('127.0.0.2', 12346),
        ('127.0.0.1', 65535),
      ]);
    },
    skip: !Platform.isLinux,
  );

  test('stop while binding invalidates the pending listener', () async {
    final discovery = LanDiscovery(loopback: true);
    addTearDown(discovery.stop);
    final pending = discovery.start(
      InternetAddress.loopbackIPv4,
      (_, _) => fail('Stopped'),
    );
    discovery.stop();
    await pending;
    expect(discovery.active, isFalse);
  }, skip: !Platform.isLinux);

  test('rejects malformed, downgraded and excess untrusted hints', () async {
    final observer = LanDiscovery(loopback: true);
    addTearDown(observer.stop);
    final sender = InternetAddress('127.0.0.55');
    final seen = <int>[];
    await observer.start(InternetAddress.loopbackIPv4, (ip, port) {
      if (ip == sender) seen.add(port);
    });
    final tx = await RawDatagramSocket.bind(sender, 0);
    addTearDown(tx.close);
    tx
      ..multicastHops = 0
      ..multicastLoopback = true
      ..setRawOption(
        RawSocketOption(
          RawSocketOption.levelIPv4,
          RawSocketOption.IPv4MulticastInterface,
          sender.rawAddress,
        ),
      );
    void hint(List<int> data) {
      tx.send(data, InternetAddress('239.255.79.82'), 46582);
    }

    const v2 = [67, 79, 82, 69, 2];
    hint([67, 79, 82, 69, 1, 6, 1]);
    hint([67, 79, 82, 69, 3, 6, 2]);
    hint([...v2, 3, 255]);
    hint([...v2, 7]);
    hint([...v2, 7, 0, 0]);
    for (var i = 0; i < 16; i++) {
      hint([...v2, 4, i]);
    }
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(seen, [1024, 1025, 1026]);
  }, skip: !Platform.isLinux);
}
