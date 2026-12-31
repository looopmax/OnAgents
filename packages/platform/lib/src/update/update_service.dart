import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:http/http.dart' as http;
import 'package:cryptography/cryptography.dart' show SimpleKeyPair;

import 'envelope.dart';
import 'hot_config.dart';
import 'native_bridge.dart';
import 'update_index.dart';
import 'update_rules.dart';

enum UpdatePhase {
  idle,
  checking,
  upToDate,
  available,
  downloading,
  verifying,
  readyToInstall,
  installing,
  failed,
}

class _HttpStatusFailure implements Exception {
  _HttpStatusFailure(this.statusCode);
  final int statusCode;
}

class _ResponseTooLarge implements Exception {}

class _PayloadSizeFailure implements Exception {
  const _PayloadSizeFailure();
}

class UpdateService extends ChangeNotifier {
  UpdateService({
    required this.nativeInfo,
    required this.publicKeyHex,
    required this.channel,
    required this.indexUri,
    this.hotConfigUri,
    required this.updatesRoot,
    UpdateBridge? bridge,
    http.Client? httpClient,
    this.helperPath,
    DateTime Function()? clock,
    List<String> windowsThumbprints = const [],
    this.downloadTimeout = const Duration(minutes: 10),
    this.requestTimeout = const Duration(seconds: 20),
  }) : bridge = bridge ?? UpdateBridge(),
       _httpClient = httpClient ?? http.Client(),
       _clock = clock ?? DateTime.now,
       windowsThumbprints = List.unmodifiable(windowsThumbprints);

  final NativeUpdateInfo nativeInfo;
  final String publicKeyHex;
  final String channel;
  final Uri indexUri;
  final Uri? hotConfigUri;
  final Directory updatesRoot;
  final UpdateBridge bridge;
  final http.Client _httpClient;
  final String? helperPath;
  final DateTime Function() _clock;
  final List<String> windowsThumbprints;
  final Duration downloadTimeout;
  final Duration requestTimeout;

  UpdatePhase phase = UpdatePhase.idle;
  UpdateIndex? availableIndex;
  UpdateArtifact? selectedArtifact;
  double progress = 0.0;
  String statusMessage = '';
  String errorCode = '';
  String? downloadedPackagePath;
  HotConfig? hotConfig;
  String lastUpdateSummary = '';

  bool autoCheck = true;
  bool autoDownload = true;
  bool installOnExit = false;
  bool hotConfigEnabled = true;

  String _rolloutId = '';
  int _highestBuild = 0;
  int _hotConfigVersion = 0;
  bool _checking = false;
  bool _downloadCancelled = false;
  StreamSubscription<List<int>>? _activeDownloadSub;
  Completer<void>? _downloadCancelCompleter;

  String get rolloutId => _rolloutId;
  int get storedHotConfigVersion => _hotConfigVersion;
  int get highestLocalBuild => math.max(nativeInfo.build, _highestBuild);

  bool get mandatory {
    final index = availableIndex;
    return index != null && nativeInfo.build < index.minSupportedBuild;
  }

  bool get requiresSchemaMigration {
    final artifact = selectedArtifact;
    return artifact != null &&
        artifact.workspaceSchema > kCurrentWorkspaceSchema;
  }

  String get announcement => hotConfig?.announcement ?? '';

  bool flag(String key, [bool fallback = false]) =>
      hotConfig?.flag(key, fallback) ?? fallback;

  bool get isHotConfigExpired {
    final cfg = hotConfig;
    return cfg != null && !cfg.isTimeValid(_nowUtc());
  }

  File get _stateFile => File(_join(updatesRoot.path, 'state.json'));
  File get _hotConfigFile => File(_join(updatesRoot.path, 'hot_config.json'));
  File get _lastUpdateFile => File(_join(updatesRoot.path, 'last-update.json'));
  File get _readyMarkerFile =>
      File(_join(updatesRoot.path, 'ready-install.json'));
  File get _readyIndexFile => File(_join(updatesRoot.path, 'ready-index.json'));
  File get _candidateIndexFile =>
      File(_join(updatesRoot.path, 'candidate-index.json'));

  static String _join(String a, String b) => a.endsWith(Platform.pathSeparator)
      ? '$a$b'
      : '$a${Platform.pathSeparator}$b';

  DateTime _nowUtc() => _clock().toUtc();

