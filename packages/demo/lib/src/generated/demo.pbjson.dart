// This is a generated file - do not edit.
//
// Generated from demo.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, unused_import

import 'dart:convert' as $convert;
import 'dart:core' as $core;
import 'dart:typed_data' as $typed_data;

@$core.Deprecated('Use actionDescriptor instead')
const Action$json = {
  '1': 'Action',
  '2': [
    {'1': 'SYNC', '2': 0},
    {'1': 'CHAT', '2': 1},
    {'1': 'START', '2': 2},
    {'1': 'APPROVE', '2': 3},
    {'1': 'DENY', '2': 4},
    {'1': 'REOPEN', '2': 5},
    {'1': 'WITHOUT_SOURCES', '2': 6},
    {'1': 'PAUSE', '2': 7},
    {'1': 'RESUME', '2': 8},
    {'1': 'CANCEL', '2': 9},
    {'1': 'REVISE', '2': 10},
    {'1': 'ACCEPT', '2': 11},
    {'1': 'SAVE_AGENT', '2': 12},
    {'1': 'SAVE_ROOM', '2': 13},
    {'1': 'RESET', '2': 14},
  ],
};

/// Descriptor for `Action`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List actionDescriptor = $convert.base64Decode(
    'CgZBY3Rpb24SCAoEU1lOQxAAEggKBENIQVQQARIJCgVTVEFSVBACEgsKB0FQUFJPVkUQAxIICg'
    'RERU5ZEAQSCgoGUkVPUEVOEAUSEwoPV0lUSE9VVF9TT1VSQ0VTEAYSCQoFUEFVU0UQBxIKCgZS'
    'RVNVTUUQCBIKCgZDQU5DRUwQCRIKCgZSRVZJU0UQChIKCgZBQ0NFUFQQCxIOCgpTQVZFX0FHRU'
    '5UEAwSDQoJU0FWRV9ST09NEA0SCQoFUkVTRVQQDg==');

@$core.Deprecated('Use phaseDescriptor instead')
const Phase$json = {
  '1': 'Phase',
  '2': [
    {'1': 'IDLE', '2': 0},
    {'1': 'REQUESTED', '2': 1},
    {'1': 'DECLINED', '2': 2},
    {'1': 'RUNNING', '2': 3},
    {'1': 'PAUSED', '2': 4},
    {'1': 'REVIEW', '2': 5},
    {'1': 'ACCEPTED', '2': 6},
    {'1': 'CANCELLED', '2': 7},
  ],
};

/// Descriptor for `Phase`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List phaseDescriptor = $convert.base64Decode(
    'CgVQaGFzZRIICgRJRExFEAASDQoJUkVRVUVTVEVEEAESDAoIREVDTElORUQQAhILCgdSVU5OSU'
    '5HEAMSCgoGUEFVU0VEEAQSCgoGUkVWSUVXEAUSDAoIQUNDRVBURUQQBhINCglDQU5DRUxMRUQQ'
    'Bw==');

@$core.Deprecated('Use agentDescriptor instead')
const Agent$json = {
  '1': 'Agent',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 9, '10': 'id'},
    {'1': 'name', '3': 2, '4': 1, '5': 9, '10': 'name'},
    {'1': 'role', '3': 3, '4': 1, '5': 9, '10': 'role'},
    {'1': 'style', '3': 4, '4': 1, '5': 13, '10': 'style'},
    {'1': 'instructions', '3': 5, '4': 1, '5': 9, '10': 'instructions'},
  ],
};

/// Descriptor for `Agent`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List agentDescriptor = $convert.base64Decode(
    'CgVBZ2VudBIOCgJpZBgBIAEoCVICaWQSEgoEbmFtZRgCIAEoCVIEbmFtZRISCgRyb2xlGAMgAS'
    'gJUgRyb2xlEhQKBXN0eWxlGAQgASgNUgVzdHlsZRIiCgxpbnN0cnVjdGlvbnMYBSABKAlSDGlu'
    'c3RydWN0aW9ucw==');

@$core.Deprecated('Use roomSpecDescriptor instead')
const RoomSpec$json = {
  '1': 'RoomSpec',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 9, '10': 'id'},
    {'1': 'name', '3': 2, '4': 1, '5': 9, '10': 'name'},
    {'1': 'members', '3': 3, '4': 3, '5': 9, '10': 'members'},
    {'1': 'lead', '3': 4, '4': 1, '5': 9, '10': 'lead'},
    {'1': 'direct', '3': 5, '4': 1, '5': 8, '10': 'direct'},
  ],
};

