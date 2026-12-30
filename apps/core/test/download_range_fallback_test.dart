import 'dart:io';

import 'package:core_app/data/github.dart';
import 'package:core_app/data/linux_download.dart';
import 'package:core_app/domain/project.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test(
    'a full HTTP 200 replaces the partial download when Range is ignored',
    () async {
      final cache = await Directory.systemTemp.createTemp('core-resume-');
      addTearDown(() => cache.delete(recursive: true));
      const project = Project(
        id: 'game',
        name: 'Game',
        description: 'Test',
        repository: 'owner/game',
      );
      const bytes = [1, 2, 3, 4, 5];
      final build = LinuxBuild(
        version: '1.0.0',
        dev: false,
        digest: 'sha256:${sha256.convert(bytes)}',
        size: bytes.length,
        assetId: 12,
      );
      final ranges = <String?>[];
      final client = MockClient((request) async {
        ranges.add(request.headers['Range']);
        return http.Response.bytes(
          ranges.length == 1 ? bytes.take(2).toList() : bytes,
          200,
        );
      });
      addTearDown(client.close);
      final github = GitHub(client: client);
      Future<File> fetch() =>
          LinuxDownload(github, cache).fetch(project, build, (_) {});

      await expectLater(fetch(), throwsA(isA<HttpException>()));
      final file = await fetch();
      expect(ranges, [null, 'bytes=2-']);
      expect(await file.readAsBytes(), bytes);
    },
  );
}