  Future<void> initialize() async {
    await updatesRoot.create(recursive: true);
    await _loadState();

    final now = _nowUtc();
    hotConfig = null;
    if (hotConfigEnabled &&
        publicKeyHex.isNotEmpty &&
        _hotConfigVersion > 0 &&
        await _hotConfigFile.exists()) {
      try {
        final raw = await _hotConfigFile.readAsString();
        final cfg = await HotConfig.verifyAndParse(
          raw,
          publicKeyHex: publicKeyHex,
        );
        if (cfg.configVersion == _hotConfigVersion &&
            cfg.allowsAppBuild(nativeInfo.build)) {
          hotConfig = cfg;
          if (!cfg.isTimeValid(now)) {
            // Cached last-known-good flags stay usable after expiry; recorded
            // through isHotConfigExpired for callers/UI.
            debugPrint('onagents update: using expired cached hot config');
          }
        }
      } on Object {
        hotConfig = null;
      }
    }

    lastUpdateSummary = '';
    if (await _lastUpdateFile.exists()) {
      try {
        final decoded = jsonDecode(await _lastUpdateFile.readAsString());
        if (decoded is Map) {
          lastUpdateSummary = _formatLastUpdateSummary(
            status: decoded['status']?.toString() ?? '',
            reasonCode: decoded['reasonCode']?.toString() ?? '',
            toBuild: decoded['toBuild'],
          );
        }
      } on Object {
        lastUpdateSummary = '';
      } finally {
        try {
          await _lastUpdateFile.delete();
        } on Object {
          // Ignore deletion races.
        }
      }
    }

    await _restoreReadyDownload();
    await _syncReadyMarker();
    notifyListeners();
  }

  String _formatLastUpdateSummary({
    required String status,
    required String reasonCode,
    Object? toBuild,
  }) {
    switch (status) {
      case 'success':
        return '已更新到最新版本';
      case 'rolledBack':
        return '新版本未能正常启动，已自动恢复上一版本';
      case 'failed':
        return '上次更新未完成，当前仍使用原版本';
      default:
        if (reasonCode.isNotEmpty) {
          return '上次更新未完成（$reasonCode），当前仍使用原版本';
        }
        return '上次更新未完成，当前仍使用原版本';
    }
  }

  Future<void> _loadState() async {
    var loaded = <String, dynamic>{};
    if (await _stateFile.exists()) {
      try {
        final decoded = jsonDecode(await _stateFile.readAsString());
        if (decoded is Map<String, dynamic>) loaded = decoded;
      } on Object {
        loaded = {};
      }
    }
    autoCheck = loaded['autoCheck'] is bool
        ? loaded['autoCheck'] as bool
        : true;
    autoDownload = loaded['autoDownload'] is bool
        ? loaded['autoDownload'] as bool
        : true;
    installOnExit = loaded['installOnExit'] is bool
        ? loaded['installOnExit'] as bool
        : false;
    hotConfigEnabled = loaded['hotConfigEnabled'] is bool
        ? loaded['hotConfigEnabled'] as bool
        : true;
    final highest = loaded['highestBuild'];
    _highestBuild = highest is int && highest >= 0 ? highest : 0;
    final hotVer = loaded['hotConfigVersion'];
    _hotConfigVersion = hotVer is int && hotVer >= 0 ? hotVer : 0;

    final existingId = loaded['rolloutId'];
    var needPersist = loaded.isEmpty;
    if (existingId is String && existingId.isNotEmpty) {
      _rolloutId = existingId;
    } else {
      _rolloutId = _randomHex32();
      needPersist = true;
    }
    if (needPersist) await _writeState();
  }

  String _randomHex32() {
    final rng = math.Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  Future<void> _writeState() async {
    await _atomicWriteJson(_stateFile, {
      'rolloutId': _rolloutId,
      'autoCheck': autoCheck,
      'autoDownload': autoDownload,
      'installOnExit': installOnExit,
      'hotConfigEnabled': hotConfigEnabled,
      'highestBuild': _highestBuild,
      'hotConfigVersion': _hotConfigVersion,
    });
  }

  Future<void> setPreferences({
    bool? autoCheck,
    bool? autoDownload,
    bool? installOnExit,
    bool? hotConfigEnabled,
  }) async {
    if (autoCheck != null) this.autoCheck = autoCheck;
    if (autoDownload != null) this.autoDownload = autoDownload;
    if (installOnExit != null) this.installOnExit = installOnExit;
    if (hotConfigEnabled != null) {
      this.hotConfigEnabled = hotConfigEnabled;
      if (!hotConfigEnabled) hotConfig = null;
    }
    await _writeState();
    await _syncReadyMarker();
    notifyListeners();
  }

  Future<void> _atomicWriteString(File file, String content) async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(content, flush: true);
    if (Platform.isWindows && await file.exists()) {
      await file.delete();
    }
    await tmp.rename(file.path);
  }