/// Descriptor for `RoomSpec`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List roomSpecDescriptor = $convert.base64Decode(
    'CghSb29tU3BlYxIOCgJpZBgBIAEoCVICaWQSEgoEbmFtZRgCIAEoCVIEbmFtZRIYCgdtZW1iZX'
    'JzGAMgAygJUgdtZW1iZXJzEhIKBGxlYWQYBCABKAlSBGxlYWQSFgoGZGlyZWN0GAUgASgIUgZk'
    'aXJlY3Q=');

@$core.Deprecated('Use clientCommandDescriptor instead')
const ClientCommand$json = {
  '1': 'ClientCommand',
  '2': [
    {'1': 'protocol_version', '3': 1, '4': 1, '5': 13, '10': 'protocolVersion'},
    {'1': 'command_id', '3': 2, '4': 1, '5': 9, '10': 'commandId'},
    {
      '1': 'action',
      '3': 3,
      '4': 1,
      '5': 14,
      '6': '.onagents.demo.v1.Action',
      '10': 'action'
    },
    {'1': 'room_id', '3': 4, '4': 1, '5': 9, '10': 'roomId'},
    {'1': 'text', '3': 5, '4': 1, '5': 9, '10': 'text'},
    {'1': 'task_id', '3': 6, '4': 1, '5': 9, '10': 'taskId'},
    {'1': 'revision', '3': 7, '4': 1, '5': 13, '10': 'revision'},
    {'1': 'sources', '3': 8, '4': 3, '5': 13, '10': 'sources'},
    {'1': 'artifact_version', '3': 9, '4': 1, '5': 13, '10': 'artifactVersion'},
    {
      '1': 'agent',
      '3': 10,
      '4': 1,
      '5': 11,
      '6': '.onagents.demo.v1.Agent',
      '10': 'agent'
    },
    {
      '1': 'room',
      '3': 11,
      '4': 1,
      '5': 11,
      '6': '.onagents.demo.v1.RoomSpec',
      '10': 'room'
    },
    {'1': 'target_id', '3': 12, '4': 1, '5': 9, '10': 'targetId'},
  ],
};

/// Descriptor for `ClientCommand`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List clientCommandDescriptor = $convert.base64Decode(
    'Cg1DbGllbnRDb21tYW5kEikKEHByb3RvY29sX3ZlcnNpb24YASABKA1SD3Byb3RvY29sVmVyc2'
    'lvbhIdCgpjb21tYW5kX2lkGAIgASgJUgljb21tYW5kSWQSMAoGYWN0aW9uGAMgASgOMhgub25h'
    'Z2VudHMuZGVtby52MS5BY3Rpb25SBmFjdGlvbhIXCgdyb29tX2lkGAQgASgJUgZyb29tSWQSEg'
    'oEdGV4dBgFIAEoCVIEdGV4dBIXCgd0YXNrX2lkGAYgASgJUgZ0YXNrSWQSGgoIcmV2aXNpb24Y'
    'ByABKA1SCHJldmlzaW9uEhgKB3NvdXJjZXMYCCADKA1SB3NvdXJjZXMSKQoQYXJ0aWZhY3Rfdm'
    'Vyc2lvbhgJIAEoDVIPYXJ0aWZhY3RWZXJzaW9uEi0KBWFnZW50GAogASgLMhcub25hZ2VudHMu'
    'ZGVtby52MS5BZ2VudFIFYWdlbnQSLgoEcm9vbRgLIAEoCzIaLm9uYWdlbnRzLmRlbW8udjEuUm'
    '9vbVNwZWNSBHJvb20SGwoJdGFyZ2V0X2lkGAwgASgJUgh0YXJnZXRJZA==');

@$core.Deprecated('Use reportDescriptor instead')
const Report$json = {
  '1': 'Report',
  '2': [
    {'1': 'version', '3': 1, '4': 1, '5': 13, '10': 'version'},
    {'1': 'summary', '3': 2, '4': 1, '5': 9, '10': 'summary'},
    {'1': 'risks', '3': 3, '4': 1, '5': 9, '10': 'risks'},
    {'1': 'request', '3': 4, '4': 1, '5': 9, '10': 'request'},
    {'1': 'risk_first', '3': 5, '4': 1, '5': 8, '10': 'riskFirst'},
  ],
};

/// Descriptor for `Report`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List reportDescriptor = $convert.base64Decode(
    'CgZSZXBvcnQSGAoHdmVyc2lvbhgBIAEoDVIHdmVyc2lvbhIYCgdzdW1tYXJ5GAIgASgJUgdzdW'
    '1tYXJ5EhQKBXJpc2tzGAMgASgJUgVyaXNrcxIYCgdyZXF1ZXN0GAQgASgJUgdyZXF1ZXN0Eh0K'
    'CnJpc2tfZmlyc3QYBSABKAhSCXJpc2tGaXJzdA==');

