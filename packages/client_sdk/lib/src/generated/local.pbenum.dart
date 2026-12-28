// This is a generated file - do not edit.
//
// Generated from local.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names

import 'dart:core' as $core;

import 'package:protobuf/protobuf.dart' as $pb;

/// Unix sockets prefix each message with its big-endian u32 size. Native bindings use raw bytes.
class Operation extends $pb.ProtobufEnum {
  static const Operation SYNC = Operation._(0, _omitEnumNames ? '' : 'SYNC');
  static const Operation SAVE_MEMBER =
      Operation._(1, _omitEnumNames ? '' : 'SAVE_MEMBER');
  static const Operation IMPORT_MODEL =
      Operation._(2, _omitEnumNames ? '' : 'IMPORT_MODEL');
  static const Operation DOWNLOAD_MODEL =
      Operation._(3, _omitEnumNames ? '' : 'DOWNLOAD_MODEL');
  static const Operation CANCEL_INSTALL =
      Operation._(4, _omitEnumNames ? '' : 'CANCEL_INSTALL');
  static const Operation START = Operation._(5, _omitEnumNames ? '' : 'START');
  static const Operation APPROVE =
      Operation._(6, _omitEnumNames ? '' : 'APPROVE');
  static const Operation DECLINE =
      Operation._(7, _omitEnumNames ? '' : 'DECLINE');
  static const Operation REVISE =
      Operation._(8, _omitEnumNames ? '' : 'REVISE');
  static const Operation ACCEPT =
      Operation._(9, _omitEnumNames ? '' : 'ACCEPT');
  static const Operation CANCEL =
      Operation._(10, _omitEnumNames ? '' : 'CANCEL');
  static const Operation RETRY = Operation._(11, _omitEnumNames ? '' : 'RETRY');
  static const Operation STOP_HOST =
      Operation._(12, _omitEnumNames ? '' : 'STOP_HOST');
  static const Operation SAVE_TEAM =
      Operation._(13, _omitEnumNames ? '' : 'SAVE_TEAM');
  static const Operation SUBMIT_INPUT =
      Operation._(14, _omitEnumNames ? '' : 'SUBMIT_INPUT');
  static const Operation RENAME_DEVICE =
      Operation._(15, _omitEnumNames ? '' : 'RENAME_DEVICE');
  static const Operation DISCOVER_DEVICES =
      Operation._(16, _omitEnumNames ? '' : 'DISCOVER_DEVICES');
  static const Operation END_DISCOVERY =
      Operation._(17, _omitEnumNames ? '' : 'END_DISCOVERY');

  static const $core.List<Operation> values = <Operation>[
    SYNC,
    SAVE_MEMBER,
    IMPORT_MODEL,
    DOWNLOAD_MODEL,
    CANCEL_INSTALL,
    START,
    APPROVE,
    DECLINE,
    REVISE,
    ACCEPT,
    CANCEL,
    RETRY,
    STOP_HOST,
    SAVE_TEAM,
    SUBMIT_INPUT,
    RENAME_DEVICE,
    DISCOVER_DEVICES,
    END_DISCOVERY,
  ];

  static final $core.List<Operation?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 17);
  static Operation? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const Operation._(super.value, super.name);
}

class Step extends $pb.ProtobufEnum {
  static const Step IDLE = Step._(0, _omitEnumNames ? '' : 'IDLE');
  static const Step COLLECT = Step._(1, _omitEnumNames ? '' : 'COLLECT');
  static const Step QUESTION = Step._(2, _omitEnumNames ? '' : 'QUESTION');
  static const Step ANSWER = Step._(3, _omitEnumNames ? '' : 'ANSWER');
  static const Step WRITE = Step._(4, _omitEnumNames ? '' : 'WRITE');
  static const Step DESIGN = Step._(5, _omitEnumNames ? '' : 'DESIGN');

  static const $core.List<Step> values = <Step>[
    IDLE,
    COLLECT,
    QUESTION,
    ANSWER,
    WRITE,
    DESIGN,
  ];

  static final $core.List<Step?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 5);
  static Step? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const Step._(super.value, super.name);
}

class Stage extends $pb.ProtobufEnum {
  static const Stage WAITING = Stage._(0, _omitEnumNames ? '' : 'WAITING');
  static const Stage RUNNING = Stage._(1, _omitEnumNames ? '' : 'RUNNING');
  static const Stage REVIEW = Stage._(2, _omitEnumNames ? '' : 'REVIEW');
  static const Stage ACCEPTED = Stage._(3, _omitEnumNames ? '' : 'ACCEPTED');
  static const Stage DECLINED = Stage._(4, _omitEnumNames ? '' : 'DECLINED');
  static const Stage CANCELLED = Stage._(5, _omitEnumNames ? '' : 'CANCELLED');
  static const Stage INTERRUPTED =
      Stage._(6, _omitEnumNames ? '' : 'INTERRUPTED');
  static const Stage NEEDS_INPUT =
      Stage._(7, _omitEnumNames ? '' : 'NEEDS_INPUT');

