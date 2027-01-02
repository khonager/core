import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitType, PointerDeviceKind;

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'paired_actions.dart';

import '../data/android_updates.dart';
import '../data/update_queue.dart';
import '../data/deck_update_badge.dart';
import '../data/deck_updates.dart';
import '../data/windows_updates.dart';
import '../data/core_updater.dart';
import '../data/library.dart';
import '../data/github_device_flow.dart';
import '../data/github.dart';
import '../data/linux_game.dart';
import '../domain/project.dart';
import '../platform/linux_gamepad.dart';
import '../platform/linux_store.dart';
import '../platform/steam_library.dart';
import 'details_screen.dart';
import 'desktop_filter.dart';
import 'github_device_dialog.dart';
import 'theme.dart';
import 'library_screen.dart';
import 'paired_devices.dart';
import 'catalog_session.dart';
import 'trusted_devices.dart';
import 'updates_screen.dart';

Widget coreHome(Library library) {
  if (!library.device.linux &&
      (library.device.android ||
          library.device.windows ||
          library.device.host == TargetPlatform.macOS)) {
    return _LibraryWithDevices(library);
  }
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

class _LibraryWithDevices extends StatefulWidget {
  const _LibraryWithDevices(this.library);
  final Library library;
  @override
  State<_LibraryWithDevices> createState() => _LibraryWithDevicesState();
}

class _LibraryWithDevicesState extends State<_LibraryWithDevices> {
  bool devices = false;

  @override
  void initState() {
    super.initState();
    final lib = widget.library;
    if (lib.device.android || lib.device.windowsX64) {
      // Android delegates consent to the OS. Windows has no custom review.
      lib.updates ??= UpdateQueue(
        lib.device.android ? AndroidUpdates(lib) : WindowsUpdates(lib),
        (_, _, _) async => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final library = widget.library;
    return AnimatedBuilder(
      animation: library,
      builder: (context, _) {
        final eos = library.projects
            .where((p) => p.developmentFeed)
            .firstOrNull;
        final supportsUpdates =
            library.device.android || library.device.windowsX64;
        final supportsDevices = eos != null || !library.device.android;
        if (!supportsUpdates && !supportsDevices) {
          return LibraryScreen(library: library);
        }
        NavigationBar menu([BuildContext? route]) => NavigationBar(
          selectedIndex: route != null
              ? 1
              : devices
              ? (supportsUpdates ? 2 : 1)
              : 0,
          onDestinationSelected: (i) {
            if (supportsUpdates && i == 1) {
              if (route != null) return;
              if (devices) setState(() => devices = false);
              Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (page) =>
                      UpdatesScreen.shared(library.updates!, menu: menu(page)),
                ),
              );
              return;
            }
            if (route != null) Navigator.pop(route);
            setState(() => devices = i != 0);
          },
          destinations: [
            const NavigationDestination(
              icon: Icon(Icons.apps_rounded),
              label: 'Library',
            ),
            if (supportsUpdates)
              const NavigationDestination(
                icon: Icon(Icons.system_update_alt_rounded),
                label: 'Updates',
              ),
            if (supportsDevices)
              const NavigationDestination(
                icon: Icon(Icons.devices),
                label: 'Devices',
              ),
          ],
        );
        return PopScope(
          canPop: !devices,
          onPopInvokedWithResult: (popped, result) {
            if (!popped && devices) setState(() => devices = false);
          },
          child: Scaffold(
            body: devices
                ? !library.device.android
                      ? TrustedDevices(library)
                      : PairedDevices(
                          project: eos!,
                          manageOnly: true,
                          session: (_) => TrustedDevices(library),
                          savedDevices: () =>
                              library.preferences.get(TrustedDevices.optIn) ==
                              true,
                          temporarySession: (_) => CatalogSession(library),
                        )
                : LibraryScreen(library: library),
            bottomNavigationBar: menu(),
          ),
        );
      },
    );
  }
}

class GameLibrary extends StatefulWidget {
  const GameLibrary({
    super.key,
    required this.library,
    required this.projects,
    this.offline,
    this.store,
    this.cache,
    this.updater,
    this.steam,
  });
  final Library library;
  final List<Project> projects;
  final Directory? offline, cache;
  final LinuxStore? store;
  final CoreUpdater? updater;
  final SteamLibrary? steam;
  @override
  State<GameLibrary> createState() => _GameLibraryState();
}

class _GameLibraryState extends State<GameLibrary> with WidgetsBindingObserver {
  late final List<LinuxGame> games;
  late final LinuxGamepad gamepad;
  late final CoreUpdater core;
  late final updatesSource = DeckUpdates(games, core);
  late final queue = UpdateQueue(updatesSource, confirm, allowAppend: true);
  late final DeckUpdateBadge updateBadge;
  bool _libraryVisible = false;
  int index = 0;
  bool active = true;
  final primary = FocusNode(debugLabel: 'Game action');
  late final choices = List.generate(
    games.length,
    (i) => FocusNode(debugLabel: 'Game $i'),
  );
  final inputClock = Stopwatch()..start();
  final lastInput = <LogicalKeyboardKey, (bool, int)>{};
  FocusHighlightStrategy? oldHighlight;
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
      unawaited(loadIcon(item));
      unawaited(item.refresh(force: false));
    }
    final manager = FocusManager.instance;
    manager.addEarlyKeyEventHandler(keyboard);
    gamepad = LinuxGamepad(onKey: pad)..start();
    core =
        widget.updater ??
        CoreUpdater(cache: games.first.cache, quota: widget.library.coreQuota);
    core.addListener(redraw);
    queue.addListener(redraw);
    updateBadge = DeckUpdateBadge(updatesSource, queue);
    widget.library.gameCatalog?.addListener(addTitles);
    addTitles();
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    active = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Wait for the outgoing view's focus listeners to detach.
      oldHighlight = manager.highlightStrategy;
      manager.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
      unawaited(
        core.start().then((_) async {
          if (mounted) {
            await core.installer.cleanOldVersions(
              widget.library.preferences.getBool('linux.keepPrevious') ?? false,
            );
          }
        }),
      );
      unawaited(syncSteam(quiet: true));
    });
  }

  // Append titles without replacing active transfers, selection or focus.
  void addTitles() {
    final catalog = widget.library.gameCatalog;
    if (catalog == null || !mounted) return;
    for (final entry in catalog.current.entries.values) {
      if (entry.title == null ||
          games.any((g) => g.project.id == entry.id) ||
          widget.library.projects.any((p) => p.id == entry.id)) {
        continue;
      }
      final item = LinuxGame(
        widget.library,
        entry.newProject,
        offline: widget.offline,
        store: widget.store,
        cache: widget.cache,
      );
      choices.add(FocusNode(debugLabel: 'Game ${games.length}'));
      games.add(item);
      updateBadge.watch(item);
      item.addListener(redraw);
      unawaited(item.refresh(force: false));
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _libraryVisible = ModalRoute.isCurrentOf(context) ?? true;
    updateBadge.visible = active && _libraryVisible;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    active = state == AppLifecycleState.resumed;
    updateBadge.visible = active && _libraryVisible;
    if (!active) {
      gamepad.dispose();
    } else if (!playing) {
      gamepad.start();
      unawaited(game.refreshLocal());
      if (FocusManager.instance.primaryFocus is FocusScopeNode) focusAction();
    }
  }

  void redraw() {
    if (!mounted) return;
    setState(() {
      if (!visible(game.project)) {
        final next = games.indexWhere((g) => visible(g.project));
        if (next >= 0) index = next;
      }
    });
  }

  @override
  void dispose() {
    widget.library.gameCatalog?.removeListener(addTitles);
    WidgetsBinding.instance.removeObserver(this);
    gamepad.dispose();
    updateBadge.dispose();
    queue.removeListener(redraw);
    queue.dispose();
    core.removeListener(redraw);
    core.dispose();
    FocusManager.instance.removeEarlyKeyEventHandler(keyboard);
    if (oldHighlight case final previous?) {
      FocusManager.instance.highlightStrategy = previous;
    }
    primary.dispose();
    for (final choice in choices) {
      choice.dispose();
    }
    for (final item in games) {
      item.removeListener(redraw);
      item.dispose();
    }
    super.dispose();
  }

  void focusAction() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        if (primary.context != null && primary.canRequestFocus) {
          reveal(primary);
        } else if (choices[index].context != null) {
          reveal(choices[index]);
        }
      }
    });
  }

  bool get playing => games.any((g) => g.action == GameAction.running);

  void reveal(FocusNode node) {
    node.requestFocus();
    final target = node.context;
    if (target != null && target.mounted) {
      Scrollable.ensureVisible(target, alignment: .5);
    }
  }

  // Steam Input can emit keyboard events alongside SDL. Keep text editing
  // and modified shortcuts on Flutter's normal keyboard path.
  KeyEventResult keyboard(KeyEvent event) {
    if (!mounted || !active || playing) return KeyEventResult.ignored;
    final hardware = HardwareKeyboard.instance;
    if (hardware.isControlPressed ||
        hardware.isAltPressed ||
        hardware.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    final key = switch (event.logicalKey) {
      LogicalKeyboardKey.gameButtonA ||
      LogicalKeyboardKey.numpadEnter => LogicalKeyboardKey.enter,
      LogicalKeyboardKey.gameButtonB => LogicalKeyboardKey.escape,
      LogicalKeyboardKey.gameButtonLeft1 => LogicalKeyboardKey.shiftLeft,
      LogicalKeyboardKey.gameButtonRight1 => LogicalKeyboardKey.tab,
      LogicalKeyboardKey.tab when hardware.isShiftPressed =>
        LogicalKeyboardKey.shiftLeft,
      LogicalKeyboardKey.tab ||
      LogicalKeyboardKey.enter ||
      LogicalKeyboardKey.escape ||
      LogicalKeyboardKey.arrowUp ||
      LogicalKeyboardKey.arrowDown ||
      LogicalKeyboardKey.arrowLeft ||
      LogicalKeyboardKey.arrowRight => event.logicalKey,
      _ => null,
    };
    if (key == null ||
        FocusManager.instance.primaryFocus?.context
                ?.findAncestorWidgetOfExactType<EditableText>() !=
            null) {
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent ||
        (event is KeyRepeatEvent &&
            key != LogicalKeyboardKey.enter &&
            key != LogicalKeyboardKey.escape)) {
      pad(key, keyboardInput: true);
    }
    return KeyEventResult.handled;
  }

  void pad(LogicalKeyboardKey key, {bool keyboardInput = false}) {
    if (!mounted ||
        !active ||
        games.any((g) => g.action == GameAction.running)) {
      return;
    }
    final now = inputClock.elapsedMilliseconds;
    final previous = lastInput[key];
    if (previous != null &&
        previous.$1 != keyboardInput &&
        now - previous.$2 < 90) {
      return;
    }
    lastInput[key] = (keyboardInput, now);
    final node = FocusManager.instance.primaryFocus;
    if (key == LogicalKeyboardKey.escape) {
      if (Navigator.canPop(context)) {
        Navigator.maybePop(context);
      } else if (!visible(game.project)) {
        setState(() {
          filter.group = CatalogGroup.all;
        });
        focusAction();
      } else if (queue.operation(game.project.id) != null) {
        focusAction();
      } else if (game.action == GameAction.downloading ||
          game.action == GameAction.installing) {
        game.cancel();
      } else if (primary.hasPrimaryFocus) {
        reveal(choices[index]);
      } else {
        focusAction();
        redraw();
      }
      return;
    }
    if (node == null || node.context == null || node is FocusScopeNode) {
      if (ModalRoute.of(context)?.isCurrent == true) {
        focusAction();
        redraw();
      } else {
        node?.nextFocus();
      }
      return;
    }
    if (ModalRoute.of(context)?.isCurrent == true) {
      final choice = choices.indexOf(node);
      if (choice >= 0 && key == LogicalKeyboardKey.arrowRight) {
        setState(() => index = choice);
        focusAction();
        return;
      }
      if (node == primary && key == LogicalKeyboardKey.arrowLeft) {
        reveal(choices[index]);
        return;
      }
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

  late final steam = widget.steam ?? SteamLibrary(store: widget.store);
  bool steamSaving = false;
  String? get steamAccount {
    final value = widget.library.preferences.get(SteamLibrary.preference);
    return value is String ? value : null;
  }

  Future<void> syncSteam({bool quiet = false}) async {
    final account = steamAccount;
    if (account == null || steamSaving || !mounted) return;
    setState(() => steamSaving = true);
    try {
      final status = await steam.sync(
        account,
        games.map((g) => g.project).toList(),
      );
      if (!mounted) return;
      if (status.startsWith(SteamLibrary.review) && !quiet) {
        final help = await showDialog<bool>(
          context: context,
          builder: (context) => CoreActionDialog(
            title: const Text('Check Elements of Survival'),
            content: const Text(
              'A shortcut may be manual or have its own history or artwork. Core has left it in place. You can keep both, or hide one in Steam without deleting it.',
            ),
            actions: [
              TextButton(
                autofocus: true,
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Keep both'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Show how to hide one'),
              ),
            ],
          ),
        );
        if (help == true && mounted) {
          await showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('Review in Steam'),
              content: const Text(
                'Open Properties for each shortcut. Core’s Target ends in /elemental/current/launch. Keep the entry with your preferred controls and play history. On the other one choose Manage → Hide this game. Hidden Games lets you undo this.',
              ),
              actions: [
                TextButton(
                  autofocus: true,
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Close'),
                ),
              ],
            ),
          );
        }
      } else if (!quiet ||
          status.startsWith('Added ') ||
          status.startsWith('Updated ') ||
          status.contains('Synced Steam artwork') ||
          status.startsWith(SteamLibrary.review)) {
        message(status);
      }
    } catch (_) {
      message(SteamLibrary.failed);
    } finally {
      if (mounted) setState(() => steamSaving = false);
    }
  }

  Future<void> steamSettings() async {
    if (steamSaving) {
      message('Checking installed Steam shortcuts…');
      return;
    }
    try {
      final accounts = steam.accounts();
      final saved = steamAccount;
      final picked = await showDialog<String>(
        context: context,
        builder: (context) => CoreActionDialog(
          title: const Text('Steam library'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Sync installed games and missing artwork to one account. Keep custom images and Steam IDs. Core backs up the list before repairing verified duplicates.',
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Sync waits while Steam is running. In Desktop Mode, exit Steam fully and open Core outside Steam. Start Steam again after sync.',
                  ),
                  const SizedBox(height: 14),
                  if (accounts.isEmpty)
                    const Text(
                      'No native Steam account found. Sign in to Steam on this device first.',
                    ),
                  for (final id in accounts)
                    FilledButton(
                      onPressed: () => Navigator.pop(context, id),
                      child: Text(
                        id == saved
                            ? 'Sync account $id'
                            : 'Enable for account $id',
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            if (saved != null)
              TextButton(
                onPressed: () => Navigator.pop(context, ''),
                child: const Text('Turn off auto-add'),
              ),
            TextButton(
              autofocus: true,
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
      if (!mounted || picked == null) return;
      final prefs = widget.library.preferences;
      if (picked.isEmpty) {
        if (!await prefs.remove(SteamLibrary.preference)) {
          throw StateError('Could not save');
        }
        message('Auto-add off. Existing Steam shortcuts are unchanged.');
      } else {
        if (!await prefs.setString(SteamLibrary.preference, picked)) {
          throw StateError('Could not save');
        }
        await syncSteam();
      }
    } catch (_) {
      message(SteamLibrary.failed);
    }
  }

  Future<void> access() async {
    final lib = widget.library;
    final auth = lib.auth;
    final configured = auth is GitHubDeviceFlow && auth.configured;
    final connected = lib.github.connected;
    final action = await showDialog<String>(
      context: context,
      builder: (context) => CoreActionDialog(
        title: Text(game.isPrivate ? 'Private games' : 'GitHub sign-in'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Text(
              [
                'Core updates and public games work without signing in.',
                if (connected)
                  'Disconnect to remove stored access on this device. To revoke access on GitHub, go to Settings → Applications → Authorized GitHub Apps.',
                if (configured)
                  'Approve on your phone. Core saves access in the system keyring and can retry limited Core and EOS checks with your GitHub allowance.'
                else
                  'Phone sign-in is not configured in this build. The Core owner needs to enable GitHub App Device Flow and set CORE_GITHUB_CLIENT_ID for the next build.',
              ].join('\n\n'),
            ),
          ),
        ),
        actions: [
          TextButton(
            autofocus: !configured,
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          if (connected)
            TextButton(
              onPressed: () => Navigator.pop(context, 'disconnect'),
              child: const Text('Disconnect'),
            ),
          if (game.isPrivate)
            TextButton(
              onPressed: () => Navigator.pop(context, 'token'),
              child: const Text('Use a token'),
            ),
          if (configured)
            FilledButton.icon(
              autofocus: true,
              onPressed: () => Navigator.pop(context, 'phone'),
              icon: const Icon(Icons.qr_code),
              label: const Text('Sign in with phone'),
            ),
        ],
      ),
    );
    if (!mounted || action == null) return;
    try {
      if (action == 'phone' && configured) {
        final session = await showGitHubDeviceDialog(context, auth);
        if (!mounted || session == null) return;
        await lib.connectCredentials(session);
      } else if (action == 'disconnect') {
        await lib.connect(null);
      } else if (action == 'token') {
        final token = await askForGitHubToken(context, lib, message);
        if (!mounted || token == null) return;
        await lib.connect(token.isEmpty ? null : token);
      }
      if (!mounted) return;
      message(
        lib.github.connected
            ? 'GitHub access saved in the keyring.'
            : 'GitHub disconnected on this device.',
      );
      if (action == 'phone') unawaited(core.check());
      for (final item in games.where(
        (item) =>
            item.isPrivate ||
            (action == 'phone' && item.project.developmentFeed),
      )) {
        unawaited(item.refresh());
      }
    } on GitHubException catch (error) {
      message(error.message);
    } on StateError {
      message('Wait for the current refresh to finish and try again.');
    } catch (_) {
      message(
        'Could not change GitHub access. Check your connection and unlock the system keyring.',
      );
    } finally {
      if (mounted) focusAction();
    }
  }

  Future<void> updates() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => UpdatesScreen.shared(queue)),
    );
    if (mounted) focusAction();
  }

  Future<void> devices() async {
    final eos = games.singleWhere((g) => g.project.developmentFeed);
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => PairedDevices(
          session: (_) => TrustedDevices(widget.library, games: games),
          savedDevices: () =>
              widget.library.preferences.get(TrustedDevices.optIn) == true,
          temporarySession: (_) => CatalogSession(widget.library, games: games),
          legacyAvailable: !eos.locked && !eos.checking && eos.dev,
          receiveOnly: true,
          project: eos.project,
          store: eos.store,
          cache: eos.cache,
        ),
      ),
    );
    if (!mounted) return;
    await eos.refresh();
    if (mounted) focusAction();
  }

  Future<void> apps() async {
    final project = await Navigator.push<Project>(
      context,
      MaterialPageRoute(
        builder: (context) => LibraryScreen(
          library: widget.library,
          filter: filter,
          linuxGames: () => [
            for (final g in games) g.project,
            for (final p in widget.library.projects)
              if (p.id == 'core') p,
          ],
          onGames: (p) => Navigator.pop(context, p),
        ),
      ),
    );
    if (!mounted) return;
    if (project?.id == 'core') {
      await showCore();
      if (!mounted) return;
    } else if (project != null) {
      final next = games.indexWhere((g) => g.project.id == project.id);
      if (next >= 0) {
        setState(() {
          index = next;
          if (!visible(game.project)) filter.group = CatalogGroup.all;
        });
      }
    }
    for (final item in games) {
      item.select(widget.library.prefersDevelopment(item.project));
      // Returning from search should not force another catalog download.
      item.refresh(force: false);
    }
    focusAction();
  }

  Future<bool> confirm(
    String title,
    String text,
    String verb, {
    bool focusExit = false,
  }) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => CoreActionDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              autofocus: !focusExit,
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              autofocus: focusExit,
              onPressed: () => Navigator.pop(context, true),
              child: Text(verb),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> updateCore() async {
    final displayed = core.offer;
    if (queue.busy || displayed == null) return;
    UpdateItem? item;
    try {
      item = await updatesSource.forCore();
    } catch (_) {
      if (mounted) message('Could not verify the installed Core version.');
      return;
    }
    if (!mounted || queue.busy) return;
    if (item == null || !identical(core.offer, displayed)) {
      message('Refresh to check the current Core update.');
      return;
    }
    await queue.submit(
      item,
      available: games
          .map((g) => updatesSource.forGame(g))
          .whereType<UpdateItem>(),
    );
  }

  Future<void> updateGame(LinuxGame item, {bool fullApproved = false}) async {
    final job = updatesSource.forGame(item, fullApproved: fullApproved);
    if (queue.busy || job == null) {
      message(
        queue.busy
            ? 'Finish the current updates first.'
            : 'Refresh to check this update.',
      );
      return;
    }
    await queue.submit(
      job,
      available: games
          .map((g) => updatesSource.forGame(g))
          .whereType<UpdateItem>(),
    );
  }

  Future<void> install() async {
    final item = game;
    if (item.differentChannel &&
        !await confirm(
          'Switch release channel?',
          'Replace the installed build with ${item.dev ? 'Development' : 'Stable'} ${LinuxGame.label(item.offer!.version)}? Your saves stay on this device.',
          'Switch',
        )) {
      return;
    }
    if (!mounted) return;
    final adding = item.installed == null;
    if (adding || item.differentChannel) {
      await item.install();
    } else {
      await updateGame(item);
    }
    if (adding && item.installed != null) unawaited(syncSteam());
    focusAction();
  }

  Future<void> confirmFull() async {
    final item = game;
    final build = item.offer;
    final base = item.installed?['digest'];
    final retry = item.deltaFailed;
    if (build == null || base == null || !item.canInstall || item.locked) {
      return;
    }
    final approved = await confirm(
      'Download full game?',
      'Download ${item.displayName} ${LinuxGame.label(build.version)} (${downloadSize(build.size)})? Your saves stay on this device.',
      'Download full',
    );
    if (!mounted) return;
    if (approved &&
        item == game &&
        item.offer?.digest == build.digest &&
        item.installed?['digest'] == base &&
        item.canInstall &&
        item.deltaFailed == retry &&
        !item.locked &&
        (retry ||
            (item.deltaBytes == null &&
                !item.checking &&
                item.fullReason != null))) {
      await updateGame(item, fullApproved: true);
    }
    focusAction();
  }

  Future<void> remove() async {
    final item = game;
    if (await confirm(
          'Remove ${item.displayName}?',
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
    if (active) gamepad.start();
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

  final Map<String, MemoryImage> _icons = {};

  Future<void> loadIcon(LinuxGame item) async {
    final pin = item.project.linuxX64?['iconDigest'];
    if (pin == null) return;
    try {
      final path = '${item.offline.path}/${item.project.id}.png';
      if (await FileSystemEntity.type(path, followLinks: false) !=
          FileSystemEntityType.file) {
        return;
      }
      final file = File(path);
      if (await file.length() > 256 * 1024) return;
      final bytes = await file.readAsBytes();
      if (mounted && 'sha256:${sha256.convert(bytes)}' == pin) {
        setState(() => _icons[item.project.id] = MemoryImage(bytes));
      }
    } on FileSystemException {
      // A personal bundle can supply a private icon. Keep the catalog fallback.
    }
  }

  Widget gameIcon(LinuxGame item, double size) {
    final image = _icons[item.project.id];
    final fallback = ProjectIcon(item.project, size: size);
    if (image == null) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * .27),
      child: Image(
        image: image,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, error, stack) => fallback,
      ),
    );
  }

  TextTheme get textTheme => Theme.of(context).textTheme;
  static final focusBorder = WidgetStateProperty.resolveWith<BorderSide?>(
    (states) => states.contains(WidgetState.focused)
        ? const BorderSide(width: 3, color: CoreColors.blue)
        : BorderSide.none,
  );

  Widget button(
    String title,
    IconData icon,
    VoidCallback? press, {
    bool main = false,
    FocusNode? node,
    bool auto = false,
    Widget? leading,
  }) {
    return FilledButton.icon(
      autofocus: auto,
      focusNode: node,
      style: ButtonStyle(
        visualDensity: VisualDensity.standard,
        minimumSize: WidgetStatePropertyAll(Size(52, main ? 62 : 56)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        ),
        textStyle: WidgetStatePropertyAll(
          main ? textTheme.titleMedium : textTheme.bodyLarge,
        ),
        side: focusBorder,
        backgroundColor: main
            ? null
            : const WidgetStatePropertyAll(CoreColors.surface),
        foregroundColor: main
            ? null
            : WidgetStatePropertyAll(
                press == null ? CoreColors.muted : CoreColors.ink,
              ),
      ),
      onPressed: press,
      icon: leading ?? Icon(icon, size: 24),
      label: Text(title),
    );
  }

  Widget chooser(int i) {
    final item = games[i];
    final installed = item.installed != null;
    final update = installed && item.canInstall && !item.differentChannel;
    final preview = item.project.hasNativePreview;
    final label = switch (item.action) {
      GameAction.running => 'Playing',
      GameAction.installing => 'Installing…',
      GameAction.downloading => 'Downloading…',
      GameAction.removing => 'Removing…',
      GameAction.checking => 'Checking…',
      _ when update => 'Update available',
      _ when installed => 'Installed',
      _ when item.canInstall => 'Ready to install',
      _ when item.checking => 'Checking…',
      _ when !item.dev && preview => 'Development preview',
      _ when item.needsAccess => 'Private releases',
      _ => 'No Linux build',
    };
    final color = update
        ? CoreColors.orange
        : installed
        ? CoreColors.green
        : CoreColors.neutral;
    return FilledButton(
      focusNode: choices[i],
      onPressed: () {
        setState(() => index = i);
        focusAction();
      },
      style: ButtonStyle(
        alignment: Alignment.centerLeft,
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
        foregroundColor: const WidgetStatePropertyAll(CoreColors.ink),
        backgroundColor: WidgetStatePropertyAll(
          i == index ? CoreColors.surface : Colors.transparent,
        ),
        side: focusBorder,
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 8),
            child: Row(
              children: [
                gameIcon(item, 70),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.displayName, style: textTheme.titleLarge),
                      const SizedBox(height: 4),
                      Text(
                        item.project.description,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        label,
                        style: textTheme.bodySmall?.copyWith(
                          color: installed && !update
                              ? CoreColors.green
                              : CoreColors.muted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Container(
            height: 3,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ],
      ),
    );
  }

  String downloadSize(int bytes) {
    if (bytes < 1000) return '$bytes B';
    if (bytes < 1000000) return '${(bytes / 1000).toStringAsFixed(1)} kB';
    return '${(bytes / 1000000).toStringAsFixed(bytes < 10000000 ? 2 : 1)} MB';
  }

  Widget actionRow() {
    final g = game;
    final job = queue.operation(g.project.id);
    if (job != null) return SharedUpdate(queue, job, cancelFocus: primary);
    final build = g.offer;
    final installed = g.installed;
    final busy = g.action;
    final small = g.deltaBytes;
    final total = g.tryingDelta ? small : build?.size;
    final failed =
        !g.locked && g.deltaFailed && g.canInstall && installed != null;
    final checkingSmall =
        g.project.developmentFeed &&
        g.checking &&
        g.canInstall &&
        installed != null &&
        !g.differentChannel &&
        !failed &&
        small == null;
    final reason = !g.locked && g.canInstall && !checkingSmall
        ? g.fullReason
        : null;
    final fullOnly =
        reason != null &&
        small == null &&
        installed != null &&
        !g.differentChannel &&
        !failed;
    final canCancel =
        busy == GameAction.downloading || busy == GameAction.installing;
    final state = switch (busy) {
      GameAction.downloading when g.waiting =>
        'Waiting for network · ${downloadSize(g.bytes)} saved',
      GameAction.downloading when g.tryingDelta && small != null =>
        'Downloading small update · ${downloadSize(g.bytes)} / ${downloadSize(small)}',
      GameAction.downloading when g.tryingDelta =>
        'Checking for a smaller update…',
      GameAction.downloading =>
        'Downloading ${(g.bytes / 1000000).toStringAsFixed(1)} / ${(build!.size / 1000000).toStringAsFixed(1)} MB',
      GameAction.installing when g.tryingDelta =>
        'Applying and verifying the smaller update…',
      GameAction.installing => 'Verifying and installing…',
      GameAction.removing => 'Removing game files…',
      GameAction.checking => 'Checking installed files…',
      GameAction.running => 'Playing · Quit the game to return here',
      null when g.external => 'Game in use · Close it before making changes',
      null when failed => reason ?? g.problem ?? 'Small update interrupted.',
      null when checkingSmall => 'Checking for a smaller update…',
      null when g.problem != null && !fullOnly => g.problem!,
      null when g.canInstall && small != null =>
        'Update to ${LinuxGame.label(build!.version)}  ·  Small update up to ${downloadSize(small)}',
      null when g.canInstall =>
        '${g.differentChannel
            ? 'Switch to'
            : installed == null
            ? 'Available'
            : 'Update to'} ${LinuxGame.label(build!.version)}  ·  ${(build.size / 1000000).toStringAsFixed(1)} MB${(g.project.developmentFeed || build.deltaDigest != null) && installed != null ? ' full download' : ''}${build.local != null ? '  ·  Included offline' : ''}',
      null when installed != null && !g.differentChannel =>
        'Ready to play offline',
      _ when g.checking => 'Checking releases…',
      _ when !g.dev && g.project.hasNativePreview =>
        'Select Development to check the native preview.',
      _ when g.project.developmentFeed =>
        'No published preview found. Save Elemental-Crossing-v0.3-Linux.tar.gz in Downloads and select Check again.',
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
            color: failed || g.problem != null
                ? CoreColors.red
                : CoreColors.ink,
            fontWeight: FontWeight.w600,
          ),
        ),
        if (g.dev &&
            g.project.id == 'shadow-strike-arena' &&
            build?.version == '0.6.26' &&
            busy == null) ...[
          const SizedBox(height: 6),
          Text(
            'Standard is the default. Settings → LAN → Cheetah (Experimental) '
            'requires two players on 0.6.26, Blade 5/5/5, Sunfall Shrine '
            'and direct IP on UDP 32744.',
            style: textTheme.bodyMedium,
          ),
        ],
        if (failed && small != null) ...[
          const SizedBox(height: 6),
          Text(
            'Retrying the small update uses up to ${downloadSize(small)}.',
            style: textTheme.bodyMedium,
          ),
        ] else if (reason != null && reason != state) ...[
          const SizedBox(height: 6),
          Text(reason, style: textTheme.bodyMedium),
          if (fullOnly && g.problem != null && g.problem != reason)
            Text(g.problem!, style: const TextStyle(color: CoreColors.red)),
        ],
        const SizedBox(height: 16),
        if (canCancel) ...[
          LinearProgressIndicator(
            value: busy == GameAction.downloading && total != null && total > 0
                ? (g.bytes / total).clamp(0.0, 1.0)
                : null,
            color: CoreColors.blue,
            backgroundColor: CoreColors.surface,
          ),
          const SizedBox(height: 12),
        ],
        LayoutBuilder(
          builder: (context, constraints) {
            final actions = <Widget>[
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
                if (g.canInstall && !checkingSmall)
                  button(
                    failed
                        ? 'Retry small'
                        : fullOnly
                        ? 'Download full'
                        : g.problem != null
                        ? 'Retry'
                        : installed == null
                        ? 'Install'
                        : g.differentChannel
                        ? 'Switch build'
                        : 'Update',
                    Icons.download_rounded,
                    fullOnly ? confirmFull : install,
                    main: installed == null,
                    node: installed == null ? primary : null,
                    auto: installed == null,
                  ),
                if (failed)
                  button(
                    'Download full · ${downloadSize(build!.size)}',
                    Icons.download_rounded,
                    confirmFull,
                  ),
                if (installed == null &&
                    !g.canInstall &&
                    !g.dev &&
                    g.project.hasNativePreview)
                  button(
                    'View development build',
                    Icons.science_outlined,
                    () async {
                      await g.select(true);
                      focusAction();
                    },
                    main: true,
                    node: primary,
                    auto: true,
                  )
                else if (installed == null && !g.canInstall)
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
            ];
            if (actions.isEmpty) return const SizedBox.shrink();
            if (actions.length == 2) {
              return PairedActions(
                stack:
                    constraints.maxWidth < 420 ||
                    MediaQuery.textScalerOf(context).scale(16) > 21,
                children: actions,
              );
            }
            if (failed &&
                constraints.maxWidth >= 620 &&
                MediaQuery.textScalerOf(context).scale(16) <= 21) {
              return Wrap(spacing: 12, runSpacing: 10, children: actions);
            }
            if (constraints.maxWidth < actions.length * 210 ||
                MediaQuery.textScalerOf(context).scale(16) > 21) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final item in actions)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: item,
                    ),
                ],
              );
            }
            return Row(
              children: [
                for (final (i, item) in actions.indexed) ...[
                  if (i > 0) const SizedBox(width: 12),
                  Expanded(child: item),
                ],
              ],
            );
          },
        ),
      ],
    );
  }

  // Keep the button mounted and focusable during a check. The model owns
  // the in-flight check, queue and transfer, including interrupted downloads.
  ({LinuxGame target, bool dev, String? offer, Object? installed})? lastCheck;

  Future<void> refreshTitle(LinuxGame target) async {
    if (target.checking ||
        target.action != null ||
        queue.operation(target.project.id) != null) {
      return;
    }
    final dev = target.dev;
    await target.refresh(force: true);
    if (!mounted ||
        game != target ||
        target.dev != dev ||
        target.action != null) {
      return;
    }
    setState(
      () => lastCheck = (
        target: target,
        dev: dev,
        offer: target.offer?.digest,
        installed: target.installed?['digest'],
      ),
    );
  }

  String checkHint(LinuxGame target) {
    if (target.checking) {
      return 'Checking installed files and releases…';
    }
    if (target.notice case final notice?) {
      return notice;
    }
    if (target.cachedCatalog) {
      return 'Showing the last verified catalog. Installed games work offline.';
    }
    if (target.needsAccess) {
      return 'Connect GitHub to check private releases. Installed games work offline.';
    }
    if (target.action != null) {
      return 'Refresh is available when the current operation finishes.';
    }
    if (target.problem != null) {
      return 'Refresh to try again.';
    }
    if (lastCheck ==
        (
          target: target,
          dev: target.dev,
          offer: target.offer?.digest,
          installed: target.installed?['digest'],
        )) {
      final channel = target.dev ? 'Development' : 'Stable';
      if (target.offer == null) {
        return 'Checked $channel. No compatible release found.';
      }
      if (target.installed == null || target.differentChannel) {
        return 'Checked $channel. You choose when to install.';
      }
      return target.canInstall
          ? 'Checked $channel. Update available.'
          : 'Checked $channel. No newer version found.';
    }
    return 'Refresh to check for updates. You choose when to install.';
  }

  Widget details(bool compact) {
    if (!visible(game.project)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Library', style: textTheme.headlineLarge),
          const SizedBox(height: 20),
          Text(
            otherEntries.isEmpty && !showCoreEntry
                ? 'No matching titles.'
                : 'Choose a title to see its details.',
          ),
          if (filter.group == CatalogGroup.all ||
              filter.group == CatalogGroup.games) ...[
            button('Check again', Icons.refresh_rounded, refresh),
            if (games.any((item) => item.needsAccess))
              button('GitHub access', Icons.key_rounded, access),
          ],
        ],
      );
    }
    final g = game;
    final record = g.installed;
    final sha = record?['sha'] as String?;
    final github = widget.library.github.connected
        ? 'GitHub connected'
        : 'GitHub access';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 12,
          runSpacing: 10,
          children: [
            button(
              g.checking ? 'Checking…' : 'Refresh',
              Icons.refresh_rounded,
              (g.action != null && g.action != GameAction.checking) ||
                      queue.operation(g.project.id) != null
                  ? null
                  : () => refreshTitle(g),
            ),
            if (g.isPrivate ||
                g.project.developmentFeed ||
                widget.library.github.connected ||
                (widget.library.auth is GitHubDeviceFlow &&
                    widget.library.auth.configured))
              button(github, Icons.key_rounded, access),
            button(
              'Exit Core',
              Icons.logout_rounded,
              core.busy || games.any((g) => g.action != null) ? null : exitCore,
            ),
          ],
        ),
        const SizedBox(height: 24),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            gameIcon(g, compact ? 72 : 96),
            const SizedBox(width: 20),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(g.displayName, style: textTheme.headlineMedium),
                  const SizedBox(height: 6),
                  Text(
                    g.project.description,
                    style: textTheme.bodyLarge?.copyWith(
                      color: CoreColors.muted,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    record == null
                        ? 'Not installed'
                        : 'Installed  ${LinuxGame.label(record['version'])}   ·   ${record['dev'] == true ? 'Development' : 'Stable'}${sha == null ? '' : '   ·   ${sha.substring(0, 7)}'}',
                    style: textTheme.bodyMedium?.copyWith(
                      color: record == null
                          ? CoreColors.muted
                          : CoreColors.green,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 30),
        Text('Linux releases', style: textTheme.titleMedium),
        const SizedBox(height: 14),
        if (MediaQuery.textScalerOf(context).scale(16) > 24 || compact) ...[
          for (final dev in [false, true])
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: button(
                dev ? 'Development' : 'Stable',
                g.dev == dev
                    ? Icons.check_circle_rounded
                    : Icons.circle_outlined,
                g.locked ? null : () => g.select(dev),
              ),
            ),
        ] else
          SegmentedButton<bool>(
            style: ButtonStyle(
              visualDensity: VisualDensity.standard,
              minimumSize: const WidgetStatePropertyAll(Size(52, 54)),
              textStyle: WidgetStatePropertyAll(textTheme.bodyLarge),
              side: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.focused)
                    ? const BorderSide(width: 3, color: CoreColors.blue)
                    : const BorderSide(color: CoreColors.muted),
              ),
            ),
            segments: const [
              ButtonSegment(value: false, label: Text('Stable')),
              ButtonSegment(value: true, label: Text('Development')),
            ],
            selected: {g.dev},
            onSelectionChanged: g.locked ? null : (v) => g.select(v.first),
          ),
        const SizedBox(height: 26),
        actionRow(),
        const SizedBox(height: 20),
        Text(checkHint(g), style: textTheme.bodyMedium),
        const SizedBox(height: 24),
        const Divider(),
        const SizedBox(height: 16),

        const SizedBox(height: 26),
        Wrap(
          spacing: 24,
          runSpacing: 12,
          children: [
            for (final item in const [
              ('D-pad', 'Move'),
              ('A', 'Select'),
              ('B', 'Back'),
              ('LB / RB', 'Cycle controls'),
            ])
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: CoreColors.surface,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      child: Text(
                        item.$1,
                        style: textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(item.$2, style: textTheme.bodyMedium),
                ],
              ),
          ],
        ),
      ],
    );
  }

  Future<void> exitCore() async {
    if (await confirm(
      'Exit Core?',
      'Return to your desktop or Steam library.',
      'Exit',
      focusExit: true,
    )) {
      await ServicesBinding.instance.exitApplication(AppExitType.cancelable);
    }
  }

  late final filter = DesktopFilter(
    library: widget.library,
    linuxAvailable: (p) =>
        p.id == 'core' ||
        games.any((g) => g.project.id == p.id && g.hasLocalRoute),
  );
  bool visible(Project p) =>
      filter.accepts(p, widget.library.device, deck: true);
  Iterable<Project> get otherEntries => widget.library.projects.where(
    (p) => p.id != 'core' && p.linuxX64?['schema'] != 1 && visible(p),
  );
  Future<void> openEntry(Project p) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => DetailsScreen(project: p, library: widget.library),
      ),
    );
  }

  Widget sidebar() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Image.asset(
            'assets/icons/core.png',
            width: 46,
            height: 46,
            excludeFromSemantics: true,
          ),
          const SizedBox(width: 10),
          Expanded(child: Text('Core', style: textTheme.headlineLarge)),
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            style: ButtonStyle(
              minimumSize: const WidgetStatePropertyAll(Size.square(54)),
              side: focusBorder,
            ),
            onPressed: refresh,
          ),
        ],
      ),
      const SizedBox(height: 20),
      CatalogFilters(filter, redraw, known: true),
      button(
        'Updates',
        Icons.system_update_alt_rounded,
        updates,
        leading: ValueListenableBuilder<bool>(
          valueListenable: updateBadge,
          child: const Icon(Icons.system_update_alt_rounded, size: 24),
          builder: (context, available, icon) => available
              ? Semantics(
                  label: 'Updates available for installed apps',
                  child: Badge(
                    key: const ValueKey('deck-update-badge'),
                    backgroundColor: const Color(0xffd72e40),
                    smallSize: 8,
                    child: icon,
                  ),
                )
              : icon!,
        ),
      ),
      if (games.any((g) => g.project.developmentFeed))
        button('Devices', Icons.devices, devices),
      const SizedBox(height: 26),
      Text('Library', style: textTheme.titleMedium),
      const SizedBox(height: 12),
      for (var i = 0; i < games.length; i++)
        if (visible(games[i].project)) chooser(i),
      if (showCoreEntry)
        button(
          'Core',
          Icons.apps_rounded,
          showCore,
          leading: Image.asset('assets/icons/core.png', width: 30, height: 30),
        ),
      for (final entry in otherEntries)
        button(
          '${entry.name} · ${filter.label(entry, widget.library.device, deck: true)}',
          entry.safeWebsite == null
              ? Icons.apps_rounded
              : Icons.language_rounded,
          () => openEntry(entry),
        ),
      if (!visible(game.project) && otherEntries.isEmpty && !showCoreEntry)
        const Text(
          'No matching titles. Try All or turn off the device filter.',
        ),
      button('Search library', Icons.search_rounded, apps),
      button(
        widget.library.preferences.getBool('linux.keepPrevious') == true
            ? 'Keep previous version: On'
            : 'Keep previous version: Off',
        Icons.history,
        () async {
          final prefs = widget.library.preferences;
          final keep = prefs.getBool('linux.keepPrevious') != true;
          if (await confirm(
            keep
                ? 'Keep one previous version?'
                : 'Keep only the current version?',
            keep
                ? 'Keep one verified previous copy for recovery after updates. This uses more disk space.'
                : 'Remove verified old copies after successful updates. Personal files stay in place.',
            keep ? 'Keep previous' : 'Keep current only',
          )) {
            await prefs.setBool('linux.keepPrevious', keep);
            if (mounted) setState(() {});
          }
        },
      ),
      const SizedBox(height: 16),
      button(
        steamSaving ? 'Syncing shortcuts…' : 'Steam library',
        Icons.sports_esports_outlined,
        steamSettings,
      ),
    ],
  );

  // Steam Input can present a touchscreen as primary-button motion.
  // Restrict this to the game panes. Flutter's vertical drag recognizer
  // accepts only the primary button and cancels taps after drag slop.
  Widget pane(BuildContext context, EdgeInsets padding, Widget child) {
    final behavior = ScrollConfiguration.of(context);
    return ScrollConfiguration(
      behavior: behavior.copyWith(
        dragDevices: {
          ...behavior.dragDevices,
          PointerDeviceKind.touch,
          PointerDeviceKind.mouse,
        },
      ),
      child: SingleChildScrollView(padding: padding, child: child),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, box) {
          if (box.maxWidth < 900) {
            return pane(
              context,
              const EdgeInsets.all(22),
              Column(
                children: [
                  sidebar(),
                  const SizedBox(height: 24),
                  details(true),
                ],
              ),
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 390,
                child: pane(context, const EdgeInsets.all(24), sidebar()),
              ),
              const VerticalDivider(width: 1),
              Expanded(
                child: pane(
                  context,
                  const EdgeInsets.fromLTRB(24, 20, 24, 32),
                  Align(
                    alignment: Alignment.topLeft,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1100),
                      child: details(false),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
  void refresh() {
    unawaited(core.check());
    for (final g in games) {
      g.refresh();
    }
  }

  bool get showCoreEntry =>
      filter.group == CatalogGroup.all || filter.group == CatalogGroup.apps;
  Future<void> showCore() async {
    final current = core.installer.currentVersion();
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (route) => Scaffold(
          appBar: AppBar(title: const Text('Library')),
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Image.asset(
                            'assets/icons/core.png',
                            width: 72,
                            height: 72,
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Text('Core', style: textTheme.headlineLarge),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      FutureBuilder<String?>(
                        future: current,
                        builder: (_, snapshot) => Text(
                          snapshot.hasData
                              ? 'Installed ${snapshot.data} · Linux / Steam Deck'
                              : 'Linux / Steam Deck',
                          style: textTheme.titleMedium,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Manage your apps and games. Core updates take effect when you close and reopen Core.',
                      ),
                      const Divider(height: 40),
                      ListenableBuilder(
                        listenable: Listenable.merge([core, queue, ...games]),
                        builder: (_, child) => updateControls(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget updateControls() {
    final job = queue.operation('core');
    if (job != null) return SharedUpdate(queue, job);
    if (core.current == null && core.error == null) {
      return const SizedBox.shrink();
    }
    final waiting = core.pending;
    final offer = core.offer;
    final gameBusy = games.any((g) => g.action != null);
    final status = switch (core) {
      _ when waiting => 'Open Core again from Steam to finish updating.',
      _ when core.staging => 'Verifying Core and the new catalog…',
      _ when core.waiting =>
        'Waiting for network · ${downloadSize(core.bytes)} saved',
      _ when core.downloading => 'Downloading Core ${offer!.version}…',
      _ when core.checking => 'Checking for updates…',
      _ when core.error != null => core.error!,
      _ when offer != null =>
        'Version ${offer.version}  ·  ${(offer.size / 1000000).toStringAsFixed(1)} MB',
      _ => 'No newer version found.',
    };
    final primaryAction = waiting
        ? button(
            'Close to update',
            Icons.restart_alt_rounded,
            gameBusy || queue.running
                ? null
                : () async {
                    if (await confirm(
                      'Close Core?',
                      'Reopen Core from Steam to load the new version and catalog. Your installed games and saves stay here.',
                      'Close',
                      focusExit: true,
                    )) {
                      await ServicesBinding.instance.exitApplication(
                        AppExitType.cancelable,
                      );
                    }
                  },
          )
        : core.downloading
        ? button('Cancel update', Icons.close_rounded, core.cancel)
        : offer != null && !core.busy
        ? button(
            'Update Core',
            Icons.system_update_alt_rounded,
            gameBusy || queue.busy ? null : updateCore,
            auto: true,
          )
        : null;
    final action = Wrap(
      spacing: 12,
      runSpacing: 8,
      children: [
        if (!waiting && !core.busy)
          button(
            core.checking ? 'Checking…' : 'Refresh',
            Icons.refresh_rounded,
            core.current == null ? null : () => core.checkCurrent(),
            auto: offer == null,
          ),
        ?primaryAction,
      ],
    );
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Core updates', style: textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(status, style: textTheme.bodyMedium),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (constraints.maxWidth < 690 ||
              MediaQuery.textScalerOf(context).scale(16) > 21) ...[
            title,
            const SizedBox(height: 12),
            action,
          ] else
            Row(
              children: [
                Expanded(child: title),
                const SizedBox(width: 14),
                action,
              ],
            ),
          if (core.busy) ...[
            const SizedBox(height: 12),
            LinearProgressIndicator(
              value: core.downloading ? core.bytes / offer!.size : null,
              backgroundColor: CoreColors.surface,
              color: CoreColors.blue,
            ),
          ],
        ],
      ),
    );
  }
}