@$core.Deprecated('Use taskDescriptor instead')
const Task$json = {
  '1': 'Task',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 9, '10': 'id'},
    {'1': 'goal', '3': 2, '4': 1, '5': 9, '10': 'goal'},
    {'1': 'revision', '3': 3, '4': 1, '5': 13, '10': 'revision'},
    {
      '1': 'phase',
      '3': 4,
      '4': 1,
      '5': 14,
      '6': '.onagents.demo.v1.Phase',
      '10': 'phase'
    },
    {'1': 'sources', '3': 5, '4': 3, '5': 13, '10': 'sources'},
    {
      '1': 'reports',
      '3': 6,
      '4': 3,
      '5': 11,
      '6': '.onagents.demo.v1.Report',
      '10': 'reports'
    },
    {'1': 'step', '3': 7, '4': 1, '5': 13, '10': 'step'},
    {'1': 'reader', '3': 8, '4': 1, '5': 9, '10': 'reader'},
    {'1': 'reviewer', '3': 9, '4': 1, '5': 9, '10': 'reviewer'},
  ],
};

/// Descriptor for `Task`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List taskDescriptor = $convert.base64Decode(
    'CgRUYXNrEg4KAmlkGAEgASgJUgJpZBISCgRnb2FsGAIgASgJUgRnb2FsEhoKCHJldmlzaW9uGA'
    'MgASgNUghyZXZpc2lvbhItCgVwaGFzZRgEIAEoDjIXLm9uYWdlbnRzLmRlbW8udjEuUGhhc2VS'
    'BXBoYXNlEhgKB3NvdXJjZXMYBSADKA1SB3NvdXJjZXMSMgoHcmVwb3J0cxgGIAMoCzIYLm9uYW'
    'dlbnRzLmRlbW8udjEuUmVwb3J0UgdyZXBvcnRzEhIKBHN0ZXAYByABKA1SBHN0ZXASFgoGcmVh'
    'ZGVyGAggASgJUgZyZWFkZXISGgoIcmV2aWV3ZXIYCSABKAlSCHJldmlld2Vy');

@$core.Deprecated('Use postDescriptor instead')
const Post$json = {
  '1': 'Post',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 9, '10': 'id'},
    {'1': 'author', '3': 2, '4': 1, '5': 9, '10': 'author'},
    {'1': 'text', '3': 3, '4': 1, '5': 9, '10': 'text'},
    {'1': 'time', '3': 4, '4': 1, '5': 9, '10': 'time'},
    {'1': 'task_id', '3': 5, '4': 1, '5': 9, '10': 'taskId'},
    {'1': 'reply_to', '3': 6, '4': 1, '5': 9, '10': 'replyTo'},
    {'1': 'version', '3': 7, '4': 1, '5': 13, '10': 'version'},
  ],
};

/// Descriptor for `Post`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List postDescriptor = $convert.base64Decode(
    'CgRQb3N0Eg4KAmlkGAEgASgJUgJpZBIWCgZhdXRob3IYAiABKAlSBmF1dGhvchISCgR0ZXh0GA'
    'MgASgJUgR0ZXh0EhIKBHRpbWUYBCABKAlSBHRpbWUSFwoHdGFza19pZBgFIAEoCVIGdGFza0lk'
    'EhkKCHJlcGx5X3RvGAYgASgJUgdyZXBseVRvEhgKB3ZlcnNpb24YByABKA1SB3ZlcnNpb24=');

@$core.Deprecated('Use roomDescriptor instead')
const Room$json = {
  '1': 'Room',
  '2': [
    {
      '1': 'spec',
      '3': 1,
      '4': 1,
      '5': 11,
      '6': '.onagents.demo.v1.RoomSpec',
      '10': 'spec'
    },
    {
      '1': 'posts',
      '3': 2,
      '4': 3,
      '5': 11,
      '6': '.onagents.demo.v1.Post',
      '10': 'posts'
    },
    {
      '1': 'tasks',
      '3': 3,
      '4': 3,
      '5': 11,
      '6': '.onagents.demo.v1.Task',
      '10': 'tasks'
    },
  ],
};

