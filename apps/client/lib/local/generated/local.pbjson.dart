// This is a generated file - do not edit.
//
// Generated from local.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, unused_import

import 'dart:convert' as $convert;
import 'dart:core' as $core;
import 'dart:typed_data' as $typed_data;

@$core.Deprecated('Use operationDescriptor instead')
const Operation$json = {
  '1': 'Operation',
  '2': [
    {'1': 'SYNC', '2': 0},
    {'1': 'SAVE_MEMBER', '2': 1},
    {'1': 'IMPORT_MODEL', '2': 2},
    {'1': 'DOWNLOAD_MODEL', '2': 3},
    {'1': 'CANCEL_INSTALL', '2': 4},
    {'1': 'START', '2': 5},
    {'1': 'APPROVE', '2': 6},
    {'1': 'DECLINE', '2': 7},
    {'1': 'REVISE', '2': 8},
    {'1': 'ACCEPT', '2': 9},
    {'1': 'CANCEL', '2': 10},
    {'1': 'RETRY', '2': 11},
    {'1': 'STOP_HOST', '2': 12},
    {'1': 'SAVE_TEAM', '2': 13},
  ],
};

/// Descriptor for `Operation`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List operationDescriptor = $convert.base64Decode(
    'CglPcGVyYXRpb24SCAoEU1lOQxAAEg8KC1NBVkVfTUVNQkVSEAESEAoMSU1QT1JUX01PREVMEA'
    'ISEgoORE9XTkxPQURfTU9ERUwQAxISCg5DQU5DRUxfSU5TVEFMTBAEEgkKBVNUQVJUEAUSCwoH'
    'QVBQUk9WRRAGEgsKB0RFQ0xJTkUQBxIKCgZSRVZJU0UQCBIKCgZBQ0NFUFQQCRIKCgZDQU5DRU'
    'wQChIJCgVSRVRSWRALEg0KCVNUT1BfSE9TVBAMEg0KCVNBVkVfVEVBTRAN');

@$core.Deprecated('Use stepDescriptor instead')
const Step$json = {
  '1': 'Step',
  '2': [
    {'1': 'IDLE', '2': 0},
    {'1': 'COLLECT', '2': 1},
    {'1': 'QUESTION', '2': 2},
    {'1': 'ANSWER', '2': 3},
    {'1': 'WRITE', '2': 4},
  ],
};

/// Descriptor for `Step`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List stepDescriptor = $convert.base64Decode(
    'CgRTdGVwEggKBElETEUQABILCgdDT0xMRUNUEAESDAoIUVVFU1RJT04QAhIKCgZBTlNXRVIQAx'
    'IJCgVXUklURRAE');

@$core.Deprecated('Use stageDescriptor instead')
const Stage$json = {
  '1': 'Stage',
  '2': [
    {'1': 'WAITING', '2': 0},
    {'1': 'RUNNING', '2': 1},
    {'1': 'REVIEW', '2': 2},
    {'1': 'ACCEPTED', '2': 3},
    {'1': 'DECLINED', '2': 4},
    {'1': 'CANCELLED', '2': 5},
    {'1': 'INTERRUPTED', '2': 6},
  ],
};

/// Descriptor for `Stage`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List stageDescriptor = $convert.base64Decode(
    'CgVTdGFnZRILCgdXQUlUSU5HEAASCwoHUlVOTklORxABEgoKBlJFVklFVxACEgwKCEFDQ0VQVE'
    'VEEAMSDAoIREVDTElORUQQBBINCglDQU5DRUxMRUQQBRIPCgtJTlRFUlJVUFRFRBAG');

@$core.Deprecated('Use installStageDescriptor instead')
const InstallStage$json = {
  '1': 'InstallStage',
  '2': [
    {'1': 'MISSING', '2': 0},
    {'1': 'DOWNLOADING', '2': 1},
    {'1': 'COPYING', '2': 2},
    {'1': 'VERIFYING', '2': 3},
    {'1': 'TESTING', '2': 4},
    {'1': 'READY', '2': 5},
  ],
};

/// Descriptor for `InstallStage`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List installStageDescriptor = $convert.base64Decode(
    'CgxJbnN0YWxsU3RhZ2USCwoHTUlTU0lORxAAEg8KC0RPV05MT0FESU5HEAESCwoHQ09QWUlORx'
    'ACEg0KCVZFUklGWUlORxADEgsKB1RFU1RJTkcQBBIJCgVSRUFEWRAF');

