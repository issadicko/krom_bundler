import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'logger.dart';

/// One backend the CLI talks to, with its own credentials.
class KromEnv {
  KromEnv({this.remoteUrl, this.token, this.accessToken});

  factory KromEnv.fromJson(Map<String, dynamic> json) => KromEnv(
        remoteUrl: json['remoteUrl'] as String?,
        token: json['token'] as String?,
        accessToken: json['accessToken'] as String?,
      );

  String? remoteUrl;

  /// Legacy JWT obtained via email/password login. Kept for retro-compat.
  String? token;

  /// Personal Access Token (PAT), e.g. `krom_pat_...`.
  String? accessToken;

  /// Prefers the Personal Access Token, falling back to the legacy JWT.
  String? get authToken =>
      (accessToken != null && accessToken!.isNotEmpty) ? accessToken : token;

  bool get isAuthenticated => authToken?.isNotEmpty ?? false;

  Map<String, dynamic> toJson() => {
        if (remoteUrl != null) 'remoteUrl': remoteUrl,
        if (token != null) 'token': token,
        if (accessToken != null) 'accessToken': accessToken,
      };
}

/// Persistent CLI configuration stored at `~/.krom/config.json`: named
/// environments, each with its backend and credentials, and a default one.
///
/// ```json
/// {
///   "defaultEnv": "preprod",
///   "envs": {
///     "preprod": { "remoteUrl": "https://…", "accessToken": "krom_pat_…" },
///     "prod": { "remoteUrl": "https://…" }
///   }
/// }
/// ```
///
/// Commands talk to the active environment: `--env`, else `KROM_ENV`, else
/// the default. [remoteUrl], [authToken] and the other getters read it.
///
/// A file from before environments (`remoteUrl`, `token`, `accessToken` at
/// the top level) loads as the environment [legacyEnvName]. The next save
/// rewrites it in the new shape.
class KromConfig {
  static final KromConfig _instance = KromConfig._internal();
  factory KromConfig() => _instance;
  KromConfig._internal();

  static const legacyEnvName = 'default';
  static final _validName = RegExp(r'^[a-z0-9][a-z0-9_-]*$');

  static bool isValidName(String name) => _validName.hasMatch(name);

  final Map<String, KromEnv> _envs = {};
  String? _defaultEnv;
  String? _selected;
  File? _file;

  /// Environments by name, in the order they were added.
  Map<String, KromEnv> get envs => Map.unmodifiable(_envs);

  String? get defaultEnv => _defaultEnv;

  /// The environment commands talk to.
  String? get activeName => _selected ?? _defaultEnv;

  KromEnv? get active => _envs[activeName];

  /// Picks the active environment for this run only: it is never saved.
  void select(String? name) =>
      _selected = (name == null || name.isEmpty) ? null : name;

  String? get remoteUrl => active?.remoteUrl;

  String? get token => active?.token;

  String? get accessToken => active?.accessToken;

  String? get authToken => active?.authToken;

  bool get isAuthenticated => active?.isAuthenticated ?? false;

  /// Reads and writes [file] instead of `~/.krom/config.json`.
  void useFile(File file) => _file = file;

  File get _configFile {
    if (_file != null) return _file!;
    final home = Platform.isWindows
        ? Platform.environment['APPDATA']
        : Platform.environment['HOME'];
    return File(p.join(home!, '.krom', 'config.json'));
  }

  Future<void> load() async {
    _envs.clear();
    _defaultEnv = null;
    final file = _configFile;
    if (!await file.exists()) return;
    try {
      final data =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final envs = data['envs'];
      if (envs is Map<String, dynamic>) {
        envs.forEach((name, env) {
          if (env is Map<String, dynamic>) _envs[name] = KromEnv.fromJson(env);
        });
        final name = data['defaultEnv'];
        if (name is String && _envs.containsKey(name)) _defaultEnv = name;
      } else {
        final legacy = KromEnv.fromJson(data);
        if (legacy.remoteUrl != null || legacy.authToken != null) {
          _envs[legacyEnvName] = legacy;
          _defaultEnv = legacyEnvName;
        }
      }
    } catch (_) {
      // An unreadable file behaves like a missing one.
    }
  }

