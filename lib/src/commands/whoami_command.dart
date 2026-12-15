import 'package:args/command_runner.dart';
import '../utils/config.dart';
import '../utils/logger.dart';

/// Whoami command - reports the current authentication state.
class WhoamiCommand extends Command<int> {
  @override
  final name = 'whoami';

  @override
  final description = 'Show the current authentication status';

  @override
  Future<int> run() async {
    final config = KromConfig();
    final name = config.activeName;
    if (name == null) {
      Logger.warn('No environment configured.');
      Logger.hint('Add one with "krom env add <name> <url>".');
      return 0;
    }
    if (config.active == null) {
      Logger.error('Unknown environment "$name".');
      if (config.envs.isNotEmpty) {
        Logger.hint('Known: ${config.envs.keys.join(', ')}.');
      }
      return 1;
    }
    final remoteUrl = config.remoteUrl;

    Logger.keyValue('Environment', name);
    Logger.keyValue('Remote', remoteUrl ?? '(not set)');

    if (config.isAuthenticated) {
      final method =
          (config.accessToken != null && config.accessToken!.isNotEmpty)
              ? 'Personal Access Token'
              : 'legacy session (email/password)';
      Logger.success('Authenticated');
      Logger.keyValue('Method', method);
    } else {
      Logger.warn('Not authenticated.');
      Logger.hint('Run "krom login --with-token${config.envFlag()}" to '
          'authenticate.');
    }

    if (remoteUrl == null) {
      Logger.hint('Set its URL with "krom env add $name <url>".');
    }

    return 0;
  }
}
