import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../local/app_folder.dart';

/// A browser installed on this computer.
class SystemBrowser {
  const SystemBrowser(this.id, this.name, this.path, {required this.gecko});

  /// Its command, which is also the name of its folder here.
  final String id;
  final String name;
  final String path;

  /// Firefox and its relatives. The others are relatives of Chromium.
  final bool gecko;
}

/// Linux has no browser view of the system, so one of the installed browsers
/// stands in for it: with a profile of its own, apart from the person's tabs,
/// passwords and sign-ins there.
///
/// The person signs in in an ordinary window. Afterwards the same browser runs
/// without a window and loads the pages, so the cookies never leave it here
/// either: from its cookie store only the names are read, to see that somebody
/// has signed in.
class BrowserSession {
  BrowserSession({Future<Directory> Function()? folder, Map<String, String>? environment})
    : _folder = folder ?? (() async => Directory('${(await appDataFolder()).path}/youtube')),
      _environment = environment ?? Platform.environment;

  static const List<(String, String, bool)> _known = <(String, String, bool)>[
    ('firefox', 'Firefox', true),
    ('librewolf', 'LibreWolf', true),
    ('zen-browser', 'Zen', true),
    ('waterfox', 'Waterfox', true),
    ('floorp', 'Floorp', true),
    ('google-chrome-stable', 'Google Chrome', false),
    ('chromium', 'Chromium', false),
    ('brave', 'Brave', false),
    ('vivaldi-stable', 'Vivaldi', false),
    ('opera', 'Opera', false),
    ('microsoft-edge-stable', 'Microsoft Edge', false),
    ('yandex-browser-stable', 'Yandex Browser', false),
  ];

  static const String signInPage =
      'https://accounts.google.com/ServiceLogin?service=youtube&passive=true'
      '&continue=https%3A%2F%2Fwww.youtube.com%2Fsignin%3Faction_handle_signin%3Dtrue%26app%3Ddesktop%26next%3D%252F';

  /// A page of youtube.com with nothing on it, so no script of theirs runs.
  static const String quietPage = 'https://www.youtube.com/robots.txt';

  final Future<Directory> Function() _folder;
  final Map<String, String> _environment;
  Process? _window;
  Process? _hidden;
  _Remote? _remote;
  Future<_Remote>? _starting;

  /// A hidden browser that nobody asks anything goes away by itself.
  Timer? _idle;
  static const Duration _patience = Duration(minutes: 1);

  List<SystemBrowser> installed() {
    final List<String> folders = (_environment['PATH'] ?? '').split(':').where((String s) => s.isNotEmpty).toList();
    return <SystemBrowser>[
      for (final (String id, String name, bool gecko) in _known)
        if (folders.map((String f) => '$f/$id').where((String p) => File(p).existsSync()).firstOrNull case final String path)
          SystemBrowser(id, name, path, gecko: gecko),
    ];
  }

  /// The same calls that Windows and Android answer natively.
  Future<Object?> call(String method, Map<String, Object?> arguments) async {
    switch (method) {
      case 'signIn':
        return _signIn(arguments['browser'] as String?);
      case 'evaluate':
        _idle?.cancel();
        _idle = Timer(_patience, () => unawaited(_rest()));
        final _Remote remote = await (_starting ??= _start());
        try {
          return jsonEncode(await remote.evaluate(arguments['script']! as String));
        } catch (error) {
          await _rest();
          throw PlatformException(code: 'unreachable', message: '$error');
        }
      case 'rest':
        await _rest();
      case 'signOut':
        await _rest();
        _window?.kill();
        final Directory folder = await _folder();
        for (int left = 20; folder.existsSync(); left--) {
          try {
            await folder.delete(recursive: true);
          } on FileSystemException {
            // Parts of the browser still write for a moment after it has closed.
            if (left == 0) rethrow;
            await Future<void>.delayed(const Duration(milliseconds: 150));
          }
        }
    }
    return null;
  }

  Future<File> _choice() async => File('${(await _folder()).path}/browser');