@$core.Deprecated('Use commandDescriptor instead')
const Command$json = {
  '1': 'Command',
  '2': [
    {'1': 'version', '3': 1, '4': 1, '5': 13, '10': 'version'},
    {'1': 'command_id', '3': 2, '4': 1, '5': 9, '10': 'commandId'},
    {
      '1': 'operation',
      '3': 3,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v2.Operation',
      '10': 'operation'
    },
    {'1': 'task_id', '3': 4, '4': 1, '5': 13, '10': 'taskId'},
    {'1': 'revision', '3': 5, '4': 1, '5': 13, '10': 'revision'},
    {'1': 'draft_version', '3': 6, '4': 1, '5': 13, '10': 'draftVersion'},
    {
      '1': 'member',
      '3': 7,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v2.Member',
      '10': 'member'
    },
    {'1': 'text', '3': 8, '4': 1, '5': 9, '10': 'text'},
    {'1': 'paths', '3': 9, '4': 3, '5': 9, '10': 'paths'},
    {'1': 'offset', '3': 10, '4': 1, '5': 13, '10': 'offset'},
    {
      '1': 'expected_activity',
      '3': 11,
      '4': 1,
      '5': 9,
      '10': 'expectedActivity'
    },
    {
      '1': 'team',
      '3': 12,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v2.Team',
      '10': 'team'
    },
  ],
};

/// Descriptor for `Command`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List commandDescriptor = $convert.base64Decode(
    'CgdDb21tYW5kEhgKB3ZlcnNpb24YASABKA1SB3ZlcnNpb24SHQoKY29tbWFuZF9pZBgCIAEoCV'
    'IJY29tbWFuZElkEjoKCW9wZXJhdGlvbhgDIAEoDjIcLm9uYWdlbnRzLmxvY2FsLnYyLk9wZXJh'
    'dGlvblIJb3BlcmF0aW9uEhcKB3Rhc2tfaWQYBCABKA1SBnRhc2tJZBIaCghyZXZpc2lvbhgFIA'
    'EoDVIIcmV2aXNpb24SIwoNZHJhZnRfdmVyc2lvbhgGIAEoDVIMZHJhZnRWZXJzaW9uEjEKBm1l'
    'bWJlchgHIAEoCzIZLm9uYWdlbnRzLmxvY2FsLnYyLk1lbWJlclIGbWVtYmVyEhIKBHRleHQYCC'
    'ABKAlSBHRleHQSFAoFcGF0aHMYCSADKAlSBXBhdGhzEhYKBm9mZnNldBgKIAEoDVIGb2Zmc2V0'
    'EisKEWV4cGVjdGVkX2FjdGl2aXR5GAsgASgJUhBleHBlY3RlZEFjdGl2aXR5EisKBHRlYW0YDC'
    'ABKAsyFy5vbmFnZW50cy5sb2NhbC52Mi5UZWFtUgR0ZWFt');

@$core.Deprecated('Use memberDescriptor instead')
const Member$json = {
  '1': 'Member',
  '2': [
    {'1': 'name', '3': 1, '4': 1, '5': 9, '10': 'name'},
    {'1': 'instructions', '3': 2, '4': 1, '5': 9, '10': 'instructions'},
    {'1': 'avatar', '3': 3, '4': 1, '5': 13, '10': 'avatar'},
  ],
};

/// Descriptor for `Member`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List memberDescriptor = $convert.base64Decode(
    'CgZNZW1iZXISEgoEbmFtZRgBIAEoCVIEbmFtZRIiCgxpbnN0cnVjdGlvbnMYAiABKAlSDGluc3'
    'RydWN0aW9ucxIWCgZhdmF0YXIYAyABKA1SBmF2YXRhcg==');

@$core.Deprecated('Use teamDescriptor instead')
const Team$json = {
  '1': 'Team',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 13, '10': 'id'},
    {'1': 'revision', '3': 2, '4': 1, '5': 13, '10': 'revision'},
    {'1': 'name', '3': 3, '4': 1, '5': 9, '10': 'name'},
    {
      '1': 'editor',
      '3': 4,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v2.Member',
      '10': 'editor'
    },
    {
      '1': 'researcher',
      '3': 5,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v2.Member',
      '10': 'researcher'
    },
    {
      '1': 'reviewer',
      '3': 6,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v2.Member',
      '10': 'reviewer'
    },
  ],
};

