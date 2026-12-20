import 'package:material_ui/material_ui.dart';

/// Install once at startup. Flutter still reports the original exception to
/// FlutterError.onError before asking for a replacement widget.
void installBuildActivityFallback() {
  final original = ErrorWidget.builder;
  ErrorWidget.builder = (details) => Builder(
    builder: (context) {
      final activity = context.findAncestorStateOfType<_BuildActivityState>();
      if (activity == null) return original(details);
      // A child could have failed inside a Row, or in a scrolling list with
      // unbounded height. Show recovery controls at the section level instead.
      activity.showFailure();
      return const SizedBox.shrink();
    },
  );
}

class BuildActivity extends StatefulWidget {
  const BuildActivity({super.key, required this.builder, required this.reload});

  final WidgetBuilder builder;
  final Future<void> Function() reload;

  @override
  State<BuildActivity> createState() => _BuildActivityState();
}

class _BuildActivityState extends State<BuildActivity> {
  bool failed = false;
  bool retrying = false;
  bool pending = false;

  void showFailure() {
    if (pending || failed) return;
    pending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        setState(() {
          pending = false;
          failed = true;
        });
      }
    });
  }

  Future<void> retry() async {
    if (retrying) return;
    setState(() => retrying = true);
    try {
      await widget.reload();
      if (mounted) setState(() => failed = false);
    } finally {
      if (mounted) setState(() => retrying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!failed) return Builder(builder: widget.builder);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Core couldn’t display build activity.'),
        TextButton(
          onPressed: retrying ? null : retry,
          child: Text(retrying ? 'Refreshing…' : 'Retry'),
        ),
      ],
    );
  }
}
