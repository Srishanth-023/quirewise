import 'dart:convert';
import 'dart:typed_data';

enum ToolAvailabilityStatus {
  available,
  onDemand,
  desktopOnly,
}

class ToolAvailability {
  const ToolAvailability({
    required this.id,
    required this.status,
    this.reason,
    this.componentId,
  });

  final String id;
  final ToolAvailabilityStatus status;
  final String? reason;
  final String? componentId;

  factory ToolAvailability.fromJson(Map<String, dynamic> json) {
    final raw = json['status'] as String? ?? 'desktop-only';
    final status = switch (raw) {
      'available' => ToolAvailabilityStatus.available,
      'on-demand' => ToolAvailabilityStatus.onDemand,
      _ => ToolAvailabilityStatus.desktopOnly,
    };
    return ToolAvailability(
      id: json['id'] as String,
      status: status,
      reason: json['reason'] as String?,
      componentId: json['component_id'] as String?,
    );
  }
}

class ToolEntry {
  const ToolEntry({
    required this.id,
    required this.group,
    required this.label,
    required this.inputMode,
    required this.optionsSchema,
    required this.availability,
  });

  final String id;
  final String group;
  final String label;
  final String inputMode;
  final Map<String, dynamic> optionsSchema;
  final ToolAvailability availability;

  bool get isMultiFile => inputMode == 'all-together';
  bool get isAvailable => availability.status == ToolAvailabilityStatus.available;

  String get displayName => _prettyToolTitle(id);

  String get groupDisplayName => switch (group) {
        'organize' => 'Organize',
        'optimize' => 'Optimize',
        'convert-to-pdf' => 'Convert to PDF',
        'convert-from-pdf' => 'Convert from PDF',
        'edit' => 'Edit',
        'forms' => 'Forms',
        'security' => 'Security',
        'intelligence' => 'Intelligence',
        'validation' => 'Validation',
        _ => group,
      };

  factory ToolEntry.fromJson(Map<String, dynamic> json) {
    final desc = Map<String, dynamic>.from(json['descriptor'] as Map);
    final avail = Map<String, dynamic>.from(json['availability'] as Map);
    final rawSchema = desc['options_schema'];
    return ToolEntry(
      id: desc['id'] as String,
      group: desc['group'] as String,
      label: desc['label'] as String,
      inputMode: desc['input_mode'] as String,
      optionsSchema: rawSchema is Map
          ? Map<String, dynamic>.from(rawSchema)
          : const <String, dynamic>{},
      availability: ToolAvailability.fromJson(avail),
    );
  }
}

String _prettyToolTitle(String kebabId) {
  return switch (kebabId) {
    'alternate-mix' => 'Alternate & Mix',
    'n-up' => 'N-Up Layout',
    'pdf-to-word' => 'PDF to Word',
    'pdf-to-powerpoint' => 'PDF to PowerPoint',
    'pdf-to-excel' => 'PDF to Excel',
    'pdf-to-markdown' => 'PDF to Markdown',
    'pdf-to-html' => 'PDF to HTML',
    'pdf-to-images' => 'PDF to Images',
    'pdf-to-text' => 'PDF to Text',
    'pdf-to-tiff' => 'PDF to TIFF',
    'tiff-to-pdf' => 'TIFF to PDF',
    'images-to-pdf' => 'Images to PDF',
    'word-to-pdf' => 'Word to PDF',
    'powerpoint-to-pdf' => 'PowerPoint to PDF',
    'excel-to-pdf' => 'Excel to PDF',
    'html-to-pdf' => 'HTML to PDF',
    'pdf-to-pdfa' => 'PDF to PDF/A',
    'validate-pdfa' => 'Validate PDF/A',
    'check-pdfua' => 'Check Accessibility (PDF/UA)',
    'ocr' => 'OCR Recognition',
    'ai-summarizer' => 'AI Summarizer',
    'edit-pdf' => 'Edit PDF',
    'fill-sign' => 'Fill & Sign',
    'sign-pdf' => 'Visual Signature',
    _ => kebabId
        .split('-')
        .map((w) => w.isEmpty ? '' : '${w[0].toUpperCase()}${w.substring(1)}')
        .join(' '),
  };
}

class PickedDocument {
  const PickedDocument({
    required this.path,
    required this.name,
    required this.sizeBytes,
    this.password,
    this.report,
  });

  final String path;
  final String name;
  final int sizeBytes;
  final String? password;
  final InspectReport? report;

  bool get isPdf => name.toLowerCase().endsWith('.pdf');

  PickedDocument copyWith({
    String? password,
    bool clearPassword = false,
    InspectReport? report,
  }) {
    return PickedDocument(
      path: path,
      name: name,
      sizeBytes: sizeBytes,
      password: clearPassword ? null : (password ?? this.password),
      report: report ?? this.report,
    );
  }
}

class PageDimension {
  const PageDimension({
    required this.widthPt,
    required this.heightPt,
    required this.rotation,
  });

  final double widthPt;
  final double heightPt;
  final int rotation;

  factory PageDimension.fromJson(Map<String, dynamic> json) {
    return PageDimension(
      widthPt: (json['width_pt'] as num?)?.toDouble() ?? 612.0,
      heightPt: (json['height_pt'] as num?)?.toDouble() ?? 792.0,
      rotation: (json['rotation'] as num?)?.toInt() ?? 0,
    );
  }
}

class InspectReport {
  const InspectReport({
    required this.locked,
    required this.pageCount,
    required this.fileSize,
    required this.pdfVersion,
    required this.hasTextLayer,
    required this.hasForms,
    required this.hasJavascript,
    required this.embeddedFiles,
    required this.signatureCount,
    required this.encryptionMethod,
    required this.pages,
    required this.suggestions,
  });

