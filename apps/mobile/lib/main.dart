import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:local_auth/local_auth.dart';
import 'screens/canvas_editor_screen.dart';
import 'screens/home_shell.dart';
import 'screens/onboarding_screen.dart';
import 'screens/privacy_policy_screen.dart';
import 'screens/recipes_screen.dart';
import 'screens/tool_execution_screen.dart';
import 'screens/viewer_screen.dart';
import 'state/app_providers.dart';
import 'theme/ink_paper_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    const ProviderScope(
      child: QuirewiseMobileApp(),
    ),
  );
}

class QuirewiseMobileApp extends ConsumerStatefulWidget {
  const QuirewiseMobileApp({super.key});

  @override
  ConsumerState<QuirewiseMobileApp> createState() => _QuirewiseMobileAppState();
}

class _QuirewiseMobileAppState extends ConsumerState<QuirewiseMobileApp>
    with WidgetsBindingObserver {
  late final GoRouter _router;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const _RootGate(),
        ),
        GoRoute(
          path: '/viewer',
          builder: (context, state) {
            final path = state.uri.queryParameters['path'] ?? '';
            return ViewerScreen(filePath: path);
          },
        ),
        GoRoute(
          path: '/tool/:id',
          builder: (context, state) {
            final id = state.pathParameters['id'] ?? 'merge';
            return ToolExecutionScreen(toolId: id);
          },
        ),
        GoRoute(
          path: '/canvas',
          builder: (context, state) {
            final mode = state.uri.queryParameters['mode'] ?? 'annotate';
            final path = state.uri.queryParameters['path'] ?? '';
            return CanvasEditorScreen(mode: mode, filePath: path);
          },
        ),
        GoRoute(
          path: '/recipes',
          builder: (context, state) => const RecipesScreen(),
        ),
        GoRoute(
          path: '/privacy-policy',
          builder: (context, state) => const PrivacyPolicyScreen(),
        ),
      ],
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(appControllerProvider.notifier).refreshIncomingShares();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider);
    return MaterialApp.router(
      title: 'Quirewise',
      debugShowCheckedModeBanner: false,
      themeMode: appState.themeMode,
      theme: InkPaperTheme.build(Brightness.light),
      darkTheme: InkPaperTheme.build(Brightness.dark),
      routerConfig: _router,
    );
  }
}

class _RootGate extends ConsumerWidget {
  const _RootGate();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);

    if (state.initializing) {
      return const Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text('Starting Quirewise Offline Engine...'),
            ],
          ),
        ),
      );
    }

    if (state.initError != null) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.error_outline, color: context.inkColors.danger, size: 42),
                const SizedBox(height: 12),
                const Text('Unable to initialize Quirewise Core'),
                const SizedBox(height: 8),
                Text(state.initError!, textAlign: TextAlign.center),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: controller.bootstrap,
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (state.biometricLockEnabled && !state.biometricUnlocked) {
      return _BiometricGateScreen(
        onUnlocked: controller.markBiometricUnlocked,
      );
    }

    if (!state.onboardingSeen) {
      return OnboardingScreen(
        onComplete: controller.completeOnboarding,
      );
    }

    return const HomeShell();
  }
}

class _BiometricGateScreen extends StatefulWidget {
  const _BiometricGateScreen({required this.onUnlocked});

  final VoidCallback onUnlocked;

  @override
  State<_BiometricGateScreen> createState() => _BiometricGateScreenState();
}

class _BiometricGateScreenState extends State<_BiometricGateScreen> {
  String? _status;

  @override
  void initState() {
    super.initState();
    Future.microtask(_authenticate);
  }

  Future<void> _authenticate() async {
    try {
      final auth = LocalAuthentication();
      final ok = await auth.authenticate(
        localizedReason: 'Unlock Quirewise to access your workspace',
        persistAcrossBackgrounding: true,
      );
      if (ok && mounted) {
        widget.onUnlocked();
      } else if (mounted) {
        setState(() => _status = 'Authentication cancelled');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _status = e.toString());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.inkColors;
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lock_outline, size: 48, color: c.accent),
              const SizedBox(height: 16),
              Text(
                'Quirewise is locked',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              if (_status != null) ...[
                const SizedBox(height: 8),
                Text(_status!, style: TextStyle(color: c.textMuted)),
              ],
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: _authenticate,
                icon: const Icon(Icons.fingerprint),
                label: const Text('Unlock'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