  Future<void> _atomicWriteJson(File file, Map<String, dynamic> json) =>
      _atomicWriteString(file, jsonEncode(json));

  Future<void> _restoreReadyDownload() async {
    if (publicKeyHex.isEmpty || !await _readyIndexFile.exists()) return;
    try {
      final decoded = jsonDecode(await _readyIndexFile.readAsString());
      if (decoded is! Map) return;
      final envelopeB64 = decoded['envelope'];
      if (envelopeB64 is! String) return;
      final envelopeBytes = base64Decode(envelopeB64);
      final index = await UpdateIndex.verifyAndParse(
        envelopeBytes,
        publicKeyHex: publicKeyHex,
        expectedChannel: channel,
      );
      if (index.channel != channel ||
          index.build <= nativeInfo.build ||
          index.revokedBuilds.contains(index.build)) {
        return;
      }
      final targetName = decoded['target'] as String?;
      final artifact = targetName != null
          ? index.artifactForTarget(targetName)
          : index.artifactForTarget(selectArtifactTarget(nativeInfo));
      if (artifact == null) return;
      final ext = packageExtensionForTarget(artifact.target);
      final pkgFile = File(
        _join(
          _join(updatesRoot.path, 'downloads/${index.build}'),
          'package$ext',
        ),
      );
      if (!await pkgFile.exists()) return;
      if (await pkgFile.length() != artifact.size) return;
      if (await _sha256OfFile(pkgFile) != artifact.sha256) return;

      availableIndex = index;
      selectedArtifact = artifact;
      downloadedPackagePath = pkgFile.path;
      progress = 1.0;
      phase = UpdatePhase.readyToInstall;
      errorCode = '';
    } on Object {
      // Ignore invalid local ready caches.
    }
  }

  Future<void> _syncReadyMarker() async {
    final index = availableIndex;
    final artifact = selectedArtifact;
    final pkgPath = downloadedPackagePath;
    if (phase == UpdatePhase.readyToInstall &&
        installOnExit &&
        nativeInfo.usesDesktopHelper &&
        index != null &&
        artifact != null &&
        pkgPath != null) {
      final jobFile = File(
        _join(updatesRoot.path, 'jobs/exit-${index.build}.json'),
      );
      final job = _buildJobJson(index, artifact, pkgPath, relaunch: false);
      await _atomicWriteJson(jobFile, job);
      final effectiveHelper = _effectiveHelperPath();
      final customHelper = helperPath != null && helperPath!.isNotEmpty;
      await _atomicWriteJson(_readyMarkerFile, {
        'jobPath': jobFile.absolute.path,
        'build': index.build,
        if (!customHelper && effectiveHelper != null)
          'helperPath': effectiveHelper,
      });
    } else if (await _readyMarkerFile.exists()) {
      await _readyMarkerFile.delete();
    }
  }

