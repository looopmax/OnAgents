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
  static const Operation ACCOUNT_BACKUP =
      Operation._(220, _omitEnumNames ? '' : 'ACCOUNT_BACKUP');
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
  static const Operation MANAGE_HOSTS =
      Operation._(18, _omitEnumNames ? '' : 'MANAGE_HOSTS');
  static const Operation CONVERSATION =
      Operation._(19, _omitEnumNames ? '' : 'CONVERSATION');
  static const Operation ACCOUNT_LINK =
      Operation._(20, _omitEnumNames ? '' : 'ACCOUNT_LINK');
  static const Operation INSPECT_HOST =
      Operation._(21, _omitEnumNames ? '' : 'INSPECT_HOST');
  static const Operation INFERENCE_QUEUE =
      Operation._(100, _omitEnumNames ? '' : 'INFERENCE_QUEUE');
  static const Operation DEVICE_NAME =
      Operation._(22, _omitEnumNames ? '' : 'DEVICE_NAME');
  static const Operation DEVICE_MODELS =
      Operation._(240, _omitEnumNames ? '' : 'DEVICE_MODELS');
  static const Operation DEVICE_ATTACHMENT =
      Operation._(270, _omitEnumNames ? '' : 'DEVICE_ATTACHMENT');
  static const Operation REVIEW_TOOL =
      Operation._(260, _omitEnumNames ? '' : 'REVIEW_TOOL');
  static const Operation MANAGE_HARNESSES =
      Operation._(150, _omitEnumNames ? '' : 'MANAGE_HARNESSES');

  static const $core.List<Operation> values = <Operation>[
    SYNC,
    ACCOUNT_BACKUP,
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
    MANAGE_HOSTS,
    CONVERSATION,
    ACCOUNT_LINK,
    INSPECT_HOST,
    INFERENCE_QUEUE,
    DEVICE_NAME,
    DEVICE_MODELS,
    DEVICE_ATTACHMENT,
    REVIEW_TOOL,
    MANAGE_HARNESSES,
  ];

  static final $core.Map<$core.int, Operation> _byValue =
      $pb.ProtobufEnum.initByValue(values);
  static Operation? valueOf($core.int value) => _byValue[value];

  const Operation._(super.value, super.name);
}

class ArchiveAction extends $pb.ProtobufEnum {
  static const ArchiveAction ARCHIVE_LIST =
      ArchiveAction._(0, _omitEnumNames ? '' : 'ARCHIVE_LIST');
  static const ArchiveAction ARCHIVE_CREATE =
      ArchiveAction._(1, _omitEnumNames ? '' : 'ARCHIVE_CREATE');
  static const ArchiveAction ARCHIVE_RESTORE =
      ArchiveAction._(2, _omitEnumNames ? '' : 'ARCHIVE_RESTORE');
  static const ArchiveAction ARCHIVE_READ =
      ArchiveAction._(3, _omitEnumNames ? '' : 'ARCHIVE_READ');
  static const ArchiveAction ARCHIVE_ROTATE =
      ArchiveAction._(4, _omitEnumNames ? '' : 'ARCHIVE_ROTATE');

  static const $core.List<ArchiveAction> values = <ArchiveAction>[
    ARCHIVE_LIST,
    ARCHIVE_CREATE,
    ARCHIVE_RESTORE,
    ARCHIVE_READ,
    ARCHIVE_ROTATE,
  ];

  static final $core.List<ArchiveAction?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 4);
  static ArchiveAction? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const ArchiveAction._(super.value, super.name);
}

/// Peer identity is the complete SHA-256 fingerprint of its pinned TLS certificate.
/// Never substitute a discovery token, display name or private DeviceProfile.id.
class HostAction extends $pb.ProtobufEnum {
  static const HostAction HOST_UNSPECIFIED =
      HostAction._(0, _omitEnumNames ? '' : 'HOST_UNSPECIFIED');
  static const HostAction CREATE_INVITE =
      HostAction._(1, _omitEnumNames ? '' : 'CREATE_INVITE');
  static const HostAction JOIN_SPACE =
      HostAction._(2, _omitEnumNames ? '' : 'JOIN_SPACE');
  static const HostAction CONFIRM_HOST =
      HostAction._(3, _omitEnumNames ? '' : 'CONFIRM_HOST');
  static const HostAction CANCEL_PAIRING =
      HostAction._(4, _omitEnumNames ? '' : 'CANCEL_PAIRING');
  static const HostAction REVOKE_HOST =
      HostAction._(5, _omitEnumNames ? '' : 'REVOKE_HOST');
  static const HostAction PAUSE_LINKS =
      HostAction._(6, _omitEnumNames ? '' : 'PAUSE_LINKS');
  static const HostAction RESUME_LINKS =
      HostAction._(7, _omitEnumNames ? '' : 'RESUME_LINKS');
  static const HostAction LEAVE_SPACE =
      HostAction._(8, _omitEnumNames ? '' : 'LEAVE_SPACE');
  static const HostAction UPDATE_ROUTE =
      HostAction._(9, _omitEnumNames ? '' : 'UPDATE_ROUTE');
  static const HostAction COLLABORATE =
      HostAction._(10, _omitEnumNames ? '' : 'COLLABORATE');
  static const HostAction RETRY_LINK =
      HostAction._(11, _omitEnumNames ? '' : 'RETRY_LINK');
  static const HostAction RETIRE_LOST_MANAGER =
      HostAction._(285, _omitEnumNames ? '' : 'RETIRE_LOST_MANAGER');
  static const HostAction SET_RECOVERY_MANAGER =
      HostAction._(286, _omitEnumNames ? '' : 'SET_RECOVERY_MANAGER');
  static const HostAction CLEAR_RECOVERY_MANAGER =
      HostAction._(287, _omitEnumNames ? '' : 'CLEAR_RECOVERY_MANAGER');
  static const HostAction RECOVER_MANAGEMENT =
      HostAction._(288, _omitEnumNames ? '' : 'RECOVER_MANAGEMENT');

  static const $core.List<HostAction> values = <HostAction>[
    HOST_UNSPECIFIED,
    CREATE_INVITE,
    JOIN_SPACE,
    CONFIRM_HOST,
    CANCEL_PAIRING,
    REVOKE_HOST,
    PAUSE_LINKS,
    RESUME_LINKS,
    LEAVE_SPACE,
    UPDATE_ROUTE,
    COLLABORATE,
    RETRY_LINK,
    RETIRE_LOST_MANAGER,
    SET_RECOVERY_MANAGER,
    CLEAR_RECOVERY_MANAGER,
    RECOVER_MANAGEMENT,
  ];

  static final $core.Map<$core.int, HostAction> _byValue =
      $pb.ProtobufEnum.initByValue(values);
  static HostAction? valueOf($core.int value) => _byValue[value];

  const HostAction._(super.value, super.name);
}

class HostRole extends $pb.ProtobufEnum {
  static const HostRole STANDALONE =
      HostRole._(0, _omitEnumNames ? '' : 'STANDALONE');
  static const HostRole MANAGER =
      HostRole._(1, _omitEnumNames ? '' : 'MANAGER');
  static const HostRole PARTICIPANT =
      HostRole._(2, _omitEnumNames ? '' : 'PARTICIPANT');
  static const HostRole JOINING =
      HostRole._(3, _omitEnumNames ? '' : 'JOINING');

  static const $core.List<HostRole> values = <HostRole>[
    STANDALONE,
    MANAGER,
    PARTICIPANT,
    JOINING,
  ];

  static final $core.List<HostRole?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 3);
  static HostRole? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const HostRole._(super.value, super.name);
}