/// Descriptor for `Team`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List teamDescriptor = $convert.base64Decode(
    'CgRUZWFtEg4KAmlkGAEgASgNUgJpZBIaCghyZXZpc2lvbhgCIAEoDVIIcmV2aXNpb24SEgoEbm'
    'FtZRgDIAEoCVIEbmFtZRIxCgZlZGl0b3IYBCABKAsyGS5vbmFnZW50cy5sb2NhbC52Mi5NZW1i'
    'ZXJSBmVkaXRvchI5CgpyZXNlYXJjaGVyGAUgASgLMhkub25hZ2VudHMubG9jYWwudjIuTWVtYm'
    'VyUgpyZXNlYXJjaGVyEjUKCHJldmlld2VyGAYgASgLMhkub25hZ2VudHMubG9jYWwudjIuTWVt'
    'YmVyUghyZXZpZXdlcg==');

@$core.Deprecated('Use citationDescriptor instead')
const Citation$json = {
  '1': 'Citation',
  '2': [
    {'1': 'file', '3': 1, '4': 1, '5': 13, '10': 'file'},
    {'1': 'line', '3': 2, '4': 1, '5': 13, '10': 'line'},
    {'1': 'quote', '3': 3, '4': 1, '5': 9, '10': 'quote'},
  ],
};

/// Descriptor for `Citation`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List citationDescriptor = $convert.base64Decode(
    'CghDaXRhdGlvbhISCgRmaWxlGAEgASgNUgRmaWxlEhIKBGxpbmUYAiABKA1SBGxpbmUSFAoFcX'
    'VvdGUYAyABKAlSBXF1b3Rl');

@$core.Deprecated('Use turnDescriptor instead')
const Turn$json = {
  '1': 'Turn',
  '2': [
    {
      '1': 'step',
      '3': 1,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v2.Step',
      '10': 'step'
    },
    {'1': 'text', '3': 2, '4': 1, '5': 9, '10': 'text'},
    {
      '1': 'citations',
      '3': 3,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v2.Citation',
      '10': 'citations'
    },
    {'1': 'input_tokens', '3': 4, '4': 1, '5': 13, '10': 'inputTokens'},
    {'1': 'output_tokens', '3': 5, '4': 1, '5': 13, '10': 'outputTokens'},
  ],
};

/// Descriptor for `Turn`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List turnDescriptor = $convert.base64Decode(
    'CgRUdXJuEisKBHN0ZXAYASABKA4yFy5vbmFnZW50cy5sb2NhbC52Mi5TdGVwUgRzdGVwEhIKBH'
    'RleHQYAiABKAlSBHRleHQSOQoJY2l0YXRpb25zGAMgAygLMhsub25hZ2VudHMubG9jYWwudjIu'
    'Q2l0YXRpb25SCWNpdGF0aW9ucxIhCgxpbnB1dF90b2tlbnMYBCABKA1SC2lucHV0VG9rZW5zEi'
    'MKDW91dHB1dF90b2tlbnMYBSABKA1SDG91dHB1dFRva2Vucw==');

@$core.Deprecated('Use taskRowDescriptor instead')
const TaskRow$json = {
  '1': 'TaskRow',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 13, '10': 'id'},
    {'1': 'goal', '3': 2, '4': 1, '5': 9, '10': 'goal'},
    {
      '1': 'stage',
      '3': 3,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v2.Stage',
      '10': 'stage'
    },
    {'1': 'revision', '3': 4, '4': 1, '5': 13, '10': 'revision'},
    {'1': 'created', '3': 5, '4': 1, '5': 13, '10': 'created'},
    {'1': 'member_name', '3': 6, '4': 1, '5': 9, '10': 'memberName'},
    {'1': 'team_id', '3': 7, '4': 1, '5': 13, '10': 'teamId'},
    {'1': 'team_name', '3': 8, '4': 1, '5': 9, '10': 'teamName'},
  ],
};

