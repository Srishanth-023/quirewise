import 'dart:convert';
import 'package:flutter/services.dart';
import '../models/mobile_models.dart';
import '../src/rust/api.dart' as rust_api;
import '../src/rust/frb_generated.dart';

class WorkerFailureException implements Exception {
  const WorkerFailureException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => '[$code] $message';
}

class MobileBootstrapInfo {
  const MobileBootstrapInfo({
    required this.version,
    required this.toolCount,
    required this.stageDir,
    required this.inputsDir,
    required this.filesDir,
    required this.cacheDir,
    required this.nativeLibDir,
    required this.directDownloads,
  });

  final String? version;
  final int toolCount;
  final String stageDir;
  final String inputsDir;
  final String filesDir;
  final String cacheDir;
  final String nativeLibDir;
  final bool directDownloads;
}

class ToolValidationResult {
  const ToolValidationResult({
    required this.valid,
    this.totalUnits,
    this.errorCode,
    this.errorMessage,
  });

  final bool valid;
  final int? totalUnits;
  final String? errorCode;
  final String? errorMessage;

  factory ToolValidationResult.fromJson(Map<String, dynamic> json) {
    return ToolValidationResult(
      valid: json['valid'] as bool? ?? false,
      totalUnits: (json['total_units'] as num?)?.toInt(),
      errorCode: json['error_code'] as String?,
      errorMessage: json['error_message'] as String?,
    );
  }
}

abstract class QuirewisePlatform {
  Future<MobileBootstrapInfo> initPlatform();
  Future<List<ToolEntry>> listTools();
  Future<List<PickedDocument>> consumeSharedInputs();
  Future<List<PickedDocument>> pickDocuments({
    bool allowMultiple = true,
    List<String> mimeTypes = const ['application/pdf'],
  });
  Future<InspectReport> inspectDocument(String filePath, {String? password});
  Future<RenderedPageThumb> renderPageThumb({
    required String filePath,
    required int pageZeroBased,
    int maxEdge = 1200,
    String? password,
  });
  Future<ToolValidationResult> validateToolRequest({
    required String toolId,
    required Map<String, dynamic> options,
    required List<PickedDocument> inputs,
  });
  Future<List<StagedOutput>> runToolUnit({
    required String toolId,
    required Map<String, dynamic> options,
    required List<PickedDocument> inputs,
    required String stageDir,
    required String namingPattern,
  });
  Future<PickedDocument?> capturePhoto();
  Future<List<StagedOutput>> renderHtmlToPdf({
    required String htmlPath,
    required String stageDir,
    required String outputName,
  });
  Future<List<Map<String, dynamic>>> listRecipes();
  Future<Map<String, dynamic>> saveRecipe(Map<String, dynamic> recipe);
  Future<void> deleteRecipe(String id);
  Future<String> previewOutputName({
    required String patternText,
    required String sourceStem,
    required String toolLabel,
  });
  Future<void> validateNamingPattern(String patternText);
  Future<Map<String, dynamic>> loadSettingsJson();
  Future<Map<String, dynamic>> saveSettingsJson(Map<String, dynamic> settings);
  Future<List<RecentEntry>> listRecentFiles();
  Future<void> recordRecentFile(String path);
  Future<void> clearRecentFiles();
  Future<String> saveToDownloads({
    required String sourcePath,
    required String displayName,
  });
  Future<String?> saveWithPicker({
    required String sourcePath,
    required String suggestedName,
  });
  Future<bool> shareFile({
    required String sourcePath,
    String mimeType = 'application/pdf',
  });
  Future<bool> openExternal({
    required String sourcePath,
    String mimeType = 'application/pdf',
  });
  Future<int> clearSandboxCache();
}

class AndroidBridge implements QuirewisePlatform {
  static const MethodChannel _channel = MethodChannel('in.struzon.quirewise/platform');
  bool _frbInitialized = false;