  Future<void> check({bool manual = false, bool forceDownload = false}) async {
    if (phase == UpdatePhase.downloading ||
        phase == UpdatePhase.verifying ||
        phase == UpdatePhase.installing) {
      return;
    }
    if (_checking || phase == UpdatePhase.checking) return;

    _checking = true;
    final prevReadyIndex = phase == UpdatePhase.readyToInstall
        ? availableIndex
        : null;
    final prevReadyArtifact = phase == UpdatePhase.readyToInstall
        ? selectedArtifact
        : null;
    final prevReadyPath = phase == UpdatePhase.readyToInstall
        ? downloadedPackagePath
        : null;

    phase = UpdatePhase.checking;
    errorCode = '';
    statusMessage = '';
    notifyListeners();

    Future<void> hotFuture = Future.value();
    if (hotConfigUri != null && hotConfigEnabled) {
      hotFuture = refreshHotConfig();
    }

    try {
      if (publicKeyHex.trim().isEmpty) {
        throw _UpdateCheckFailure(
          'not_configured',
          manual ? '未配置更新公钥，无法检查更新，请联系开发者' : '未配置更新公钥，无法检查更新',
        );
      }

      final bodyBytes = await _fetchBytes(indexUri);
      UpdateIndex index;
      try {
        index = await UpdateIndex.verifyAndParse(
          bodyBytes,
          publicKeyHex: publicKeyHex,
          expectedChannel: channel,
        );
      } on FormatException catch (e) {
        if (e.message.contains('channel')) {
          throw _UpdateCheckFailure(
            'channel_mismatch',
            manual ? '更新渠道不匹配，请检查后重试' : '更新渠道不匹配',
          );
        }
        throw _UpdateCheckFailure(
          'signature_invalid',
          manual ? '更新索引签名或格式无效，请稍后重试' : '更新索引签名或格式无效',
        );
      }

      if (index.channel != channel) {
        throw _UpdateCheckFailure('channel_mismatch', '更新渠道不匹配');
      }
      if (!index.isTimeValid(_nowUtc())) {
        throw _UpdateCheckFailure(
          'index_expired',
          manual ? '更新索引已过期或尚未生效，请稍后重试' : '更新索引已过期或尚未生效',
        );
      }

      final isNewBuild = index.build > highestLocalBuild;
      final notRevoked = !index.revokedBuilds.contains(index.build);
      final isMandatory = nativeInfo.build < index.minSupportedBuild;
      var inRollout = isMandatory;
      if (notRevoked && isNewBuild && !inRollout) {
        final bucket = rolloutBucketSync(_rolloutId, index.build);
        inRollout = bucket < index.rolloutPercent;
      }

      if (!isNewBuild || !notRevoked || !inRollout) {
        await hotFuture;
        if (prevReadyIndex != null &&
            prevReadyArtifact != null &&
            prevReadyPath != null &&
            prevReadyIndex.build > nativeInfo.build &&
            !index.revokedBuilds.contains(prevReadyIndex.build) &&
            await File(prevReadyPath).exists()) {
          availableIndex = prevReadyIndex;
          selectedArtifact = prevReadyArtifact;
          downloadedPackagePath = prevReadyPath;
          progress = 1.0;
          phase = UpdatePhase.readyToInstall;
          errorCode = '';
          statusMessage = '';
          await _syncReadyMarker();
          notifyListeners();
          return;
        }
        await _clearReadyState();
        availableIndex = null;
        selectedArtifact = null;
        downloadedPackagePath = null;
        progress = 0.0;
        phase = UpdatePhase.upToDate;
        statusMessage = manual ? '当前已是最新版本' : '';
        errorCode = '';
        await _syncReadyMarker();
        notifyListeners();
        return;
      }

      await _atomicWriteJson(_candidateIndexFile, {
        'envelope': base64Encode(utf8.encode(index.rawEnvelope)),
        'envelopeText': index.rawEnvelope,
        'target': selectArtifactTarget(nativeInfo),
        'artifact': index
            .artifactForTarget(selectArtifactTarget(nativeInfo))
            ?.toJson(),
        'build': index.build,
      });

      final target = selectArtifactTarget(nativeInfo);
      final artifact = target.isEmpty ? null : index.artifactForTarget(target);

      availableIndex = index;
      selectedArtifact = artifact;
      progress = 0.0;
      phase = UpdatePhase.available;
      errorCode = '';
      if (artifact == null) {
        statusMessage = nativeInfo.usesStore
            ? '新版本已发布，请前往应用商店更新'
            : '当前安装方式暂不支持自动下载';
      } else {
        statusMessage = '';
      }
      await _syncReadyMarker();
      notifyListeners();

      await hotFuture;
      if (artifact != null &&
          ((autoDownload && nativeInfo.canBackgroundDownload) ||
              forceDownload)) {
        await download();
      }
    } on _UpdateCheckFailure catch (e) {
      try {
        await hotFuture;
      } on Object {
        // refreshHotConfig never throws.
      }
      phase = UpdatePhase.failed;
      errorCode = e.code;
      statusMessage = e.message;
      notifyListeners();
    } on _HttpStatusFailure catch (e) {
      await _swallow(hotFuture);
      phase = UpdatePhase.failed;
      errorCode = 'http_status';
      statusMessage = manual
          ? '获取更新索引失败（HTTP ${e.statusCode}），请稍后重试'
          : '获取更新索引失败（HTTP ${e.statusCode}）';
      notifyListeners();
    } on Object catch (e) {
      await _swallow(hotFuture);
      phase = UpdatePhase.failed;
      errorCode = e is _ResponseTooLarge ? 'signature_invalid' : 'network';
      statusMessage = e is _ResponseTooLarge
          ? '更新索引超出大小限制'
          : (manual ? '网络异常，无法检查更新，请检查网络后重试' : '网络异常，无法检查更新');
      notifyListeners();
    } finally {
      _checking = false;
    }
  }

