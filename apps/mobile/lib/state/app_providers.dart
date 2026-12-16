import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/mobile_models.dart';
import '../platform/android_bridge.dart';

final platformProvider = Provider<QuirewisePlatform>((ref) => AndroidBridge());

class AppState {
  const AppState({
    this.initialized = false,
    this.initializing = false,
    this.initError,
    this.bootstrap,
    this.onboardingSeen = false,
    this.biometricLockEnabled = false,
    this.biometricUnlocked = true,
    this.tools = const [],
    this.workspaceDocs = const [],
    this.selectedDocPath,
    this.recentFiles = const [],
    this.recipes = const [],
    this.jobs = const [],
    this.settings = const {},
  });

  final bool initialized;
  final bool initializing;
  final String? initError;
  final MobileBootstrapInfo? bootstrap;
  final bool onboardingSeen;
  final bool biometricLockEnabled;
  final bool biometricUnlocked;
  final List<ToolEntry> tools;
  final List<PickedDocument> workspaceDocs;
  final String? selectedDocPath;
  final List<RecentEntry> recentFiles;
  final List<Map<String, dynamic>> recipes;
  final List<ExecutionJob> jobs;
  final Map<String, dynamic> settings;

  String get namingPattern =>
      (settings['naming_pattern'] as String?) ?? '{filename} ({tool})';

  bool get directDownloads => bootstrap?.directDownloads ?? false;
  bool get autoDownload => directDownloads && settings['auto_download'] == true;

  bool get rememberRecents => settings['remember_recent_files'] as bool? ?? true;

  ThemeMode get themeMode {
    final pref = settings['theme'] as String? ?? 'system';
    return switch (pref) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  PickedDocument? get selectedDoc {
    if (workspaceDocs.isEmpty) return null;
    if (selectedDocPath == null) return workspaceDocs.first;
    for (final d in workspaceDocs) {
      if (d.path == selectedDocPath) return d;
    }
    return workspaceDocs.first;
  }

  AppState copyWith({
    bool? initialized,
    bool? initializing,
    String? initError,
    bool clearInitError = false,
    MobileBootstrapInfo? bootstrap,
    bool? onboardingSeen,
    bool? biometricLockEnabled,
    bool? biometricUnlocked,
    List<ToolEntry>? tools,
    List<PickedDocument>? workspaceDocs,
    String? selectedDocPath,
    bool clearSelectedDoc = false,
    List<RecentEntry>? recentFiles,
    List<Map<String, dynamic>>? recipes,
    List<ExecutionJob>? jobs,
    Map<String, dynamic>? settings,
  }) {
    return AppState(
      initialized: initialized ?? this.initialized,
      initializing: initializing ?? this.initializing,
      initError: clearInitError ? null : (initError ?? this.initError),
      bootstrap: bootstrap ?? this.bootstrap,
      onboardingSeen: onboardingSeen ?? this.onboardingSeen,
      biometricLockEnabled: biometricLockEnabled ?? this.biometricLockEnabled,
      biometricUnlocked: biometricUnlocked ?? this.biometricUnlocked,
      tools: tools ?? this.tools,
      workspaceDocs: workspaceDocs ?? this.workspaceDocs,
      selectedDocPath:
          clearSelectedDoc ? null : (selectedDocPath ?? this.selectedDocPath),
      recentFiles: recentFiles ?? this.recentFiles,
      recipes: recipes ?? this.recipes,
      jobs: jobs ?? this.jobs,
      settings: settings ?? this.settings,
    );
  }
}

class AppController extends Notifier<AppState> {
  static const _prefOnboardingKey = 'quirewise.onboarding_seen.v1';
  static const _prefBiometricKey = 'quirewise.biometric_lock.v1';

  QuirewisePlatform get _platform => ref.read(platformProvider);

  @override
  AppState build() {
    Future.microtask(bootstrap);
    return const AppState(initializing: true);
  }

  Future<void> bootstrap() async {
    state = state.copyWith(initializing: true, clearInitError: true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final onboardingSeen = prefs.getBool(_prefOnboardingKey) ?? false;
      final bioEnabled = prefs.getBool(_prefBiometricKey) ?? false;

      final boot = await _platform.initPlatform();
      final tools = await _platform.listTools();
      final settings = await _platform.loadSettingsJson();
      final recents = await _platform.listRecentFiles();
      final recipes = await _platform.listRecipes();
      final shared = await _platform.consumeSharedInputs();

      state = state.copyWith(
        initialized: true,
        initializing: false,
        bootstrap: boot,
        onboardingSeen: onboardingSeen,
        biometricLockEnabled: bioEnabled,
        biometricUnlocked: !bioEnabled,
        tools: tools,
        settings: settings,
        recentFiles: recents,
        recipes: recipes,
      );

      if (shared.isNotEmpty) {
        await addDocumentsToWorkspace(shared);
      }
    } catch (err) {
      state = state.copyWith(
        initialized: false,
        initializing: false,
        initError: err.toString(),
      );
    }
  }