/// Local diagnostics only. A timeout by itself is never proof of a firewall.
class HostLinkIssue extends $pb.ProtobufEnum {
  static const HostLinkIssue NO_LINK_ISSUE =
      HostLinkIssue._(0, _omitEnumNames ? '' : 'NO_LINK_ISSUE');
  static const HostLinkIssue LINK_OFFLINE =
      HostLinkIssue._(1, _omitEnumNames ? '' : 'LINK_OFFLINE');
  static const HostLinkIssue LINK_SLEEPING =
      HostLinkIssue._(2, _omitEnumNames ? '' : 'LINK_SLEEPING');
  static const HostLinkIssue LINK_UDP_DENIED =
      HostLinkIssue._(3, _omitEnumNames ? '' : 'LINK_UDP_DENIED');
  static const HostLinkIssue LINK_PUNCH_TIMEOUT =
      HostLinkIssue._(4, _omitEnumNames ? '' : 'LINK_PUNCH_TIMEOUT');
  static const HostLinkIssue LINK_IDENTITY =
      HostLinkIssue._(5, _omitEnumNames ? '' : 'LINK_IDENTITY');
  static const HostLinkIssue LINK_TIMEOUT =
      HostLinkIssue._(6, _omitEnumNames ? '' : 'LINK_TIMEOUT');
  static const HostLinkIssue LINK_NO_ROUTE =
      HostLinkIssue._(7, _omitEnumNames ? '' : 'LINK_NO_ROUTE');

  static const $core.List<HostLinkIssue> values = <HostLinkIssue>[
    NO_LINK_ISSUE,
    LINK_OFFLINE,
    LINK_SLEEPING,
    LINK_UDP_DENIED,
    LINK_PUNCH_TIMEOUT,
    LINK_IDENTITY,
    LINK_TIMEOUT,
    LINK_NO_ROUTE,
  ];

  static final $core.List<HostLinkIssue?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 7);
  static HostLinkIssue? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const HostLinkIssue._(super.value, super.name);
}

class CollaborationAction extends $pb.ProtobufEnum {
  static const CollaborationAction NO_ACTION =
      CollaborationAction._(0, _omitEnumNames ? '' : 'NO_ACTION');
  static const CollaborationAction PUBLISH_AGENT =
      CollaborationAction._(1, _omitEnumNames ? '' : 'PUBLISH_AGENT');
  static const CollaborationAction HIDE_AGENT =
      CollaborationAction._(2, _omitEnumNames ? '' : 'HIDE_AGENT');
  static const CollaborationAction SEND_NOTE =
      CollaborationAction._(3, _omitEnumNames ? '' : 'SEND_NOTE');
  static const CollaborationAction REQUEST_WORK =
      CollaborationAction._(4, _omitEnumNames ? '' : 'REQUEST_WORK');
  static const CollaborationAction ALLOW_RUN =
      CollaborationAction._(5, _omitEnumNames ? '' : 'ALLOW_RUN');
  static const CollaborationAction REFUSE_WORK =
      CollaborationAction._(6, _omitEnumNames ? '' : 'REFUSE_WORK');
  static const CollaborationAction SHARE_RESULT =
      CollaborationAction._(7, _omitEnumNames ? '' : 'SHARE_RESULT');
  static const CollaborationAction WITHDRAW =
      CollaborationAction._(8, _omitEnumNames ? '' : 'WITHDRAW');
  static const CollaborationAction READ_DELIVERY =
      CollaborationAction._(9, _omitEnumNames ? '' : 'READ_DELIVERY');

  static const $core.List<CollaborationAction> values = <CollaborationAction>[
    NO_ACTION,
    PUBLISH_AGENT,
    HIDE_AGENT,
    SEND_NOTE,
    REQUEST_WORK,
    ALLOW_RUN,
    REFUSE_WORK,
    SHARE_RESULT,
    WITHDRAW,
    READ_DELIVERY,
  ];

  static final $core.List<CollaborationAction?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 9);
  static CollaborationAction? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const CollaborationAction._(super.value, super.name);
}

class DeliveryPhase extends $pb.ProtobufEnum {
  static const DeliveryPhase QUEUED =
      DeliveryPhase._(0, _omitEnumNames ? '' : 'QUEUED');
  static const DeliveryPhase DELIVERED =
      DeliveryPhase._(1, _omitEnumNames ? '' : 'DELIVERED');
  static const DeliveryPhase AWAITING_APPROVAL =
      DeliveryPhase._(2, _omitEnumNames ? '' : 'AWAITING_APPROVAL');
  static const DeliveryPhase AUTHORIZED =
      DeliveryPhase._(3, _omitEnumNames ? '' : 'AUTHORIZED');
  static const DeliveryPhase EXECUTING =
      DeliveryPhase._(4, _omitEnumNames ? '' : 'EXECUTING');
  static const DeliveryPhase PRIVATE_DRAFT =
      DeliveryPhase._(5, _omitEnumNames ? '' : 'PRIVATE_DRAFT');
  static const DeliveryPhase SHARED =
      DeliveryPhase._(6, _omitEnumNames ? '' : 'SHARED');
  static const DeliveryPhase REFUSED =
      DeliveryPhase._(7, _omitEnumNames ? '' : 'REFUSED');
  static const DeliveryPhase WITHDRAWING =
      DeliveryPhase._(8, _omitEnumNames ? '' : 'WITHDRAWING');
  static const DeliveryPhase WITHDRAWN =
      DeliveryPhase._(9, _omitEnumNames ? '' : 'WITHDRAWN');
  static const DeliveryPhase RUN_FAILED =
      DeliveryPhase._(10, _omitEnumNames ? '' : 'RUN_FAILED');
  static const DeliveryPhase EXPIRED =
      DeliveryPhase._(11, _omitEnumNames ? '' : 'EXPIRED');
  static const DeliveryPhase INVALIDATED =
      DeliveryPhase._(12, _omitEnumNames ? '' : 'INVALIDATED');

  static const $core.List<DeliveryPhase> values = <DeliveryPhase>[
    QUEUED,
    DELIVERED,
    AWAITING_APPROVAL,
    AUTHORIZED,
    EXECUTING,
    PRIVATE_DRAFT,
    SHARED,
    REFUSED,
    WITHDRAWING,
    WITHDRAWN,
    RUN_FAILED,
    EXPIRED,
    INVALIDATED,
  ];

  static final $core.List<DeliveryPhase?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 12);
  static DeliveryPhase? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const DeliveryPhase._(super.value, super.name);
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

class ToolKind extends $pb.ProtobufEnum {
  static const ToolKind UNKNOWN_TOOL =
      ToolKind._(0, _omitEnumNames ? '' : 'UNKNOWN_TOOL');
  static const ToolKind CALCULATE =
      ToolKind._(1, _omitEnumNames ? '' : 'CALCULATE');
  static const ToolKind FIND_IN_DOCUMENT =
      ToolKind._(2, _omitEnumNames ? '' : 'FIND_IN_DOCUMENT');
  static const ToolKind READ_LINES =
      ToolKind._(3, _omitEnumNames ? '' : 'READ_LINES');

  static const $core.List<ToolKind> values = <ToolKind>[
    UNKNOWN_TOOL,
    CALCULATE,
    FIND_IN_DOCUMENT,
    READ_LINES,
  ];

  static final $core.List<ToolKind?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 3);
  static ToolKind? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const ToolKind._(super.value, super.name);
}

