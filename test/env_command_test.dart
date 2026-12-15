import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:krom_bundler/src/commands/env_command.dart';
import 'package:krom_bundler/src/utils/config.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late File file;
  final config = KromConfig();

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('krom_env_test');
    file = File(p.join(tmp.path, 'config.json'));
    config
      ..useFile(file)
      ..select(null);
    await config.load();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<int?> krom(List<String> args) =>
      (CommandRunner<int>('krom', 'test')..addCommand(EnvCommand())).run(args);

  test('add, use, rename and remove are saved', () async {
    expect(await krom(['env', 'add', 'preprod', 'https://pre.example.com']), 0);
    expect(await krom(['env', 'add', 'prod', 'https://prod.example.com']), 0);
    expect(await krom(['env', 'use', 'prod']), 0);

    await config.load();
    expect(config.envs.keys, ['preprod', 'prod']);
    expect(config.defaultEnv, 'prod');

    expect(await krom(['env', 'rename', 'preprod', 'staging']), 0);
    expect(await krom(['env', 'remove', 'staging']), 0);

    await config.load();
    expect(config.envs.keys, ['prod']);
    expect(config.defaultEnv, 'prod');
  });

  test('add --default makes a later environment the default', () async {
    await krom(['env', 'add', 'preprod', 'https://pre.example.com']);
    await krom(['env', 'add', 'prod', 'https://prod.example.com', '--default']);
    expect(config.defaultEnv, 'prod');
  });

  test('add refuses a bad name or a bad URL, and writes nothing', () async {
    expect(await krom(['env', 'add', 'Prod', 'https://prod.example.com']), 1);
    expect(await krom(['env', 'add', 'prod', 'prod.example.com']), 1);
    expect(await krom(['env', 'add', 'prod', 'ftp://prod.example.com']), 1);
    expect(file.existsSync(), isFalse);
  });

  test('add with a new URL clears the credentials', () async {
    await krom(['env', 'add', 'prod', 'https://a.example.com']);
    config.setAccessToken('pat');
    await config.save();

    await krom(['env', 'add', 'prod', 'https://b.example.com']);
    await config.load();
    expect(config.envs['prod']!.isAuthenticated, isFalse);
  });

  test('use, rename and remove refuse an unknown environment', () async {
    await krom(['env', 'add', 'preprod', 'https://pre.example.com']);
    expect(await krom(['env', 'use', 'prod']), 1);
    expect(await krom(['env', 'rename', 'prod', 'live']), 1);
    expect(await krom(['env', 'remove', 'prod']), 1);
  });

  test('rename refuses a taken or invalid name', () async {
    await krom(['env', 'add', 'preprod', 'https://pre.example.com']);
    await krom(['env', 'add', 'prod', 'https://prod.example.com']);
    expect(await krom(['env', 'rename', 'preprod', 'prod']), 1);
    expect(await krom(['env', 'rename', 'preprod', 'Pre Prod']), 1);
  });

  test('remove refuses the default while others remain', () async {
    await krom(['env', 'add', 'preprod', 'https://pre.example.com']);
    await krom(['env', 'add', 'prod', 'https://prod.example.com']);
    expect(await krom(['env', 'remove', 'preprod']), 1);
    expect(await krom(['env', 'remove', 'prod']), 0);
    expect(await krom(['env', 'remove', 'preprod']), 0);
    expect(config.defaultEnv, isNull);
  });

  test('a wrong number of arguments is a usage error', () async {
    expect(() => krom(['env', 'add', 'prod']), throwsA(isA<UsageException>()));
    expect(() => krom(['env', 'use']), throwsA(isA<UsageException>()));
  });
}