  Future<void> refreshIncomingShares() async {
    if (!state.initialized) return;
    final shared = await _platform.consumeSharedInputs();
    if (shared.isNotEmpty) {
      await addDocumentsToWorkspace(shared);
    }
  }

  Future<void> completeOnboarding() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefOnboardingKey, true);
    state = state.copyWith(onboardingSeen: true);
  }

  Future<void> setBiometricLock(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefBiometricKey, enabled);
    state = state.copyWith(biometricLockEnabled: enabled, biometricUnlocked: true);
  }

  void markBiometricUnlocked() {
    state = state.copyWith(biometricUnlocked: true);
  }

  Future<List<PickedDocument>> pickAndAddDocuments({
    bool allowMultiple = true,
    List<String> mimeTypes = const ['application/pdf'],
  }) async {
    final picked = await _platform.pickDocuments(
      allowMultiple: allowMultiple,
      mimeTypes: mimeTypes,
    );
    if (picked.isNotEmpty) {
      await addDocumentsToWorkspace(picked);
    }
    return picked;
  }

  Future<void> addDocumentsToWorkspace(List<PickedDocument> docs) async {
    final current = [...state.workspaceDocs];
    String? focusPath = state.selectedDocPath;
    for (final doc in docs) {
      final exists = current.any((d) => d.path == doc.path);
      if (!exists) {
        current.add(doc);
      }
      focusPath ??= doc.path;
      await _platform.recordRecentFile(doc.path);
    }
    if (docs.isNotEmpty) {
      focusPath = docs.first.path;
    }
    final recents = await _platform.listRecentFiles();
    state = state.copyWith(
      workspaceDocs: current,
      selectedDocPath: focusPath,
      recentFiles: recents,
    );

    for (final doc in docs) {
      if (doc.report == null && doc.isPdf) {
        try {
          await inspectDocument(doc.path, password: doc.password);
        } catch (_) {
          // Document may be password protected or malformed; viewer handles prompts cleanly.
        }
      }
    }
  }

  void selectDocument(String path) {
    state = state.copyWith(selectedDocPath: path);
  }

  void removeDocument(String path) {
    final updated = state.workspaceDocs.where((d) => d.path != path).toList();
    final nextSelected = state.selectedDocPath == path
        ? (updated.isEmpty ? null : updated.first.path)
        : state.selectedDocPath;
    state = state.copyWith(
      workspaceDocs: updated,
      selectedDocPath: nextSelected,
      clearSelectedDoc: nextSelected == null,
    );
  }

  void moveWorkspaceDoc(int fromIndex, int toIndex) {
    final list = [...state.workspaceDocs];
    if (fromIndex < 0 || fromIndex >= list.length) return;
    if (toIndex < 0 || toIndex >= list.length) return;
    final moved = list.removeAt(fromIndex);
    list.insert(toIndex, moved);
    state = state.copyWith(workspaceDocs: list);
  }

  Future<InspectReport> inspectDocument(String path, {String? password}) async {
    final report = await _platform.inspectDocument(path, password: password);
    final updated = state.workspaceDocs.map((doc) {
      if (doc.path != path) return doc;
      return doc.copyWith(password: password, report: report);
    }).toList();
    state = state.copyWith(workspaceDocs: updated);
    return report;
  }

  Future<ExecutionJob> executeTool({
    required ToolEntry tool,
    required Map<String, dynamic> options,
    required List<PickedDocument> inputs,
  }) async {
    final boot = state.bootstrap;
    if (boot == null) {
      throw const WorkerFailureException('QW-INTERNAL', 'Core is not initialized.');
    }
    final jobId = 'job_${DateTime.now().microsecondsSinceEpoch}';
    final running = ExecutionJob(
      id: jobId,
      toolId: tool.id,
      toolTitle: tool.displayName,
      status: JobRunStatus.running,
      startedAt: DateTime.now(),
    );
    state = state.copyWith(jobs: [running, ...state.jobs]);

    try {
      final outputs = await _platform.runToolUnit(
        toolId: tool.id,
        options: options,
        inputs: inputs,
        stageDir: boot.stageDir,
        namingPattern: state.namingPattern,
      );
      var processedOutputs = outputs;
      if (state.autoDownload && outputs.isNotEmpty) {
        final autoSaved = <StagedOutput>[];
        for (final out in outputs) {
          try {
            final dest = await _platform.saveToDownloads(
              sourcePath: out.path,
              displayName: out.name,
            );
            autoSaved.add(out.copyWith(savedDestination: dest));
          } catch (_) {
            autoSaved.add(out);
          }
        }
        processedOutputs = autoSaved;
      }

      final completed = running.copyWith(
        status: JobRunStatus.succeeded,
        outputs: processedOutputs,
      );
      _replaceJob(completed);
      return completed;
    } on WorkerFailureException catch (e) {
      final failed = running.copyWith(
        status: JobRunStatus.failed,
        errorCode: e.code,
        errorMessage: e.message,
      );
      _replaceJob(failed);
      return failed;
    } catch (e) {
      final failed = running.copyWith(
        status: JobRunStatus.failed,
        errorCode: 'QW-INTERNAL',
        errorMessage: e.toString(),
      );
      _replaceJob(failed);
      return failed;
    }
  }

  Future<String> saveOutputToDownloads(String jobId, StagedOutput output) async {
    final dest = await _platform.saveToDownloads(
      sourcePath: output.path,
      displayName: output.name,
    );
    _markOutputSaved(jobId, output.path, dest);
    return dest;
  }

  Future<String?> saveOutputWithPicker(String jobId, StagedOutput output) async {
    final dest = await _platform.saveWithPicker(
      sourcePath: output.path,
      suggestedName: output.name,
    );
    if (dest != null) {
      _markOutputSaved(jobId, output.path, dest);
    }
    return dest;
  }

  Future<void> addStagedOutputToWorkspace(StagedOutput output) async {
    final doc = PickedDocument(
      path: output.path,
      name: output.name,
      sizeBytes: output.bytes,
    );
    await addDocumentsToWorkspace([doc]);
  }

  Future<void> updateSettings(Map<String, dynamic> patch) async {
    final merged = {...state.settings, ...patch};
    final saved = await _platform.saveSettingsJson(merged);
    state = state.copyWith(settings: saved);
  }

  Future<PickedDocument?> capturePhotoAndAdd() async {
    final doc = await _platform.capturePhoto();
    if (doc != null) {
      await addDocumentsToWorkspace([doc]);
    }
    return doc;
  }

  Future<void> saveRecipe(Map<String, dynamic> recipe) async {
    await _platform.saveRecipe(recipe);
    final updated = await _platform.listRecipes();
    state = state.copyWith(recipes: updated);
  }

  Future<void> deleteRecipe(String id) async {
    await _platform.deleteRecipe(id);
    final updated = await _platform.listRecipes();
    state = state.copyWith(recipes: updated);
  }

  Future<ExecutionJob> runRecipe(
    Map<String, dynamic> recipe,
    PickedDocument initialInput,
  ) async {
    final steps = (recipe['steps'] as List<dynamic>? ?? const []);
    if (steps.isEmpty) {
      throw const WorkerFailureException('QW-OPTION-INVALID', 'Recipe has no steps.');
    }
    var currentDoc = initialInput;
    ExecutionJob? lastJob;
    for (final rawStep in steps) {
      if (rawStep is! Map) continue;
      final stepMap = Map<String, dynamic>.from(rawStep);
      final optsRaw = stepMap['options'];
      if (optsRaw is! Map) continue;
      final opts = Map<String, dynamic>.from(optsRaw);
      final toolId = opts['tool'] as String? ?? '';
      ToolEntry? toolEntry;
      for (final t in state.tools) {
        if (t.id == toolId) {
          toolEntry = t;
          break;
        }
      }
      if (toolEntry == null) {
        throw WorkerFailureException('QW-INTERNAL', 'Unknown recipe step tool: $toolId');
      }
      final job = await executeTool(
        tool: toolEntry,
        options: opts,
        inputs: [currentDoc],
      );
      lastJob = job;
      if (job.status != JobRunStatus.succeeded || job.outputs.isEmpty) {
        return job;
      }
      final nextOut = job.outputs.first;
      currentDoc = PickedDocument(
        path: nextOut.path,
        name: nextOut.name,
        sizeBytes: nextOut.bytes,
      );
    }
    return lastJob!;
  }

  Future<void> clearRecentFiles() async {
    await _platform.clearRecentFiles();
    state = state.copyWith(recentFiles: const []);
  }

  Future<int> clearSandboxCache() async {
    final freed = await _platform.clearSandboxCache();
    state = state.copyWith(workspaceDocs: const [], clearSelectedDoc: true);
    return freed;
  }

  void _replaceJob(ExecutionJob updated) {
    final next = state.jobs.map((j) => j.id == updated.id ? updated : j).toList();
    state = state.copyWith(jobs: next);
  }

  void _markOutputSaved(String jobId, String outputPath, String dest) {
    final next = state.jobs.map((job) {
      if (job.id != jobId) return job;
      final outputs = job.outputs
          .map((o) => o.path == outputPath ? o.copyWith(savedDestination: dest) : o)
          .toList();
      return job.copyWith(outputs: outputs);
    }).toList();
    state = state.copyWith(jobs: next);
  }
}

final appControllerProvider =
    NotifierProvider<AppController, AppState>(AppController.new);