class ToolOutcome extends $pb.ProtobufEnum {
  static const ToolOutcome TOOL_UNSPECIFIED =
      ToolOutcome._(0, _omitEnumNames ? '' : 'TOOL_UNSPECIFIED');
  static const ToolOutcome TOOL_SUCCEEDED =
      ToolOutcome._(1, _omitEnumNames ? '' : 'TOOL_SUCCEEDED');
  static const ToolOutcome TOOL_INVALID =
      ToolOutcome._(2, _omitEnumNames ? '' : 'TOOL_INVALID');
  static const ToolOutcome TOOL_DENIED =
      ToolOutcome._(3, _omitEnumNames ? '' : 'TOOL_DENIED');
  static const ToolOutcome TOOL_OUT_OF_RANGE =
      ToolOutcome._(4, _omitEnumNames ? '' : 'TOOL_OUT_OF_RANGE');
  static const ToolOutcome TOOL_TIMED_OUT =
      ToolOutcome._(5, _omitEnumNames ? '' : 'TOOL_TIMED_OUT');
  static const ToolOutcome TOOL_CANCELLED =
      ToolOutcome._(6, _omitEnumNames ? '' : 'TOOL_CANCELLED');
  static const ToolOutcome TOOL_BUDGET =
      ToolOutcome._(7, _omitEnumNames ? '' : 'TOOL_BUDGET');

  static const $core.List<ToolOutcome> values = <ToolOutcome>[
    TOOL_UNSPECIFIED,
    TOOL_SUCCEEDED,
    TOOL_INVALID,
    TOOL_DENIED,
    TOOL_OUT_OF_RANGE,
    TOOL_TIMED_OUT,
    TOOL_CANCELLED,
    TOOL_BUDGET,
  ];

  static final $core.List<ToolOutcome?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 7);
  static ToolOutcome? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const ToolOutcome._(super.value, super.name);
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

/// OFFER, OUTBOX and WITHDRAW are local operations on the source. Only
/// LIST and OPEN leave the controller. The result is an expiring read-only
/// preview. One user-initiated OPEN may be outstanding for a given source.
class AttachmentAction extends $pb.ProtobufEnum {
  static const AttachmentAction ATTACHMENT_UNSPECIFIED =
      AttachmentAction._(0, _omitEnumNames ? '' : 'ATTACHMENT_UNSPECIFIED');
  static const AttachmentAction ATTACHMENT_OFFER =
      AttachmentAction._(1, _omitEnumNames ? '' : 'ATTACHMENT_OFFER');
  static const AttachmentAction ATTACHMENT_OUTBOX =
      AttachmentAction._(2, _omitEnumNames ? '' : 'ATTACHMENT_OUTBOX');
  static const AttachmentAction ATTACHMENT_WITHDRAW =
      AttachmentAction._(3, _omitEnumNames ? '' : 'ATTACHMENT_WITHDRAW');
  static const AttachmentAction ATTACHMENT_LIST =
      AttachmentAction._(4, _omitEnumNames ? '' : 'ATTACHMENT_LIST');
  static const AttachmentAction ATTACHMENT_OPEN =
      AttachmentAction._(5, _omitEnumNames ? '' : 'ATTACHMENT_OPEN');
  static const AttachmentAction ATTACHMENT_POLL =
      AttachmentAction._(6, _omitEnumNames ? '' : 'ATTACHMENT_POLL');
  static const AttachmentAction ATTACHMENT_CANCEL =
      AttachmentAction._(7, _omitEnumNames ? '' : 'ATTACHMENT_CANCEL');

  static const $core.List<AttachmentAction> values = <AttachmentAction>[
    ATTACHMENT_UNSPECIFIED,
    ATTACHMENT_OFFER,
    ATTACHMENT_OUTBOX,
    ATTACHMENT_WITHDRAW,
    ATTACHMENT_LIST,
    ATTACHMENT_OPEN,
    ATTACHMENT_POLL,
    ATTACHMENT_CANCEL,
  ];

  static final $core.List<AttachmentAction?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 7);
  static AttachmentAction? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const AttachmentAction._(super.value, super.name);
}

class AttachmentState extends $pb.ProtobufEnum {
  static const AttachmentState ATTACHMENT_UNSET =
      AttachmentState._(0, _omitEnumNames ? '' : 'ATTACHMENT_UNSET');
  static const AttachmentState ATTACHMENT_PENDING =
      AttachmentState._(1, _omitEnumNames ? '' : 'ATTACHMENT_PENDING');
  static const AttachmentState ATTACHMENT_READY =
      AttachmentState._(2, _omitEnumNames ? '' : 'ATTACHMENT_READY');
  static const AttachmentState ATTACHMENT_DENIED =
      AttachmentState._(3, _omitEnumNames ? '' : 'ATTACHMENT_DENIED');
  static const AttachmentState ATTACHMENT_EXPIRED =
      AttachmentState._(4, _omitEnumNames ? '' : 'ATTACHMENT_EXPIRED');
  static const AttachmentState ATTACHMENT_OFFLINE =
      AttachmentState._(5, _omitEnumNames ? '' : 'ATTACHMENT_OFFLINE');

  static const $core.List<AttachmentState> values = <AttachmentState>[
    ATTACHMENT_UNSET,
    ATTACHMENT_PENDING,
    ATTACHMENT_READY,
    ATTACHMENT_DENIED,
    ATTACHMENT_EXPIRED,
    ATTACHMENT_OFFLINE,
  ];

  static final $core.List<AttachmentState?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 5);
  static AttachmentState? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const AttachmentState._(super.value, super.name);
}

class AccessAction extends $pb.ProtobufEnum {
  static const AccessAction ACCESS_UNKNOWN =
      AccessAction._(0, _omitEnumNames ? '' : 'ACCESS_UNKNOWN');
  static const AccessAction ACCESS_LIST =
      AccessAction._(1, _omitEnumNames ? '' : 'ACCESS_LIST');
  static const AccessAction ACCESS_PREPARE =
      AccessAction._(2, _omitEnumNames ? '' : 'ACCESS_PREPARE');
  static const AccessAction ACCESS_ALLOW =
      AccessAction._(3, _omitEnumNames ? '' : 'ACCESS_ALLOW');
  static const AccessAction ACCESS_REFUSE =
      AccessAction._(4, _omitEnumNames ? '' : 'ACCESS_REFUSE');
  static const AccessAction ACCESS_CANCEL =
      AccessAction._(5, _omitEnumNames ? '' : 'ACCESS_CANCEL');
  static const AccessAction ACCESS_REVOKE =
      AccessAction._(6, _omitEnumNames ? '' : 'ACCESS_REVOKE');
  static const AccessAction ACCESS_REVEAL =
      AccessAction._(7, _omitEnumNames ? '' : 'ACCESS_REVEAL');
  static const AccessAction ACCESS_ACKNOWLEDGE =
      AccessAction._(8, _omitEnumNames ? '' : 'ACCESS_ACKNOWLEDGE');

  static const $core.List<AccessAction> values = <AccessAction>[
    ACCESS_UNKNOWN,
    ACCESS_LIST,
    ACCESS_PREPARE,
    ACCESS_ALLOW,
    ACCESS_REFUSE,
    ACCESS_CANCEL,
    ACCESS_REVOKE,
    ACCESS_REVEAL,
    ACCESS_ACKNOWLEDGE,
  ];

  static final $core.List<AccessAction?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 8);
  static AccessAction? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const AccessAction._(super.value, super.name);
}

class AccessKind extends $pb.ProtobufEnum {
  static const AccessKind ACCESS_UNSPECIFIED =
      AccessKind._(0, _omitEnumNames ? '' : 'ACCESS_UNSPECIFIED');
  static const AccessKind ACCESS_READ =
      AccessKind._(1, _omitEnumNames ? '' : 'ACCESS_READ');
  static const AccessKind ACCESS_WRITE =
      AccessKind._(2, _omitEnumNames ? '' : 'ACCESS_WRITE');
  static const AccessKind ACCESS_REMOVE =
      AccessKind._(3, _omitEnumNames ? '' : 'ACCESS_REMOVE');
  static const AccessKind ACCESS_COUNT =
      AccessKind._(4, _omitEnumNames ? '' : 'ACCESS_COUNT');
  static const AccessKind ACCESS_SORT =
      AccessKind._(5, _omitEnumNames ? '' : 'ACCESS_SORT');
  static const AccessKind ACCESS_WEB =
      AccessKind._(6, _omitEnumNames ? '' : 'ACCESS_WEB');

