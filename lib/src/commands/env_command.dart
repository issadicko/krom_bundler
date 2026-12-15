import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:args/command_runner.dart';

import '../utils/config.dart';
import '../utils/logger.dart';

/// `krom env`: the backends the CLI knows, and the default one.
class EnvCommand extends Command<int> {
  EnvCommand() {
    addSubcommand(_EnvList());
    addSubcommand(_EnvAdd());
    addSubcommand(_EnvUse());
    addSubcommand(_EnvRename());
    addSubcommand(_EnvRemove());
  }

  @override
  final name = 'env';

  @override
  final description = 'Manage backend environments (preprod, prod…). '
      'Pick one per command with --env <name> or KROM_ENV.';
}

abstract class _EnvSubcommand extends Command<int> {
  KromConfig get config => KromConfig();

  /// The positional arguments, or a usage error when there are not [count].
  List<String> positionals(int count, String usage) {
    final rest = argResults!.rest;
    if (rest.length != count) usageException('Usage: krom env $usage');
    return rest;
  }

  /// Logs an error and returns false when [name] is not configured.
  bool exists(String name) {
    if (config.envs.containsKey(name)) return true;
    Logger.error('Unknown environment "$name".');
    if (config.envs.isNotEmpty) {
      Logger.hint('Known: ${config.envs.keys.join(', ')}.');
    }
    return false;
  }
}

class _EnvList extends _EnvSubcommand {
  _EnvList() {
    argParser.addFlag('json',
        negatable: false, help: 'Print the environments as JSON.');
  }

  @override
  final name = 'list';

  @override
  final aliases = const ['ls'];

  @override
  final description = 'List the environments; * marks the default.';

  @override
  Future<int> run() async {
    final envs = config.envs;
    if (argResults!['json'] as bool) {
      stdout.writeln(jsonEncode({
        'default': config.defaultEnv,
        'active': config.activeName,
        'envs': [
          for (final e in envs.entries)
            {
              'name': e.key,
              'url': e.value.remoteUrl,
              'authenticated': e.value.isAuthenticated,
            },
        ],
      }));
      return 0;
    }

    if (envs.isEmpty) {
      Logger.info('No environment.');
      Logger.hint('Add one with "krom env add <name> <url>".');
      return 0;
    }
    String urlOf(KromEnv env) => env.remoteUrl ?? '(no url)';
    final width = envs.keys.map((n) => n.length).reduce(max);
    final urlWidth = envs.values.map((e) => urlOf(e).length).reduce(max);
    for (final e in envs.entries) {
      final mark = e.key == config.defaultEnv ? '*' : ' ';
      final status = e.value.isAuthenticated ? 'logged in' : 'not logged in';
      final active = e.key == config.activeName && e.key != config.defaultEnv
          ? '  (active)'
          : '';
      stdout.writeln('  $mark ${e.key.padRight(width)}  '
          '${urlOf(e.value).padRight(urlWidth)}  $status$active');
    }
    return 0;
  }
}

class _EnvAdd extends _EnvSubcommand {
  _EnvAdd() {
    argParser.addFlag('default',
        negatable: false, help: 'Also make it the default environment.');
  }

  @override
  final name = 'add';

  @override
  final description = 'Add an environment, or change its backend URL.';

  @override
  String get invocation => 'krom env add <name> <url>';

  @override
  Future<int> run() async {
    final args = positionals(2, 'add <name> <url>');
    final name = args[0];
    final url = args[1];
    if (!KromConfig.isValidName(name)) {
      Logger.error('Invalid environment name "$name".');
      Logger.hint('Use lowercase letters, digits, "-" and "_", e.g. "prod".');
      return 1;
    }
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !(uri.scheme == 'http' || uri.scheme == 'https') ||
        uri.host.isEmpty) {
      Logger.error('Invalid backend URL "$url".');
      Logger.hint(
          'Expected http(s)://host[:port], e.g. https://api.example.com');
      return 1;
    }

    final existed = config.envs.containsKey(name);
    final dropped = config.setEnvUrl(name, url);
    if (argResults!['default'] as bool) config.setDefault(name);
    await config.save();

    final env = config.envs[name]!;
    Logger.success('${existed ? 'Updated' : 'Added'} environment "$name" '
        '(${env.remoteUrl}).');
    if (dropped) {
      Logger.warn('Its credentials were cleared: they belonged to the '
          'previous URL.');
    }
    if (config.defaultEnv == name) Logger.info('"$name" is the default.');
    if (!env.isAuthenticated) {
      Logger.hint(
          'Log in with "krom login --with-token${config.envFlag(name)}".');
    }
    return 0;
  }
}

class _EnvUse extends _EnvSubcommand {
  @override
  final name = 'use';

  @override
  final description = 'Make an environment the default.';

  @override
  String get invocation => 'krom env use <name>';

  @override
  Future<int> run() async {
    final name = positionals(1, 'use <name>')[0];
    if (!exists(name)) return 1;
    config.setDefault(name);
    await config.save();
    Logger.success('Default environment: "$name" '
        '(${config.envs[name]!.remoteUrl ?? 'no url'}).');
    return 0;
  }
}

class _EnvRename extends _EnvSubcommand {
  @override
  final name = 'rename';

  @override
  final description = 'Rename an environment, keeping its credentials.';

  @override
  String get invocation => 'krom env rename <old> <new>';

  @override
  Future<int> run() async {
    final args = positionals(2, 'rename <old> <new>');
    final from = args[0];
    final to = args[1];
    if (!exists(from)) return 1;
    if (!KromConfig.isValidName(to)) {
      Logger.error('Invalid environment name "$to".');
      Logger.hint('Use lowercase letters, digits, "-" and "_", e.g. "prod".');
      return 1;
    }
    if (config.envs.containsKey(to)) {
      Logger.error('Environment "$to" already exists.');
      return 1;
    }
    config.renameEnv(from, to);
    await config.save();
    Logger.success('Renamed "$from" to "$to".');
    return 0;
  }
}

class _EnvRemove extends _EnvSubcommand {
  @override
  final name = 'remove';

  @override
  final aliases = const ['rm'];

  @override
  final description = 'Remove an environment and its credentials.';

  @override
  String get invocation => 'krom env remove <name>';

  @override
  Future<int> run() async {
    final name = positionals(1, 'remove <name>')[0];
    if (!exists(name)) return 1;
    if (name == config.defaultEnv && config.envs.length > 1) {
      final other = config.envs.keys.firstWhere((n) => n != name);
      Logger.error('"$name" is the default environment.');
      Logger.hint('Pick another default first, e.g. "krom env use $other".');
      return 1;
    }
    config.removeEnv(name);
    await config.save();
    Logger.success('Removed environment "$name".');
    return 0;
  }
}
