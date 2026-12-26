import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';

import '../data/github_device_flow.dart';
import 'theme.dart';

const _verificationUrl = GitHubDeviceFlow.verificationUrl;
const _expired = 'The GitHub sign-in code expired. Try again.';
const _failed =
    'Could not connect to GitHub. Check your connection and try again.';

/// Only a confirmed session leaves the dialog. The caller owns persistence.
Future<GitHubDeviceSession?> showGitHubDeviceDialog(
  BuildContext context,
  GitHubDeviceFlow flow,
) => showDialog<GitHubDeviceSession>(
  context: context,
  builder: (_) => _DeviceDialog(flow),
);

class _DeviceDialog extends StatefulWidget {
  const _DeviceDialog(this.flow);
  final GitHubDeviceFlow flow;

  @override
  State<_DeviceDialog> createState() => _DeviceDialogState();
}

class _DeviceDialogState extends State<_DeviceDialog> {
  String? _userCode;
  String? _error;
  GitHubDeviceSession? _session;
  Timer? _timer;
  int _seconds = 0;
  int _attempt = 0;
  final _cancel = FocusNode(debugLabel: 'Cancel GitHub sign-in');

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _stop() {
    _attempt++;
    _timer?.cancel();
  }

  @override
  void dispose() {
    _stop();
    _cancel.dispose();
    super.dispose();
  }

  void _fail(String message) {
    _stop();
    setState(() {
      _userCode = null;
      _error = message;
    });
  }