  static const $core.List<AccessKind> values = <AccessKind>[
    ACCESS_UNSPECIFIED,
    ACCESS_READ,
    ACCESS_WRITE,
    ACCESS_REMOVE,
    ACCESS_COUNT,
    ACCESS_SORT,
    ACCESS_WEB,
  ];

  static final $core.List<AccessKind?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 6);
  static AccessKind? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const AccessKind._(super.value, super.name);
}

class AccessPhase extends $pb.ProtobufEnum {
  static const AccessPhase ACCESS_UNSET =
      AccessPhase._(0, _omitEnumNames ? '' : 'ACCESS_UNSET');
  static const AccessPhase ACCESS_PENDING =
      AccessPhase._(1, _omitEnumNames ? '' : 'ACCESS_PENDING');
  static const AccessPhase ACCESS_RUNNING =
      AccessPhase._(2, _omitEnumNames ? '' : 'ACCESS_RUNNING');
  static const AccessPhase ACCESS_READY =
      AccessPhase._(3, _omitEnumNames ? '' : 'ACCESS_READY');
  static const AccessPhase ACCESS_REFUSED =
      AccessPhase._(4, _omitEnumNames ? '' : 'ACCESS_REFUSED');
  static const AccessPhase ACCESS_CANCELLED =
      AccessPhase._(5, _omitEnumNames ? '' : 'ACCESS_CANCELLED');
  static const AccessPhase ACCESS_REVOKED =
      AccessPhase._(6, _omitEnumNames ? '' : 'ACCESS_REVOKED');
  static const AccessPhase ACCESS_EXPIRED =
      AccessPhase._(7, _omitEnumNames ? '' : 'ACCESS_EXPIRED');
  static const AccessPhase ACCESS_FAILED =
      AccessPhase._(8, _omitEnumNames ? '' : 'ACCESS_FAILED');
  static const AccessPhase ACCESS_INTERRUPTED =
      AccessPhase._(9, _omitEnumNames ? '' : 'ACCESS_INTERRUPTED');
  static const AccessPhase ACCESS_RECONCILED =
      AccessPhase._(10, _omitEnumNames ? '' : 'ACCESS_RECONCILED');
  static const AccessPhase ACCESS_CONSUMED =
      AccessPhase._(11, _omitEnumNames ? '' : 'ACCESS_CONSUMED');

  static const $core.List<AccessPhase> values = <AccessPhase>[
    ACCESS_UNSET,
    ACCESS_PENDING,
    ACCESS_RUNNING,
    ACCESS_READY,
    ACCESS_REFUSED,
    ACCESS_CANCELLED,
    ACCESS_REVOKED,
    ACCESS_EXPIRED,
    ACCESS_FAILED,
    ACCESS_INTERRUPTED,
    ACCESS_RECONCILED,
    ACCESS_CONSUMED,
  ];

  static final $core.List<AccessPhase?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 11);
  static AccessPhase? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const AccessPhase._(super.value, super.name);
}

/// Edits use the revision read from the owner, never a mutable display name.
/// The destination is the account device UUID plus its pinned fingerprint.
class DeviceNameAction extends $pb.ProtobufEnum {
  static const DeviceNameAction CHECK_DEVICE_NAME =
      DeviceNameAction._(0, _omitEnumNames ? '' : 'CHECK_DEVICE_NAME');
  static const DeviceNameAction REQUEST_DEVICE_NAME =
      DeviceNameAction._(1, _omitEnumNames ? '' : 'REQUEST_DEVICE_NAME');
  static const DeviceNameAction SET_DEVICE_NAME =
      DeviceNameAction._(2, _omitEnumNames ? '' : 'SET_DEVICE_NAME');

  static const $core.List<DeviceNameAction> values = <DeviceNameAction>[
    CHECK_DEVICE_NAME,
    REQUEST_DEVICE_NAME,
    SET_DEVICE_NAME,
  ];

  static final $core.List<DeviceNameAction?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 2);
  static DeviceNameAction? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const DeviceNameAction._(super.value, super.name);
}

class DeviceNameState extends $pb.ProtobufEnum {
  static const DeviceNameState NAME_UNKNOWN =
      DeviceNameState._(0, _omitEnumNames ? '' : 'NAME_UNKNOWN');
  static const DeviceNameState NAME_PENDING =
      DeviceNameState._(1, _omitEnumNames ? '' : 'NAME_PENDING');
  static const DeviceNameState NAME_READY =
      DeviceNameState._(2, _omitEnumNames ? '' : 'NAME_READY');
  static const DeviceNameState NAME_CONFLICT =
      DeviceNameState._(3, _omitEnumNames ? '' : 'NAME_CONFLICT');
  static const DeviceNameState NAME_UNAVAILABLE =
      DeviceNameState._(4, _omitEnumNames ? '' : 'NAME_UNAVAILABLE');
  static const DeviceNameState NAME_EXPIRED =
      DeviceNameState._(5, _omitEnumNames ? '' : 'NAME_EXPIRED');

  static const $core.List<DeviceNameState> values = <DeviceNameState>[
    NAME_UNKNOWN,
    NAME_PENDING,
    NAME_READY,
    NAME_CONFLICT,
    NAME_UNAVAILABLE,
    NAME_EXPIRED,
  ];

  static final $core.List<DeviceNameState?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 5);
  static DeviceNameState? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const DeviceNameState._(super.value, super.name);
}

/// No executable, command arguments, path, credentials or arbitrary settings
/// are ever accepted. Unavailable adapters are never replaced with a fallback.
class HarnessAction extends $pb.ProtobufEnum {
  static const HarnessAction HARNESS_UNSPECIFIED =
      HarnessAction._(0, _omitEnumNames ? '' : 'HARNESS_UNSPECIFIED');
  static const HarnessAction HARNESS_LIST =
      HarnessAction._(1, _omitEnumNames ? '' : 'HARNESS_LIST');
  static const HarnessAction HARNESS_MOUNT =
      HarnessAction._(2, _omitEnumNames ? '' : 'HARNESS_MOUNT');
  static const HarnessAction HARNESS_PROBE =
      HarnessAction._(3, _omitEnumNames ? '' : 'HARNESS_PROBE');
  static const HarnessAction HARNESS_PAUSE =
      HarnessAction._(4, _omitEnumNames ? '' : 'HARNESS_PAUSE');
  static const HarnessAction HARNESS_ENABLE =
      HarnessAction._(5, _omitEnumNames ? '' : 'HARNESS_ENABLE');
  static const HarnessAction HARNESS_REMOVE =
      HarnessAction._(6, _omitEnumNames ? '' : 'HARNESS_REMOVE');
  static const HarnessAction HARNESS_ASSIGN =
      HarnessAction._(7, _omitEnumNames ? '' : 'HARNESS_ASSIGN');
  static const HarnessAction HARNESS_CREATE_AGENT =
      HarnessAction._(8, _omitEnumNames ? '' : 'HARNESS_CREATE_AGENT');
  static const HarnessAction HARNESS_RENAME_AGENT =
      HarnessAction._(9, _omitEnumNames ? '' : 'HARNESS_RENAME_AGENT');
  static const HarnessAction HARNESS_GRANT =
      HarnessAction._(10, _omitEnumNames ? '' : 'HARNESS_GRANT');
  static const HarnessAction HARNESS_REVOKE =
      HarnessAction._(11, _omitEnumNames ? '' : 'HARNESS_REVOKE');
  static const HarnessAction HARNESS_POLL =
      HarnessAction._(12, _omitEnumNames ? '' : 'HARNESS_POLL');
  static const HarnessAction HARNESS_ACCESS =
      HarnessAction._(13, _omitEnumNames ? '' : 'HARNESS_ACCESS');

