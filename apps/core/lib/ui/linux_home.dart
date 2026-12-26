import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitType;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/library.dart';
import '../data/linux_game.dart';
import '../domain/project.dart';
import '../platform/linux_gamepad.dart';
import '../platform/linux_store.dart';
import 'details_screen.dart';
import 'game_art.dart';
import 'library_screen.dart';

Widget coreHome(Library library) {
  if (!library.device.linux || !LinuxStore.supported) {
    return LibraryScreen(library: library);
  }
  return AnimatedBuilder(
    animation: library,
    builder: (context, _) {
      final games = library.projects
          .where((p) => p.linuxX64?['schema'] == 1)
          .toList();
      if (games.isEmpty) return LibraryScreen(library: library);
      return GameLibrary(library: library, projects: games);
    },
  );
}

const _background = Color(0xff101921);
const _panel = Color(0xff1d303c);
const _white = Color(0xfff7f5ea);
const _muted = Color(0xffb6c8cd);
const _accent = Color(0xff99efd4);

class GameLibrary extends StatefulWidget {
  const GameLibrary({
    super.key,
    required this.library,
    required this.projects,
    this.offline,
    this.store,
    this.cache,
  });
  final Library library;
  final List<Project> projects;
  final Directory? offline, cache;
  final LinuxStore? store;
  @override
  State<GameLibrary> createState() => _GameLibraryState();
}

