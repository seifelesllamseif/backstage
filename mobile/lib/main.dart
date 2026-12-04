import 'package:cupertino_native_better/cupertino_native_better.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'backstage.dart';
import 'screens/home.dart';
import 'screens/welcome.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final ws = await Backstage.restore();
  runApp(
    ProviderScope(
      // Errors are shown with a retry button; no silent background retries.
      retry: (_, _) => null,
      overrides: [workspaceProvider.overrideWith(() => WorkspaceNotifier(ws))],
      child: const App(),
    ),
  );
}

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Grove',
    debugShowCheckedModeBanner: false,
    theme: buildTheme(),
    // Keeps the native glass bar and buttons under sheets and dialogs.
    navigatorObservers: [CNTabBarRouteObserver()],
    home: const Gate(),
  );
}

/// Connect → sign in → your tree. No router: three states, one switch.
class Gate extends ConsumerWidget {
  const Gate({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(workspaceProvider) == null) return const ConnectScreen();
    final auth = ref.watch(authProvider);
    if (auth.isLoading && !auth.hasValue) return const Scaffold();
    if (auth.value == null) return const LoginScreen();
    return const HomeScreen();
  }
}
