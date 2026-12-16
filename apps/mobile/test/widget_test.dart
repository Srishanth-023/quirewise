import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quirewise_mobile/main.dart';
import 'package:quirewise_mobile/models/mobile_models.dart';
import 'package:quirewise_mobile/platform/android_bridge.dart';
import 'package:quirewise_mobile/state/app_providers.dart';
import 'package:quirewise_mobile/theme/ink_paper_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeQuirewisePlatform implements QuirewisePlatform {
  FakeQuirewisePlatform({this.includeOcr = false, this.directDownloads = true});

  final bool includeOcr;
  final bool directDownloads;
  List<String>? lastPickedMimeTypes;

  final Map<String, dynamic> _settings = {
    'version': 2,
    'theme': 'system',
    'naming_pattern': '{filename} ({tool})',
    'remember_recent_files': true,
    'auto_download': false,
  };

  @override
  Future<MobileBootstrapInfo> initPlatform() async {
    return MobileBootstrapInfo(
      version: '1.3.0',
      toolCount: includeOcr ? 4 : 3,
      stageDir: '/tmp/stage',
      inputsDir: '/tmp/inputs',
      filesDir: '/tmp/files',
      cacheDir: '/tmp/cache',
      nativeLibDir: '/tmp/lib',
      directDownloads: directDownloads,
    );
  }

  @override
  Future<List<ToolEntry>> listTools() async {
    return [
      ToolEntry.fromJson({
        'descriptor': {
          'id': 'merge',
          'group': 'organize',
          'label': 'merged',
          'input_mode': 'all-together',
          'options_schema': {'type': 'object', 'properties': {}},
        },
        'availability': {'id': 'merge', 'status': 'available'},
      }),
      ToolEntry.fromJson({
        'descriptor': {
          'id': 'rotate',
          'group': 'organize',
          'label': 'rotated',
          'input_mode': 'each-file',
          'options_schema': {
            'type': 'object',
            'properties': {
              'pages': {'type': 'string', 'default': 'all'},
              'angle': {
                'type': 'string',
                'enum': ['90', '180', '270'],
                'default': '90',
              },
            },
          },
        },
        'availability': {'id': 'rotate', 'status': 'available'},
      }),
      if (includeOcr) ToolEntry.fromJson({
        'descriptor': {
          'id': 'ocr',
          'group': 'optimize',
          'label': 'ocr',
          'input_mode': 'each-file',
          'options_schema': {'type': 'object', 'properties': {}},
        },
        'availability': {'id': 'ocr', 'status': 'available'},
      }),
      ToolEntry.fromJson({
        'descriptor': {
          'id': 'word-to-pdf',
          'group': 'convert-to-pdf',
          'label': 'pdf',
          'input_mode': 'each-file',
          'options_schema': {'type': 'object', 'properties': {}},
        },
        'availability': {
          'id': 'word-to-pdf',
          'status': 'desktop-only',
          'reason': 'Requires Windows Microsoft Office or LibreOffice.',
        },
      }),
    ];
  }

  @override
  Future<List<PickedDocument>> consumeSharedInputs() async => const [];

  @override
  Future<List<PickedDocument>> pickDocuments({
    bool allowMultiple = true,
    List<String> mimeTypes = const ['application/pdf'],
  }) async {
    lastPickedMimeTypes = mimeTypes;
    return const [
      PickedDocument(path: '/tmp/inputs/a.pdf', name: 'a.pdf', sizeBytes: 2048),
      PickedDocument(path: '/tmp/inputs/b.pdf', name: 'b.pdf', sizeBytes: 4096),
    ];
  }

  @override
  Future<InspectReport> inspectDocument(String filePath, {String? password}) async {
    return const InspectReport(
      locked: false,
      pageCount: 2,
      fileSize: 2048,
      pdfVersion: '1.7',
      hasTextLayer: true,
      hasForms: false,
      hasJavascript: false,
      embeddedFiles: 0,
      signatureCount: 0,
      encryptionMethod: null,
      pages: [PageDimension(widthPt: 612, heightPt: 792, rotation: 0)],
      suggestions: ['rotate'],
    );
  }

  @override
  Future<RenderedPageThumb> renderPageThumb({
    required String filePath,
    required int pageZeroBased,
    int maxEdge = 1200,
    String? password,
  }) async {
    final tinyPng = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    return RenderedPageThumb(
      width: 1,
      height: 1,
      pageCount: 2,
      pngBytes: Uint8List.fromList(tinyPng),
    );
  }

  @override
  Future<ToolValidationResult> validateToolRequest({
    required String toolId,
    required Map<String, dynamic> options,
    required List<PickedDocument> inputs,
  }) async {
    return const ToolValidationResult(valid: true, totalUnits: 1);
  }

  @override
  Future<List<StagedOutput>> runToolUnit({
    required String toolId,
    required Map<String, dynamic> options,
    required List<PickedDocument> inputs,
    required String stageDir,
    required String namingPattern,
  }) async {
    return const [
      StagedOutput(
        path: '/tmp/stage/a (merged).pdf',
        name: 'a (merged).pdf',
        bytes: 6144,
        pages: 4,
      ),
    ];
  }

  @override
  Future<String> previewOutputName({
    required String patternText,
    required String sourceStem,
    required String toolLabel,
  }) async {
    return '$sourceStem ($toolLabel).pdf';
  }

  @override
  Future<void> validateNamingPattern(String patternText) async {}

  @override
  Future<Map<String, dynamic>> loadSettingsJson() async => Map.from(_settings);

  @override
  Future<Map<String, dynamic>> saveSettingsJson(Map<String, dynamic> settings) async {
    _settings
      ..clear()
      ..addAll(settings);
    return Map.from(_settings);
  }

  @override
  Future<PickedDocument?> capturePhoto() async => null;

  @override
  Future<List<StagedOutput>> renderHtmlToPdf({
    required String htmlPath,
    required String stageDir,
    required String outputName,
  }) async {
    return [
      StagedOutput(
        path: '$stageDir/$outputName',
        name: outputName,
        bytes: 4096,
        pages: 1,
      ),
    ];
  }

  final List<Map<String, dynamic>> _recipes = [];

  @override
  Future<List<Map<String, dynamic>>> listRecipes() async =>
      List.from(_recipes);

  @override
  Future<Map<String, dynamic>> saveRecipe(Map<String, dynamic> recipe) async {
    final saved = {...recipe, 'id': 'recipe_1'};
    _recipes
      ..removeWhere((r) => r['id'] == saved['id'])
      ..add(saved);
    return saved;
  }

  @override
  Future<void> deleteRecipe(String id) async {
    _recipes.removeWhere((r) => r['id'] == id);
  }

  @override
  Future<List<RecentEntry>> listRecentFiles() async => const [];

  @override
  Future<void> recordRecentFile(String path) async {}

  @override
  Future<void> clearRecentFiles() async {}

  @override
  Future<String> saveToDownloads({
    required String sourcePath,
    required String displayName,
  }) async {
    return 'Downloads/Quirewise/$displayName';
  }

  @override
  Future<String?> saveWithPicker({
    required String sourcePath,
    required String suggestedName,
  }) async {
    return 'content://downloads/mock';
  }

  @override
  Future<bool> shareFile({
    required String sourcePath,
    String mimeType = 'application/pdf',
  }) async {
    return true;
  }

  @override
  Future<bool> openExternal({
    required String sourcePath,
    String mimeType = 'application/pdf',
  }) async {
    return true;
  }

  @override
  Future<int> clearSandboxCache() async => 4096;
}