  final bool locked;
  final int pageCount;
  final int fileSize;
  final String? pdfVersion;
  final bool hasTextLayer;
  final bool hasForms;
  final bool hasJavascript;
  final int embeddedFiles;
  final int signatureCount;
  final String? encryptionMethod;
  final List<PageDimension> pages;
  final List<String> suggestions;

  factory InspectReport.fromJson(Map<String, dynamic> json) {
    final pagesList = (json['pages'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(PageDimension.fromJson)
        .toList();
    final enc = json['encryption'] as Map<String, dynamic>?;
    final suggestionsRaw = (json['suggestions'] as List<dynamic>? ?? const []);
    final suggestionNames = suggestionsRaw.map((item) {
      if (item is Map<String, dynamic>) {
        return (item['tool'] ?? item['title'] ?? '').toString();
      }
      return item.toString();
    }).where((s) => s.isNotEmpty).toList();

    return InspectReport(
      locked: json['locked'] as bool? ?? false,
      pageCount: (json['page_count'] as num?)?.toInt() ?? pagesList.length,
      fileSize: (json['file_size'] as num?)?.toInt() ?? 0,
      pdfVersion: json['pdf_version'] as String?,
      hasTextLayer: json['has_text_layer'] as bool? ?? false,
      hasForms: json['has_forms'] as bool? ?? false,
      hasJavascript: json['has_javascript'] as bool? ?? false,
      embeddedFiles: (json['embedded_files'] as num?)?.toInt() ?? 0,
      signatureCount: (json['signature_count'] as num?)?.toInt() ?? 0,
      encryptionMethod: enc?['method'] as String?,
      pages: pagesList,
      suggestions: suggestionNames,
    );
  }
}

class RenderedPageThumb {
  const RenderedPageThumb({
    required this.width,
    required this.height,
    required this.pageCount,
    required this.pngBytes,
  });

  final int width;
  final int height;
  final int pageCount;
  final Uint8List pngBytes;

  factory RenderedPageThumb.fromJson(Map<String, dynamic> json) {
    final b64 = json['png'] as String? ?? '';
    return RenderedPageThumb(
      width: (json['width'] as num?)?.toInt() ?? 0,
      height: (json['height'] as num?)?.toInt() ?? 0,
      pageCount: (json['page_count'] as num?)?.toInt() ?? 0,
      pngBytes: base64Decode(b64),
    );
  }
}

class StagedOutput {
  const StagedOutput({
    required this.path,
    required this.name,
    required this.bytes,
    this.pages,
    this.savedDestination,
  });

  final String path;
  final String name;
  final int bytes;
  final int? pages;
  final String? savedDestination;

  bool get isPdf => name.toLowerCase().endsWith('.pdf');

  String get mimeType => inferMimeType(name);

  StagedOutput copyWith({String? savedDestination}) {
    return StagedOutput(
      path: path,
      name: name,
      bytes: bytes,
      pages: pages,
      savedDestination: savedDestination ?? this.savedDestination,
    );
  }

  factory StagedOutput.fromJson(Map<String, dynamic> json) {
    return StagedOutput(
      path: json['path'] as String,
      name: json['name'] as String,
      bytes: (json['bytes'] as num?)?.toInt() ?? 0,
      pages: (json['pages'] as num?)?.toInt(),
    );
  }
}

enum JobRunStatus {
  running,
  succeeded,
  failed,
}

class ExecutionJob {
  const ExecutionJob({
    required this.id,
    required this.toolId,
    required this.toolTitle,
    required this.status,
    required this.startedAt,
    this.outputs = const [],
    this.errorCode,
    this.errorMessage,
  });

  final String id;
  final String toolId;
  final String toolTitle;
  final JobRunStatus status;
  final DateTime startedAt;
  final List<StagedOutput> outputs;
  final String? errorCode;
  final String? errorMessage;

  ExecutionJob copyWith({
    JobRunStatus? status,
    List<StagedOutput>? outputs,
    String? errorCode,
    String? errorMessage,
  }) {
    return ExecutionJob(
      id: id,
      toolId: toolId,
      toolTitle: toolTitle,
      status: status ?? this.status,
      startedAt: startedAt,
      outputs: outputs ?? this.outputs,
      errorCode: errorCode ?? this.errorCode,
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }
}

class RecentEntry {
  const RecentEntry({
    required this.path,
    required this.name,
    required this.openedAtEpochSec,
  });

  final String path;
  final String name;
  final int openedAtEpochSec;

  factory RecentEntry.fromJson(Map<String, dynamic> json) {
    return RecentEntry(
      path: json['path'] as String,
      name: json['name'] as String,
      openedAtEpochSec: (json['opened_at'] as num?)?.toInt() ?? 0,
    );
  }
}

String formatBytesCompact(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

String inferMimeType(String fileName) {
  final idx = fileName.lastIndexOf('.');
  final ext = idx >= 0 ? fileName.substring(idx + 1).toLowerCase() : '';
  return switch (ext) {
    'pdf' => 'application/pdf',
    'png' => 'image/png',
    'jpg' || 'jpeg' => 'image/jpeg',
    'webp' => 'image/webp',
    'tif' || 'tiff' => 'image/tiff',
    'txt' => 'text/plain',
    'md' || 'markdown' => 'text/markdown',
    'html' || 'htm' => 'text/html',
    'docx' => 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'pptx' => 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'xlsx' => 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'zip' => 'application/zip',
    _ => 'application/octet-stream',
  };
}
