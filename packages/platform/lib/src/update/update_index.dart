import 'dart:convert';

import 'envelope.dart';
import 'update_rules.dart';

class UpdateArtifact {
  const UpdateArtifact({
    required this.target,
    required this.url,
    required this.size,
    required this.sha256,
    required this.workspaceSchema,
    this.manifestUrl = '',
  });

  final String target;
  final String url;
  final int size;
  final String sha256;
  final int workspaceSchema;
  final String manifestUrl;

  factory UpdateArtifact.fromJson(Map<String, dynamic> json) {
    final target = json['target'];
    if (target is! String || !kUpdateTargets.contains(target)) {
      throw FormatException('Invalid artifact target: $target');
    }
    final url = json['url'];
    if (url is! String || !isValidHttpsUrl(url)) {
      throw FormatException('Invalid artifact url: $url');
    }
    final size = json['size'];
    if (size is! int || size < 1 || size > 536870912) {
      throw FormatException('Invalid artifact size: $size');
    }
    final sha = json['sha256'];
    if (sha is! String || !isSha256Hex(sha)) {
      throw FormatException('Invalid artifact sha256: $sha');
    }
    final schema = json['workspaceSchema'];
    if (schema is! int || schema <= 0) {
      throw FormatException('Invalid workspaceSchema: $schema');
    }
    final manifestUrlRaw = json['manifestUrl'];
    if (manifestUrlRaw != null && manifestUrlRaw is! String) {
      throw const FormatException('manifestUrl must be a string');
    }
    final manifestUrl = (manifestUrlRaw as String?) ?? '';
    if (manifestUrl.isNotEmpty && !isValidHttpsUrl(manifestUrl)) {
      throw FormatException('Invalid manifestUrl: $manifestUrl');
    }
    return UpdateArtifact(
      target: target,
      url: url,
      size: size,
      sha256: sha,
      workspaceSchema: schema,
      manifestUrl: manifestUrl,
    );
  }

  Map<String, dynamic> toJson() => {
    'target': target,
    'url': url,
    'size': size,
    'sha256': sha256,
    'workspaceSchema': workspaceSchema,
    'manifestUrl': manifestUrl,
  };
}

class UpdateIndex {
  UpdateIndex({
    required this.format,
    required this.channel,
    required this.build,
    required this.version,
    required this.notes,
    required this.notesUrl,
    required this.issued,
    required this.expires,
    required this.minSupportedBuild,
    required this.rolloutPercent,
    required this.revokedBuilds,
    required this.artifacts,
    required this.rawEnvelope,
    required this.rawPayload,
  });

  final int format;
  final String channel;
  final int build;
  final String version;
  final String notes;
  final String notesUrl;
  final int issued;
  final int expires;
  final int minSupportedBuild;
  final int rolloutPercent;
  final List<int> revokedBuilds;
  final List<UpdateArtifact> artifacts;
  final String rawEnvelope;
  final Map<String, dynamic> rawPayload;

  bool isTimeValid(DateTime now) => isTimeWindowValid(issued, expires, now);

  bool isRevoked(int candidateBuild) => revokedBuilds.contains(candidateBuild);

  UpdateArtifact? artifactForTarget(String target) {
    for (final a in artifacts) {
      if (a.target == target) return a;
    }
    return null;
  }

  static Future<UpdateIndex> verifyAndParse(
    Object envelopeSource, {
    required String publicKeyHex,
    required String expectedChannel,
  }) async {
    final payloadBytes = await verifySignedEnvelope(
      envelopeSource,
      contextBytes: kIndexContextBytes,
      publicKeyHex: publicKeyHex,
    );
    final map = decodePayloadObject(payloadBytes);
    final rawEnvelope = envelopeSource is String
        ? envelopeSource
        : utf8.decode(envelopeSource as List<int>);
    return UpdateIndex.fromPayloadMap(
      map,
      expectedChannel: expectedChannel,
      rawEnvelope: rawEnvelope,
    );
  }

  factory UpdateIndex.fromPayloadMap(
    Map<String, dynamic> json, {
    required String expectedChannel,
    String rawEnvelope = '',
  }) {
    final format = json['format'];
    if (format is! int || format != 1) {
      throw FormatException('Unsupported index format: $format');
    }
    final indexChannel = json['channel'];
    if (indexChannel is! String || indexChannel != expectedChannel) {
      throw FormatException(
        'channel mismatch: expected $expectedChannel, got $indexChannel',
      );
    }
    final build = json['build'];
    if (build is! int || build < 1 || build > 2147483647) {
      throw FormatException('Invalid build: $build');
    }
    final version = json['version'];
    if (version is! String || !isVersionString(version)) {
      throw FormatException('Invalid version: $version');
    }
    final notesRaw = json['notes'];
    if (notesRaw != null && notesRaw is! String) {
      throw const FormatException('notes must be a string');
    }
    final notes = (notesRaw as String?) ?? '';
    if (utf8.encode(notes).length > 8000) {
      throw const FormatException('notes too long');
    }
    final notesUrlRaw = json['notesUrl'];
    if (notesUrlRaw != null && notesUrlRaw is! String) {
      throw const FormatException('notesUrl must be a string');
    }
    final notesUrl = (notesUrlRaw as String?) ?? '';
    if (notesUrl.isNotEmpty && !isValidHttpsUrl(notesUrl)) {
      throw FormatException('Invalid notesUrl: $notesUrl');
    }
    final issued = json['issued'];
    final expires = json['expires'];
    if (issued is! int ||
        expires is! int ||
        !(issued > 0 && expires > issued && expires - issued <= 90 * 86400)) {
      throw FormatException('Invalid time window: $issued .. $expires');
    }
    final minSupportedBuild = json['minSupportedBuild'];
    if (minSupportedBuild is! int || minSupportedBuild < 0) {
      throw FormatException('Invalid minSupportedBuild: $minSupportedBuild');
    }
    final rolloutPercent = json['rolloutPercent'];
    if (rolloutPercent is! int || rolloutPercent < 0 || rolloutPercent > 100) {
      throw FormatException('Invalid rolloutPercent: $rolloutPercent');
    }
    final revokedRaw = json['revokedBuilds'];
    final revoked = <int>[];
    if (revokedRaw != null) {
      if (revokedRaw is! List) {
        throw const FormatException('revokedBuilds must be a list');
      }
      for (final item in revokedRaw) {
        if (item is! int || item <= 0) {
          throw FormatException('Invalid revoked build: $item');
        }
        revoked.add(item);
      }
    }
    final artifactsRaw = json['artifacts'];
    if (artifactsRaw is! List ||
        artifactsRaw.isEmpty ||
        artifactsRaw.length > 32) {
      throw const FormatException('artifacts must be a non-empty list (<= 32)');
    }
    final artifacts = <UpdateArtifact>[];
    for (final item in artifactsRaw) {
      if (item is! Map) {
        throw const FormatException('artifact entry must be a map');
      }
      artifacts.add(
        UpdateArtifact.fromJson(item.map((k, v) => MapEntry(k.toString(), v))),
      );
    }
    return UpdateIndex(
      format: format,
      channel: indexChannel,
      build: build,
      version: version,
      notes: notes,
      notesUrl: notesUrl,
      issued: issued,
      expires: expires,
      minSupportedBuild: minSupportedBuild,
      rolloutPercent: rolloutPercent,
      revokedBuilds: List.unmodifiable(revoked),
      artifacts: List.unmodifiable(artifacts),
      rawEnvelope: rawEnvelope,
      rawPayload: json,
    );
  }
}
