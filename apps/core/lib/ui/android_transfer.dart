import '../domain/project.dart';

// A paused transfer still owns its partial file. Only the downloader can tell
// an interruption from a slow transfer, so never infer it from the percentage.
class AndroidTransfer {
  const AndroidTransfer(this.progress, this.label, {this.recover});

  final double? progress;
  final String label;
  final String? recover;

  // Rolling tags can move during an interruption. Match every available
  // identifier against the same APK before showing a version or changelog.
  static bool matchesRelease(Release release, Map<String, dynamic> data) {
    if (release.tag != data['releaseTag']) return false;
    final api = data['assetApi'] ?? data['api'];
    final digest = data['targetDigest'];
    if (api == null && digest == null) return false;
    return release.apks.any((asset) {
      if (digest != null && digest != asset['digest']) return false;
      if (api == null) return true;
      final id = asset['id'];
      return api is String &&
          api == asset['url'] &&
          (id == null || api.endsWith('/releases/assets/$id'));
    });
  }

  static AndroidTransfer? read(Map<String, dynamic>? data) {
    if (data == null) return null;
    switch (data['phase']) {
      case 'ready':
        return const AndroidTransfer(1, 'Download ready to install');
      case 'installing':
        return AndroidTransfer(null, switch (data['installStep']) {
          'writing' => 'Verifying and preparing APK…',
          'confirming' || 'waiting' => 'Confirm installation in Android',
          _ => 'Waiting for Android to finish…',
        });
      case 'downloading':
        final raw = data['progress'];
        final progress = raw is num && raw.isFinite
            ? raw.clamp(0, 1).toDouble()
            : null;
        // Older Android workers provide only the offline and signed-link fields.
        final recovery =
            data['recovery'] ??
            (data['offline'] == true
                ? 'offline'
                : data['job'] != null
                ? 'refresh'
                : null);
        final (status, recover) = switch (recovery) {
          'offline' => ('Offline · Waiting for internet', null),
          'paused' => ('Download paused', 'Resume download'),
          'retrying' => ('Waiting to retry', 'Retry now'),
          'refresh' => ('Waiting for a new download link', 'Retry now'),
          _ => (progress == null ? 'Downloading…' : 'Downloading', null),
        };
        return AndroidTransfer(
          progress,
          progress == null ? status : '$status · ${(progress * 100).round()}%',
          recover: recover,
        );
      default:
        return null;
    }
  }
}
