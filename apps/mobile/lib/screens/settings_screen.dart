import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:local_auth/local_auth.dart';
import '../models/mobile_models.dart';
import '../state/app_providers.dart';
import '../theme/ink_paper_theme.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final TextEditingController _patternController = TextEditingController();
  bool _syncedInitialPattern = false;
  String? _patternError;

  @override
  void dispose() {
    _patternController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);
    final c = context.inkColors;
    final theme = Theme.of(context);

    if (!_syncedInitialPattern && state.settings.isNotEmpty) {
      _patternController.text = state.namingPattern;
      _syncedInitialPattern = true;
    }

    final installedVersion = state.bootstrap?.version;
    final capabilities = '${state.tools.length} registered capabilities';
    final currentTheme = (state.settings['theme'] as String?) ?? 'system';

    return CustomScrollView(
      slivers: [
        const SliverAppBar(
          floating: true,
          title: Text('Settings'),
        ),
        SliverPadding(
          padding: const EdgeInsets.all(16),
          sliver: SliverList.list(
            children: [
              Text('APPEARANCE',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: c.accent,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.9,
                  )),
              const SizedBox(height: 8),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Theme', style: theme.textTheme.titleSmall),
                      const SizedBox(height: 10),
                      SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(value: 'system', label: Text('System')),
                          ButtonSegment(value: 'light', label: Text('Light')),
                          ButtonSegment(value: 'dark', label: Text('Dark')),
                        ],
                        selected: {currentTheme},
                        onSelectionChanged: (sel) {
                          controller.updateSettings({'theme': sel.first});
                        },
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text('FILES & NAMING',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: c.accent,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.9,
                  )),
              const SizedBox(height: 8),
              Card(
                child: Column(
                  children: [
                    if (state.directDownloads) ...[
                      SwitchListTile(
                        title: const Text('Auto-save outputs to Downloads'),
                        subtitle: const Text(
                          'Off by default. When off, results stage for review before downloading.',
                        ),
                        value: state.autoDownload,
                        onChanged: (v) => controller.updateSettings({'auto_download': v}),
                      ),
                      const Divider(height: 1),
                    ],
                    SwitchListTile(
                      title: const Text('Remember recent files'),
                      subtitle: const Text('Keep a local list of recently opened documents.'),
                      value: state.rememberRecents,
                      onChanged: (v) =>
                          controller.updateSettings({'remember_recent_files': v}),
                    ),
                    const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TextField(
                            controller: _patternController,
                            decoration: InputDecoration(
                              labelText: 'Output Naming Pattern',
                              errorText: _patternError,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Align(
                            alignment: Alignment.centerRight,
                            child: OutlinedButton(
                              onPressed: () async {
                                final text = _patternController.text.trim();
                                final messenger = ScaffoldMessenger.of(context);
                                try {
                                  await ref
                                      .read(platformProvider)
                                      .validateNamingPattern(text);
                                  await controller.updateSettings(
                                      {'naming_pattern': text});
                                  if (mounted) {
                                    setState(() => _patternError = null);
                                    messenger.showSnackBar(
                                      const SnackBar(
                                        content: Text('Naming pattern updated'),
                                      ),
                                    );
                                  }
                                } catch (e) {
                                  if (mounted) {
                                    setState(() => _patternError = e.toString());
                                  }
                                }
                              },
                              child: const Text('Apply Pattern'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Text('PRIVACY & SECURITY',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: c.accent,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.9,
                  )),
              const SizedBox(height: 8),
              Card(
                child: Column(
                  children: [
                    SwitchListTile(
                      title: const Text('Biometric or device unlock'),
                      subtitle: const Text(
                        'Require fingerprint, face, or device PIN when opening Quirewise.',
                      ),
                      value: state.biometricLockEnabled,
                      onChanged: (v) async {
                        if (v) {
                          final auth = LocalAuthentication();
                          final supported = await auth.isDeviceSupported();
                          if (!supported) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Configure a screen lock in Android Settings first.',
                                  ),
                                ),
                              );
                            }
                            return;
                          }
                        }
                        await controller.setBiometricLock(v);
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.cleaning_services_outlined),
                      title: const Text('Clear sandbox cache'),
                      subtitle: const Text(
                        'Deletes temporary imported inputs and staged intermediate outputs.',
                      ),
                      onTap: () async {
                        final freed = await controller.clearSandboxCache();
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Freed ${formatBytesCompact(freed)} from private cache',
                              ),
                            ),
                          );
                        }
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.privacy_tip_outlined),
                      title: const Text('Privacy policy'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => context.push('/privacy-policy'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Text('ENGINES & AUTOMATION',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: c.accent,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.9,
                  )),
              const SizedBox(height: 8),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.playlist_play),
                      title: const Text('Automation Recipes'),
                      subtitle: Text(
                        '${state.recipes.length} saved multi-step workflow(s)',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => context.push('/recipes'),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: Icon(Icons.memory_outlined, color: c.accent),
                      title: const Text('Local Engines Status'),
                      subtitle: Text(
                        'Ready: PDFium, lopdf, Raster, Export, CMS, WebView HTML-to-PDF, OCR (English and other Latin scripts)  |  '
                        'On-demand: Local AI (GGUF)  |  '
                        'Desktop-only: Office COM, LibreOffice, qpdf, veraPDF',
                        style: theme.textTheme.bodySmall?.copyWith(color: c.textMuted),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Quirewise for Android', style: theme.textTheme.titleSmall),
                      const SizedBox(height: 6),
                      Text(
                        installedVersion == null
                            ? capabilities
                            : 'Version $installedVersion  |  $capabilities',
                        style: theme.textTheme.bodySmall?.copyWith(color: c.textMuted),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Document processing runs offline. Quirewise opens untrusted PDFs '
                        'in an isolated Android process.',
                        style: theme.textTheme.bodySmall?.copyWith(color: c.textMuted),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