  Future<SystemBrowser> _chosen() async {
    final File file = await _choice();
    final String id = file.existsSync() ? (await file.readAsString()).trim() : '';
    return installed().where((SystemBrowser b) => b.id == id).firstOrNull ??
        (throw PlatformException(code: 'no_browser', message: 'not installed: $id'));
  }

  Future<Directory> _profile(SystemBrowser browser) async {
    final Directory folder = await Directory('${(await _folder()).path}/${browser.id}').create(recursive: true);
    await Process.run('chmod', <String>['700', folder.path]);
    if (browser.gecko) {
      await File('${folder.path}/user.js').writeAsString('''
user_pref("browser.aboutwelcome.enabled", false);
user_pref("browser.shell.checkDefaultBrowser", false);
user_pref("browser.startup.page", 0);
user_pref("datareporting.policy.dataSubmissionEnabled", false);
user_pref("datareporting.policy.dataSubmissionPolicyBypassNotification", true);
user_pref("termsofuse.bypassNotification", true);
user_pref("network.cookie.lifetimePolicy", 0);
user_pref("privacy.sanitize.sanitizeOnShutdown", false);
user_pref("privacy.clearOnShutdown.cookies", false);
user_pref("privacy.clearOnShutdown_v2.cookiesAndStorage", false);
''');
    }
    return folder;
  }

  List<String> _arguments(SystemBrowser browser, String profile, {required bool hidden}) => browser.gecko
      ? <String>[
          '--no-remote', '--profile', profile, //
          if (hidden) ...<String>['--headless', '--remote-debugging-port', '0', quietPage],
          if (!hidden) signInPage,
        ]
      : <String>[
          '--user-data-dir=$profile', '--no-first-run', '--no-default-browser-check', //
          if (hidden) ...<String>['--headless=new', '--remote-debugging-port=0', 'about:blank'],
          if (!hidden) ...<String>['--new-window', signInPage],
        ];

  /// Waits until somebody has signed in, or closed the window.
  Future<bool> _signIn(String? id) async {
    final List<SystemBrowser> all = installed();
    final SystemBrowser? browser = all.where((SystemBrowser b) => id == null || b.id == id).firstOrNull;
    if (browser == null) throw PlatformException(code: 'no_browser', message: 'none installed');
    if (_window != null) return false;
    await _rest();
    final Directory profile = await _profile(browser);
    await (await _choice()).writeAsString(browser.id);
    final Process window = _window = await Process.start(browser.path, _arguments(browser, profile.path, hidden: false));
    unawaited(window.stdout.drain<void>());
    unawaited(window.stderr.drain<void>());
    bool closed = false;
    final Future<int> exit = window.exitCode.whenComplete(() => closed = true);
    try {
      while (!closed) {
        await Future.any(<Future<void>>[Future<void>.delayed(const Duration(seconds: 1)), exit]);
        if (await signedIn(browser, profile.path)) break;
      }
      if (closed) return await signedIn(browser, profile.path);
      // The rest of the sign-in still arrives.
      await Future.any(<Future<void>>[Future<void>.delayed(const Duration(seconds: 2)), exit]);
      window.kill();
      await exit.timeout(
        const Duration(seconds: 10),
        onTimeout: () {
          window.kill(ProcessSignal.sigkill);
          return 0;
        },
      );
      return true;
    } finally {
      _window = null;
    }
  }

  /// Whether Google has left its sign-in for YouTube in the cookie store.
  static Future<bool> signedIn(SystemBrowser browser, String profile) async {
    final (String table, String host, List<String> places) = browser.gecko
        ? ('moz_cookies', 'host', <String>['cookies.sqlite'])
        : ('cookies', 'host_key', <String>['Default/Cookies', 'Default/Network/Cookies']);
    final File? store = places.map((String p) => File('$profile/$p')).where((File f) => f.existsSync()).firstOrNull;
    if (store == null) return false;
    // The browser holds the original, so a copy is asked.
    final Directory copy = await Directory(profile).createTemp('look');
    try {
      final String path = '${copy.path}/c';
      await store.copy(path);
      final File log = File('${store.path}-wal');
      if (log.existsSync()) await log.copy('$path-wal');
      final Database db = await databaseFactoryFfi.openDatabase(path, options: OpenDatabaseOptions(singleInstance: false));
      try {
        return (await db.rawQuery(
          "SELECT 1 FROM $table WHERE name = 'SAPISID' AND $host LIKE '%youtube.com' LIMIT 1",
        )).isNotEmpty;
      } finally {
        await db.close();
      }
    } on Exception {
      // Caught in the middle of a change. There is a next time.
      return false;
    } finally {
      await copy.delete(recursive: true);
    }
  }

