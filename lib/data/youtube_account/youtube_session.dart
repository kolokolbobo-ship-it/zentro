import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../local/app_folder.dart';
import 'browser_session.dart';

enum YouTubeSessionError {
  /// This computer has no WebView2, the browser component of Windows, or on
  /// Linux no browser that Zentro can use.
  noBrowser,

  /// Nobody is signed in, or Google ended the session.
  signedOut,

  /// No answer, or one nobody could read.
  unreachable,
}

class YouTubeSessionException implements Exception {
  const YouTubeSessionException(this.error, [this.detail]);

  final YouTubeSessionError error;
  final String? detail;

  @override
  String toString() => 'YouTubeSessionException(${error.name}${detail == null ? '' : ', $detail'})';
}

/// The person's own YouTube session, in a browser view of the system (WebView2
/// on Windows, WebView on Android, an installed browser on Linux).
///
/// The person signs in on Google's page. The cookies stay inside that browser
/// view: Zentro neither reads nor stores nor sends them. It only asks the view
/// to load a page of youtube.com and takes the answer.
class YouTubeSession {
  YouTubeSession([this._channel = const MethodChannel('app.zentro/youtube'), BrowserSession? browser])
    : _browser = browser ?? (Platform.isLinux ? BrowserSession() : null);

  final MethodChannel _channel;
  final BrowserSession? _browser;
  Future<void> _turn = Future<void>.value();
  Map<String, dynamic>? _page;

  bool get available => Platform.isWindows || Platform.isAndroid || browsers.isNotEmpty;

  /// What the person can choose from. Empty where the system has a view of its
  /// own, and there is nothing to choose.
  List<SystemBrowser> get browsers => _browser?.installed() ?? const <SystemBrowser>[];

  static const Duration _timeout = Duration(seconds: 30);

  Future<T?> _native<T>(String method, [Map<String, Object?> arguments = const <String, Object?>{}]) async {
    try {
      if (_browser case final BrowserSession browser) return await browser.call(method, arguments) as T?;
      return await _channel.invokeMethod<T>(method, <String, Object?>{
        'folder': Platform.isWindows ? '${(await appDataFolder()).path}\\youtube' : '',
        ...arguments,
      });
    } on MissingPluginException {
      throw const YouTubeSessionException(YouTubeSessionError.noBrowser);
    } on PlatformException catch (error) {
      throw YouTubeSessionException(
        error.code == 'no_browser' ? YouTubeSessionError.noBrowser : YouTubeSessionError.unreachable,
        error.message,
      );
    }
  }

  /// Opens Google's sign-in page. False when the person closed it.
  Future<bool> signIn({required String title, SystemBrowser? browser}) async {
    _page = null;
    return await _native<bool>('signIn', <String, Object?>{'title': title, 'browser': ?browser?.id}) ?? false;
  }

  /// Forgets the session, the cookies and everything else the view kept.
  Future<void> signOut() {
    _page = null;
    return _native<void>('signOut');
  }

  /// Frees the memory of the view.
  Future<void> rest() async {
    _page = null;
    try {
      await _native<void>('rest');
    } on YouTubeSessionException {
      // It was not there.
    }
  }

  /// One page of youtube.com as JSON. [language] is the one for titles.
  Future<Map<String, dynamic>> browse({String? id, String? continuation, required String language}) async {
    final Map<String, dynamic> page = _page ??= await _run(_open, const <String, Object?>{});
    return _run(_browse, <String, Object?>{
      ...page,
      'language': language,
      'body': <String, Object?>{'browseId': ?id, 'continuation': ?continuation},
    });
  }

  /// Whether YouTube itself says that somebody is signed in.
  Future<bool> check() async {
    final Map<String, dynamic> page = _page = await _run(_open, const <String, Object?>{});
    return page['loggedIn'] == true;
  }

  /// Runs [script] in the view, one at a time. Both systems can only hand back
  /// what is ready at once, so the answer is left in the page and asked for.
  Future<Map<String, dynamic>> _run(String script, Map<String, Object?> input) {
    final Future<Map<String, dynamic>> result = _turn.then((_) async {
      await _native<String>('evaluate', <String, Object?>{
        'script':
            'window.zentro = null; (async () => { const input = ${jsonEncode(input)}; $script })()'
            '.then((r) => { window.zentro = JSON.stringify(r); }, '
            "(e) => { window.zentro = JSON.stringify({failure: String(e)}); }); ''",
      });
      final Stopwatch waited = Stopwatch()..start();
      while (waited.elapsed < _timeout) {
        await Future<void>.delayed(const Duration(milliseconds: 60));
        final Object? answer = jsonDecode(
          await _native<String>('evaluate', <String, Object?>{'script': "window.zentro || ''"}) ?? '""',
        );
        if (answer is! String || answer.isEmpty) continue;
        final Map<String, dynamic> json = jsonDecode(answer) as Map<String, dynamic>;
        if (json['failure'] case final String failure) {
          throw YouTubeSessionException(YouTubeSessionError.unreachable, failure);
        }
        return json;
      }
      throw const YouTubeSessionException(YouTubeSessionError.unreachable, 'timeout');
    });
    _turn = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  /// What the page needs to know to ask for others, as youtube.com says it.
  static const String _open = r'''
    const html = await (await fetch('/?app=desktop', {credentials: 'include'})).text();
    const config = {};
    for (const part of html.split('ytcfg.set(').slice(1)) {
      const end = part.indexOf(');');
      try { Object.assign(config, JSON.parse(part.slice(0, end))); } catch (_) {}
    }
    if (!config.INNERTUBE_CONTEXT) throw new Error('no page');
    return {
      loggedIn: config.LOGGED_IN === true,
      context: config.INNERTUBE_CONTEXT,
      user: String(config.SESSION_INDEX || '0'),
      channel: config.DELEGATED_SESSION_ID || '',
    };
  ''';

  /// The request youtube.com makes when one of its pages is opened, signed the
  /// way its own script does. The value it is signed with never leaves here.
  static const String _browse = r'''
    const headers = {'Content-Type': 'application/json', 'X-Origin': location.origin, 'X-Goog-AuthUser': input.user};
    if (input.channel) headers['X-Goog-PageId'] = input.channel;
    const key = document.cookie.match(/(?:^|; )(?:SAPISID|__Secure-3PAPISID)=([^;]+)/);
    if (key) {
      const time = Math.floor(Date.now() / 1000);
      const bytes = new TextEncoder().encode(`${time} ${key[1]} ${location.origin}`);
      const hash = [...new Uint8Array(await crypto.subtle.digest('SHA-1', bytes))];
      headers.Authorization = `SAPISIDHASH ${time}_${hash.map((b) => b.toString(16).padStart(2, '0')).join('')}`;
    }
    input.context.client.hl = input.language;
    const answer = await fetch('/youtubei/v1/browse?prettyPrint=false', {
      method: 'POST', credentials: 'include', headers,
      body: JSON.stringify({context: input.context, ...input.body}),
    });
    if (!answer.ok && answer.status !== 401) throw new Error('HTTP ' + answer.status);
    return await answer.json();
  ''';
}