/// Descriptor for `TaskRow`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List taskRowDescriptor = $convert.base64Decode(
    'CgdUYXNrUm93Eg4KAmlkGAEgASgNUgJpZBISCgRnb2FsGAIgASgJUgRnb2FsEi4KBXN0YWdlGA'
    'MgASgOMhgub25hZ2VudHMubG9jYWwudjIuU3RhZ2VSBXN0YWdlEhoKCHJldmlzaW9uGAQgASgN'
    'UghyZXZpc2lvbhIYCgdjcmVhdGVkGAUgASgNUgdjcmVhdGVkEh8KC21lbWJlcl9uYW1lGAYgAS'
    'gJUgptZW1iZXJOYW1lEhcKB3RlYW1faWQYByABKA1SBnRlYW1JZBIbCgl0ZWFtX25hbWUYCCAB'
    'KAlSCHRlYW1OYW1l');

@$core.Deprecated('Use sourceDescriptor instead')
const Source$json = {
  '1': 'Source',
  '2': [
    {'1': 'path', '3': 1, '4': 1, '5': 9, '10': 'path'},
    {'1': 'bytes', '3': 2, '4': 1, '5': 13, '10': 'bytes'},
  ],
};

/// Descriptor for `Source`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List sourceDescriptor = $convert.base64Decode(
    'CgZTb3VyY2USEgoEcGF0aBgBIAEoCVIEcGF0aBIUCgVieXRlcxgCIAEoDVIFYnl0ZXM=');

@$core.Deprecated('Use draftDescriptor instead')
const Draft$json = {
  '1': 'Draft',
  '2': [
    {'1': 'version', '3': 1, '4': 1, '5': 13, '10': 'version'},
    {'1': 'text', '3': 2, '4': 1, '5': 9, '10': 'text'},
    {'1': 'instruction', '3': 3, '4': 1, '5': 9, '10': 'instruction'},
    {'1': 'input_tokens', '3': 4, '4': 1, '5': 13, '10': 'inputTokens'},
    {'1': 'output_tokens', '3': 5, '4': 1, '5': 13, '10': 'outputTokens'},
    {'1': 'created', '3': 6, '4': 1, '5': 13, '10': 'created'},
    {
      '1': 'turns',
      '3': 7,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v2.Turn',
      '10': 'turns'
    },
  ],
};

/// Descriptor for `Draft`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List draftDescriptor = $convert.base64Decode(
    'CgVEcmFmdBIYCgd2ZXJzaW9uGAEgASgNUgd2ZXJzaW9uEhIKBHRleHQYAiABKAlSBHRleHQSIA'
    'oLaW5zdHJ1Y3Rpb24YAyABKAlSC2luc3RydWN0aW9uEiEKDGlucHV0X3Rva2VucxgEIAEoDVIL'
    'aW5wdXRUb2tlbnMSIwoNb3V0cHV0X3Rva2VucxgFIAEoDVIMb3V0cHV0VG9rZW5zEhgKB2NyZW'
    'F0ZWQYBiABKA1SB2NyZWF0ZWQSLQoFdHVybnMYByADKAsyFy5vbmFnZW50cy5sb2NhbC52Mi5U'
    'dXJuUgV0dXJucw==');

@$core.Deprecated('Use taskDescriptor instead')
const Task$json = {
  '1': 'Task',
  '2': [
    {
      '1': 'row',
      '3': 1,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v2.TaskRow',
      '10': 'row'
    },
    {
      '1': 'member',
      '3': 2,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v2.Member',
      '10': 'member'
    },
    {
      '1': 'sources',
      '3': 3,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v2.Source',
      '10': 'sources'
    },
    {
      '1': 'drafts',
      '3': 4,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v2.Draft',
      '10': 'drafts'
    },
    {'1': 'instruction', '3': 5, '4': 1, '5': 9, '10': 'instruction'},
    {'1': 'error', '3': 6, '4': 1, '5': 9, '10': 'error'},
    {'1': 'attempts', '3': 7, '4': 1, '5': 13, '10': 'attempts'},
    {'1': 'partial', '3': 8, '4': 1, '5': 9, '10': 'partial'},
    {
      '1': 'team',
      '3': 9,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v2.Team',
      '10': 'team'
    },
    {
      '1': 'step',
      '3': 10,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v2.Step',
      '10': 'step'
    },
    {
      '1': 'turns',
      '3': 11,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v2.Turn',
      '10': 'turns'
    },
    {'1': 'budget_exhausted', '3': 12, '4': 1, '5': 8, '10': 'budgetExhausted'},
  ],
};