  Future<void> _start() async {
    _stop();
    // Retry removes its own button. Restore a safe focus target before
    // a new account can appear under the controller's confirm button.
    if (_cancel.context != null) _cancel.requestFocus();
    final attempt = _attempt;
    bool cancelled() => !mounted || attempt != _attempt;
    setState(() => _error = null);
    try {
      final code = await widget.flow.start();
      if (cancelled()) return;
      if (code.verificationUrl != _verificationUrl ||
          !RegExp(r'^[A-Z0-9]{4}-[A-Z0-9]{4}$').hasMatch(code.userCode) ||
          code.userCode == code.deviceCode) {
        return _fail('GitHub returned an invalid sign-in code.');
      }
      int remaining() =>
          (code.expiresAt.difference(DateTime.now()).inMilliseconds / 1000)
              .ceil();
      final lifetime = remaining();
      if (lifetime <= 0) return _fail(_expired);
      setState(() {
        _userCode = code.userCode;
        _seconds = lifetime;
      });
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (cancelled()) return;
        if (timer.tick >= lifetime) return _fail(_expired);
        final left = remaining().clamp(0, lifetime - timer.tick);
        if (left == 0) return _fail(_expired);
        setState(() => _seconds = left);
      });
      final session = await widget.flow.poll(code, cancelled: cancelled);
      if (cancelled()) return;
      if (remaining() <= 0) return _fail(_expired);
      if (session == null) return _fail('GitHub sign-in was cancelled.');
      _stop();
      setState(() {
        _userCode = null;
        _session = session;
      });
    } on GitHubAuthException catch (error) {
      // Only show known explanations. Never surface a raw server response.
      if (!cancelled()) {
        _fail(switch (error.message) {
          _expired ||
          'GitHub sign-in was cancelled.' ||
          'GitHub sign-in is not enabled for this app.' ||
          'GitHub sign-in is not configured correctly.' ||
          'GitHub sign-in is rate limited. Try again later.' => error.message,
          _ => _failed,
        });
      }
    } catch (_) {
      if (!cancelled()) _fail(_failed);
    }
  }

  Widget _pair(String code, TextTheme text) {
    final expires =
        '${_seconds ~/ 60}:${(_seconds % 60).toString().padLeft(2, '0')}';
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 570;
        final qr = Semantics(
          image: true,
          label: 'QR code for $_verificationUrl',
          child: RepaintBoundary(
            key: const ValueKey('github-device-qr'),
            child: CustomPaint(
              size: Size.square(compact ? 222 : 259),
              painter: const _VerificationQr(),
            ),
          ),
        );
        final instructions = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Scan with your phone or visit', style: text.bodyLarge),
            Text(_verificationUrl, style: text.titleMedium),
            const SizedBox(height: 20),
            Text('Enter this code on GitHub', style: text.bodyLarge),
            const SizedBox(height: 8),
            Container(
              decoration: BoxDecoration(
                color: CoreColors.surface,
                borderRadius: BorderRadius.circular(14),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  code,
                  semanticsLabel: 'Code ${code.split('').join(' ')}',
                  style: text.headlineLarge?.copyWith(
                    fontFamily: 'monospace',
                    letterSpacing: 2,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text('Expires in $expires', style: text.bodyMedium),
          ],
        );
        if (compact) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [qr, const SizedBox(height: 16), instructions],
          );
        }
        return Row(
          children: [
            qr,
            const SizedBox(width: 28),
            Expanded(child: instructions),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final session = _session;
    final error = _error;
    final side = WidgetStateProperty.resolveWith<BorderSide?>(
      (states) => states.contains(WidgetState.focused)
          ? const BorderSide(width: 3, color: CoreColors.blue)
          : BorderSide.none,
    );
    return PopScope<GitHubDeviceSession>(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _stop();
      },
      child: Dialog(
        backgroundColor: CoreColors.background,
        insetPadding: const EdgeInsets.all(16),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.textScalerOf(context).scale(16) > 21 ? 900 : 720,
        ),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          session == null
                              ? 'Sign in to GitHub'
                              : 'Connect this account?',
                          style: text.headlineMedium,
                        ),
                      ),
                      const SizedBox(height: 20),
                      if (session != null) ...[
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            '@${session.login}',
                            style: text.titleLarge,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Core will use this GitHub account on this device to check for and download private releases.',
                          style: text.bodyLarge,
                        ),
                      ] else if (error != null)
                        Semantics(
                          liveRegion: true,
                          child: Text(error, style: text.bodyLarge),
                        )
                      else if (_userCode case final code?)
                        _pair(code, text)
                      else ...[
                        const LinearProgressIndicator(),
                        const SizedBox(height: 12),
                        const Text('Requesting a sign-in code…'),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 12,
                runSpacing: 8,
                children: [
                  FilledButton(
                    focusNode: _cancel,
                    autofocus: true,
                    style: ButtonStyle(
                      side: side,
                      backgroundColor: const WidgetStatePropertyAll(
                        CoreColors.surface,
                      ),
                      foregroundColor: const WidgetStatePropertyAll(
                        CoreColors.ink,
                      ),
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                  if (error != null || session != null)
                    FilledButton(
                      style: ButtonStyle(side: side),
                      onPressed: session == null
                          ? _start
                          : () => Navigator.of(context).pop(session),
                      child: Text(
                        session == null ? 'Try again' : 'Connect account',
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The public address is fixed. No account, pairing code or credential can
/// enter the QR payload. Preserve a white quiet zone of at least four cells.
class _VerificationQr extends CustomPainter {
  const _VerificationQr();
  static final _image = QrImage(
    QrCode.fromData(
      data: _verificationUrl,
      errorCorrectLevel: QrErrorCorrectLevel.Q,
    ),
  );

  @override
  void paint(Canvas canvas, Size size) {
    final count = _image.moduleCount;
    final cell = (size.shortestSide / (count + 8)).floorToDouble();
    final offset = ((size.shortestSide - count * cell) / 2).floorToDouble();
    final paint = Paint()
      ..color = Colors.white
      ..isAntiAlias = false;
    canvas.drawRect(Offset.zero & size, paint);
    paint.color = Colors.black;
    for (int row = 0; row < count; row++) {
      for (int col = 0; col < count; col++) {
        if (_image.isDark(row, col)) {
          canvas.drawRect(
            Rect.fromLTWH(offset + col * cell, offset + row * cell, cell, cell),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_VerificationQr oldDelegate) => false;
}
