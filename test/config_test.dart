import 'dart:convert';
import 'dart:io';

import 'package:krom_bundler/src/utils/config.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late File file;
  final config = KromConfig();

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('krom_config_test');
    file = File(p.join(tmp.path, 'config.json'));
    config
      ..useFile(file)
      ..select(null);
    await config.load();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<void> loadJson(Map<String, dynamic> json) async {
    file.writeAsStringSync(jsonEncode(json));
    await config.load();
  }

  Map<String, dynamic> savedJson() =>
      jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;

  group('auth token precedence', () {
    setUp(() => config.setEnvUrl('preprod', 'https://pre.example.com'));

    test('authToken prefers accessToken (PAT) over legacy token', () {
      config
        ..setToken('legacy-jwt')
        ..setAccessToken('krom_pat_abc');
      expect(config.authToken, 'krom_pat_abc');
      expect(config.isAuthenticated, isTrue);
    });

    test('authToken falls back to legacy token when no PAT', () {
      config.setToken('legacy-jwt');
      expect(config.authToken, 'legacy-jwt');
      expect(config.isAuthenticated, isTrue);
    });

    test('empty accessToken falls back to legacy token', () {
      config
        ..setToken('legacy-jwt')
        ..setAccessToken('');
      expect(config.authToken, 'legacy-jwt');
    });

    test('isAuthenticated is false with no credentials', () {
      expect(config.authToken, isNull);
      expect(config.isAuthenticated, isFalse);
    });

    test('clearTokens removes both credentials', () {
      config
        ..setToken('legacy-jwt')
        ..setAccessToken('krom_pat_abc')
        ..clearTokens();
      expect(config.accessToken, isNull);
      expect(config.token, isNull);
      expect(config.isAuthenticated, isFalse);
    });
  });

  group('environments', () {
    test('a file from before environments loads as "default"', () async {
      await loadJson(
          {'remoteUrl': 'https://old.example.com', 'accessToken': 'pat'});

      expect(config.envs.keys, ['default']);
      expect(config.defaultEnv, 'default');
      expect(config.remoteUrl, 'https://old.example.com');
      expect(config.authToken, 'pat');
    });

    test('an old file is rewritten in the new shape on save', () async {
      await loadJson({'remoteUrl': 'https://old.example.com', 'token': 'jwt'});
      await config.save();

      expect(savedJson(), {
        'defaultEnv': 'default',
        'envs': {
          'default': {'remoteUrl': 'https://old.example.com', 'token': 'jwt'},
        },
      });
    });

    test('saves and reloads every environment and the default', () async {
      config
        ..setEnvUrl('preprod', 'https://pre.example.com')
        ..setAccessToken('pat-pre')
        ..setEnvUrl('prod', 'https://prod.example.com');
      await config.save();
      await config.load();

      expect(config.envs.keys, ['preprod', 'prod']);
      expect(config.defaultEnv, 'preprod');
      expect(config.envs['preprod']!.authToken, 'pat-pre');
      expect(config.envs['prod']!.isAuthenticated, isFalse);
    });

    test('the first environment becomes the default, not the next ones', () {
      config
        ..setEnvUrl('preprod', 'https://pre.example.com')
        ..setEnvUrl('prod', 'https://prod.example.com');
      expect(config.defaultEnv, 'preprod');
    });

    test('the selection wins over the default and is never saved', () async {
      config
        ..setEnvUrl('preprod', 'https://pre.example.com')
        ..setEnvUrl('prod', 'https://prod.example.com')
        ..select('prod');
      expect(config.activeName, 'prod');
      expect(config.remoteUrl, 'https://prod.example.com');

      await config.save();
      expect(savedJson()['defaultEnv'], 'preprod');
    });

    test('a new URL clears the credentials, the same URL keeps them', () {
      config
        ..setEnvUrl('prod', 'https://a.example.com')
        ..setAccessToken('pat');

      expect(config.setEnvUrl('prod', 'https://a.example.com/'), isFalse);
      expect(config.authToken, 'pat');
      expect(config.remoteUrl, 'https://a.example.com');

      expect(config.setEnvUrl('prod', 'https://b.example.com'), isTrue);
      expect(config.isAuthenticated, isFalse);
    });

    test('setRemoteUrl targets the active environment, else "default"', () {
      config.setRemoteUrl('https://a.example.com');
      expect(config.envs.keys, ['default']);

      config
        ..setEnvUrl('prod', 'https://prod.example.com')
        ..select('prod')
        ..setRemoteUrl('https://prod2.example.com');
      expect(config.envs['prod']!.remoteUrl, 'https://prod2.example.com');
      expect(config.envs['default']!.remoteUrl, 'https://a.example.com');
    });

    test('rename keeps the order, the default and the credentials', () {
      config
        ..setEnvUrl('default', 'https://pre.example.com')
        ..setAccessToken('pat')
        ..setEnvUrl('prod', 'https://prod.example.com')
        ..renameEnv('default', 'preprod');

      expect(config.envs.keys, ['preprod', 'prod']);
      expect(config.defaultEnv, 'preprod');
      expect(config.authToken, 'pat');
    });

    test('removing the default leaves no default', () {
      config
        ..setEnvUrl('prod', 'https://prod.example.com')
        ..removeEnv('prod');
      expect(config.envs, isEmpty);
      expect(config.defaultEnv, isNull);
    });

    test('a default naming a missing environment is ignored', () async {
      await loadJson({
        'defaultEnv': 'gone',
        'envs': {
          'prod': {'remoteUrl': 'https://prod.example.com'},
        },
      });
      expect(config.defaultEnv, isNull);
    });
  });

  group('requireBackend', () {
    test('refuses when no environment is configured', () {
      expect(config.requireBackend(), isNull);
    });

    test('refuses an unknown selected environment', () {
      config
        ..setEnvUrl('preprod', 'https://pre.example.com')
        ..setAccessToken('pat')
        ..select('prod');
      expect(config.requireBackend(), isNull);
    });

    test('refuses without credentials unless needsAuth is false', () {
      config.setEnvUrl('preprod', 'https://pre.example.com');
      expect(config.requireBackend(), isNull);
      expect(config.requireBackend(needsAuth: false)?.remoteUrl,
          'https://pre.example.com');
    });

    test('returns the active environment when it is ready', () {
      config
        ..setEnvUrl('preprod', 'https://pre.example.com')
        ..setEnvUrl('prod', 'https://prod.example.com')
        ..select('prod')
        ..setAccessToken('pat-prod');
      expect(config.requireBackend()?.authToken, 'pat-prod');
    });

    test('envFlag names only a non-default environment', () {
      config
        ..setEnvUrl('preprod', 'https://pre.example.com')
        ..setEnvUrl('prod', 'https://prod.example.com');
      expect(config.envFlag(), '');
      expect(config.envFlag('prod'), ' --env prod');
    });
  });

  group('extractEnvOption', () {
    test('takes --env <name> wherever it sits', () {
      final r = extractEnvOption(['publish', '--env', 'prod', '--submit']);
      expect(r.env, 'prod');
      expect(r.args, ['publish', '--submit']);
    });

    test('takes --env=<name>', () {
      final r = extractEnvOption(['--env=prod', 'whoami']);
      expect(r.env, 'prod');
      expect(r.args, ['whoami']);
    });

    test('leaves the arguments after -- alone', () {
      final r = extractEnvOption(['dev', '--', '--env', 'x']);
      expect(r.env, isNull);
      expect(r.args, ['dev', '--', '--env', 'x']);
    });

    test('refuses --env without a name', () {
      expect(
          () => extractEnvOption(['publish', '--env']), throwsFormatException);
      expect(
          () => extractEnvOption(['--env', '--submit']), throwsFormatException);
      expect(() => extractEnvOption(['--env=']), throwsFormatException);
    });
  });
}