/// Descriptor for `Task`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List taskDescriptor = $convert.base64Decode(
    'CgRUYXNrEiwKA3JvdxgBIAEoCzIaLm9uYWdlbnRzLmxvY2FsLnYyLlRhc2tSb3dSA3JvdxIxCg'
    'ZtZW1iZXIYAiABKAsyGS5vbmFnZW50cy5sb2NhbC52Mi5NZW1iZXJSBm1lbWJlchIzCgdzb3Vy'
    'Y2VzGAMgAygLMhkub25hZ2VudHMubG9jYWwudjIuU291cmNlUgdzb3VyY2VzEjAKBmRyYWZ0cx'
    'gEIAMoCzIYLm9uYWdlbnRzLmxvY2FsLnYyLkRyYWZ0UgZkcmFmdHMSIAoLaW5zdHJ1Y3Rpb24Y'
    'BSABKAlSC2luc3RydWN0aW9uEhQKBWVycm9yGAYgASgJUgVlcnJvchIaCghhdHRlbXB0cxgHIA'
    'EoDVIIYXR0ZW1wdHMSGAoHcGFydGlhbBgIIAEoCVIHcGFydGlhbBIrCgR0ZWFtGAkgASgLMhcu'
    'b25hZ2VudHMubG9jYWwudjIuVGVhbVIEdGVhbRIrCgRzdGVwGAogASgOMhcub25hZ2VudHMubG'
    '9jYWwudjIuU3RlcFIEc3RlcBItCgV0dXJucxgLIAMoCzIXLm9uYWdlbnRzLmxvY2FsLnYyLlR1'
    'cm5SBXR1cm5zEikKEGJ1ZGdldF9leGhhdXN0ZWQYDCABKAhSD2J1ZGdldEV4aGF1c3RlZA==');

@$core.Deprecated('Use modelDescriptor instead')
const Model$json = {
  '1': 'Model',
  '2': [
    {'1': 'name', '3': 1, '4': 1, '5': 9, '10': 'name'},
    {'1': 'sha256', '3': 2, '4': 1, '5': 9, '10': 'sha256'},
    {'1': 'size', '3': 3, '4': 1, '5': 13, '10': 'size'},
    {
      '1': 'stage',
      '3': 4,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v2.InstallStage',
      '10': 'stage'
    },
    {'1': 'received', '3': 5, '4': 1, '5': 13, '10': 'received'},
    {'1': 'error', '3': 6, '4': 1, '5': 9, '10': 'error'},
    {'1': 'disk_mib', '3': 7, '4': 1, '5': 13, '10': 'diskMib'},
    {'1': 'memory_mib', '3': 8, '4': 1, '5': 13, '10': 'memoryMib'},
    {
      '1': 'required_memory_mib',
      '3': 9,
      '4': 1,
      '5': 13,
      '10': 'requiredMemoryMib'
    },
    {'1': 'engine', '3': 10, '4': 1, '5': 8, '10': 'engine'},
    {'1': 'file_name', '3': 11, '4': 1, '5': 9, '10': 'fileName'},
  ],
};

/// Descriptor for `Model`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List modelDescriptor = $convert.base64Decode(
    'CgVNb2RlbBISCgRuYW1lGAEgASgJUgRuYW1lEhYKBnNoYTI1NhgCIAEoCVIGc2hhMjU2EhIKBH'
    'NpemUYAyABKA1SBHNpemUSNQoFc3RhZ2UYBCABKA4yHy5vbmFnZW50cy5sb2NhbC52Mi5JbnN0'
    'YWxsU3RhZ2VSBXN0YWdlEhoKCHJlY2VpdmVkGAUgASgNUghyZWNlaXZlZBIUCgVlcnJvchgGIA'
    'EoCVIFZXJyb3ISGQoIZGlza19taWIYByABKA1SB2Rpc2tNaWISHQoKbWVtb3J5X21pYhgIIAEo'
    'DVIJbWVtb3J5TWliEi4KE3JlcXVpcmVkX21lbW9yeV9taWIYCSABKA1SEXJlcXVpcmVkTWVtb3'
    'J5TWliEhYKBmVuZ2luZRgKIAEoCFIGZW5naW5lEhsKCWZpbGVfbmFtZRgLIAEoCVIIZmlsZU5h'
    'bWU=');