  @override
  Future<MobileBootstrapInfo> initPlatform() async {
    if (!_frbInitialized) {
      await RustLib.init();
      _frbInitialized = true;
    }
    final rawPaths = await _channel.invokeMapMethod<String, dynamic>('getContextPaths');
    if (rawPaths == null) {
      throw const WorkerFailureException('QW-INTERNAL', 'Failed reading Android context dirs.');
    }
    final filesDir = rawPaths['filesDir'] as String? ?? '';
    final cacheDir = rawPaths['cacheDir'] as String? ?? '';
    final noBackupDir = rawPaths['noBackupDir'] as String? ?? '';
    final nativeLibDir = rawPaths['nativeLibDir'] as String? ?? '';

    final summaryRaw = await rust_api.initMobileCore(
      filesDir: filesDir,
      cacheDir: cacheDir,
      noBackupDir: noBackupDir,
      nativeLibDir: nativeLibDir,
    );
    final summary = jsonDecode(summaryRaw) as Map<String, dynamic>;
    return MobileBootstrapInfo(
      version: rawPaths['versionName'] as String?,
      toolCount: (summary['tool_count'] as num?)?.toInt() ?? 0,
      stageDir: summary['stage_dir'] as String? ?? '$cacheDir/stage',
      inputsDir: summary['inputs_dir'] as String? ?? '$cacheDir/inputs',
      filesDir: filesDir,
      cacheDir: cacheDir,
      nativeLibDir: nativeLibDir,
      directDownloads: rawPaths['directDownloads'] == true,
    );
  }

  @override
  Future<List<ToolEntry>> listTools() async {
    final raw = await rust_api.listToolsWithAvailabilityJson();
    final list = jsonDecode(raw) as List<dynamic>;
    return list
        .whereType<Map<String, dynamic>>()
        .map(ToolEntry.fromJson)
        .toList(growable: false);
  }

  List<PickedDocument> _parsePickedList(List<dynamic>? raw) {
    if (raw == null) return const [];
    final out = <PickedDocument>[];
    for (final item in raw) {
      if (item is Map) {
        final map = Map<String, dynamic>.from(item);
        final path = map['path'] as String?;
        final name = map['name'] as String?;
        if (path != null && path.isNotEmpty) {
          out.add(
            PickedDocument(
              path: path,
              name: (name != null && name.isNotEmpty) ? name : 'document.pdf',
              sizeBytes: (map['sizeBytes'] as num?)?.toInt() ?? 0,
            ),
          );
        }
      }
    }
    return out;
  }

  @override
  Future<List<PickedDocument>> consumeSharedInputs() async {
    final raw = await _channel.invokeListMethod<dynamic>('consumeSharedInputs');
    return _parsePickedList(raw);
  }

  @override
  Future<List<PickedDocument>> pickDocuments({
    bool allowMultiple = true,
    List<String> mimeTypes = const ['application/pdf'],
  }) async {
    final raw = await _channel.invokeListMethod<dynamic>('pickDocuments', {
      'allowMultiple': allowMultiple,
      'mimeTypes': mimeTypes,
    });
    return _parsePickedList(raw);
  }

  Map<String, dynamic> _unwrapWorkerJson(String rawResponse) {
    final map = jsonDecode(rawResponse) as Map<String, dynamic>;
    if (map['ok'] != true) {
      final err = map['error'] as Map<String, dynamic>?;
      throw WorkerFailureException(
        err?['code'] as String? ?? 'QW-INTERNAL',
        err?['message'] as String? ?? 'Isolated worker failed.',
      );
    }
    return map;
  }

  @override
  Future<InspectReport> inspectDocument(String filePath, {String? password}) async {
    final query = <String, dynamic>{
      'type': 'inspect',
      'path': '__FD_0__',
      'password': (password != null && password.isNotEmpty) ? password : null,
    };
    final respRaw = await _channel.invokeMethod<String>('runWorkerQuery', {
      'filePath': filePath,
      'queryJson': jsonEncode(query),
    });
    if (respRaw == null) {
      throw const WorkerFailureException('QW-INTERNAL', 'Empty response from isolated worker.');
    }
    final envelope = _unwrapWorkerJson(respRaw);
    final result = envelope['data'] as Map<String, dynamic>;
    final payload = result['value'] as Map<String, dynamic>? ?? result;
    return InspectReport.fromJson(payload);
  }