  Future<void> _swallow(Future<void> future) async {
    try {
      await future;
    } on Object {
      // Ignore secondary errors.
    }
  }

  Future<void> _clearReadyState() async {
    if (await _readyIndexFile.exists()) {
      await _readyIndexFile.delete();
    }
  }

  Future<List<int>> _fetchBytes(
    Uri uri, {
    int maxBytes = kMaxEnvelopeBytes,
  }) async {
    final req = http.Request('GET', uri);
    req.headers['Cache-Control'] = 'no-cache';
    final streamed = await _httpClient.send(req).timeout(requestTimeout);
    if (streamed.statusCode != 200) {
      await streamed.stream.listen((_) {}).cancel();
      throw _HttpStatusFailure(streamed.statusCode);
    }
    final builder = BytesBuilder(copy: false);
    var total = 0;
    await for (final chunk in streamed.stream.timeout(requestTimeout)) {
      total += chunk.length;
      if (total > maxBytes) throw _ResponseTooLarge();
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

  Future<void> download() async {
    if ((phase != UpdatePhase.available && phase != UpdatePhase.failed) ||
        selectedArtifact == null ||
        availableIndex == null) {
      return;
    }
    final index = availableIndex!;
    final artifact = selectedArtifact!;
    if (phase == UpdatePhase.failed && errorCode == 'hash_mismatch') {
      errorCode = '';
    }

    _downloadCancelled = false;
    phase = UpdatePhase.downloading;
    errorCode = '';
    statusMessage = '';
    progress = 0.0;
    notifyListeners();

    RandomAccessFile? raf;
    StreamSubscription<List<int>>? sub;
    try {
      final dir = Directory(
        _join(updatesRoot.path, 'downloads/${index.build}'),
      );
      await dir.create(recursive: true);
      final ext = packageExtensionForTarget(artifact.target);
      final finalFile = File(_join(dir.path, 'package$ext'));
      final partFile = File('${finalFile.path}.part');

      if (await finalFile.exists() &&
          await finalFile.length() == artifact.size &&
          await _sha256OfFile(finalFile) == artifact.sha256) {
        downloadedPackagePath = finalFile.path;
        await _onVerifiedPackageReady(
          index,
          artifact,
          finalFile,
          alreadyFinal: true,
        );
        return;
      }

      var startOffset = 0;
      if (await partFile.exists()) {
        final len = await partFile.length();
        if (len > 0 && len < artifact.size) {
          startOffset = len;
        } else if (len >= artifact.size) {
          await partFile.delete();
        }
      }

      http.StreamedResponse response;
      var appendMode = false;
      if (startOffset > 0) {
        response = await _sendDownloadRequest(artifact.url, startOffset);
        if (response.statusCode == 206 &&
            _isValidContentRange(
              _headerValue(response.headers, 'content-range'),
              startOffset,
              artifact.size,
            )) {
          appendMode = true;
        } else {
          await response.stream.listen((_) {}).cancel();
          if (await partFile.exists()) await partFile.delete();
          startOffset = 0;
          response = await _sendDownloadRequest(artifact.url, null);
        }
      } else {
        response = await _sendDownloadRequest(artifact.url, null);
      }

      if (response.statusCode != 200 && response.statusCode != 206) {
        await response.stream.listen((_) {}).cancel();
        throw _HttpStatusFailure(response.statusCode);
      }

      raf = await partFile.open(
        mode: appendMode ? FileMode.writeOnlyAppend : FileMode.write,
      );
      var written = startOffset;
      progress = (written / artifact.size).clamp(0.0, 1.0);
      notifyListeners();

      final done = Completer<void>();
      final cancelCompleter = Completer<void>();
      _downloadCancelCompleter = cancelCompleter;
      var writeChain = Future<void>.value();
      var writeError = false;

      sub = response.stream.listen(
        (chunk) {
          if (_downloadCancelled) return;
          writeChain = writeChain.then((_) async {
            if (_downloadCancelled || done.isCompleted) return;
            if (written + chunk.length > artifact.size ||
                written + chunk.length > 536870912) {
              throw _PayloadSizeFailure();
            }
            await raf!.writeFrom(chunk);
            written += chunk.length;
            progress = (written / artifact.size).clamp(0.0, 1.0);
            if (progress < 1.0) notifyListeners();
          });
        },
        onError: (Object e, StackTrace st) {
          if (!done.isCompleted) done.completeError(e, st);
        },
        onDone: () {
          writeChain
              .then((_) {
                if (!done.isCompleted) done.complete();
              })
              .catchError((Object e, StackTrace st) {
                if (!done.isCompleted) done.completeError(e, st);
              });
        },
        cancelOnError: true,
      );
      _activeDownloadSub = sub;

      try {
        await Future.any([done.future, cancelCompleter.future]).timeout(
          downloadTimeout,
          onTimeout: () {
            throw TimeoutException('Download timed out', downloadTimeout);
          },
        );
        await writeChain;
      } finally {
        _downloadCancelCompleter = null;
        _activeDownloadSub = null;
        try {
          await sub.cancel();
        } on Object {
          // Already cancelled.
        }
        try {
          await writeChain;
        } on Object {
          writeError = true;
        }
        await raf.close();
        raf = null;
      }

      if (_downloadCancelled) {
        phase = UpdatePhase.available;
        statusMessage = '已取消下载';
        notifyListeners();
        return;
      }
      if (writeError) {
        throw const _PayloadSizeFailure();
      }

      phase = UpdatePhase.verifying;
      progress = 1.0;
      notifyListeners();

      if (await partFile.length() != artifact.size ||
          await _sha256OfFile(partFile) != artifact.sha256) {
        if (await partFile.exists()) await partFile.delete();
        throw const _HashMismatchFailure();
      }

      if (nativeInfo.installKind == UpdateInstallKind.winInno &&
          helperPath != null &&
          helperPath!.isNotEmpty) {
        final verifyJob = File(
          _join(updatesRoot.path, 'jobs/verify-${index.build}.json'),
        );
        await _atomicWriteJson(
          verifyJob,
          _buildJobJson(
            index,
            artifact,
            partFile.absolute.path,
            relaunch: false,
          ),
        );
        ProcessResult result;
        try {
          result = await Process.run(helperPath!, [
            '--job',
            verifyJob.path,
            '--verify-only',
          ]).timeout(const Duration(seconds: 60));
        } on Object {
          if (await partFile.exists()) await partFile.delete();
          throw const _AuthenticodeFailure();
        }
        if (result.exitCode != 0) {
          if (await partFile.exists()) await partFile.delete();
          throw const _AuthenticodeFailure();
        }
      }

      if (await finalFile.exists()) await finalFile.delete();
      await partFile.rename(finalFile.path);
      downloadedPackagePath = finalFile.path;
      await _onVerifiedPackageReady(index, artifact, finalFile);
    } on _HashMismatchFailure {
      phase = UpdatePhase.failed;
      errorCode = 'hash_mismatch';
      statusMessage = '安装包完整性校验失败，已删除损坏文件';
      notifyListeners();
    } on _AuthenticodeFailure {
      phase = UpdatePhase.failed;
      errorCode = 'signature_invalid';
      statusMessage = '安装包数字签名或证书验证未通过';
      notifyListeners();
    } on _PayloadSizeFailure {
      phase = UpdatePhase.failed;
      errorCode = 'hash_mismatch';
      statusMessage = '安装包大小异常，请重试';
      notifyListeners();
    } on _HttpStatusFailure catch (e) {
      phase = UpdatePhase.failed;
      errorCode = 'http_status';
      statusMessage = '下载安装包失败（HTTP ${e.statusCode}）';
      notifyListeners();
    } on Object {
      if (_downloadCancelled) {
        phase = UpdatePhase.available;
        statusMessage = '已取消下载';
      } else {
        phase = UpdatePhase.failed;
        errorCode = 'network';
        statusMessage = '下载中断或网络异常，可重试继续下载';
      }
      notifyListeners();
    } finally {
      try {
        await raf?.close();
      } on Object {
        // Already closed.
      }
    }
  }

  Future<http.StreamedResponse> _sendDownloadRequest(
    String url,
    int? rangeStart,
  ) async {
    final req = http.Request('GET', Uri.parse(url));
    if (rangeStart != null) {
      req.headers['Range'] = 'bytes=$rangeStart-';
    }
    return _httpClient.send(req).timeout(const Duration(seconds: 30));
  }

  String? _headerValue(Map<String, String> headers, String name) {
    final lower = name.toLowerCase();
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == lower) return entry.value;
    }
    return null;
  }