  static const $core.List<HarnessAction> values = <HarnessAction>[
    HARNESS_UNSPECIFIED,
    HARNESS_LIST,
    HARNESS_MOUNT,
    HARNESS_PROBE,
    HARNESS_PAUSE,
    HARNESS_ENABLE,
    HARNESS_REMOVE,
    HARNESS_ASSIGN,
    HARNESS_CREATE_AGENT,
    HARNESS_RENAME_AGENT,
    HARNESS_GRANT,
    HARNESS_REVOKE,
    HARNESS_POLL,
    HARNESS_ACCESS,
  ];

  static final $core.List<HarnessAction?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 13);
  static HarnessAction? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const HarnessAction._(super.value, super.name);
}

class HarnessState extends $pb.ProtobufEnum {
  static const HarnessState HARNESS_UNKNOWN =
      HarnessState._(0, _omitEnumNames ? '' : 'HARNESS_UNKNOWN');
  static const HarnessState HARNESS_READY =
      HarnessState._(1, _omitEnumNames ? '' : 'HARNESS_READY');
  static const HarnessState HARNESS_PENDING =
      HarnessState._(2, _omitEnumNames ? '' : 'HARNESS_PENDING');
  static const HarnessState HARNESS_DENIED =
      HarnessState._(3, _omitEnumNames ? '' : 'HARNESS_DENIED');
  static const HarnessState HARNESS_STALE =
      HarnessState._(4, _omitEnumNames ? '' : 'HARNESS_STALE');
  static const HarnessState HARNESS_BUSY =
      HarnessState._(5, _omitEnumNames ? '' : 'HARNESS_BUSY');
  static const HarnessState HARNESS_EXPIRED =
      HarnessState._(6, _omitEnumNames ? '' : 'HARNESS_EXPIRED');
  static const HarnessState HARNESS_UNAVAILABLE =
      HarnessState._(7, _omitEnumNames ? '' : 'HARNESS_UNAVAILABLE');

  static const $core.List<HarnessState> values = <HarnessState>[
    HARNESS_UNKNOWN,
    HARNESS_READY,
    HARNESS_PENDING,
    HARNESS_DENIED,
    HARNESS_STALE,
    HARNESS_BUSY,
    HARNESS_EXPIRED,
    HARNESS_UNAVAILABLE,
  ];

  static final $core.List<HarnessState?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 7);
  static HarnessState? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const HarnessState._(super.value, super.name);
}

/// An inspection never selects a chat. The inspector names a device and
/// pins the fingerprint from the current account directory.
class InspectionAction extends $pb.ProtobufEnum {
  static const InspectionAction CHECK_HOST_STATUS =
      InspectionAction._(0, _omitEnumNames ? '' : 'CHECK_HOST_STATUS');
  static const InspectionAction REQUEST_HOST_STATUS =
      InspectionAction._(1, _omitEnumNames ? '' : 'REQUEST_HOST_STATUS');
  static const InspectionAction SHARE_HOST_STATUS =
      InspectionAction._(2, _omitEnumNames ? '' : 'SHARE_HOST_STATUS');
  static const InspectionAction STOP_SHARING_HOST_STATUS =
      InspectionAction._(3, _omitEnumNames ? '' : 'STOP_SHARING_HOST_STATUS');

  static const $core.List<InspectionAction> values = <InspectionAction>[
    CHECK_HOST_STATUS,
    REQUEST_HOST_STATUS,
    SHARE_HOST_STATUS,
    STOP_SHARING_HOST_STATUS,
  ];

  static final $core.List<InspectionAction?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 3);
  static InspectionAction? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const InspectionAction._(super.value, super.name);
}

class InspectionState extends $pb.ProtobufEnum {
  static const InspectionState INSPECTION_NONE =
      InspectionState._(0, _omitEnumNames ? '' : 'INSPECTION_NONE');
  static const InspectionState INSPECTION_PENDING =
      InspectionState._(1, _omitEnumNames ? '' : 'INSPECTION_PENDING');
  static const InspectionState INSPECTION_READY =
      InspectionState._(2, _omitEnumNames ? '' : 'INSPECTION_READY');
  static const InspectionState INSPECTION_DENIED =
      InspectionState._(3, _omitEnumNames ? '' : 'INSPECTION_DENIED');
  static const InspectionState INSPECTION_EXPIRED =
      InspectionState._(4, _omitEnumNames ? '' : 'INSPECTION_EXPIRED');

  static const $core.List<InspectionState> values = <InspectionState>[
    INSPECTION_NONE,
    INSPECTION_PENDING,
    INSPECTION_READY,
    INSPECTION_DENIED,
    INSPECTION_EXPIRED,
  ];

  static final $core.List<InspectionState?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 4);
  static InspectionState? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const InspectionState._(super.value, super.name);
}

class HostWork extends $pb.ProtobufEnum {
  static const HostWork WORK_IDLE =
      HostWork._(0, _omitEnumNames ? '' : 'WORK_IDLE');
  static const HostWork WORK_TASK =
      HostWork._(1, _omitEnumNames ? '' : 'WORK_TASK');
  static const HostWork WORK_CHAT =
      HostWork._(2, _omitEnumNames ? '' : 'WORK_CHAT');
  static const HostWork WORK_GROUP =
      HostWork._(3, _omitEnumNames ? '' : 'WORK_GROUP');
  static const HostWork WORK_COLLABORATION =
      HostWork._(4, _omitEnumNames ? '' : 'WORK_COLLABORATION');
  static const HostWork WORK_INSTALLING =
      HostWork._(5, _omitEnumNames ? '' : 'WORK_INSTALLING');

  static const $core.List<HostWork> values = <HostWork>[
    WORK_IDLE,
    WORK_TASK,
    WORK_CHAT,
    WORK_GROUP,
    WORK_COLLABORATION,
    WORK_INSTALLING,
  ];

  static final $core.List<HostWork?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 5);
  static HostWork? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const HostWork._(super.value, super.name);
}

