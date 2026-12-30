import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Keep the original buttons (including focus nodes, callbacks and roles).
/// Both slots take the height of the taller label, even when stacked.
class PairedActions extends StatelessWidget {
  const PairedActions({super.key, required this.children, this.stack});
  final List<Widget> children;
  final bool? stack;

  static bool stackFor(BuildContext context, double width) =>
      width <
      2 * (108 * MediaQuery.textScalerOf(context).scale(14) / 14 + 28) + 12;

  @override
  Widget build(BuildContext context) {
    if (children.length != 2) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      );
    }
    Widget layout(bool vertical) {
      // IntrinsicHeight gives equal flex factors the maximum wrapped height
      // in a column, and stretches both buttons to the taller one in a row.
      return DefaultTextStyle.merge(
        textAlign: TextAlign.center,
        child: IntrinsicHeight(
          child: Flex(
            direction: vertical ? Axis.vertical : Axis.horizontal,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: children.first),
              const SizedBox(width: 12, height: 12),
              Expanded(child: children.last),
            ],
          ),
        ),
      );
    }

    final theme = Theme.of(context);
    final geometry = ButtonStyle(
      visualDensity: VisualDensity.standard,
      minimumSize: const WidgetStatePropertyAll(Size(48, 52)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      ),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      side: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.focused)
            ? const BorderSide(width: 3, color: CoreColors.blue)
            : null,
      ),
    );
    return Theme(
      data: theme.copyWith(
        textButtonTheme: TextButtonThemeData(
          style: geometry
              .copyWith(
                backgroundColor: const WidgetStatePropertyAll(
                  CoreColors.surface,
                ),
                side: WidgetStateProperty.resolveWith(
                  (states) => states.contains(WidgetState.focused)
                      ? const BorderSide(width: 3, color: CoreColors.blue)
                      : const BorderSide(color: CoreColors.neutral),
                ),
              )
              .merge(theme.textButtonTheme.style),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: geometry.merge(theme.filledButtonTheme.style),
        ),
      ),
      child: stack != null
          ? layout(stack!)
          : LayoutBuilder(
              builder: (context, box) =>
                  layout(stackFor(context, box.maxWidth)),
            ),
    );
  }
}

/// Keep both controls visible while the prompt scrolls. Even the actions
/// can scroll independently with an on-screen keyboard or very large type.
class CoreActionDialog extends StatelessWidget {
  const CoreActionDialog({
    super.key,
    required this.title,
    required this.content,
    required this.actions,
    this.scrollable = false,
  });
  final Widget title;
  final Widget content;
  final List<Widget> actions;
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    if (actions.length != 2) {
      return AlertDialog(
        title: title,
        content: content,
        actions: actions,
        scrollable: scrollable,
      );
    }
    // Resolve constraints outside AlertDialog's IntrinsicWidth.
    return LayoutBuilder(
      builder: (context, box) {
        const inset = EdgeInsets.all(16);
        const padding = EdgeInsets.fromLTRB(24, 12, 24, 24);
        final available = box.deflate(MediaQuery.viewInsetsOf(context) + inset);
        final width = (available.maxWidth - padding.horizontal).clamp(
          0.0,
          440.0,
        );
        return AlertDialog(
          insetPadding: inset,
          constraints: const BoxConstraints(maxWidth: 488),
          actionsAlignment: MainAxisAlignment.center,
          scrollable: true,
          title: title,
          contentPadding: const EdgeInsets.fromLTRB(24, 16, 24, 12),
          content: content,
          actionsPadding: padding,
          actions: [
            ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: width,
                maxWidth: width,
                maxHeight:
                    (available.maxHeight - padding.vertical).clamp(
                      0.0,
                      double.infinity,
                    ) *
                    0.65,
              ),
              child: SingleChildScrollView(
                child: PairedActions(
                  stack: PairedActions.stackFor(context, width),
                  children: actions,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