  static const $core.List<Stage> values = <Stage>[
    WAITING,
    RUNNING,
    REVIEW,
    ACCEPTED,
    DECLINED,
    CANCELLED,
    INTERRUPTED,
    NEEDS_INPUT,
  ];

  static final $core.List<Stage?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 7);
  static Stage? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const Stage._(super.value, super.name);
}

/// One Run is still one Task. A session can own a sequence of runs.
class SessionEventKind extends $pb.ProtobufEnum {
  static const SessionEventKind IMPORTED =
      SessionEventKind._(0, _omitEnumNames ? '' : 'IMPORTED');
  static const SessionEventKind STARTED =
      SessionEventKind._(1, _omitEnumNames ? '' : 'STARTED');
  static const SessionEventKind INVOKED =
      SessionEventKind._(2, _omitEnumNames ? '' : 'INVOKED');
  static const SessionEventKind ASKED =
      SessionEventKind._(3, _omitEnumNames ? '' : 'ASKED');
  static const SessionEventKind ANSWERED =
      SessionEventKind._(4, _omitEnumNames ? '' : 'ANSWERED');
  static const SessionEventKind GRANT_REQUESTED =
      SessionEventKind._(5, _omitEnumNames ? '' : 'GRANT_REQUESTED');
  static const SessionEventKind GRANT_ALLOWED =
      SessionEventKind._(6, _omitEnumNames ? '' : 'GRANT_ALLOWED');
  static const SessionEventKind GRANT_DENIED =
      SessionEventKind._(7, _omitEnumNames ? '' : 'GRANT_DENIED');
  static const SessionEventKind DRAFT_SAVED =
      SessionEventKind._(8, _omitEnumNames ? '' : 'DRAFT_SAVED');
  static const SessionEventKind REVISION_REQUESTED =
      SessionEventKind._(9, _omitEnumNames ? '' : 'REVISION_REQUESTED');
  static const SessionEventKind FINISHED =
      SessionEventKind._(10, _omitEnumNames ? '' : 'FINISHED');
  static const SessionEventKind STOPPED =
      SessionEventKind._(11, _omitEnumNames ? '' : 'STOPPED');
  static const SessionEventKind FAILED =
      SessionEventKind._(12, _omitEnumNames ? '' : 'FAILED');
  static const SessionEventKind RESUMED =
      SessionEventKind._(13, _omitEnumNames ? '' : 'RESUMED');
  static const SessionEventKind COMPACTED =
      SessionEventKind._(14, _omitEnumNames ? '' : 'COMPACTED');
  static const SessionEventKind UNCHANGED =
      SessionEventKind._(15, _omitEnumNames ? '' : 'UNCHANGED');

  static const $core.List<SessionEventKind> values = <SessionEventKind>[
    IMPORTED,
    STARTED,
    INVOKED,
    ASKED,
    ANSWERED,
    GRANT_REQUESTED,
    GRANT_ALLOWED,
    GRANT_DENIED,
    DRAFT_SAVED,
    REVISION_REQUESTED,
    FINISHED,
    STOPPED,
    FAILED,
    RESUMED,
    COMPACTED,
    UNCHANGED,
  ];

  static final $core.List<SessionEventKind?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 15);
  static SessionEventKind? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const SessionEventKind._(super.value, super.name);
}

class InstallStage extends $pb.ProtobufEnum {
  static const InstallStage MISSING =
      InstallStage._(0, _omitEnumNames ? '' : 'MISSING');
  static const InstallStage DOWNLOADING =
      InstallStage._(1, _omitEnumNames ? '' : 'DOWNLOADING');
  static const InstallStage COPYING =
      InstallStage._(2, _omitEnumNames ? '' : 'COPYING');
  static const InstallStage VERIFYING =
      InstallStage._(3, _omitEnumNames ? '' : 'VERIFYING');
  static const InstallStage TESTING =
      InstallStage._(4, _omitEnumNames ? '' : 'TESTING');
  static const InstallStage READY =
      InstallStage._(5, _omitEnumNames ? '' : 'READY');

  static const $core.List<InstallStage> values = <InstallStage>[
    MISSING,
    DOWNLOADING,
    COPYING,
    VERIFYING,
    TESTING,
    READY,
  ];

  static final $core.List<InstallStage?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 5);
  static InstallStage? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const InstallStage._(super.value, super.name);
}

const $core.bool _omitEnumNames =
    $core.bool.fromEnvironment('protobuf.omit_enum_names');