  bool _isValidContentRange(
    String? header,
    int expectedStart,
    int expectedTotal,
  ) {
    if (header == null) return false;
    final match = RegExp(
      r'^\s*bytes\s+(\d+)-(\d+)/(\d+|\*)\s*$',
    ).firstMatch(header);
    if (match == null) return false;
    final start = int.tryParse(match.group(1)!);
    final end = int.tryParse(match.group(2)!);
    final totalStr = match.group(3)!;
    if (start == null || end == null || start != expectedStart || end < start) {
      return false;
    }
    if (totalStr != '*' && int.tryParse(totalStr) != expectedTotal) {
      return false;
    }
    return true;
  }

  Future<void> _onVerifiedPackageReady(
    UpdateIndex index,
    UpdateArtifact artifact,
    File finalFile, {
    bool alreadyFinal = false,
  }) async {
    if (!alreadyFinal) {
      await _atomicWriteJson(_readyIndexFile, {
        'envelope': base64Encode(utf8.encode(index.rawEnvelope)),
        'target': artifact.target,
        'build': index.build,
      });
      await _atomicWriteJson(
        File(
          _join(updatesRoot.path, 'downloads/${index.build}/candidate.json'),
        ),
        {'artifact': artifact.toJson(), 'build': index.build},
      );
    }
    availableIndex = index;
    selectedArtifact = artifact;
    downloadedPackagePath = finalFile.path;
    phase = UpdatePhase.readyToInstall;
    progress = 1.0;
    errorCode = '';
    statusMessage = '';
    await _syncReadyMarker();
    notifyListeners();
  }

