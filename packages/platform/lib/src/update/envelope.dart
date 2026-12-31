import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'update_rules.dart';

const int kMaxEnvelopeBytes = 512 * 1024;
const int kMaxPayloadBytes = 256 * 1024;

Future<List<int>> verifySignedEnvelope(
  Object envelopeSource, {
  required List<int> contextBytes,
  required String publicKeyHex,
}) async {
  final Uint8List rawBytes;
  if (envelopeSource is String) {
    rawBytes = Uint8List.fromList(utf8.encode(envelopeSource));
  } else if (envelopeSource is List<int>) {
    rawBytes = Uint8List.fromList(envelopeSource);
  } else {
    throw const FormatException('Envelope must be a String or List<int>');
  }
  if (rawBytes.isEmpty || rawBytes.length > kMaxEnvelopeBytes) {
    throw const FormatException('Envelope size exceeds limit');
  }

  Object? decoded;
  try {
    decoded = jsonDecode(utf8.decode(rawBytes));
  } on Object catch (e) {
    throw FormatException('Invalid envelope JSON: $e');
  }
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('Envelope must be a JSON object');
  }
  if (decoded.length != 2 ||
      !decoded.containsKey('payload') ||
      !decoded.containsKey('signature')) {
    throw const FormatException(
      'Envelope must contain only payload and signature',
    );
  }
  final payloadB64 = decoded['payload'];
  final signatureHex = decoded['signature'];
  if (payloadB64 is! String || signatureHex is! String) {
    throw const FormatException('payload and signature must be strings');
  }
  if (!isSignatureHex(signatureHex)) {
    throw const FormatException(
      'signature must be 128 lowercase hex characters',
    );
  }

  List<int> payloadBytes;
  try {
    payloadBytes = base64Decode(payloadB64);
  } on FormatException {
    throw const FormatException('Invalid base64 payload');
  }
  if (payloadBytes.isEmpty || payloadBytes.length > kMaxPayloadBytes) {
    throw const FormatException('Decoded payload size out of range');
  }
  if (base64Encode(payloadBytes) != payloadB64) {
    throw const FormatException(
      'Payload base64 must be standard padded encoding',
    );
  }

  if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(publicKeyHex)) {
    throw const FormatException(
      'publicKeyHex must be 64 lowercase hex characters',
    );
  }
  final pkBytes = <int>[];
  for (var i = 0; i < 64; i += 2) {
    pkBytes.add(int.parse(publicKeyHex.substring(i, i + 2), radix: 16));
  }
  final sigBytes = <int>[];
  for (var i = 0; i < 128; i += 2) {
    sigBytes.add(int.parse(signatureHex.substring(i, i + 2), radix: 16));
  }

  final message = <int>[...contextBytes, ...payloadBytes];
  final publicKey = SimplePublicKey(pkBytes, type: KeyPairType.ed25519);
  bool ok;
  try {
    ok = await Ed25519().verify(
      message,
      signature: Signature(sigBytes, publicKey: publicKey),
    );
  } on Object catch (e) {
    throw FormatException('Signature verification failed: $e');
  }
  if (!ok) {
    throw const FormatException('Signature verification failed');
  }
  return payloadBytes;
}

Map<String, dynamic> decodePayloadObject(List<int> payloadBytes) {
  Object? json;
  try {
    json = jsonDecode(utf8.decode(payloadBytes));
  } on Object catch (e) {
    throw FormatException('Invalid payload JSON: $e');
  }
  if (json is! Map<String, dynamic>) {
    throw const FormatException('Payload must be a JSON object');
  }
  return json;
}

Future<String> buildSignedEnvelope({
  required List<int> payloadBytes,
  required List<int> contextBytes,
  required SimpleKeyPair keyPair,
}) async {
  final signature = await Ed25519().sign([
    ...contextBytes,
    ...payloadBytes,
  ], keyPair: keyPair);
  return jsonEncode({
    'payload': base64Encode(payloadBytes),
    'signature': signature.bytes
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join(),
  });
}
