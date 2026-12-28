import 'dart:async';
import 'dart:io';

import 'package:core_app/data/game_catalog.dart';
import 'package:core_app/data/mac_manager.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'mac_catalog_test.dart' show feed, game;

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dev.khonager.core/mac');
  late Directory temp;
  late SharedPreferences prefs;
  late List<String> events;
  late Future<Object?> Function(MethodCall) native;
  Map<String, Object> folder(String kind, {bool persistent = true}) => {
    'kind': kind,
    'persistent': persistent,
    'path': kind == 'shared'
        ? '/Applications'
        : '${temp.path}/$kind/Applications',
  };
  MacManager fresh() {
    final manager = MacManager(
      MacCatalog(
        prefs,
        MockClient((r) async {
          if (r.url == MacCatalog.endpoint) return http.Response('', 503);
          fail('Unexpected transfer after a lost grant');
        }),
        feed(1, [game()]),
      ),
    );
    addTearDown(manager.dispose);
    manager.start();
    return manager;
  }

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('core-grant-');
    events = [];
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) {
      events.add(call.method);
      return native(call);
    });
  });
  tearDown(() async {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    await temp.delete(recursive: true);
  });
  test(
    'Home selection persists across managers, cancel retains it and a revoked grant stops installation',
    () async {
      Map<String, Object>? saved;
      var cancel = false;
      native = (call) async {
        if (call.method == 'restore') return saved;
        if (call.method == 'authorize') {
          return cancel ? null : saved = folder('home');
        }
        throw PlatformException(code: 'folder-expired');
      };
      final first = fresh();
      await first.ready;
      expect(await first.authorize(), true);
      expect(first.folderLabel, '~/Applications/Core Library');
      final next = fresh();
      await next.ready;
      expect(next.folderLabel, first.folderLabel);
      cancel = true;
      expect(await next.changeFolder(), false);
      expect(next.folderLabel, first.folderLabel);
      await next.install(next.release('elemental', true)!);
      expect(next.authorized, false);
      expect(next.error('access'), contains('expired'));
      expect(next.busy('elemental'), false);
      expect(events, [
        'restore',
        'authorize',
        'restore',
        'authorize',
        'checkFolder',
      ]);
    },
  );
  test(
    'Expired grant, non-writable shared folder and private fallback',
    () async {
      native = (call) async => switch (call.method) {
        'restore' => throw PlatformException(code: 'folder-expired'),
        'authorize' => throw PlatformException(code: 'folder-locked'),
        _ => folder('internal'),
      };
      final manager = fresh();
      await manager.ready;
      expect(manager.error('access'), contains('expired'));
      expect(await manager.changeFolder(), false);
      expect(manager.error('access'), contains('Cannot write'));
      expect(await manager.useCoreStorage(), true);
      expect(manager.folderLabel, 'Core storage');
      expect(manager.error('access'), isNull);
      expect(manager.sessionOnly, false);
    },
  );
  test(
    'Two clicks share a picker, session-only access is explicit and bad roots cannot replace it',
    () async {
      final selected = Completer<Object?>();
      native = (call) async =>
          call.method == 'restore' ? null : selected.future;
      final manager = fresh();
      await manager.ready;
      final first = manager.authorize();
      final second = manager.authorize();
      expect(manager.canChangeFolder, false);
      selected.complete(folder('shared', persistent: false));
      expect(await first, true);
      expect(await second, true);
      expect(manager.folderLabel, '/Applications/Core Library');
      expect(manager.sessionOnly, true);
      expect(events, ['restore', 'authorize']);
      native = (call) async => {
        ...folder('home'),
        'path': '/tmp/../Applications',
      };
      expect(await manager.changeFolder(), false);
      expect(manager.folderLabel, '/Applications/Core Library');
      expect(manager.canChangeFolder, true);
    },
  );
}
