import 'dart:convert';

import 'envelope.dart';
import 'update_rules.dart';

final RegExp _featureKeyRe = RegExp(r'^[a-zA-Z][a-zA-Z0-9_.-]{0,63}$');

class HotConfig {
  HotConfig({
    required this.format,
    required this.configVersion,
    required this.schemaVersion,
    required this.issued,
    required this.expires,
    required this.minAppBuild,
    required this.maxAppBuild,
    required Map<String, bool> features,
    required this.announcement,
    required List<Map<String, Object?>> modelPresets,
    this.rawEnvelope = '',
  }) : features = Map.unmodifiable(features),
       modelPresets = List.unmodifiable(modelPresets);

  final int format;
  final int configVersion;
  final int schemaVersion;
  final int issued;
  final int expires;
  final int minAppBuild;
  final int maxAppBuild;
  final Map<String, bool> features;
  final String announcement;
  final List<Map<String, Object?>> modelPresets;
  final String rawEnvelope;

  bool flag(String key, [bool fallback = false]) => features[key] ?? fallback;

  bool allowsAppBuild(int build) =>
      build >= minAppBuild && (maxAppBuild == 0 || build <= maxAppBuild);

  bool isTimeValid(DateTime now) => isTimeWindowValid(issued, expires, now);

  static Future<HotConfig> verifyAndParse(
    Object envelopeSource, {
    required String publicKeyHex,
  }) async {
    final payloadBytes = await verifySignedEnvelope(
      envelopeSource,
      contextBytes: kHotConfigContextBytes,
      publicKeyHex: publicKeyHex,
    );
    final map = decodePayloadObject(payloadBytes);
    final rawEnvelope = envelopeSource is String
        ? envelopeSource
        : utf8.decode(envelopeSource as List<int>);
    return HotConfig.fromPayloadMap(map, rawEnvelope: rawEnvelope);
  }

  factory HotConfig.fromPayloadMap(
    Map<String, dynamic> json, {
    String rawEnvelope = '',
  }) {
    final format = json['format'];
    if (format is! int || format != 1) {
      throw FormatException('Unsupported hot config format: $format');
    }
    final configVersion = json['configVersion'];
    if (configVersion is! int || configVersion < 1) {
      throw FormatException('Invalid configVersion: $configVersion');
    }
    final schemaVersion = json['schemaVersion'];
    if (schemaVersion is! int || schemaVersion != 1) {
      throw FormatException('Invalid schemaVersion: $schemaVersion');
    }
    final issued = json['issued'];
    final expires = json['expires'];
    if (issued is! int ||
        expires is! int ||
        !(issued > 0 && expires > issued && expires - issued <= 90 * 86400)) {
      throw FormatException('Invalid time window: $issued .. $expires');
    }
    final minAppBuildRaw = json['minAppBuild'];
    if (minAppBuildRaw != null && minAppBuildRaw is! int) {
      throw const FormatException('minAppBuild must be an int');
    }
    final minAppBuild = (minAppBuildRaw as int?) ?? 1;
    if (minAppBuild < 1) {
      throw FormatException('Invalid minAppBuild: $minAppBuild');
    }
    final maxAppBuildRaw = json['maxAppBuild'];
    if (maxAppBuildRaw != null && maxAppBuildRaw is! int) {
      throw const FormatException('maxAppBuild must be an int');
    }
    final maxAppBuild = (maxAppBuildRaw as int?) ?? 0;
    if (maxAppBuild < 0) {
      throw FormatException('Invalid maxAppBuild: $maxAppBuild');
    }
    final featuresRaw = json['features'];
    if (featuresRaw is! Map || featuresRaw.length > 128) {
      throw const FormatException('features must be a map with <= 128 keys');
    }
    final features = <String, bool>{};
    for (final entry in featuresRaw.entries) {
      final key = entry.key;
      if (key is! String || !_featureKeyRe.hasMatch(key)) {
        throw FormatException('Invalid feature key: $key');
      }
      final value = entry.value;
      if (value is! bool) {
        throw FormatException('Feature value for $key must be bool');
      }
      features[key] = value;
    }
    final announcementRaw = json['announcement'];
    if (announcementRaw != null && announcementRaw is! String) {
      throw const FormatException('announcement must be a string');
    }
    final announcement = (announcementRaw as String?) ?? '';
    if (utf8.encode(announcement).length > 4000) {
      throw const FormatException('announcement too long');
    }
    final presetsRaw = json['modelPresets'];
    final presets = <Map<String, Object?>>[];
    if (presetsRaw != null) {
      if (presetsRaw is! List || presetsRaw.length > 64) {
        throw const FormatException(
          'modelPresets must be a list of <= 64 items',
        );
      }
      for (final item in presetsRaw) {
        if (item is! Map) {
          throw const FormatException('modelPresets item must be a map');
        }
        final mapped = <String, Object?>{};
        for (final entry in item.entries) {
          if (entry.key is! String) {
            throw const FormatException('modelPresets key must be string');
          }
          mapped[entry.key as String] = entry.value;
        }
        presets.add(Map.unmodifiable(mapped));
      }
    }
    return HotConfig(
      format: format,
      configVersion: configVersion,
      schemaVersion: schemaVersion,
      issued: issued,
      expires: expires,
      minAppBuild: minAppBuild,
      maxAppBuild: maxAppBuild,
      features: features,
      announcement: announcement,
      modelPresets: presets,
      rawEnvelope: rawEnvelope,
    );
  }
}
