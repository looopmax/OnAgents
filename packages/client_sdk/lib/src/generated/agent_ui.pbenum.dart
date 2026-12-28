// This is a generated file - do not edit.
//
// Generated from agent_ui.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names

import 'dart:core' as $core;

import 'package:protobuf/protobuf.dart' as $pb;

/// A bounded, declarative view. No URLs, executable markup, callbacks, paths,
/// permission grants or Host operations. Only the Host assigns identities.
class UiKind extends $pb.ProtobufEnum {
  static const UiKind UNSPECIFIED =
      UiKind._(0, _omitEnumNames ? '' : 'UNSPECIFIED');
  static const UiKind TEXT = UiKind._(1, _omitEnumNames ? '' : 'TEXT');
  static const UiKind PARAGRAPH =
      UiKind._(2, _omitEnumNames ? '' : 'PARAGRAPH');
  static const UiKind SINGLE = UiKind._(3, _omitEnumNames ? '' : 'SINGLE');
  static const UiKind MULTIPLE = UiKind._(4, _omitEnumNames ? '' : 'MULTIPLE');
  static const UiKind TOGGLE = UiKind._(5, _omitEnumNames ? '' : 'TOGGLE');
  static const UiKind NOTE = UiKind._(6, _omitEnumNames ? '' : 'NOTE');

  static const $core.List<UiKind> values = <UiKind>[
    UNSPECIFIED,
    TEXT,
    PARAGRAPH,
    SINGLE,
    MULTIPLE,
    TOGGLE,
    NOTE,
  ];

  static final $core.List<UiKind?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 6);
  static UiKind? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const UiKind._(super.value, super.name);
}

const $core.bool _omitEnumNames =
    $core.bool.fromEnvironment('protobuf.omit_enum_names');