  void cancelDownload() {
    if (phase != UpdatePhase.downloading) return;
    _downloadCancelled = true;
    final sub = _activeDownloadSub;
    _activeDownloadSub = null;
    if (sub != null) unawaited(sub.cancel());
    final c = _downloadCancelCompleter;
    if (c != null && !c.isCompleted) c.complete();
    phase = UpdatePhase.available;
    statusMessage = '已取消下载';
    notifyListeners();
  }

  Future<bool> installNow({
    Future<void> Function()? flushDraft,
    Future<bool> Function()? stopHost,
  }) async {
    final index = availableIndex;
    final artifact = selectedArtifact;
    final kind = nativeInfo.installKind;

    if (kind == UpdateInstallKind.mas ||
        kind == UpdateInstallKind.iosAppStore) {
      return false;
    }

    if (kind == UpdateInstallKind.androidApk) {
      if (downloadedPackagePath == null || artifact == null || index == null) {
        return false;
      }
      final versionCode = androidVersionCode(index.build, artifact.target);
      try {
        final result = await bridge.installApk(
          path: downloadedPackagePath!,
          expectedSha256: artifact.sha256,
          expectedCertSha256: nativeInfo.certificateSha256,
          expectedVersionCode: versionCode,
        );
        if (result == 'permissionRequired') {
          statusMessage = '请在系统设置中允许安装未知来源应用，然后重试';
          notifyListeners();
          return false;
        }
        if (result == 'started') {
          statusMessage = '已打开系统安装确认';
          notifyListeners();
          return true;
        }
        statusMessage = '安装未能启动，请稍后重试';
        notifyListeners();
        return false;
      } on Object catch (e) {
        statusMessage = _installExceptionMessage(e);
        notifyListeners();
        return false;
      }
    }

    if (kind == UpdateInstallKind.linuxDeb ||
        kind == UpdateInstallKind.linuxRpm ||
        kind == UpdateInstallKind.linuxFlatpak) {
      if (downloadedPackagePath == null) return false;
      await bridge.openPath(downloadedPackagePath!);
      statusMessage = '已打开安装包位置，请通过系统软件安装器完成安装';
      notifyListeners();
      return true;
    }

    if (nativeInfo.usesDesktopHelper) {
      if (downloadedPackagePath == null || artifact == null || index == null) {
        return false;
      }
      final effectiveHelper = _effectiveHelperPath();
      if (effectiveHelper == null || effectiveHelper.isEmpty) {
        statusMessage = '未找到更新安装助手';
        notifyListeners();
        return false;
      }
      try {
        if (flushDraft != null) await flushDraft();
        if (stopHost != null) {
          try {
            await stopHost();
          } on Object {
            // Helper re-checks locks and fails safely if host is still running.
          }
        }
        final jobFile = File(
          _join(updatesRoot.path, 'jobs/install-${index.build}.json'),
        );
        await _atomicWriteJson(
          jobFile,
          _buildJobJson(
            index,
            artifact,
            downloadedPackagePath!,
            relaunch: true,
          ),
        );
        if (await _readyMarkerFile.exists()) {
          await _readyMarkerFile.delete();
        }
        phase = UpdatePhase.installing;
        statusMessage = '';
        notifyListeners();
        await bridge.launchHelperAndExit(
          helperPath: effectiveHelper,
          jobPath: jobFile.absolute.path,
        );
        return true;
      } on Object catch (e) {
        phase = UpdatePhase.failed;
        errorCode = 'install_failed';
        statusMessage = _installExceptionMessage(e);
        notifyListeners();
        return false;
      }
    }

    return false;
  }