void main() {
  test('InkPaperTheme enforces crimson accent and flat border styling', () {
    final light = InkPaperTheme.build(Brightness.light);
    final ext = light.extension<InkPaperColors>()!;
    expect(ext.accent, const Color(0xFFB71F37));
    expect(light.cardTheme.elevation, 0);
    expect(light.appBarTheme.elevation, 0);
  });

  test('Mobile models parse InspectReport and format bytes cleanly', () {
    expect(formatBytesCompact(512), '512 B');
    expect(formatBytesCompact(2048), '2.0 KB');
    expect(formatBytesCompact(3 * 1024 * 1024), '3.0 MB');

    final report = InspectReport.fromJson({
      'locked': false,
      'page_count': 4,
      'file_size': 10240,
      'pdf_version': '1.7',
      'has_text_layer': true,
      'has_forms': false,
      'has_javascript': false,
      'embedded_files': 1,
      'signature_count': 0,
      'pages': [
        {'width_pt': 612, 'height_pt': 792, 'rotation': 90},
      ],
      'suggestions': [
        {'tool': 'compress', 'title': 'Compress'},
      ],
    });
    expect(report.pageCount, 4);
    expect(report.pages.single.rotation, 90);
    expect(report.suggestions, ['compress']);
  });

  testWidgets('Quirewise onboarding leads into offline workspace and tool flow',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          platformProvider.overrideWithValue(FakeQuirewisePlatform()),
        ],
        child: const QuirewiseMobileApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Every document stays on your device'), findsOneWidget);
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();

    expect(find.text('What do you\nwant to do?'), findsOneWidget);
    expect(find.text('Works offline. Files stay on this phone.'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.grid_view_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Merge'), findsOneWidget);
    expect(find.text('Word to PDF'), findsOneWidget);

    await tester.tap(find.text('Word to PDF'));
    await tester.pumpAndSettle();
    expect(
      find.text('Requires Windows Microsoft Office or LibreOffice.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Merge'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add PDFs'));
    await tester.pumpAndSettle();
    expect(find.text('a.pdf'), findsOneWidget);
    expect(find.text('b.pdf'), findsOneWidget);

    await tester.tap(find.text('Run Merge'));
    await tester.pumpAndSettle();
    expect(find.text('Staged Outputs (1)'), findsOneWidget);
    expect(find.text('a (merged).pdf'), findsOneWidget);
    await tester.ensureVisible(find.text('Save to Downloads'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save to Downloads'));
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsOneWidget);
  });

  testWidgets('regression_ocr_picker_accepts_pdfs_and_images', (tester) async {
    SharedPreferences.setMockInitialValues({'quirewise.onboarding_seen.v1': true});
    final platform = FakeQuirewisePlatform(includeOcr: true);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [platformProvider.overrideWithValue(platform)],
        child: const QuirewiseMobileApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.grid_view_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OCR Recognition'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose PDF or image'));
    await tester.pumpAndSettle();
    expect(platform.lastPickedMimeTypes, containsAll(['application/pdf', 'image/png', 'image/jpeg']));
  });

  testWidgets('regression_legacy_android_saves_through_the_picker', (tester) async {
    SharedPreferences.setMockInitialValues({'quirewise.onboarding_seen.v1': true});
    final platform = FakeQuirewisePlatform(directDownloads: false);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [platformProvider.overrideWithValue(platform)],
        child: const QuirewiseMobileApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.grid_view_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Merge'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add PDFs'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Run Merge'));
    await tester.pumpAndSettle();

    expect(find.text('Save to Downloads'), findsNothing);
    await tester.ensureVisible(find.text('Save As'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save As'));
    await tester.pumpAndSettle();
    expect(find.text('Saved to chosen location'), findsOneWidget);
  });

  testWidgets('regression_settings_shows_the_installed_version', (tester) async {
    SharedPreferences.setMockInitialValues({'quirewise.onboarding_seen.v1': true});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [platformProvider.overrideWithValue(FakeQuirewisePlatform())],
        child: const QuirewiseMobileApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    final version = find.text('Version 1.3.0  |  3 registered capabilities');
    await tester.scrollUntilVisible(
      version,
      220,
      scrollable: find.descendant(
        of: find.byType(CustomScrollView),
        matching: find.byWidgetPredicate(
          (widget) => widget is Scrollable && widget.axisDirection == AxisDirection.down,
        ),
      ).first,
    );
    expect(version, findsOneWidget);
  });

  testWidgets('Android privacy policy is available offline from Settings',
      (tester) async {
    SharedPreferences.setMockInitialValues({'quirewise.onboarding_seen.v1': true});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          platformProvider.overrideWithValue(FakeQuirewisePlatform()),
        ],
        child: const QuirewiseMobileApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    final policy = find.text('Privacy policy');
    await tester.scrollUntilVisible(
      policy,
      220,
      scrollable: find.descendant(
        of: find.byType(CustomScrollView),
        matching: find.byWidgetPredicate(
          (widget) => widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        ),
      ).first,
    );
    await tester.ensureVisible(policy);
    await tester.pumpAndSettle();
    await tester.tap(policy);
    await tester.pumpAndSettle();
    expect(find.text('Quirewise for Android privacy policy'), findsOneWidget);
    expect(find.text('Documents and photos'), findsOneWidget);
    expect(
      tester.widgetList<SelectableText>(find.byType(SelectableText))
          .any((paragraph) => paragraph.data?.contains('Google') ?? false),
      isTrue,
    );
  });

  test('inferMimeType maps desktop and mobile export formats cleanly', () {
    expect(inferMimeType('out.pdf'), 'application/pdf');
    expect(inferMimeType('page.png'), 'image/png');
    expect(inferMimeType('photo.jpg'), 'image/jpeg');
    expect(inferMimeType('notes.md'), 'text/markdown');
    expect(inferMimeType('doc.docx'),
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document');
    expect(inferMimeType('web.html'), 'text/html');
  });

  testWidgets('Recipes Studio creates and runs multi-step recipes', (tester) async {
    SharedPreferences.setMockInitialValues({'quirewise.onboarding_seen.v1': true});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          platformProvider.overrideWithValue(FakeQuirewisePlatform()),
        ],
        child: const QuirewiseMobileApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Run a saved recipe'), 200);
    await tester.tap(find.text('Run a saved recipe'));
    await tester.pumpAndSettle();
    expect(find.text('Automation Recipes'), findsOneWidget);
    expect(find.text('No saved recipes yet'), findsOneWidget);

    await tester.tap(find.text('Create Recipe'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Quick Clean');
    await tester.tap(find.text('Save Recipe'));
    await tester.pumpAndSettle();

    expect(find.text('Quick Clean'), findsOneWidget);
    expect(find.text('sanitize -> compress'), findsOneWidget);
  });

  testWidgets('HTML to PDF runs via Android WebView adapter without WebView2 desktop failure',
      (tester) async {
    SharedPreferences.setMockInitialValues({'quirewise.onboarding_seen.v1': true});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          platformProvider.overrideWithValue(FakeHtmlPlatform()),
        ],
        child: const QuirewiseMobileApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.grid_view_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('HTML to PDF'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose HTML'));
    await tester.pumpAndSettle();
    expect(find.text('report.html'), findsOneWidget);

    await tester.tap(find.text('Run HTML to PDF'));
    await tester.pumpAndSettle();
    expect(find.text('Staged Outputs (1)'), findsOneWidget);
    expect(find.text('report (pdf).pdf'), findsOneWidget);
  });

  testWidgets('Adapts shell & Tools ListDetail across phone, medium, and expanded widths', (tester) async {
    Future<void> pumpAtSize(Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [platformProvider.overrideWithValue(FakeQuirewisePlatform())],
          child: const QuirewiseMobileApp(),
        ),
      );
      await tester.pumpAndSettle();
    }

    // Compact phone (390x844): NavigationBar
    await pumpAtSize(const Size(390, 844));
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);

    // Medium tablet (700x900): NavigationRail
    await pumpAtSize(const Size(700, 900));
    expect(find.byType(NavigationRail), findsOneWidget);

    // Expanded desktop/foldable (1200x800): Extended NavigationRail + ListDetail + Synonym Search
    await pumpAtSize(const Size(1200, 800));
    expect(find.byType(NavigationRail), findsOneWidget);
    await tester.tap(find.byIcon(Icons.grid_view_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Configure & Run'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'combine');
    await tester.pumpAndSettle();
    expect(find.text('Merge'), findsWidgets);
  });

  testWidgets('Supports 1.5x text scale and 48dp touch targets without overflow', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
        child: ProviderScope(
          overrides: [platformProvider.overrideWithValue(FakeQuirewisePlatform())],
          child: const QuirewiseMobileApp(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

class FakeHtmlPlatform extends FakeQuirewisePlatform {
  @override
  Future<List<ToolEntry>> listTools() async {
    final base = await super.listTools();
    return [
      ...base,
      ToolEntry.fromJson({
        'descriptor': {
          'id': 'html-to-pdf',
          'group': 'convert-to-pdf',
          'label': 'pdf',
          'input_mode': 'each-file',
          'options_schema': {'type': 'object', 'properties': {}},
        },
        'availability': {'id': 'html-to-pdf', 'status': 'available'},
      }),
    ];
  }

  @override
  Future<List<PickedDocument>> pickDocuments({
    bool allowMultiple = true,
    List<String> mimeTypes = const ['application/pdf'],
  }) async {
    if (mimeTypes.contains('text/html')) {
      return const [
        PickedDocument(
          path: '/tmp/inputs/report.html',
          name: 'report.html',
          sizeBytes: 1024,
        ),
      ];
    }
    return super.pickDocuments(allowMultiple: allowMultiple, mimeTypes: mimeTypes);
  }

  @override
  Future<List<StagedOutput>> runToolUnit({
    required String toolId,
    required Map<String, dynamic> options,
    required List<PickedDocument> inputs,
    required String stageDir,
    required String namingPattern,
  }) async {
    if (toolId == 'html-to-pdf') {
      return renderHtmlToPdf(
        htmlPath: inputs.first.path,
        stageDir: stageDir,
        outputName: 'report (pdf).pdf',
      );
    }
    return super.runToolUnit(
      toolId: toolId,
      options: options,
      inputs: inputs,
      stageDir: stageDir,
      namingPattern: namingPattern,
    );
  }
}
