import 'dart:io';
import 'dart:async';
import 'package:http/http.dart' as http;
import 'package:crypto/crypto.dart';
import 'package:core_app/data/github.dart';
import 'package:core_app/data/linux_download.dart';
import 'package:core_app/domain/project.dart';
import 'package:flutter_test/flutter_test.dart';

class Transport extends http.BaseClient {
  final HttpServer server;
  Transport(this.server);
  final client = http.Client();
  @override
  Future<http.StreamedResponse> send(http.BaseRequest r) async {
    final local = http.Request(
      'GET',
      Uri.parse('http://127.0.0.1:${server.port}/file'),
    );
    local.headers.addAll(r.headers);
    return client.send(local);
  }

  @override
  void close() => client.close();
}

void main() {
  test(
    'checkpoint resumes at 83 percent and never promotes changed bytes',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final client = Transport(server);
      final cache = Directory.systemTemp.createTempSync('recovery-');
      final data = List.generate(100000, (i) => i % 251);
      const p = Project(
        id: 'sample',
        name: 'Sample',
        description: '',
        repository: 'owner/sample',
      );
      final b = LinuxBuild(
        digest: 'sha256:${sha256.convert(data)}',
        size: data.length,
        dev: true,
        version: '1.0',
        assetId: 1,
      );
      final h = GitHub(client: client);
      final progress = <int>[];
      final requests = <String?>[];
      var mode = 'cut';
      server.listen((r) async {
        final range = r.headers.value('range');
        requests.add(range);
        final reply = r.response;
        reply.headers.set('ETag', '"A"');
        if (mode == 'cut') {
          reply.add(data.take(83000).toList());
        } else if (mode == 'resume' && range == 'bytes=83000-') {
          reply.statusCode = 206;
          reply.headers.set('Content-Range', 'bytes 83000-99999/100000');
          reply.add(data.sublist(83000));
        } else if (mode == 'reject' && range != null) {
          reply.statusCode = 416;
        } else if (mode == 'bad' && range != null) {
          reply.statusCode = 206;
          reply.headers.set('Content-Range', 'bytes 83001-99999/100000');
        } else if (mode == 'corrupt') {
          reply.add(data.reversed.toList());
        } else {
          reply.add(data);
        }
        await reply.close();
      });
      try {
        final intent = TransferIntent(cache, 'sample', b, 'absent', 'archive')
          ..begin();
        expect(intent.matches, isTrue);
        late LinuxDownload old;
        old = LinuxDownload(
          h,
          cache,
          onWait: (w) {
            if (w) {
              old.cancel();
            }
          },
        );
        try {
          await old.fetch(p, b, progress.add);
          throw StateError('cancel failed');
        } on HttpException {
          expect(old.cancelled, isTrue);
        }
        expect(requests.length == 1, isTrue);
        for (final m in [
          'resume',
          'ignore',
          'reject',
          'bad',
          'corrupt',
          'repeat',
        ]) {
          mode = m;
          progress.clear();
          requests.clear();
          final part = File('${cache.path}/${b.digest.substring(7)}.part');
          if (m != 'resume') {
            part.writeAsBytesSync(data.sublist(0, 83000));
          }
          if (m == 'repeat') {
            mode = 'cut';
            part.writeAsBytesSync([]);
          }
          final transfer = LinuxDownload(
            h,
            cache,
            onWait: (w) {
              if (w && m == 'repeat') {
                mode = 'resume';
              }
            },
          );
          try {
            final result = await transfer.fetch(p, b, progress.add);
            expect(m != 'corrupt', isTrue);
            expect(
              sha256.convert(result.readAsBytesSync()) == sha256.convert(data),
              isTrue,
            );
          } on FormatException {
            expect(m == 'corrupt' && part.lengthSync() == 0, isTrue);
          }
          expect(
            m == 'repeat' ||
                (progress.first == 83000 && requests.first == 'bytes=83000-'),
            isTrue,
          );
          expect(
            requests.length ==
                (['bad', 'repeat', 'reject'].contains(m) ? 2 : 1),
            isTrue,
          );
        }
        intent.clear();
        expect(!intent.matches, isTrue);
      } finally {
        client.close();
        await server.close(force: true);
        await cache.delete(recursive: true);
      }
    },
  );
}