/// Descriptor for `Room`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List roomDescriptor = $convert.base64Decode(
    'CgRSb29tEi4KBHNwZWMYASABKAsyGi5vbmFnZW50cy5kZW1vLnYxLlJvb21TcGVjUgRzcGVjEi'
    'wKBXBvc3RzGAIgAygLMhYub25hZ2VudHMuZGVtby52MS5Qb3N0UgVwb3N0cxIsCgV0YXNrcxgD'
    'IAMoCzIWLm9uYWdlbnRzLmRlbW8udjEuVGFza1IFdGFza3M=');

@$core.Deprecated('Use workspaceDescriptor instead')
const Workspace$json = {
  '1': 'Workspace',
  '2': [
    {
      '1': 'agents',
      '3': 1,
      '4': 3,
      '5': 11,
      '6': '.onagents.demo.v1.Agent',
      '10': 'agents'
    },
    {
      '1': 'rooms',
      '3': 2,
      '4': 3,
      '5': 11,
      '6': '.onagents.demo.v1.Room',
      '10': 'rooms'
    },
  ],
};

/// Descriptor for `Workspace`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List workspaceDescriptor = $convert.base64Decode(
    'CglXb3Jrc3BhY2USLwoGYWdlbnRzGAEgAygLMhcub25hZ2VudHMuZGVtby52MS5BZ2VudFIGYW'
    'dlbnRzEiwKBXJvb21zGAIgAygLMhYub25hZ2VudHMuZGVtby52MS5Sb29tUgVyb29tcw==');

@$core.Deprecated('Use textDeltaDescriptor instead')
const TextDelta$json = {
  '1': 'TextDelta',
  '2': [
    {'1': 'room_id', '3': 1, '4': 1, '5': 9, '10': 'roomId'},
    {'1': 'post_id', '3': 2, '4': 1, '5': 9, '10': 'postId'},
    {'1': 'author', '3': 3, '4': 1, '5': 9, '10': 'author'},
    {'1': 'index', '3': 4, '4': 1, '5': 13, '10': 'index'},
    {'1': 'fragment', '3': 5, '4': 1, '5': 9, '10': 'fragment'},
  ],
};

/// Descriptor for `TextDelta`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List textDeltaDescriptor = $convert.base64Decode(
    'CglUZXh0RGVsdGESFwoHcm9vbV9pZBgBIAEoCVIGcm9vbUlkEhcKB3Bvc3RfaWQYAiABKAlSBn'
    'Bvc3RJZBIWCgZhdXRob3IYAyABKAlSBmF1dGhvchIUCgVpbmRleBgEIAEoDVIFaW5kZXgSGgoI'
    'ZnJhZ21lbnQYBSABKAlSCGZyYWdtZW50');

@$core.Deprecated('Use serverFrameDescriptor instead')
const ServerFrame$json = {
  '1': 'ServerFrame',
  '2': [
    {'1': 'protocol_version', '3': 1, '4': 1, '5': 13, '10': 'protocolVersion'},
    {'1': 'command_id', '3': 2, '4': 1, '5': 9, '10': 'commandId'},
    {'1': 'seq', '3': 3, '4': 1, '5': 13, '10': 'seq'},
    {
      '1': 'snapshot',
      '3': 4,
      '4': 1,
      '5': 11,
      '6': '.onagents.demo.v1.Workspace',
      '10': 'snapshot'
    },
    {'1': 'error', '3': 5, '4': 1, '5': 9, '10': 'error'},
    {'1': 'focus_id', '3': 6, '4': 1, '5': 9, '10': 'focusId'},
    {
      '1': 'delta',
      '3': 7,
      '4': 1,
      '5': 11,
      '6': '.onagents.demo.v1.TextDelta',
      '10': 'delta'
    },
  ],
};

/// Descriptor for `ServerFrame`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List serverFrameDescriptor = $convert.base64Decode(
    'CgtTZXJ2ZXJGcmFtZRIpChBwcm90b2NvbF92ZXJzaW9uGAEgASgNUg9wcm90b2NvbFZlcnNpb2'
    '4SHQoKY29tbWFuZF9pZBgCIAEoCVIJY29tbWFuZElkEhAKA3NlcRgDIAEoDVIDc2VxEjcKCHNu'
    'YXBzaG90GAQgASgLMhsub25hZ2VudHMuZGVtby52MS5Xb3Jrc3BhY2VSCHNuYXBzaG90EhQKBW'
    'Vycm9yGAUgASgJUgVlcnJvchIZCghmb2N1c19pZBgGIAEoCVIHZm9jdXNJZBIxCgVkZWx0YRgH'
    'IAEoCzIbLm9uYWdlbnRzLmRlbW8udjEuVGV4dERlbHRhUgVkZWx0YQ==');