class _GameLibraryState extends State<GameLibrary> with WidgetsBindingObserver {
  late final List<LinuxGame> games;
  late final LinuxGamepad gamepad;
  int index = 0;
  bool active = true;
  final primary = FocusNode(debugLabel: 'Game action');
  LinuxGame get game => games[index];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    games = [
      for (final project in widget.projects)
        LinuxGame(
          widget.library,
          project,
          offline: widget.offline,
          store: widget.store,
          cache: widget.cache,
        ),
    ];
    for (final item in games) {
      item.addListener(redraw);
      unawaited(item.refresh());
    }
    gamepad = LinuxGamepad(onKey: pad)..start();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    active = state == AppLifecycleState.resumed;
    if (active && game.external) game.refresh();
  }

  void redraw() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    gamepad.dispose();
    primary.dispose();
    for (final item in games) {
      item.removeListener(redraw);
      item.dispose();
    }
    super.dispose();
  }

  void focusAction() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        primary.requestFocus();
      }
    });
  }

  void pad(LogicalKeyboardKey key) {
    if (!mounted ||
        !active ||
        games.any((g) => g.action == GameAction.running)) {
      return;
    }
    final node = FocusManager.instance.primaryFocus;
    if (key == LogicalKeyboardKey.escape) {
      if (Navigator.canPop(context)) {
        Navigator.maybePop(context);
      } else {
        focusAction();
        redraw();
      }
      return;
    }
    if (node == null || node.context == null || node is FocusScopeNode) {
      FocusScope.of(context).nextFocus();
      return;
    }
    final direction = {
      LogicalKeyboardKey.arrowLeft: TraversalDirection.left,
      LogicalKeyboardKey.arrowRight: TraversalDirection.right,
      LogicalKeyboardKey.arrowDown: TraversalDirection.down,
      LogicalKeyboardKey.arrowUp: TraversalDirection.up,
    }[key];
    if (direction != null) {
      node.focusInDirection(direction);
    } else if (key == LogicalKeyboardKey.enter) {
      Actions.maybeInvoke(node.context!, const ActivateIntent());
    } else if (key == LogicalKeyboardKey.tab) {
      node.nextFocus();
    } else if (key == LogicalKeyboardKey.shiftLeft) {
      node.previousFocus();
    }
  }

  void message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> access() async {
    final token = await askForGitHubToken(context, widget.library, message);
    if (!mounted || token == null) return;
    try {
      await widget.library.connect(token.isEmpty ? null : token);
      if (mounted) {
        for (final item in games) {
          item.refresh();
        }
      }
    } catch (_) {
      message(
        'Could not save GitHub access. Check the token and your desktop keyring.',
      );
    }
  }

  Future<void> apps() async {
    final project = await Navigator.push<Project>(
      context,
      MaterialPageRoute(
        builder: (context) => LibraryScreen(
          library: widget.library,
          onGames: (p) => Navigator.pop(context, p),
        ),
      ),
    );
    if (!mounted) return;
    if (project != null) {
      setState(
        () => index = games.indexWhere((g) => g.project.id == project.id),
      );
    }
    for (final item in games) {
      item.select(widget.library.prefersDevelopment(item.project));
      item.refresh();
    }
    focusAction();
  }

  Future<bool> confirm(String title, String text, String verb) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              autofocus: true,
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(verb),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> install() async {
    final item = game;
    if (item.differentChannel &&
        !await confirm(
          'Switch release channel?',
          'Replace the installed build with ${item.dev ? 'Development' : 'Stable'} ${item.offer!.version}? Your saves stay on this device.',
          'Switch',
        )) {
      return;
    }
    if (!mounted) return;
    await item.install();
    focusAction();
  }

  Future<void> remove() async {
    final item = game;
    if (await confirm(
          'Remove ${item.project.name}?',
          'Only managed game files will be removed. Your saves and profiles stay on this device.',
          'Remove',
        ) &&
        mounted) {
      await item.uninstall();
    }
    focusAction();
  }

  Future<void> play() async {
    if (games.any((g) => g.action == GameAction.running)) return;
    gamepad.dispose();
    await game.play();
    if (!mounted) return;
    gamepad.start();
    focusAction();
    try {
      await const MethodChannel(
        'dev.khonager.core/window',
      ).invokeMethod<void>('present');
    } on MissingPluginException {
      // The widget test host has no desktop window.
    } on PlatformException {
      // The OS still decides which window receives focus.
    }
  }

  Widget button(
    String title,
    IconData icon,
    VoidCallback? press, {
    bool main = false,
    bool selected = false,
    FocusNode? node,
    bool auto = false,
  }) {
    return FilledButton.icon(
      autofocus: auto,
      focusNode: node,
      style: ButtonStyle(
        minimumSize: WidgetStatePropertyAll(Size(0, main ? 60 : 50)),
        padding: WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: main ? 25 : 17, vertical: 12),
        ),
        textStyle: WidgetStatePropertyAll(
          TextStyle(fontSize: main ? 20 : 16, fontWeight: FontWeight.w700),
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        ),
        side: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.focused)
              ? const BorderSide(width: 3, color: Color(0xffffdc74))
              : const BorderSide(color: Color(0x336c8b97)),
        ),
        backgroundColor: WidgetStatePropertyAll(
          press == null
              ? const Color(0xff273642)
              : main
              ? _accent
              : selected
              ? const Color(0xff27574f)
              : const Color(0xff22333f),
        ),
        foregroundColor: WidgetStatePropertyAll(
          press == null
              ? _muted
              : main
              ? _background
              : selected
              ? _accent
              : _white,
        ),
        overlayColor: const WidgetStatePropertyAll(Color(0x18ffffff)),
      ),
      onPressed: press,
      icon: Icon(icon, size: main ? 26 : 21),
      label: Text(title),
    );
  }

  Widget chooser(int i) {
    final item = games[i];
    final selected = i == index;
    final fighter = item.project.id == 'shadow-strike-arena';
    final installed = item.installed != null;
    final label = item.action == GameAction.running
        ? 'Playing'
        : installed
        ? (item.canInstall && !item.differentChannel
              ? 'Update available'
              : 'Installed')
        : item.canInstall
        ? 'Ready to install'
        : item.checking
        ? 'Checking…'
        : item.needsAccess
        ? 'Private releases'
        : 'No Linux build';
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: FilledButton(
        onPressed: () => setState(() => index = i),
        style: ButtonStyle(
          alignment: Alignment.centerLeft,
          padding: const WidgetStatePropertyAll(EdgeInsets.all(16)),
          foregroundColor: const WidgetStatePropertyAll(_white),
          backgroundColor: WidgetStatePropertyAll(
            selected ? const Color(0xff233e42) : _panel,
          ),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(19)),
          ),
          side: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.focused)
                ? const BorderSide(width: 3, color: Color(0xffffdc74))
                : BorderSide(
                    width: 1.5,
                    color: selected ? _accent : Colors.transparent,
                  ),
          ),
        ),
        child: Row(
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: !fighter
                    ? const Color(0xffffda77)
                    : const Color(0xffff9980),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Icon(
                  fighter ? Icons.bolt_rounded : Icons.casino_rounded,
                  color: _background,
                  size: 29,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.project.name,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 14,
                      color: selected ? _accent : _muted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget actionRow() {
    final g = game;
    final build = g.offer;
    final installed = g.installed;
    final busy = g.action;
    final canCancel =
        busy == GameAction.downloading || busy == GameAction.installing;
    final state = switch (busy) {
      GameAction.downloading =>
        'Downloading ${(g.bytes / 1000000).toStringAsFixed(1)} / ${(build!.size / 1000000).toStringAsFixed(1)} MB',
      GameAction.installing => 'Verifying and installing…',
      GameAction.removing => 'Removing game files…',
      GameAction.checking => 'Checking installed files…',
      GameAction.running => 'Playing · Quit the game to return here',
      null when g.external => 'Game in use · Close it before making changes',
      null when g.problem != null => g.problem!,
      null when g.canInstall =>
        '${g.differentChannel
            ? 'Switch to'
            : installed == null
            ? 'Available'
            : 'Update to'} ${build!.version}  ·  ${(build.size / 1000000).toStringAsFixed(1)} MB${build.local != null ? '  ·  Included offline' : ''}',
      null when installed != null && !g.differentChannel =>
        'Ready to play offline',
      _ when g.checking => 'Checking releases…',
      _ when g.needsAccess => 'Connect to check for compatible private builds.',
      _ => 'No compatible ${g.dev ? 'development' : 'stable'} build available',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          state,
          style: TextStyle(
            fontSize: 17,
            color: g.problem != null ? const Color(0xffffb29b) : _white,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 16),
        if (canCancel) ...[
          LinearProgressIndicator(
            value: busy == GameAction.downloading
                ? g.bytes / build!.size
                : null,
            color: _accent,
            backgroundColor: _background,
          ),
          const SizedBox(height: 12),
        ],
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            if (canCancel)
              button(
                'Cancel',
                Icons.close_rounded,
                g.cancel,
                main: true,
                node: primary,
                auto: true,
              )
            else if (!g.locked) ...[
              if (installed != null)
                button(
                  'Play',
                  Icons.play_arrow_rounded,
                  play,
                  main: true,
                  node: primary,
                  auto: true,
                ),
              if (g.canInstall)
                button(
                  g.problem != null
                      ? 'Retry'
                      : installed == null
                      ? 'Install'
                      : g.differentChannel
                      ? 'Switch build'
                      : 'Update',
                  Icons.download_rounded,
                  install,
                  main: installed == null,
                  node: installed == null ? primary : null,
                  auto: installed == null,
                ),
              if (installed == null && !g.canInstall)
                button(
                  g.needsAccess ? 'Connect GitHub' : 'Check again',
                  g.needsAccess
                      ? Icons.lock_open_rounded
                      : Icons.refresh_rounded,
                  g.needsAccess ? access : g.refresh,
                  main: true,
                  node: primary,
                  auto: true,
                ),
              if (installed != null)
                button('Remove', Icons.delete_outline_rounded, remove),
            ] else if (g.external)
              button(
                'Check again',
                Icons.refresh_rounded,
                g.refresh,
                node: primary,
                auto: true,
              ),
          ],
        ),
      ],
    );
  }

  Widget hero(bool compact) {
    final g = game;
    final record = g.installed;
    final sha = record?['sha'] as String?;
    final fight = g.project.id == 'shadow-strike-arena';
    return LayoutBuilder(
      builder: (context, box) {
        final art = !compact && box.maxWidth > 665;
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            gradient: LinearGradient(
              colors: fight
                  ? const [Color(0xff2b2938), Color(0xff533740)]
                  : const [Color(0xff1b323d), Color(0xff174749)],
            ),
          ),
          child: Stack(
            children: [
              if (art)
                Positioned(
                  right: 0,
                  top: 0,
                  width: box.maxWidth * .49,
                  height: box.maxWidth * .355,
                  child: ClipRRect(
                    borderRadius: const BorderRadius.only(
                      topRight: Radius.circular(28),
                    ),
                    child: fight
                        ? const Center(
                            child: Icon(
                              Icons.bolt_rounded,
                              color: Color(0xffff9980),
                              size: 218,
                            ),
                          )
                        : const CustomPaint(painter: GameArt()),
                  ),
                ),
              Padding(
                padding: EdgeInsets.all(compact ? 22 : 36),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'LINUX   /   X86_64',
                      style: TextStyle(
                        color: _accent,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 2,
                      ),
                    ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: art ? box.maxWidth * .47 : null,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            fight ? 'Shadow Strike Arena' : g.project.name,
                            style: TextStyle(
                              color: _white,
                              fontSize: compact
                                  ? 36
                                  : fight
                                  ? 44
                                  : 55,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -1.6,
                              height: 1.03,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            g.project.description,
                            style: const TextStyle(
                              color: _muted,
                              fontSize: 18,
                              height: 1.44,
                            ),
                          ),
                          const SizedBox(height: 22),
                          Text(
                            record == null
                                ? 'Not installed'
                                : 'Installed  ${record['version']}   ·   ${record['dev'] == true ? 'Development' : 'Stable'}${sha == null ? '' : '   ·   ${sha.substring(0, 7)}'}',
                            style: const TextStyle(
                              fontSize: 16,
                              color: _accent,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 34),
                    actionRow(),
                    const SizedBox(height: 26),
                    const Divider(color: Color(0x3969989d)),
                    const SizedBox(height: 14),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        const Text(
                          'Channel   ',
                          style: TextStyle(color: _muted, fontSize: 16),
                        ),
                        for (final dev in [false, true])
                          button(
                            dev ? 'Development' : 'Stable',
                            g.dev == dev
                                ? Icons.check_circle_rounded
                                : Icons.circle_outlined,
                            g.locked ? null : () => g.select(dev),
                            selected: g.dev == dev,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final lib = widget.library;
    return Scaffold(
      backgroundColor: _background,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            final compact = box.maxWidth < 970;
            return SingleChildScrollView(
              padding: EdgeInsets.all(compact ? 20 : 36),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1440),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 14,
                        runSpacing: 12,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          const Icon(
                            Icons.sports_esports_rounded,
                            size: 42,
                            color: _accent,
                          ),
                          const Text(
                            'Core',
                            style: TextStyle(
                              fontSize: 34,
                              color: _white,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -1,
                            ),
                          ),
                          const SizedBox(width: 10),
                          button('Apps & builds', Icons.apps_rounded, apps),
                          button('Refresh', Icons.refresh_rounded, () {
                            for (final g in games) {
                              g.refresh();
                            }
                          }),
                          button(
                            lib.github.connected
                                ? 'GitHub connected'
                                : 'GitHub access',
                            Icons.key_rounded,
                            access,
                          ),
                          button(
                            'Exit Core',
                            Icons.logout_rounded,
                            games.any((g) => g.action != null)
                                ? null
                                : () async {
                                    if (await confirm(
                                      'Exit Core?',
                                      'Return to your desktop or Steam library.',
                                      'Exit',
                                    )) {
                                      await ServicesBinding.instance
                                          .exitApplication(
                                            AppExitType.cancelable,
                                          );
                                    }
                                  },
                          ),
                        ],
                      ),
                      const SizedBox(height: 30),
                      Flex(
                        direction: compact ? Axis.vertical : Axis.horizontal,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: compact ? null : 305,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'My games',
                                  style: TextStyle(
                                    fontSize: 25,
                                    fontWeight: FontWeight.bold,
                                    color: _white,
                                  ),
                                ),
                                const SizedBox(height: 18),
                                for (var i = 0; i < games.length; i++)
                                  chooser(i),
                                if (!compact) ...[
                                  const SizedBox(height: 14),
                                  Text(
                                    game.notice ??
                                        (game.needsAccess
                                            ? 'Connect GitHub to check private releases. Installed games work offline.'
                                            : 'Refresh to check for updates. You choose when to install.'),
                                    style: const TextStyle(
                                      color: _muted,
                                      fontSize: 16,
                                      height: 1.5,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: 26, height: 12),
                          if (compact)
                            hero(true)
                          else
                            Expanded(child: hero(false)),
                        ],
                      ),
                      if (compact && game.notice != null)
                        Text(
                          game.notice!,
                          style: const TextStyle(color: _muted),
                        ),
                      const SizedBox(height: 24),
                      const Text(
                        'D-pad  Move       A  Select       B  Back       LB / RB  Cycle controls',
                        style: TextStyle(
                          fontSize: 15,
                          color: _muted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