  Future<_Remote> _start() async {
    try {
      final SystemBrowser browser = await _chosen();
      final Directory profile = await _profile(browser);
      await _endLeftover(profile);
      final Process process = _hidden = await Process.start(browser.path, _arguments(browser, profile.path, hidden: true));
      await File('${profile.path}/zentro.pid').writeAsString('${process.pid}');
      final Completer<Uri> address = Completer<Uri>();
      final RegExp says = RegExp(r'(?:BiDi|DevTools) listening on (ws://\S+)');
      process.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen((String line) {
            final String? found = says.firstMatch(line)?.group(1);
            if (found != null && !address.isCompleted) address.complete(Uri.parse(found));
          });
      unawaited(process.stdout.drain<void>());
      unawaited(process.exitCode.then((_) {
        if (!address.isCompleted) address.completeError(StateError('the browser closed'));
      }));
      final Uri uri = await address.future.timeout(const Duration(seconds: 30));
      final _Remote remote = _remote = browser.gecko ? _GeckoRemote() : _ChromiumRemote();
      await remote.open(uri);
      return remote;
    } on PlatformException {
      await _rest();
      rethrow;
    } catch (error) {
      await _rest();
      throw PlatformException(code: 'unreachable', message: '$error');
    }
  }

  /// Ends the hidden browser of a Zentro that was closed before it could.
  static Future<void> _endLeftover(Directory profile) async {
    final File file = File('${profile.path}/zentro.pid');
    final int? id = file.existsSync() ? int.tryParse(await file.readAsString()) : null;
    final File command = File('/proc/$id/cmdline');
    // The number may belong to something else by now.
    if (id == null || !command.existsSync() || !(await command.readAsString()).contains(profile.path)) return;
    Process.killPid(id);
    for (int i = 0; i < 40 && command.existsSync(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  Future<void> _rest() async {
    _idle?.cancel();
    _starting = null;
    await _remote?.close();
    _remote = null;
    final Process? process = _hidden;
    _hidden = null;
    if (process == null) return;
    process.kill();
    await process.exitCode.timeout(
      const Duration(seconds: 8),
      onTimeout: () {
        process.kill(ProcessSignal.sigkill);
        return 0;
      },
    );
  }
}

/// A browser without a window that runs scripts in [BrowserSession.quietPage].
abstract class _Remote {
  WebSocket? _socket;
  int _last = 0;
  final Map<int, Completer<Map<String, dynamic>>> _waiting = <int, Completer<Map<String, dynamic>>>{};

  Future<void> open(Uri address);
  Future<Object?> evaluate(String script);

  Future<void> _connect(String address) async {
    _socket = await WebSocket.connect(address);
    _socket!.listen(
      (dynamic text) {
        final Map<String, dynamic> message = jsonDecode(text as String) as Map<String, dynamic>;
        final Completer<Map<String, dynamic>>? asked = _waiting.remove(message['id']);
        if (asked == null) return;
        if (message['error'] != null) {
          asked.completeError(StateError('${message['message'] ?? message['error']}'));
        } else {
          asked.complete((message['result'] as Map<dynamic, dynamic>? ?? const <String, dynamic>{}).cast<String, dynamic>());
        }
      },
      onDone: _fail,
      onError: (Object _) => _fail(),
    );
  }

  /// Waits for [BrowserSession.quietPage].
  Future<void> _arrive() async {
    // The first requests of a browser that has just started can be lost for good
    // (LibreWolf, while its blocker loads), so one that does not matter goes
    // first, and again until it comes back.
    const String ready = '''
      (() => {
        const host = location.host === 'www.youtube.com' && document.readyState === 'complete';
        if (!host || window.zentroReady) return host && window.zentroReady === true;
        if (!(window.zentroAsked > Date.now() - 1500)) {
          window.zentroAsked = Date.now();
          fetch('/generate_204', {cache: 'no-store'}).then(() => { window.zentroReady = true; }, () => {});
        }
        return false;
      })()
    ''';
    final Stopwatch waited = Stopwatch()..start();
    while (waited.elapsed < const Duration(seconds: 25)) {
      try {
        if (await evaluate(ready) == true) return;
      } on StateError {
        // Between two pages there is nothing to ask.
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    throw TimeoutException('youtube.com');
  }

  void _fail() {
    for (final Completer<Map<String, dynamic>> c in _waiting.values) {
      c.completeError(StateError('the browser closed'));
    }
    _waiting.clear();
  }

  Future<Map<String, dynamic>> _send(String method, Map<String, Object?> parameters, {String? session}) {
    final int id = ++_last;
    final Completer<Map<String, dynamic>> answer = _waiting[id] = Completer<Map<String, dynamic>>();
    _socket!.add(jsonEncode(<String, Object?>{'id': id, 'method': method, 'params': parameters, 'sessionId': ?session}));
    return answer.future.timeout(
      const Duration(seconds: 30),
      onTimeout: () {
        _waiting.remove(id);
        throw TimeoutException(method);
      },
    );
  }

  Future<void> close() async {
    await _socket?.close().timeout(const Duration(seconds: 1), onTimeout: () {});
  }
}

/// WebDriver BiDi, which Firefox speaks.
class _GeckoRemote extends _Remote {
  late String _context;

  @override
  Future<void> open(Uri address) async {
    await _connect('$address/session');
    await _send('session.new', <String, Object?>{'capabilities': <String, Object?>{}});
    // The page is the one the browser was started with. LibreWolf does not
    // answer when it is told to go somewhere while it is still starting.
    final Stopwatch waited = Stopwatch()..start();
    while (waited.elapsed < const Duration(seconds: 25)) {
      final Map<String, dynamic> tree = await _send('browsingContext.getTree', <String, Object?>{'maxDepth': 0});
      for (final Map<String, dynamic> page in (tree['contexts'] as List<dynamic>).cast<Map<String, dynamic>>()) {
        if (page['url'] != BrowserSession.quietPage) continue;
        _context = page['context'] as String;
        return _arrive();
      }
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    throw TimeoutException('youtube.com');
  }

  @override
  Future<Object?> evaluate(String script) async {
    final Map<String, dynamic> answer = await _send('script.evaluate', <String, Object?>{
      'expression': script,
      'target': <String, Object?>{'context': _context},
      'awaitPromise': false,
    });
    if (answer['type'] == 'exception') {
      throw StateError('${(answer['exceptionDetails'] as Map<String, dynamic>)['text']}');
    }
    return (answer['result'] as Map<String, dynamic>)['value'];
  }
}

/// The DevTools protocol of Chromium.
class _ChromiumRemote extends _Remote {
  late String _session;

  @override
  Future<void> open(Uri address) async {
    await _connect('$address');
    final Map<String, dynamic> target = await _send('Target.createTarget', <String, Object?>{'url': BrowserSession.quietPage});
    final Map<String, dynamic> attached = await _send('Target.attachToTarget', <String, Object?>{
      'targetId': target['targetId'],
      'flatten': true,
    });
    _session = attached['sessionId'] as String;
    await _arrive();
  }

  @override
  Future<Object?> evaluate(String script) async {
    final Map<String, dynamic> answer = await _send('Runtime.evaluate', <String, Object?>{
      'expression': script,
      'returnByValue': true,
    }, session: _session);
    if (answer['exceptionDetails'] != null) throw StateError('the script failed');
    return (answer['result'] as Map<String, dynamic>)['value'];
  }
}
