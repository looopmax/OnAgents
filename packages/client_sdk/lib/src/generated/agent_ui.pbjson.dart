// This is a generated file - do not edit.
//
// Generated from agent_ui.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, unused_import

import 'dart:convert' as $convert;
import 'dart:core' as $core;
import 'dart:typed_data' as $typed_data;

@$core.Deprecated('Use uiKindDescriptor instead')
const UiKind$json = {
  '1': 'UiKind',
  '2': [
    {'1': 'UNSPECIFIED', '2': 0},
    {'1': 'TEXT', '2': 1},
    {'1': 'PARAGRAPH', '2': 2},
    {'1': 'SINGLE', '2': 3},
    {'1': 'MULTIPLE', '2': 4},
    {'1': 'TOGGLE', '2': 5},
    {'1': 'NOTE', '2': 6},
  ],
};

/// Descriptor for `UiKind`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List uiKindDescriptor = $convert.base64Decode(
    'CgZVaUtpbmQSDwoLVU5TUEVDSUZJRUQQABIICgRURVhUEAESDQoJUEFSQUdSQVBIEAISCgoGU0'
    'lOR0xFEAMSDAoITVVMVElQTEUQBBIKCgZUT0dHTEUQBRIICgROT1RFEAY=');

@$core.Deprecated('Use uiFieldDescriptor instead')
const UiField$json = {
  '1': 'UiField',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 13, '10': 'id'},
    {
      '1': 'kind',
      '3': 2,
      '4': 1,
      '5': 14,
      '6': '.onagents.ui.v1.UiKind',
      '10': 'kind'
    },
    {'1': 'label', '3': 3, '4': 1, '5': 9, '10': 'label'},
    {'1': 'options', '3': 4, '4': 3, '5': 9, '10': 'options'},
    {'1': 'required', '3': 5, '4': 1, '5': 8, '10': 'required'},
  ],
};

/// Descriptor for `UiField`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List uiFieldDescriptor = $convert.base64Decode(
    'CgdVaUZpZWxkEg4KAmlkGAEgASgNUgJpZBIqCgRraW5kGAIgASgOMhYub25hZ2VudHMudWkudj'
    'EuVWlLaW5kUgRraW5kEhQKBWxhYmVsGAMgASgJUgVsYWJlbBIYCgdvcHRpb25zGAQgAygJUgdv'
    'cHRpb25zEhoKCHJlcXVpcmVkGAUgASgIUghyZXF1aXJlZA==');

@$core.Deprecated('Use uiSurfaceDescriptor instead')
const UiSurface$json = {
  '1': 'UiSurface',
  '2': [
    {'1': 'version', '3': 1, '4': 1, '5': 13, '10': 'version'},
    {'1': 'id', '3': 2, '4': 1, '5': 9, '10': 'id'},
    {'1': 'title', '3': 3, '4': 1, '5': 9, '10': 'title'},
    {'1': 'description', '3': 4, '4': 1, '5': 9, '10': 'description'},
    {
      '1': 'fields',
      '3': 5,
      '4': 3,
      '5': 11,
      '6': '.onagents.ui.v1.UiField',
      '10': 'fields'
    },
    {'1': 'actions', '3': 6, '4': 3, '5': 9, '10': 'actions'},
  ],
};

/// Descriptor for `UiSurface`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List uiSurfaceDescriptor = $convert.base64Decode(
    'CglVaVN1cmZhY2USGAoHdmVyc2lvbhgBIAEoDVIHdmVyc2lvbhIOCgJpZBgCIAEoCVICaWQSFA'
    'oFdGl0bGUYAyABKAlSBXRpdGxlEiAKC2Rlc2NyaXB0aW9uGAQgASgJUgtkZXNjcmlwdGlvbhIv'
    'CgZmaWVsZHMYBSADKAsyFy5vbmFnZW50cy51aS52MS5VaUZpZWxkUgZmaWVsZHMSGAoHYWN0aW'
    '9ucxgGIAMoCVIHYWN0aW9ucw==');

@$core.Deprecated('Use uiSelectionDescriptor instead')
const UiSelection$json = {
  '1': 'UiSelection',
  '2': [
    {'1': 'indices', '3': 1, '4': 3, '5': 13, '10': 'indices'},
  ],
};

/// Descriptor for `UiSelection`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List uiSelectionDescriptor = $convert
    .base64Decode('CgtVaVNlbGVjdGlvbhIYCgdpbmRpY2VzGAEgAygNUgdpbmRpY2Vz');

@$core.Deprecated('Use uiAnswerDescriptor instead')
const UiAnswer$json = {
  '1': 'UiAnswer',
  '2': [
    {'1': 'field_id', '3': 1, '4': 1, '5': 13, '10': 'fieldId'},
    {'1': 'text', '3': 2, '4': 1, '5': 9, '9': 0, '10': 'text'},
    {
      '1': 'selection',
      '3': 3,
      '4': 1,
      '5': 11,
      '6': '.onagents.ui.v1.UiSelection',
      '9': 0,
      '10': 'selection'
    },
    {'1': 'checked', '3': 4, '4': 1, '5': 8, '9': 0, '10': 'checked'},
  ],
  '8': [
    {'1': 'value'},
  ],
};

/// Descriptor for `UiAnswer`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List uiAnswerDescriptor = $convert.base64Decode(
    'CghVaUFuc3dlchIZCghmaWVsZF9pZBgBIAEoDVIHZmllbGRJZBIUCgR0ZXh0GAIgASgJSABSBH'
    'RleHQSOwoJc2VsZWN0aW9uGAMgASgLMhsub25hZ2VudHMudWkudjEuVWlTZWxlY3Rpb25IAFIJ'
    'c2VsZWN0aW9uEhoKB2NoZWNrZWQYBCABKAhIAFIHY2hlY2tlZEIHCgV2YWx1ZQ==');

@$core.Deprecated('Use uiEventDescriptor instead')
const UiEvent$json = {
  '1': 'UiEvent',
  '2': [
    {'1': 'version', '3': 1, '4': 1, '5': 13, '10': 'version'},
    {'1': 'surface_id', '3': 2, '4': 1, '5': 9, '10': 'surfaceId'},
    {'1': 'action', '3': 3, '4': 1, '5': 13, '10': 'action'},
    {
      '1': 'answers',
      '3': 4,
      '4': 3,
      '5': 11,
      '6': '.onagents.ui.v1.UiAnswer',
      '10': 'answers'
    },
  ],
};

/// Descriptor for `UiEvent`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List uiEventDescriptor = $convert.base64Decode(
    'CgdVaUV2ZW50EhgKB3ZlcnNpb24YASABKA1SB3ZlcnNpb24SHQoKc3VyZmFjZV9pZBgCIAEoCV'
    'IJc3VyZmFjZUlkEhYKBmFjdGlvbhgDIAEoDVIGYWN0aW9uEjIKB2Fuc3dlcnMYBCADKAsyGC5v'
    'bmFnZW50cy51aS52MS5VaUFuc3dlclIHYW5zd2Vycw==');