/// Local account-scoped chat. No model keys, OAuth tokens, or filesystem
/// capabilities are accepted here. Thread ids are stable across name edits.
class ConversationAction extends $pb.ProtobufEnum {
  static const ConversationAction READ_CHAT =
      ConversationAction._(0, _omitEnumNames ? '' : 'READ_CHAT');
  static const ConversationAction UPDATE_CHAT_RESUME =
      ConversationAction._(180, _omitEnumNames ? '' : 'UPDATE_CHAT_RESUME');
  static const ConversationAction SAVE_AGENT =
      ConversationAction._(1, _omitEnumNames ? '' : 'SAVE_AGENT');
  static const ConversationAction SAVE_GROUP =
      ConversationAction._(2, _omitEnumNames ? '' : 'SAVE_GROUP');
  static const ConversationAction SAVE_DRAFT =
      ConversationAction._(3, _omitEnumNames ? '' : 'SAVE_DRAFT');
  static const ConversationAction SEND_CHAT =
      ConversationAction._(4, _omitEnumNames ? '' : 'SEND_CHAT');
  static const ConversationAction SAVE_PREFERENCES =
      ConversationAction._(5, _omitEnumNames ? '' : 'SAVE_PREFERENCES');
  static const ConversationAction CANCEL_REPLY =
      ConversationAction._(6, _omitEnumNames ? '' : 'CANCEL_REPLY');
  static const ConversationAction START_GOAL =
      ConversationAction._(7, _omitEnumNames ? '' : 'START_GOAL');
  static const ConversationAction STOP_GOAL =
      ConversationAction._(8, _omitEnumNames ? '' : 'STOP_GOAL');
  static const ConversationAction PREPARE_GOAL =
      ConversationAction._(9, _omitEnumNames ? '' : 'PREPARE_GOAL');
  static const ConversationAction APPROVE_GOAL =
      ConversationAction._(10, _omitEnumNames ? '' : 'APPROVE_GOAL');
  static const ConversationAction DISCARD_GOAL =
      ConversationAction._(11, _omitEnumNames ? '' : 'DISCARD_GOAL');
  static const ConversationAction FETCH_AGENT_SETTINGS =
      ConversationAction._(12, _omitEnumNames ? '' : 'FETCH_AGENT_SETTINGS');
  static const ConversationAction UPDATE_AGENT_SETTINGS =
      ConversationAction._(13, _omitEnumNames ? '' : 'UPDATE_AGENT_SETTINGS');
  static const ConversationAction REVISE_GOAL =
      ConversationAction._(14, _omitEnumNames ? '' : 'REVISE_GOAL');
  static const ConversationAction ACCEPT_GOAL =
      ConversationAction._(15, _omitEnumNames ? '' : 'ACCEPT_GOAL');
  static const ConversationAction ADJUST_GOAL =
      ConversationAction._(16, _omitEnumNames ? '' : 'ADJUST_GOAL');
  static const ConversationAction TRANSFER_GROUP =
      ConversationAction._(17, _omitEnumNames ? '' : 'TRANSFER_GROUP');
  static const ConversationAction SET_TASK_SYNC =
      ConversationAction._(18, _omitEnumNames ? '' : 'SET_TASK_SYNC');
  static const ConversationAction CHECK_TASK_COPIES =
      ConversationAction._(19, _omitEnumNames ? '' : 'CHECK_TASK_COPIES');
  static const ConversationAction DELETE_TASK_COPIES =
      ConversationAction._(20, _omitEnumNames ? '' : 'DELETE_TASK_COPIES');
  static const ConversationAction SOURCE_FACT =
      ConversationAction._(21, _omitEnumNames ? '' : 'SOURCE_FACT');
  static const ConversationAction SAVE_FACT =
      ConversationAction._(22, _omitEnumNames ? '' : 'SAVE_FACT');
  static const ConversationAction REMOVE_FACT =
      ConversationAction._(23, _omitEnumNames ? '' : 'REMOVE_FACT');
  static const ConversationAction SEARCH_CHAT =
      ConversationAction._(24, _omitEnumNames ? '' : 'SEARCH_CHAT');
  static const ConversationAction SET_GROUP_MEMO_ENABLED =
      ConversationAction._(25, _omitEnumNames ? '' : 'SET_GROUP_MEMO_ENABLED');
  static const ConversationAction SAVE_GROUP_MEMO_MAIN =
      ConversationAction._(26, _omitEnumNames ? '' : 'SAVE_GROUP_MEMO_MAIN');
  static const ConversationAction SAVE_GROUP_MEMO_WORK =
      ConversationAction._(27, _omitEnumNames ? '' : 'SAVE_GROUP_MEMO_WORK');
  static const ConversationAction READ_GROUP_MEMO_DOC =
      ConversationAction._(28, _omitEnumNames ? '' : 'READ_GROUP_MEMO_DOC');
  static const ConversationAction SAVE_AGENT_TOOL_POLICY =
      ConversationAction._(29, _omitEnumNames ? '' : 'SAVE_AGENT_TOOL_POLICY');
  static const ConversationAction SET_DEVICE_TOOL_PERMISSION =
      ConversationAction._(
          30, _omitEnumNames ? '' : 'SET_DEVICE_TOOL_PERMISSION');
  static const ConversationAction DECIDE_AGENT_TOOL =
      ConversationAction._(31, _omitEnumNames ? '' : 'DECIDE_AGENT_TOOL');
  static const ConversationAction SET_GROUP_MEMORY =
      ConversationAction._(140, _omitEnumNames ? '' : 'SET_GROUP_MEMORY');
  static const ConversationAction SEND_CITATION =
      ConversationAction._(141, _omitEnumNames ? '' : 'SEND_CITATION');

  static const $core.List<ConversationAction> values = <ConversationAction>[
    READ_CHAT,
    UPDATE_CHAT_RESUME,
    SAVE_AGENT,
    SAVE_GROUP,
    SAVE_DRAFT,
    SEND_CHAT,
    SAVE_PREFERENCES,
    CANCEL_REPLY,
    START_GOAL,
    STOP_GOAL,
    PREPARE_GOAL,
    APPROVE_GOAL,
    DISCARD_GOAL,
    FETCH_AGENT_SETTINGS,
    UPDATE_AGENT_SETTINGS,
    REVISE_GOAL,
    ACCEPT_GOAL,
    ADJUST_GOAL,
    TRANSFER_GROUP,
    SET_TASK_SYNC,
    CHECK_TASK_COPIES,
    DELETE_TASK_COPIES,
    SOURCE_FACT,
    SAVE_FACT,
    REMOVE_FACT,
    SEARCH_CHAT,
    SET_GROUP_MEMO_ENABLED,
    SAVE_GROUP_MEMO_MAIN,
    SAVE_GROUP_MEMO_WORK,
    READ_GROUP_MEMO_DOC,
    SAVE_AGENT_TOOL_POLICY,
    SET_DEVICE_TOOL_PERMISSION,
    DECIDE_AGENT_TOOL,
    SET_GROUP_MEMORY,
    SEND_CITATION,
  ];

  static final $core.Map<$core.int, ConversationAction> _byValue =
      $pb.ProtobufEnum.initByValue(values);
  static ConversationAction? valueOf($core.int value) => _byValue[value];

  const ConversationAction._(super.value, super.name);
}

class ChatBackend extends $pb.ProtobufEnum {
  static const ChatBackend DEVICE_DEFAULT =
      ChatBackend._(0, _omitEnumNames ? '' : 'DEVICE_DEFAULT');
  static const ChatBackend DEVICE_GGUF =
      ChatBackend._(1, _omitEnumNames ? '' : 'DEVICE_GGUF');
  static const ChatBackend DEVICE_API =
      ChatBackend._(2, _omitEnumNames ? '' : 'DEVICE_API');

  static const $core.List<ChatBackend> values = <ChatBackend>[
    DEVICE_DEFAULT,
    DEVICE_GGUF,
    DEVICE_API,
  ];

  static final $core.List<ChatBackend?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 2);
  static ChatBackend? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const ChatBackend._(super.value, super.name);
}

class AgentSettingsState extends $pb.ProtobufEnum {
  static const AgentSettingsState SETTINGS_PENDING =
      AgentSettingsState._(0, _omitEnumNames ? '' : 'SETTINGS_PENDING');
  static const AgentSettingsState SETTINGS_READ_ONLY =
      AgentSettingsState._(1, _omitEnumNames ? '' : 'SETTINGS_READ_ONLY');
  static const AgentSettingsState SETTINGS_EDITABLE =
      AgentSettingsState._(2, _omitEnumNames ? '' : 'SETTINGS_EDITABLE');
  static const AgentSettingsState SETTINGS_SAVED =
      AgentSettingsState._(3, _omitEnumNames ? '' : 'SETTINGS_SAVED');
  static const AgentSettingsState SETTINGS_CONFLICT =
      AgentSettingsState._(4, _omitEnumNames ? '' : 'SETTINGS_CONFLICT');
  static const AgentSettingsState SETTINGS_EXPIRED =
      AgentSettingsState._(5, _omitEnumNames ? '' : 'SETTINGS_EXPIRED');

  static const $core.List<AgentSettingsState> values = <AgentSettingsState>[
    SETTINGS_PENDING,
    SETTINGS_READ_ONLY,
    SETTINGS_EDITABLE,
    SETTINGS_SAVED,
    SETTINGS_CONFLICT,
    SETTINGS_EXPIRED,
  ];