  @override
  Future<RenderedPageThumb> renderPageThumb({
    required String filePath,
    required int pageZeroBased,
    int maxEdge = 1200,
    String? password,
  }) async {
    final query = <String, dynamic>{
      'type': 'thumbnail',
      'path': '__FD_0__',
      'password': (password != null && password.isNotEmpty) ? password : null,
      'page': pageZeroBased,
      'max_edge': maxEdge,
    };
    final respRaw = await _channel.invokeMethod<String>('runWorkerQuery', {
      'filePath': filePath,
      'queryJson': jsonEncode(query),
    });
    if (respRaw == null) {
      throw const WorkerFailureException('QW-INTERNAL', 'Empty response from isolated worker.');
    }
    final envelope = _unwrapWorkerJson(respRaw);
    final result = envelope['data'] as Map<String, dynamic>;
    final payload = result['value'] as Map<String, dynamic>? ?? result;
    return RenderedPageThumb.fromJson(payload);
  }

  List<Map<String, dynamic>> _encodeInputs(
    List<PickedDocument> inputs, {
    required bool virtualizePaths,
  }) {
    final out = <Map<String, dynamic>>[];
    for (var i = 0; i < inputs.length; i++) {
      final doc = inputs[i];
      out.add({
        'path': virtualizePaths ? '__FD_${i}__' : doc.path,
        'password': (doc.password != null && doc.password!.isNotEmpty) ? doc.password : null,
        'page_count': doc.report?.pageCount,
      });
    }
    return out;
  }