  Future<void> save() async {
    final file = _configFile;
    await file.parent.create(recursive: true);
    await file.writeAsString(const JsonEncoder.withIndent('  ').convert({
      if (_defaultEnv != null) 'defaultEnv': _defaultEnv,
      'envs': {for (final e in _envs.entries) e.key: e.value.toJson()},
    }));
  }

  /// Sets the backend of [name], creating it if needed. A new URL drops the
  /// credentials: they belong to the old backend, and the CLI would send them
  /// to the new one. The first environment becomes the default.
  ///
  /// Returns true when credentials were dropped.
  bool setEnvUrl(String name, String url) {
    final env = _envs[name] ??= KromEnv();
    _defaultEnv ??= name;
    final normalized = url.replaceFirst(RegExp(r'/+$'), '');
    final dropped = env.remoteUrl != null &&
        env.remoteUrl != normalized &&
        env.isAuthenticated;
    if (env.remoteUrl != normalized) {
      env.token = null;
      env.accessToken = null;
    }
    env.remoteUrl = normalized;
    return dropped;
  }

  /// Sets the backend of the active environment, or of [legacyEnvName] when
  /// none is configured.
  bool setRemoteUrl(String url) => setEnvUrl(activeName ?? legacyEnvName, url);

  void setDefault(String name) => _defaultEnv = name;

  void renameEnv(String from, String to) {
    final renamed = {
      for (final e in _envs.entries) (e.key == from ? to : e.key): e.value,
    };
    _envs
      ..clear()
      ..addAll(renamed);
    if (_defaultEnv == from) _defaultEnv = to;
    if (_selected == from) _selected = to;
  }

  void removeEnv(String name) {
    _envs.remove(name);
    if (_defaultEnv == name) _defaultEnv = null;
  }

  /// Store the legacy JWT (email/password flow) in the active environment.
  void setToken(String? token) => active?.token = token;

  /// Store a Personal Access Token (PAT) in the active environment.
  void setAccessToken(String? accessToken) => active?.accessToken = accessToken;

  /// Clear the credentials of the active environment.
  void clearTokens() {
    active?.token = null;
    active?.accessToken = null;
  }

  /// `--env <name>` for a hint, or nothing when [name] is the default.
  String envFlag([String? name]) {
    final n = name ?? activeName;
    return (n == null || n == _defaultEnv) ? '' : ' --env $n';
  }

  /// The active environment, ready for backend calls, or null after telling
  /// the user what is missing. `login` passes [needsAuth] false. Commands that
  /// print JSON pass [announce] false.
  KromEnv? requireBackend({bool needsAuth = true, bool announce = true}) {
    final name = activeName;
    if (name == null) {
      Logger.error('No environment configured.');
      Logger.hint('Add one with "krom env add <name> <url>".');
      return null;
    }
    final env = _envs[name];
    if (env == null) {
      Logger.error('Unknown environment "$name".');
      if (_envs.isNotEmpty) Logger.hint('Known: ${_envs.keys.join(', ')}.');
      Logger.hint('Add it with "krom env add $name <url>".');
      return null;
    }
    final url = env.remoteUrl;
    if (url == null || url.isEmpty) {
      Logger.error('Environment "$name" has no backend URL.');
      Logger.hint('Set it with "krom env add $name <url>".');
      return null;
    }
    if (needsAuth && !env.isAuthenticated) {
      Logger.error('Not authenticated on "$name".');
      Logger.hint('Run "krom login --with-token${envFlag(name)}" with a '
          'Personal Access Token.');
      return null;
    }
    if (announce) Logger.keyValue('Environment', '$name ($url)');
    return env;
  }
}

/// Pulls `--env <name>` or `--env=<name>` out of [args], wherever it sits
/// before `--`. Throws a [FormatException] when the name is missing.
({String? env, List<String> args}) extractEnvOption(List<String> args) {
  String? env;
  final rest = <String>[];
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--') {
      rest.addAll(args.skip(i));
      break;
    }
    if (arg.startsWith('--env=')) {
      env = arg.substring('--env='.length);
    } else if (arg == '--env') {
      if (i + 1 >= args.length || args[i + 1].startsWith('-')) {
        throw const FormatException('"--env" needs an environment name.');
      }
      env = args[++i];
    } else {
      rest.add(arg);
    }
    if (env != null && env.isEmpty) {
      throw const FormatException('"--env" needs an environment name.');
    }
  }
  return (env: env, args: rest);
}