  static final $core.List<AgentSettingsState?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 5);
  static AgentSettingsState? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const AgentSettingsState._(super.value, super.name);
}

class ChatState extends $pb.ProtobufEnum {
  static const ChatState POSTED =
      ChatState._(0, _omitEnumNames ? '' : 'POSTED');
  static const ChatState GENERATING =
      ChatState._(1, _omitEnumNames ? '' : 'GENERATING');
  static const ChatState REPLY_FAILED =
      ChatState._(2, _omitEnumNames ? '' : 'REPLY_FAILED');
  static const ChatState REPLY_STOPPED =
      ChatState._(3, _omitEnumNames ? '' : 'REPLY_STOPPED');
  static const ChatState REMOTE_PENDING =
      ChatState._(4, _omitEnumNames ? '' : 'REMOTE_PENDING');
  static const ChatState PUBLISHING =
      ChatState._(5, _omitEnumNames ? '' : 'PUBLISHING');

  static const $core.List<ChatState> values = <ChatState>[
    POSTED,
    GENERATING,
    REPLY_FAILED,
    REPLY_STOPPED,
    REMOTE_PENDING,
    PUBLISHING,
  ];

  static final $core.List<ChatState?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 5);
  static ChatState? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const ChatState._(super.value, super.name);
}

/// Local owner controls for confirmed facts from agent/<id> private messages.
/// They never travel in an account directory, delivery payload or chat draft.
class FactKind extends $pb.ProtobufEnum {
  static const FactKind FACT_NOTE =
      FactKind._(0, _omitEnumNames ? '' : 'FACT_NOTE');
  static const FactKind FACT_PREFERENCE =
      FactKind._(1, _omitEnumNames ? '' : 'FACT_PREFERENCE');
  static const FactKind FACT_DECISION =
      FactKind._(2, _omitEnumNames ? '' : 'FACT_DECISION');
  static const FactKind FACT_TODO =
      FactKind._(3, _omitEnumNames ? '' : 'FACT_TODO');

  static const $core.List<FactKind> values = <FactKind>[
    FACT_NOTE,
    FACT_PREFERENCE,
    FACT_DECISION,
    FACT_TODO,
  ];

  static final $core.List<FactKind?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 3);
  static FactKind? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const FactKind._(super.value, super.name);
}

class CitationState extends $pb.ProtobufEnum {
  static const CitationState NOT_CITED =
      CitationState._(0, _omitEnumNames ? '' : 'NOT_CITED');
  static const CitationState CITED_SNAPSHOT =
      CitationState._(1, _omitEnumNames ? '' : 'CITED_SNAPSHOT');
  static const CitationState CITED_CHANGED =
      CitationState._(2, _omitEnumNames ? '' : 'CITED_CHANGED');
  static const CitationState CITED_DELETED =
      CitationState._(3, _omitEnumNames ? '' : 'CITED_DELETED');

  static const $core.List<CitationState> values = <CitationState>[
    NOT_CITED,
    CITED_SNAPSHOT,
    CITED_CHANGED,
    CITED_DELETED,
  ];

  static final $core.List<CitationState?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 3);
  static CitationState? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const CitationState._(super.value, super.name);
}

class AgentToolMode extends $pb.ProtobufEnum {
  static const AgentToolMode AGENT_TOOL_MODE_UNSPECIFIED =
      AgentToolMode._(0, _omitEnumNames ? '' : 'AGENT_TOOL_MODE_UNSPECIFIED');
  static const AgentToolMode ASK =
      AgentToolMode._(1, _omitEnumNames ? '' : 'ASK');
  static const AgentToolMode AUTO =
      AgentToolMode._(2, _omitEnumNames ? '' : 'AUTO');
  static const AgentToolMode FULL =
      AgentToolMode._(3, _omitEnumNames ? '' : 'FULL');

  static const $core.List<AgentToolMode> values = <AgentToolMode>[
    AGENT_TOOL_MODE_UNSPECIFIED,
    ASK,
    AUTO,
    FULL,
  ];

  static final $core.List<AgentToolMode?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 3);
  static AgentToolMode? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const AgentToolMode._(super.value, super.name);
}

/// A group goal is one explicitly requested, bounded execution. Step order
/// is a DAG over a fixed membership, modified only by an explicit user decision.
class GoalState extends $pb.ProtobufEnum {
  static const GoalState GOAL_ACTIVE =
      GoalState._(0, _omitEnumNames ? '' : 'GOAL_ACTIVE');
  static const GoalState GOAL_SUCCEEDED =
      GoalState._(1, _omitEnumNames ? '' : 'GOAL_SUCCEEDED');
  static const GoalState GOAL_FAILED =
      GoalState._(2, _omitEnumNames ? '' : 'GOAL_FAILED');
  static const GoalState GOAL_STOPPED =
      GoalState._(3, _omitEnumNames ? '' : 'GOAL_STOPPED');

  static const $core.List<GoalState> values = <GoalState>[
    GOAL_ACTIVE,
    GOAL_SUCCEEDED,
    GOAL_FAILED,
    GOAL_STOPPED,
  ];

  static final $core.List<GoalState?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 3);
  static GoalState? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const GoalState._(super.value, super.name);
}

class GoalRole extends $pb.ProtobufEnum {
  static const GoalRole GOAL_PLAN =
      GoalRole._(0, _omitEnumNames ? '' : 'GOAL_PLAN');
  static const GoalRole GOAL_CONTRIBUTE =
      GoalRole._(1, _omitEnumNames ? '' : 'GOAL_CONTRIBUTE');
  static const GoalRole GOAL_SYNTHESIZE =
      GoalRole._(2, _omitEnumNames ? '' : 'GOAL_SYNTHESIZE');

  static const $core.List<GoalRole> values = <GoalRole>[
    GOAL_PLAN,
    GOAL_CONTRIBUTE,
    GOAL_SYNTHESIZE,
  ];

  static final $core.List<GoalRole?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 2);
  static GoalRole? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const GoalRole._(super.value, super.name);
}

class DispatchState extends $pb.ProtobufEnum {
  static const DispatchState DISPATCH_WAITING =
      DispatchState._(0, _omitEnumNames ? '' : 'DISPATCH_WAITING');
  static const DispatchState DISPATCH_RETURNED =
      DispatchState._(1, _omitEnumNames ? '' : 'DISPATCH_RETURNED');
  static const DispatchState DISPATCH_FAILED =
      DispatchState._(2, _omitEnumNames ? '' : 'DISPATCH_FAILED');
  static const DispatchState DISPATCH_TIMEOUT =
      DispatchState._(3, _omitEnumNames ? '' : 'DISPATCH_TIMEOUT');
  static const DispatchState DISPATCH_RETIRED =
      DispatchState._(4, _omitEnumNames ? '' : 'DISPATCH_RETIRED');

  static const $core.List<DispatchState> values = <DispatchState>[
    DISPATCH_WAITING,
    DISPATCH_RETURNED,
    DISPATCH_FAILED,
    DISPATCH_TIMEOUT,
    DISPATCH_RETIRED,
  ];

  static final $core.List<DispatchState?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 4);
  static DispatchState? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const DispatchState._(super.value, super.name);
}

/// Reported by the executing Host. Never infer a power event from a missed heartbeat.
class DeviceActivity extends $pb.ProtobufEnum {
  static const DeviceActivity ACTIVITY_UNKNOWN =
      DeviceActivity._(0, _omitEnumNames ? '' : 'ACTIVITY_UNKNOWN');
  static const DeviceActivity ACTIVITY_IDLE =
      DeviceActivity._(1, _omitEnumNames ? '' : 'ACTIVITY_IDLE');
  static const DeviceActivity ACTIVITY_BUSY =
      DeviceActivity._(2, _omitEnumNames ? '' : 'ACTIVITY_BUSY');
  static const DeviceActivity ACTIVITY_SUSPENDING =
      DeviceActivity._(3, _omitEnumNames ? '' : 'ACTIVITY_SUSPENDING');