  @override
  Future<PickedDocument?> capturePhoto() async {
    final raw = await _channel.invokeMapMethod<String, dynamic>('capturePhoto');
    if (raw == null) return null;
    final path = raw['path'] as String?;
    if (path == null || path.isEmpty) return null;
    return PickedDocument(
      path: path,
      name: (raw['name'] as String?) ?? 'scan.jpg',
      sizeBytes: (raw['sizeBytes'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  Future<List<StagedOutput>> renderHtmlToPdf({
    required String htmlPath,
    required String stageDir,
    required String outputName,
  }) async {
    final respRaw = await _channel.invokeMethod<String>('renderHtmlToPdf', {
      'htmlPath': htmlPath,
      'stageDir': stageDir,
      'outputName': outputName,
    });
    if (respRaw == null) {
      throw const WorkerFailureException('QW-INTERNAL', 'Empty response from HTML renderer.');
    }
    final envelope = _unwrapWorkerJson(respRaw);
    final dataList = envelope['data'] as List<dynamic>? ?? const [];
    return dataList
        .whereType<Map<String, dynamic>>()
        .map(StagedOutput.fromJson)
        .toList(growable: false);
  }

  @override
  Future<List<Map<String, dynamic>>> listRecipes() async {
    final raw = await rust_api.listRecipesJson();
    final list = jsonDecode(raw) as List<dynamic>;
    return list.whereType<Map<String, dynamic>>().toList(growable: false);
  }

  @override
  Future<Map<String, dynamic>> saveRecipe(Map<String, dynamic> recipe) async {
    final raw = await rust_api.saveRecipeJson(recipeJson: jsonEncode(recipe));
    return jsonDecode(raw) as Map<String, dynamic>;
  }

  @override
  Future<void> deleteRecipe(String id) => rust_api.deleteRecipe(id: id);

  @override
  Future<ToolValidationResult> validateToolRequest({
    required String toolId,
    required Map<String, dynamic> options,
    required List<PickedDocument> inputs,
  }) async {
    final normalizedOptions = <String, dynamic>{'tool': toolId, ...options};
    final raw = await rust_api.validateToolRequestJson(
      toolIdJson: jsonEncode(toolId),
      optionsJson: jsonEncode(normalizedOptions),
      inputsJson: jsonEncode(_encodeInputs(inputs, virtualizePaths: false)),
    );
    return ToolValidationResult.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  }

  @override
  Future<List<StagedOutput>> runToolUnit({
    required String toolId,
    required Map<String, dynamic> options,
    required List<PickedDocument> inputs,
    required String stageDir,
    required String namingPattern,
  }) async {
    if (toolId == 'html-to-pdf' && inputs.isNotEmpty) {
      final first = inputs.first;
      final stem = first.name.replaceFirst(RegExp(r'\.[^.]+$'), '');
      final wanted = await previewOutputName(
        patternText: namingPattern,
        sourceStem: stem,
        toolLabel: 'pdf',
      );
      return renderHtmlToPdf(
        htmlPath: first.path,
        stageDir: stageDir,
        outputName: wanted,
      );
    }

    final normalizedOptions = <String, dynamic>{'tool': toolId, ...options};
    final inputPaths = inputs.map((d) => d.path).toList();
    if (toolId == 'digital-sign') {
      final pfxPath = normalizedOptions['pfx_path'] as String?;
      if (pfxPath != null && pfxPath.isNotEmpty && !pfxPath.startsWith('__FD_')) {
        final pfxIdx = inputPaths.length;
        inputPaths.add(pfxPath);
        normalizedOptions['pfx_path'] = '__FD_${pfxIdx}__';
      }
    }

    final request = <String, dynamic>{
      'tool': toolId,
      'options': normalizedOptions,
      'inputs': _encodeInputs(inputs, virtualizePaths: true),
      'output_dir': '__WORK_DIR__',
      'naming_pattern': namingPattern,
    };
    final respRaw = await _channel.invokeMethod<String>('runWorkerUnit', {
      'unitJson': jsonEncode(request),
      'inputPaths': inputPaths,
      'stageDir': stageDir,
    });
    if (respRaw == null) {
      throw const WorkerFailureException('QW-INTERNAL', 'Empty response from isolated worker.');
    }
    final envelope = _unwrapWorkerJson(respRaw);
    final dataList = envelope['data'] as List<dynamic>? ?? const [];
    return dataList
        .whereType<Map<String, dynamic>>()
        .map(StagedOutput.fromJson)
        .toList(growable: false);
  }

  @override
  Future<String> previewOutputName({
    required String patternText,
    required String sourceStem,
    required String toolLabel,
  }) {
    return rust_api.previewOutputName(
      patternText: patternText,
      sourceStem: sourceStem,
      toolLabel: toolLabel,
    );
  }

  @override
  Future<void> validateNamingPattern(String patternText) {
    return rust_api.validateNamingPattern(patternText: patternText);
  }

  @override
  Future<Map<String, dynamic>> loadSettingsJson() async {
    final raw = await rust_api.getSettingsJson();
    return jsonDecode(raw) as Map<String, dynamic>;
  }

  @override
  Future<Map<String, dynamic>> saveSettingsJson(Map<String, dynamic> settings) async {
    final raw = await rust_api.saveSettingsJson(settingsJson: jsonEncode(settings));
    return jsonDecode(raw) as Map<String, dynamic>;
  }

  @override
  Future<List<RecentEntry>> listRecentFiles() async {
    final raw = await rust_api.listRecentFilesJson();
    final list = jsonDecode(raw) as List<dynamic>;
    return list
        .whereType<Map<String, dynamic>>()
        .map(RecentEntry.fromJson)
        .toList(growable: false);
  }

  @override
  Future<void> recordRecentFile(String path) => rust_api.recordRecentFile(path: path);

  @override
  Future<void> clearRecentFiles() => rust_api.clearRecentFiles();

  @override
  Future<String> saveToDownloads({
    required String sourcePath,
    required String displayName,
  }) async {
    final loc = await _channel.invokeMethod<String>('saveToDownloads', {
      'sourcePath': sourcePath,
      'displayName': displayName,
    });
    return loc ?? 'Downloads/Quirewise/$displayName';
  }

  @override
  Future<String?> saveWithPicker({
    required String sourcePath,
    required String suggestedName,
  }) {
    return _channel.invokeMethod<String>('saveWithPicker', {
      'sourcePath': sourcePath,
      'suggestedName': suggestedName,
    });
  }

  @override
  Future<bool> shareFile({
    required String sourcePath,
    String mimeType = 'application/pdf',
  }) async {
    final ok = await _channel.invokeMethod<bool>('shareFile', {
      'sourcePath': sourcePath,
      'mimeType': mimeType,
    });
    return ok ?? false;
  }

  @override
  Future<bool> openExternal({
    required String sourcePath,
    String mimeType = 'application/pdf',
  }) async {
    final ok = await _channel.invokeMethod<bool>('openExternal', {
      'sourcePath': sourcePath,
      'mimeType': mimeType,
    });
    return ok ?? false;
  }

  @override
  Future<int> clearSandboxCache() async {
    final freed = await _channel.invokeMethod<int>('clearSandboxCache');
    return freed ?? 0;
  }
}