@$core.Deprecated('Use snapshotDescriptor instead')
const Snapshot$json = {
  '1': 'Snapshot',
  '2': [
    {
      '1': 'member',
      '3': 1,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v2.Member',
      '10': 'member'
    },
    {
      '1': 'model',
      '3': 2,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v2.Model',
      '10': 'model'
    },
    {
      '1': 'history',
      '3': 3,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v2.TaskRow',
      '10': 'history'
    },
    {'1': 'total', '3': 4, '4': 1, '5': 13, '10': 'total'},
    {'1': 'busy_task', '3': 5, '4': 1, '5': 13, '10': 'busyTask'},
    {
      '1': 'selected',
      '3': 6,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v2.Task',
      '10': 'selected'
    },
    {'1': 'activity_id', '3': 7, '4': 1, '5': 9, '10': 'activityId'},
    {
      '1': 'teams',
      '3': 8,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v2.Team',
      '10': 'teams'
    },
    {
      '1': 'pending_by_team',
      '3': 9,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v2.Snapshot.PendingByTeamEntry',
      '10': 'pendingByTeam'
    },
  ],
  '3': [Snapshot_PendingByTeamEntry$json],
};

@$core.Deprecated('Use snapshotDescriptor instead')
const Snapshot_PendingByTeamEntry$json = {
  '1': 'PendingByTeamEntry',
  '2': [
    {'1': 'key', '3': 1, '4': 1, '5': 13, '10': 'key'},
    {'1': 'value', '3': 2, '4': 1, '5': 13, '10': 'value'},
  ],
  '7': {'7': true},
};

/// Descriptor for `Snapshot`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List snapshotDescriptor = $convert.base64Decode(
    'CghTbmFwc2hvdBIxCgZtZW1iZXIYASABKAsyGS5vbmFnZW50cy5sb2NhbC52Mi5NZW1iZXJSBm'
    '1lbWJlchIuCgVtb2RlbBgCIAEoCzIYLm9uYWdlbnRzLmxvY2FsLnYyLk1vZGVsUgVtb2RlbBI0'
    'CgdoaXN0b3J5GAMgAygLMhoub25hZ2VudHMubG9jYWwudjIuVGFza1Jvd1IHaGlzdG9yeRIUCg'
    'V0b3RhbBgEIAEoDVIFdG90YWwSGwoJYnVzeV90YXNrGAUgASgNUghidXN5VGFzaxIzCghzZWxl'
    'Y3RlZBgGIAEoCzIXLm9uYWdlbnRzLmxvY2FsLnYyLlRhc2tSCHNlbGVjdGVkEh8KC2FjdGl2aX'
    'R5X2lkGAcgASgJUgphY3Rpdml0eUlkEi0KBXRlYW1zGAggAygLMhcub25hZ2VudHMubG9jYWwu'
    'djIuVGVhbVIFdGVhbXMSVgoPcGVuZGluZ19ieV90ZWFtGAkgAygLMi4ub25hZ2VudHMubG9jYW'
    'wudjIuU25hcHNob3QuUGVuZGluZ0J5VGVhbUVudHJ5Ug1wZW5kaW5nQnlUZWFtGkAKElBlbmRp'
    'bmdCeVRlYW1FbnRyeRIQCgNrZXkYASABKA1SA2tleRIUCgV2YWx1ZRgCIAEoDVIFdmFsdWU6Aj'
    'gB');

@$core.Deprecated('Use replyDescriptor instead')
const Reply$json = {
  '1': 'Reply',
  '2': [
    {'1': 'version', '3': 1, '4': 1, '5': 13, '10': 'version'},
    {'1': 'error', '3': 2, '4': 1, '5': 9, '10': 'error'},
    {
      '1': 'snapshot',
      '3': 3,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v2.Snapshot',
      '10': 'snapshot'
    },
    {'1': 'stopping', '3': 4, '4': 1, '5': 8, '10': 'stopping'},
  ],
};

/// Descriptor for `Reply`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List replyDescriptor = $convert.base64Decode(
    'CgVSZXBseRIYCgd2ZXJzaW9uGAEgASgNUgd2ZXJzaW9uEhQKBWVycm9yGAIgASgJUgVlcnJvch'
    'I3CghzbmFwc2hvdBgDIAEoCzIbLm9uYWdlbnRzLmxvY2FsLnYyLlNuYXBzaG90UghzbmFwc2hv'
    'dBIaCghzdG9wcGluZxgEIAEoCFIIc3RvcHBpbmc=');