  String _installExceptionMessage(Object e) {
    if (e is PlatformException) {
      if (e.code == 'certificate') {
        return '安装包签名证书与当前应用不一致';
      }
      final detail = e.message ?? e.code;
      return '无法启动安装（$detail），请稍后重试';
    }
    return '无法启动安装，请稍后重试';
  }

  Future<bool> openStore({String url = 'https://apps.apple.com/'}) =>
      bridge.openExternalUrl(url);

  String? _effectiveHelperPath() {
    if (helperPath != null && helperPath!.isNotEmpty) return helperPath;
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final name =
        (Platform.isWindows ||
            nativeInfo.installKind == UpdateInstallKind.winInno)
        ? 'onagents-updater.exe'
        : 'onagents-updater';
    return _join(exeDir, name);
  }

  Map<String, dynamic> _buildJobJson(
    UpdateIndex index,
    UpdateArtifact artifact,
    String packagePath, {
    required bool relaunch,
  }) {
    final absPackage = File(packagePath).absolute.path;
    return {
      'fromBuild': nativeInfo.build,
      'toBuild': index.build,
      'channel': channel,
      'target': artifact.target,
      'packagePath': absPackage,
      'sha256': artifact.sha256,
      'size': artifact.size,
      'workspaceSchema': artifact.workspaceSchema,
      'parentPid': pid,
      'updatesRoot': updatesRoot.absolute.path,
      'relaunch': relaunch,
      'appPath': _findAppBundlePath(),
      'installRoot': _installRoot(),
      'teamId': '',
      'allowAdhoc': channel == 'preview',
      'manifestPath': '',
      'publicKeyHex': publicKeyHex,
      'allowedThumbprints': List<String>.from(windowsThumbprints),
      'previousPackagePath': '',
    };
  }

  String _findAppBundlePath() {
    if (nativeInfo.installKind != UpdateInstallKind.macDirect &&
        !Platform.isMacOS) {
      return '';
    }
    var dir = File(Platform.resolvedExecutable).absolute.parent;
    for (var i = 0; i < 12; i++) {
      if (dir.path.endsWith('.app')) return dir.path;
      final parent = dir.parent;
      if (parent.path == dir.path) break;
      dir = parent;
    }
    return '';
  }

  String _installRoot() {
    switch (nativeInfo.installKind) {
      case UpdateInstallKind.linuxTar:
        final home = Platform.environment['HOME'] ?? '';
        return home.isNotEmpty ? '$home/.local/opt/onagents' : '/opt/onagents';
      default:
        return '';
    }
  }

  Future<void> refreshHotConfig() async {
    final uri = hotConfigUri;
    if (uri == null || !hotConfigEnabled || publicKeyHex.trim().isEmpty) return;
    try {
      final bytes = await _fetchBytes(uri);
      final cfg = await HotConfig.verifyAndParse(
        bytes,
        publicKeyHex: publicKeyHex,
      );
      if (!cfg.isTimeValid(_nowUtc())) return;
      if (!cfg.allowsAppBuild(nativeInfo.build)) return;
      if (cfg.configVersion <= _hotConfigVersion) return;

      await _atomicWriteString(_hotConfigFile, cfg.rawEnvelope);
      _hotConfigVersion = cfg.configVersion;
      await _writeState();
      hotConfig = cfg;
      notifyListeners();
    } on Object {
      // Keep last-known-good on any failure.
    }
  }
}

class _UpdateCheckFailure implements Exception {
  _UpdateCheckFailure(this.code, this.message);
  final String code;
  final String message;
}

class _HashMismatchFailure implements Exception {
  const _HashMismatchFailure();
}

class _AuthenticodeFailure implements Exception {
  const _AuthenticodeFailure();
}

Future<String> _sha256OfFile(File file) async {
  final digest = await crypto.sha256.bind(file.openRead()).first;
  return digest.toString();
}

// Retain SimpleKeyPair type reference available for callers building helpers.
typedef UpdateSigningKeyPair = SimpleKeyPair;
