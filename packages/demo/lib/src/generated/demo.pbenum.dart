// This is a generated file - do not edit.
//
// Generated from demo.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names

import 'dart:core' as $core;

import 'package:protobuf/protobuf.dart' as $pb;

/// M0: isolated synthetic workspace. No production identity, file or execution API.
class Action extends $pb.ProtobufEnum {
  static const Action SYNC = Action._(0, _omitEnumNames ? '' : 'SYNC');
  static const Action CHAT = Action._(1, _omitEnumNames ? '' : 'CHAT');
  static const Action START = Action._(2, _omitEnumNames ? '' : 'START');
  static const Action APPROVE = Action._(3, _omitEnumNames ? '' : 'APPROVE');
  static const Action DENY = Action._(4, _omitEnumNames ? '' : 'DENY');
  static const Action REOPEN = Action._(5, _omitEnumNames ? '' : 'REOPEN');
  static const Action WITHOUT_SOURCES =
      Action._(6, _omitEnumNames ? '' : 'WITHOUT_SOURCES');
  static const Action PAUSE = Action._(7, _omitEnumNames ? '' : 'PAUSE');
  static const Action RESUME = Action._(8, _omitEnumNames ? '' : 'RESUME');
  static const Action CANCEL = Action._(9, _omitEnumNames ? '' : 'CANCEL');
  static const Action REVISE = Action._(10, _omitEnumNames ? '' : 'REVISE');
  static const Action ACCEPT = Action._(11, _omitEnumNames ? '' : 'ACCEPT');
  static const Action SAVE_AGENT =
      Action._(12, _omitEnumNames ? '' : 'SAVE_AGENT');
  static const Action SAVE_ROOM =
      Action._(13, _omitEnumNames ? '' : 'SAVE_ROOM');
  static const Action RESET = Action._(14, _omitEnumNames ? '' : 'RESET');

  static const $core.List<Action> values = <Action>[
    SYNC,
    CHAT,
    START,
    APPROVE,
    DENY,
    REOPEN,
    WITHOUT_SOURCES,
    PAUSE,
    RESUME,
    CANCEL,
    REVISE,
    ACCEPT,
    SAVE_AGENT,
    SAVE_ROOM,
    RESET,
  ];

  static final $core.List<Action?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 14);
  static Action? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const Action._(super.value, super.name);
}

class Phase extends $pb.ProtobufEnum {
  static const Phase IDLE = Phase._(0, _omitEnumNames ? '' : 'IDLE');
  static const Phase REQUESTED = Phase._(1, _omitEnumNames ? '' : 'REQUESTED');
  static const Phase DECLINED = Phase._(2, _omitEnumNames ? '' : 'DECLINED');
  static const Phase RUNNING = Phase._(3, _omitEnumNames ? '' : 'RUNNING');
  static const Phase PAUSED = Phase._(4, _omitEnumNames ? '' : 'PAUSED');
  static const Phase REVIEW = Phase._(5, _omitEnumNames ? '' : 'REVIEW');
  static const Phase ACCEPTED = Phase._(6, _omitEnumNames ? '' : 'ACCEPTED');
  static const Phase CANCELLED = Phase._(7, _omitEnumNames ? '' : 'CANCELLED');

  static const $core.List<Phase> values = <Phase>[
    IDLE,
    REQUESTED,
    DECLINED,
    RUNNING,
    PAUSED,
    REVIEW,
    ACCEPTED,
    CANCELLED,
  ];

  static final $core.List<Phase?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 7);
  static Phase? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const Phase._(super.value, super.name);
}

const $core.bool _omitEnumNames =
    $core.bool.fromEnvironment('protobuf.omit_enum_names');
