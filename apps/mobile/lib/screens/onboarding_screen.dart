import 'package:flutter/material.dart';
import '../theme/ink_paper_theme.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.onComplete});

  final VoidCallback onComplete;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final PageController _controller = PageController();
  int _index = 0;

  static const _pages = [
    _OnboardingSlide(
      icon: Icons.verified_user_outlined,
      eyebrow: 'PRIVACY BY DESIGN',
      title: 'Every document stays on your device',
      body:
          'Quirewise processes PDFs strictly offline inside an isolated Android sandbox process. '
          'No telemetry, no accounts, and zero cloud uploads.',
    ),
    _OnboardingSlide(
      icon: Icons.layers_outlined,
      eyebrow: 'SHARED RUST CORE',
      title: 'Desktop precision tuned for Android',
      body:
          'Built on the same Rust 2024 engine, PDFium renderer, and structured lopdf tools that '
          'power Quirewise Desktop with non-destructive file staging.',
    ),
    _OnboardingSlide(
      icon: Icons.folder_copy_outlined,
      eyebrow: 'SAFE STORAGE ACCESS',
      title: 'You choose where every output lands',
      body:
          'Original files are never overwritten. Results stage safely in private workspace storage '
          'so you can inspect, save to Downloads, Save As via Android picker, or share.',
    ),
  ];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _next() {
    if (_index < _pages.length - 1) {
      _controller.nextPage(
        duration: InkPaperTheme.panelMotion,
        curve: Curves.easeOutCubic,
      );
    } else {
      widget.onComplete();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.inkColors;
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Row(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: c.accentSurface,
                            border: Border.all(color: c.accent, width: 1),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Icon(
                            Icons.menu_book_outlined,
                            size: 17,
                            color: c.accent,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            'Quirewise',
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: widget.onComplete,
                    child: const Text('Skip'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Expanded(
                child: PageView.builder(
                  controller: _controller,
                  itemCount: _pages.length,
                  onPageChanged: (value) => setState(() => _index = value),
                  itemBuilder: (context, idx) {
                    final slide = _pages[idx];
                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 460),
                        child: Card(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 48,
                                  height: 48,
                                  decoration: BoxDecoration(
                                    color: c.accentSurface,
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: c.accent.withValues(alpha: 0.35),
                                    ),
                                  ),
                                  child: Icon(
                                    slide.icon,
                                    color: c.accent,
                                    size: 24,
                                  ),
                                ),
                                const SizedBox(height: 20),
                                Text(
                                  slide.eyebrow,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: c.accent,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 1.0,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  slide.title,
                                  style: theme.textTheme.headlineSmall,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  slide.body,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: c.textMuted,
                                    height: 1.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(_pages.length, (i) {
                  final active = i == _index;
                  return AnimatedContainer(
                    duration: InkPaperTheme.fastMotion,
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    width: active ? 22 : 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: active ? c.accent : c.border,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  );
                }),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _next,
                child: Text(
                  _index == _pages.length - 1 ? 'Open Workspace' : 'Continue',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OnboardingSlide {
  const _OnboardingSlide({
    required this.icon,
    required this.eyebrow,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String eyebrow;
  final String title;
  final String body;
}
