import 'package:args/command_runner.dart';
import '../utils/config.dart';
import '../utils/logger.dart';

/// Logout command - clears stored credentials.
class LogoutCommand extends Command<int> {
  @override
  final name = 'logout';

  @override
  final description = 'Clear the credentials of the environment';

  @override
  Future<int> run() async {
    final config = KromConfig();

    final name = config.activeName;
    if (!config.isAuthenticated) {
      Logger.info(name == null
          ? 'You are not logged in.'
          : 'You are not logged in on "$name".');
      return 0;
    }

    config.clearTokens();
    await config.save();
    Logger.success('Logged out of "$name". Credentials cleared.');
    return 0;
  }
}
