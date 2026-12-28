import 'desktop_arch_stub.dart'
    if (dart.library.io) 'desktop_arch.dart'
    as arch;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:url_launcher/url_launcher.dart';

class Device {
  static const channel = MethodChannel('dev.khonager.core/device');
  bool get android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  bool get linux => !kIsWeb && defaultTargetPlatform == TargetPlatform.linux;
  bool get windows =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
  bool get windowsX64 => windows && arch.windowsX64;
  TargetPlatform get host => android
      ? TargetPlatform.android
      : windows
      ? TargetPlatform.windows
      : linux
      ? TargetPlatform.linux
      : defaultTargetPlatform;
  bool get secureStorage => android || linux || windows;

  Future<int?> androidApi() async {
    if (!android) return null;
    try {
      return await channel.invokeMethod<int>('androidApi');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<List<String>> supportedAbis() async {
    if (!android) return [];
    try {
      return await channel.invokeListMethod<String>('supportedAbis') ?? [];
    } on MissingPluginException {
      return [];
    } on PlatformException {
      return [];
    }
  }

  Future<String?> readToken() async => secureStorage
      ? const FlutterSecureStorage().read(key: 'github.token')
      : null;
  Future<String?> readGitHubAuth() async => secureStorage
      ? const FlutterSecureStorage().read(key: 'github.auth')
      : null;
  Future<void> storeGitHubAuth(String? value) async {
    if (!secureStorage) return;
    const storage = FlutterSecureStorage();
    if (value == null) {
      await storage.delete(key: 'github.auth');
    } else {
      await storage.write(key: 'github.auth', value: value);
    }
  }

  Future<void> storeToken(String? token) async {
    if (!secureStorage) return;
    const storage = FlutterSecureStorage();
    if (token == null) {
      await storage.delete(key: 'github.token');
    } else {
      await storage.write(key: 'github.token', value: token);
    }
  }

  Future<Map<String, dynamic>> status(String id, String? packageId) async {
    if (!android) return {};
    return Map<String, dynamic>.from(
      await channel.invokeMethod('status', {'id': id, 'package': packageId})
          as Map,
    );
  }

  Future<String?> installedDigest(String packageId, String identity) =>
      channel.invokeMethod<String>('installedDigest', {
        'package': packageId,
        'identity': identity,
      });

  Future<bool> retireInstalled(
    String id,
    String packageId,
    String job,
    String identity,
    String digest,
  ) async =>
      await channel.invokeMethod<bool>('retireInstalled', {
        'id': id,
        'package': packageId,
        'job': job,
        'identity': identity,
        'digest': digest,
      }) ==
      true;

  Future<String?> download(
    String id,
    String name,
    String url,
    String? packageId, {
    String? releaseTag,
    Map<String, dynamic>? asset,
  }) async {
    if (!android || !name.toLowerCase().endsWith('.apk')) {
      throw StateError('APK downloads require Android.');
    }
    return channel.invokeMethod<String>('download', {
      'id': id,
      'name': name,
      'url': url,
      'package': packageId,
      'releaseTag': releaseTag,
      'size': asset?['size'],
      'digest': asset?['digest'],
      'api': asset?['url'],
    });
  }

  Future<void> resumeDownload(String id, String job) =>
      channel.invokeMethod('resumeDownload', {'id': id, 'job': job});

  Future<void> installAutomatic(String id, String job) =>
      channel.invokeMethod('install', {'id': id, 'job': job});

  Future<void> renewDownload(String id, String job, String url) =>
      channel.invokeMethod('renewDownload', {'id': id, 'job': job, 'url': url});

  Future<void> install(String id) async {
    if (!android) throw StateError('APK installation requires Android.');
    await channel.invokeMethod('install', {'id': id});
  }

  Future<void> cancel(String id) => channel.invokeMethod('cancel', {'id': id});
  Future<void> uninstall(String packageId) =>
      channel.invokeMethod('uninstall', {'package': packageId});
  Future<void> launchApp(String packageId) async {
    if (!android) throw StateError('Opening installed apps requires Android.');
    await channel.invokeMethod('launchApp', {'package': packageId});
  }

  Future<bool> requestNotifications() async =>
      android && (await channel.invokeMethod<bool>('notifications')) == true;
  Future<void> notify(String id, String title, String body) async {
    if (android) {
      await channel.invokeMethod('notify', {
        'id': id,
        'title': title,
        'body': body,
      });
    }
  }

  Future<void> open(String url) async {
    final uri = Uri.parse(url);
    if (uri.scheme != 'https' && uri.scheme != 'http') {
      throw const FormatException('Unsupported link');
    }
    if (!await launchUrl(
      uri,
      mode: android ? LaunchMode.inAppBrowserView : LaunchMode.platformDefault,
    )) {
      throw StateError('Could not open this link.');
    }
  }
}