  static const $core.List<DeviceActivity> values = <DeviceActivity>[
    ACTIVITY_UNKNOWN,
    ACTIVITY_IDLE,
    ACTIVITY_BUSY,
    ACTIVITY_SUSPENDING,
  ];

  static final $core.List<DeviceActivity?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 3);
  static DeviceActivity? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const DeviceActivity._(super.value, super.name);
}

/// OAuth stays in the platform's auth adapter. No credential, arbitrary URL,
/// model instruction, plaintext send or private key enters this channel.
/// Large roster / inbox rows use contiguous chunks under the 64 KiB IPC cap.
class LinkAction extends $pb.ProtobufEnum {
  static const LinkAction LINK_UNSPECIFIED =
      LinkAction._(0, _omitEnumNames ? '' : 'LINK_UNSPECIFIED');
  static const LinkAction LINK_OPEN =
      LinkAction._(1, _omitEnumNames ? '' : 'LINK_OPEN');
  static const LinkAction LINK_DIRECTORY =
      LinkAction._(2, _omitEnumNames ? '' : 'LINK_DIRECTORY');
  static const LinkAction LINK_RECEIVE =
      LinkAction._(3, _omitEnumNames ? '' : 'LINK_RECEIVE');
  static const LinkAction LINK_TICK =
      LinkAction._(4, _omitEnumNames ? '' : 'LINK_TICK');
  static const LinkAction LINK_SENT =
      LinkAction._(5, _omitEnumNames ? '' : 'LINK_SENT');
  static const LinkAction LINK_CLOSE =
      LinkAction._(6, _omitEnumNames ? '' : 'LINK_CLOSE');
  static const LinkAction LINK_DIRECTORY_PAUSED =
      LinkAction._(7, _omitEnumNames ? '' : 'LINK_DIRECTORY_PAUSED');
  static const LinkAction LINK_LIVE =
      LinkAction._(8, _omitEnumNames ? '' : 'LINK_LIVE');
  static const LinkAction LINK_POLL_LIVE =
      LinkAction._(9, _omitEnumNames ? '' : 'LINK_POLL_LIVE');
  static const LinkAction LINK_RESET_LIVE =
      LinkAction._(10, _omitEnumNames ? '' : 'LINK_RESET_LIVE');

  /// Foreground Apple adapter. DNS-SD names are hints only. The account
  /// controller owns pin validation, challenges, receipts and delivery IDs.
  static const LinkAction LINK_NEAR_MATCH =
      LinkAction._(160, _omitEnumNames ? '' : 'LINK_NEAR_MATCH');
  static const LinkAction LINK_NEAR_OPEN =
      LinkAction._(161, _omitEnumNames ? '' : 'LINK_NEAR_OPEN');
  static const LinkAction LINK_NEAR_FRAME =
      LinkAction._(162, _omitEnumNames ? '' : 'LINK_NEAR_FRAME');
  static const LinkAction LINK_NEAR_STOP =
      LinkAction._(163, _omitEnumNames ? '' : 'LINK_NEAR_STOP');

  static const $core.List<LinkAction> values = <LinkAction>[
    LINK_UNSPECIFIED,
    LINK_OPEN,
    LINK_DIRECTORY,
    LINK_RECEIVE,
    LINK_TICK,
    LINK_SENT,
    LINK_CLOSE,
    LINK_DIRECTORY_PAUSED,
    LINK_LIVE,
    LINK_POLL_LIVE,
    LINK_RESET_LIVE,
    LINK_NEAR_MATCH,
    LINK_NEAR_OPEN,
    LINK_NEAR_FRAME,
    LINK_NEAR_STOP,
  ];

  static final $core.Map<$core.int, LinkAction> _byValue =
      $pb.ProtobufEnum.initByValue(values);
  static LinkAction? valueOf($core.int value) => _byValue[value];

  const LinkAction._(super.value, super.name);
}

/// Only the execution device may issue one scoped local grant. An authenticated
/// account channel carries a closed action and a single-use snapshot token.
class ModelAction extends $pb.ProtobufEnum {
  static const ModelAction MODEL_NONE =
      ModelAction._(0, _omitEnumNames ? '' : 'MODEL_NONE');
  static const ModelAction MODEL_ACCESS =
      ModelAction._(1, _omitEnumNames ? '' : 'MODEL_ACCESS');
  static const ModelAction MODEL_ALLOW =
      ModelAction._(2, _omitEnumNames ? '' : 'MODEL_ALLOW');
  static const ModelAction MODEL_REVOKE =
      ModelAction._(3, _omitEnumNames ? '' : 'MODEL_REVOKE');
  static const ModelAction MODEL_POLL =
      ModelAction._(4, _omitEnumNames ? '' : 'MODEL_POLL');
  static const ModelAction MODEL_READ =
      ModelAction._(5, _omitEnumNames ? '' : 'MODEL_READ');
  static const ModelAction MODEL_INSTALL =
      ModelAction._(6, _omitEnumNames ? '' : 'MODEL_INSTALL');
  static const ModelAction MODEL_USE_LOCAL =
      ModelAction._(7, _omitEnumNames ? '' : 'MODEL_USE_LOCAL');
  static const ModelAction MODEL_USE_API =
      ModelAction._(8, _omitEnumNames ? '' : 'MODEL_USE_API');
  static const ModelAction MODEL_STOP =
      ModelAction._(9, _omitEnumNames ? '' : 'MODEL_STOP');

  static const $core.List<ModelAction> values = <ModelAction>[
    MODEL_NONE,
    MODEL_ACCESS,
    MODEL_ALLOW,
    MODEL_REVOKE,
    MODEL_POLL,
    MODEL_READ,
    MODEL_INSTALL,
    MODEL_USE_LOCAL,
    MODEL_USE_API,
    MODEL_STOP,
  ];

  static final $core.List<ModelAction?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 9);
  static ModelAction? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const ModelAction._(super.value, super.name);
}

class ModelState extends $pb.ProtobufEnum {
  static const ModelState MODEL_UNKNOWN =
      ModelState._(0, _omitEnumNames ? '' : 'MODEL_UNKNOWN');
  static const ModelState MODEL_PENDING =
      ModelState._(1, _omitEnumNames ? '' : 'MODEL_PENDING');
  static const ModelState MODEL_ALLOWED =
      ModelState._(2, _omitEnumNames ? '' : 'MODEL_ALLOWED');
  static const ModelState MODEL_DENIED =
      ModelState._(3, _omitEnumNames ? '' : 'MODEL_DENIED');
  static const ModelState MODEL_EXPIRED =
      ModelState._(4, _omitEnumNames ? '' : 'MODEL_EXPIRED');
  static const ModelState MODEL_CHANGED =
      ModelState._(5, _omitEnumNames ? '' : 'MODEL_CHANGED');
  static const ModelState MODEL_APPLIED =
      ModelState._(6, _omitEnumNames ? '' : 'MODEL_APPLIED');
  static const ModelState MODEL_FAILED =
      ModelState._(7, _omitEnumNames ? '' : 'MODEL_FAILED');

  static const $core.List<ModelState> values = <ModelState>[
    MODEL_UNKNOWN,
    MODEL_PENDING,
    MODEL_ALLOWED,
    MODEL_DENIED,
    MODEL_EXPIRED,
    MODEL_CHANGED,
    MODEL_APPLIED,
    MODEL_FAILED,
  ];

  static final $core.List<ModelState?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 7);
  static ModelState? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const ModelState._(super.value, super.name);
}

const $core.bool _omitEnumNames =
    $core.bool.fromEnvironment('protobuf.omit_enum_names');
