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
    {'1': 'ACCOUNT_BACKUP', '2': 220},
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
    {'1': 'SUBMIT_INPUT', '2': 14},
    {'1': 'RENAME_DEVICE', '2': 15},
    {'1': 'DISCOVER_DEVICES', '2': 16},
    {'1': 'END_DISCOVERY', '2': 17},
    {'1': 'MANAGE_HOSTS', '2': 18},
    {'1': 'CONVERSATION', '2': 19},
    {'1': 'ACCOUNT_LINK', '2': 20},
    {'1': 'INSPECT_HOST', '2': 21},
    {'1': 'INFERENCE_QUEUE', '2': 100},
    {'1': 'DEVICE_NAME', '2': 22},
    {'1': 'DEVICE_MODELS', '2': 240},
    {'1': 'DEVICE_ATTACHMENT', '2': 270},
    {'1': 'REVIEW_TOOL', '2': 260},
    {'1': 'MANAGE_HARNESSES', '2': 150},
  ],
};

/// Descriptor for `Operation`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List operationDescriptor = $convert.base64Decode(
    'CglPcGVyYXRpb24SCAoEU1lOQxAAEhMKDkFDQ09VTlRfQkFDS1VQENwBEg8KC1NBVkVfTUVNQk'
    'VSEAESEAoMSU1QT1JUX01PREVMEAISEgoORE9XTkxPQURfTU9ERUwQAxISCg5DQU5DRUxfSU5T'
    'VEFMTBAEEgkKBVNUQVJUEAUSCwoHQVBQUk9WRRAGEgsKB0RFQ0xJTkUQBxIKCgZSRVZJU0UQCB'
    'IKCgZBQ0NFUFQQCRIKCgZDQU5DRUwQChIJCgVSRVRSWRALEg0KCVNUT1BfSE9TVBAMEg0KCVNB'
    'VkVfVEVBTRANEhAKDFNVQk1JVF9JTlBVVBAOEhEKDVJFTkFNRV9ERVZJQ0UQDxIUChBESVNDT1'
    'ZFUl9ERVZJQ0VTEBASEQoNRU5EX0RJU0NPVkVSWRAREhAKDE1BTkFHRV9IT1NUUxASEhAKDENP'
    'TlZFUlNBVElPThATEhAKDEFDQ09VTlRfTElOSxAUEhAKDElOU1BFQ1RfSE9TVBAVEhMKD0lORk'
    'VSRU5DRV9RVUVVRRBkEg8KC0RFVklDRV9OQU1FEBYSEgoNREVWSUNFX01PREVMUxDwARIWChFE'
    'RVZJQ0VfQVRUQUNITUVOVBCOAhIQCgtSRVZJRVdfVE9PTBCEAhIVChBNQU5BR0VfSEFSTkVTU0'
    'VTEJYB');

@$core.Deprecated('Use archiveActionDescriptor instead')
const ArchiveAction$json = {
  '1': 'ArchiveAction',
  '2': [
    {'1': 'ARCHIVE_LIST', '2': 0},
    {'1': 'ARCHIVE_CREATE', '2': 1},
    {'1': 'ARCHIVE_RESTORE', '2': 2},
    {'1': 'ARCHIVE_READ', '2': 3},
    {'1': 'ARCHIVE_ROTATE', '2': 4},
  ],
};

/// Descriptor for `ArchiveAction`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List archiveActionDescriptor = $convert.base64Decode(
    'Cg1BcmNoaXZlQWN0aW9uEhAKDEFSQ0hJVkVfTElTVBAAEhIKDkFSQ0hJVkVfQ1JFQVRFEAESEw'
    'oPQVJDSElWRV9SRVNUT1JFEAISEAoMQVJDSElWRV9SRUFEEAMSEgoOQVJDSElWRV9ST1RBVEUQ'
    'BA==');

@$core.Deprecated('Use hostActionDescriptor instead')
const HostAction$json = {
  '1': 'HostAction',
  '2': [
    {'1': 'HOST_UNSPECIFIED', '2': 0},
    {'1': 'CREATE_INVITE', '2': 1},
    {'1': 'JOIN_SPACE', '2': 2},
    {'1': 'CONFIRM_HOST', '2': 3},
    {'1': 'CANCEL_PAIRING', '2': 4},
    {'1': 'REVOKE_HOST', '2': 5},
    {'1': 'PAUSE_LINKS', '2': 6},
    {'1': 'RESUME_LINKS', '2': 7},
    {'1': 'LEAVE_SPACE', '2': 8},
    {'1': 'UPDATE_ROUTE', '2': 9},
    {'1': 'COLLABORATE', '2': 10},
    {'1': 'RETRY_LINK', '2': 11},
    {'1': 'RETIRE_LOST_MANAGER', '2': 285},
    {'1': 'SET_RECOVERY_MANAGER', '2': 286},
    {'1': 'CLEAR_RECOVERY_MANAGER', '2': 287},
    {'1': 'RECOVER_MANAGEMENT', '2': 288},
  ],
};

/// Descriptor for `HostAction`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List hostActionDescriptor = $convert.base64Decode(
    'CgpIb3N0QWN0aW9uEhQKEEhPU1RfVU5TUEVDSUZJRUQQABIRCg1DUkVBVEVfSU5WSVRFEAESDg'
    'oKSk9JTl9TUEFDRRACEhAKDENPTkZJUk1fSE9TVBADEhIKDkNBTkNFTF9QQUlSSU5HEAQSDwoL'
    'UkVWT0tFX0hPU1QQBRIPCgtQQVVTRV9MSU5LUxAGEhAKDFJFU1VNRV9MSU5LUxAHEg8KC0xFQV'
    'ZFX1NQQUNFEAgSEAoMVVBEQVRFX1JPVVRFEAkSDwoLQ09MTEFCT1JBVEUQChIOCgpSRVRSWV9M'
    'SU5LEAsSGAoTUkVUSVJFX0xPU1RfTUFOQUdFUhCdAhIZChRTRVRfUkVDT1ZFUllfTUFOQUdFUh'
    'CeAhIbChZDTEVBUl9SRUNPVkVSWV9NQU5BR0VSEJ8CEhcKElJFQ09WRVJfTUFOQUdFTUVOVBCg'
    'Ag==');

@$core.Deprecated('Use hostRoleDescriptor instead')
const HostRole$json = {
  '1': 'HostRole',
  '2': [
    {'1': 'STANDALONE', '2': 0},
    {'1': 'MANAGER', '2': 1},
    {'1': 'PARTICIPANT', '2': 2},
    {'1': 'JOINING', '2': 3},
  ],
};

/// Descriptor for `HostRole`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List hostRoleDescriptor = $convert.base64Decode(
    'CghIb3N0Um9sZRIOCgpTVEFOREFMT05FEAASCwoHTUFOQUdFUhABEg8KC1BBUlRJQ0lQQU5UEA'
    'ISCwoHSk9JTklORxAD');

@$core.Deprecated('Use hostLinkIssueDescriptor instead')
const HostLinkIssue$json = {
  '1': 'HostLinkIssue',
  '2': [
    {'1': 'NO_LINK_ISSUE', '2': 0},
    {'1': 'LINK_OFFLINE', '2': 1},
    {'1': 'LINK_SLEEPING', '2': 2},
    {'1': 'LINK_UDP_DENIED', '2': 3},
    {'1': 'LINK_PUNCH_TIMEOUT', '2': 4},
    {'1': 'LINK_IDENTITY', '2': 5},
    {'1': 'LINK_TIMEOUT', '2': 6},
    {'1': 'LINK_NO_ROUTE', '2': 7},
  ],
};

/// Descriptor for `HostLinkIssue`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List hostLinkIssueDescriptor = $convert.base64Decode(
    'Cg1Ib3N0TGlua0lzc3VlEhEKDU5PX0xJTktfSVNTVUUQABIQCgxMSU5LX09GRkxJTkUQARIRCg'
    '1MSU5LX1NMRUVQSU5HEAISEwoPTElOS19VRFBfREVOSUVEEAMSFgoSTElOS19QVU5DSF9USU1F'
    'T1VUEAQSEQoNTElOS19JREVOVElUWRAFEhAKDExJTktfVElNRU9VVBAGEhEKDUxJTktfTk9fUk'
    '9VVEUQBw==');

@$core.Deprecated('Use collaborationActionDescriptor instead')
const CollaborationAction$json = {
  '1': 'CollaborationAction',
  '2': [
    {'1': 'NO_ACTION', '2': 0},
    {'1': 'PUBLISH_AGENT', '2': 1},
    {'1': 'HIDE_AGENT', '2': 2},
    {'1': 'SEND_NOTE', '2': 3},
    {'1': 'REQUEST_WORK', '2': 4},
    {'1': 'ALLOW_RUN', '2': 5},
    {'1': 'REFUSE_WORK', '2': 6},
    {'1': 'SHARE_RESULT', '2': 7},
    {'1': 'WITHDRAW', '2': 8},
    {'1': 'READ_DELIVERY', '2': 9},
  ],
};

/// Descriptor for `CollaborationAction`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List collaborationActionDescriptor = $convert.base64Decode(
    'ChNDb2xsYWJvcmF0aW9uQWN0aW9uEg0KCU5PX0FDVElPThAAEhEKDVBVQkxJU0hfQUdFTlQQAR'
    'IOCgpISURFX0FHRU5UEAISDQoJU0VORF9OT1RFEAMSEAoMUkVRVUVTVF9XT1JLEAQSDQoJQUxM'
    'T1dfUlVOEAUSDwoLUkVGVVNFX1dPUksQBhIQCgxTSEFSRV9SRVNVTFQQBxIMCghXSVRIRFJBVx'
    'AIEhEKDVJFQURfREVMSVZFUlkQCQ==');

@$core.Deprecated('Use deliveryPhaseDescriptor instead')
const DeliveryPhase$json = {
  '1': 'DeliveryPhase',
  '2': [
    {'1': 'QUEUED', '2': 0},
    {'1': 'DELIVERED', '2': 1},
    {'1': 'AWAITING_APPROVAL', '2': 2},
    {'1': 'AUTHORIZED', '2': 3},
    {'1': 'EXECUTING', '2': 4},
    {'1': 'PRIVATE_DRAFT', '2': 5},
    {'1': 'SHARED', '2': 6},
    {'1': 'REFUSED', '2': 7},
    {'1': 'WITHDRAWING', '2': 8},
    {'1': 'WITHDRAWN', '2': 9},
    {'1': 'RUN_FAILED', '2': 10},
    {'1': 'EXPIRED', '2': 11},
    {'1': 'INVALIDATED', '2': 12},
  ],
};

/// Descriptor for `DeliveryPhase`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List deliveryPhaseDescriptor = $convert.base64Decode(
    'Cg1EZWxpdmVyeVBoYXNlEgoKBlFVRVVFRBAAEg0KCURFTElWRVJFRBABEhUKEUFXQUlUSU5HX0'
    'FQUFJPVkFMEAISDgoKQVVUSE9SSVpFRBADEg0KCUVYRUNVVElORxAEEhEKDVBSSVZBVEVfRFJB'
    'RlQQBRIKCgZTSEFSRUQQBhILCgdSRUZVU0VEEAcSDwoLV0lUSERSQVdJTkcQCBINCglXSVRIRF'
    'JBV04QCRIOCgpSVU5fRkFJTEVEEAoSCwoHRVhQSVJFRBALEg8KC0lOVkFMSURBVEVEEAw=');

@$core.Deprecated('Use stepDescriptor instead')
const Step$json = {
  '1': 'Step',
  '2': [
    {'1': 'IDLE', '2': 0},
    {'1': 'COLLECT', '2': 1},
    {'1': 'QUESTION', '2': 2},
    {'1': 'ANSWER', '2': 3},
    {'1': 'WRITE', '2': 4},
    {'1': 'DESIGN', '2': 5},
  ],
};

/// Descriptor for `Step`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List stepDescriptor = $convert.base64Decode(
    'CgRTdGVwEggKBElETEUQABILCgdDT0xMRUNUEAESDAoIUVVFU1RJT04QAhIKCgZBTlNXRVIQAx'
    'IJCgVXUklURRAEEgoKBkRFU0lHThAF');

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
    {'1': 'NEEDS_INPUT', '2': 7},
  ],
};

/// Descriptor for `Stage`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List stageDescriptor = $convert.base64Decode(
    'CgVTdGFnZRILCgdXQUlUSU5HEAASCwoHUlVOTklORxABEgoKBlJFVklFVxACEgwKCEFDQ0VQVE'
    'VEEAMSDAoIREVDTElORUQQBBINCglDQU5DRUxMRUQQBRIPCgtJTlRFUlJVUFRFRBAGEg8KC05F'
    'RURTX0lOUFVUEAc=');

@$core.Deprecated('Use sessionEventKindDescriptor instead')
const SessionEventKind$json = {
  '1': 'SessionEventKind',
  '2': [
    {'1': 'IMPORTED', '2': 0},
    {'1': 'STARTED', '2': 1},
    {'1': 'INVOKED', '2': 2},
    {'1': 'ASKED', '2': 3},
    {'1': 'ANSWERED', '2': 4},
    {'1': 'GRANT_REQUESTED', '2': 5},
    {'1': 'GRANT_ALLOWED', '2': 6},
    {'1': 'GRANT_DENIED', '2': 7},
    {'1': 'DRAFT_SAVED', '2': 8},
    {'1': 'REVISION_REQUESTED', '2': 9},
    {'1': 'FINISHED', '2': 10},
    {'1': 'STOPPED', '2': 11},
    {'1': 'FAILED', '2': 12},
    {'1': 'RESUMED', '2': 13},
    {'1': 'COMPACTED', '2': 14},
    {'1': 'UNCHANGED', '2': 15},
  ],
};

/// Descriptor for `SessionEventKind`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List sessionEventKindDescriptor = $convert.base64Decode(
    'ChBTZXNzaW9uRXZlbnRLaW5kEgwKCElNUE9SVEVEEAASCwoHU1RBUlRFRBABEgsKB0lOVk9LRU'
    'QQAhIJCgVBU0tFRBADEgwKCEFOU1dFUkVEEAQSEwoPR1JBTlRfUkVRVUVTVEVEEAUSEQoNR1JB'
    'TlRfQUxMT1dFRBAGEhAKDEdSQU5UX0RFTklFRBAHEg8KC0RSQUZUX1NBVkVEEAgSFgoSUkVWSV'
    'NJT05fUkVRVUVTVEVEEAkSDAoIRklOSVNIRUQQChILCgdTVE9QUEVEEAsSCgoGRkFJTEVEEAwS'
    'CwoHUkVTVU1FRBANEg0KCUNPTVBBQ1RFRBAOEg0KCVVOQ0hBTkdFRBAP');

@$core.Deprecated('Use toolKindDescriptor instead')
const ToolKind$json = {
  '1': 'ToolKind',
  '2': [
    {'1': 'UNKNOWN_TOOL', '2': 0},
    {'1': 'CALCULATE', '2': 1},
    {'1': 'FIND_IN_DOCUMENT', '2': 2},
    {'1': 'READ_LINES', '2': 3},
  ],
};

/// Descriptor for `ToolKind`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List toolKindDescriptor = $convert.base64Decode(
    'CghUb29sS2luZBIQCgxVTktOT1dOX1RPT0wQABINCglDQUxDVUxBVEUQARIUChBGSU5EX0lOX0'
    'RPQ1VNRU5UEAISDgoKUkVBRF9MSU5FUxAD');

@$core.Deprecated('Use toolOutcomeDescriptor instead')
const ToolOutcome$json = {
  '1': 'ToolOutcome',
  '2': [
    {'1': 'TOOL_UNSPECIFIED', '2': 0},
    {'1': 'TOOL_SUCCEEDED', '2': 1},
    {'1': 'TOOL_INVALID', '2': 2},
    {'1': 'TOOL_DENIED', '2': 3},
    {'1': 'TOOL_OUT_OF_RANGE', '2': 4},
    {'1': 'TOOL_TIMED_OUT', '2': 5},
    {'1': 'TOOL_CANCELLED', '2': 6},
    {'1': 'TOOL_BUDGET', '2': 7},
  ],
};

/// Descriptor for `ToolOutcome`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List toolOutcomeDescriptor = $convert.base64Decode(
    'CgtUb29sT3V0Y29tZRIUChBUT09MX1VOU1BFQ0lGSUVEEAASEgoOVE9PTF9TVUNDRUVERUQQAR'
    'IQCgxUT09MX0lOVkFMSUQQAhIPCgtUT09MX0RFTklFRBADEhUKEVRPT0xfT1VUX09GX1JBTkdF'
    'EAQSEgoOVE9PTF9USU1FRF9PVVQQBRISCg5UT09MX0NBTkNFTExFRBAGEg8KC1RPT0xfQlVER0'
    'VUEAc=');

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

@$core.Deprecated('Use attachmentActionDescriptor instead')
const AttachmentAction$json = {
  '1': 'AttachmentAction',
  '2': [
    {'1': 'ATTACHMENT_UNSPECIFIED', '2': 0},
    {'1': 'ATTACHMENT_OFFER', '2': 1},
    {'1': 'ATTACHMENT_OUTBOX', '2': 2},
    {'1': 'ATTACHMENT_WITHDRAW', '2': 3},
    {'1': 'ATTACHMENT_LIST', '2': 4},
    {'1': 'ATTACHMENT_OPEN', '2': 5},
    {'1': 'ATTACHMENT_POLL', '2': 6},
    {'1': 'ATTACHMENT_CANCEL', '2': 7},
  ],
};

/// Descriptor for `AttachmentAction`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List attachmentActionDescriptor = $convert.base64Decode(
    'ChBBdHRhY2htZW50QWN0aW9uEhoKFkFUVEFDSE1FTlRfVU5TUEVDSUZJRUQQABIUChBBVFRBQ0'
    'hNRU5UX09GRkVSEAESFQoRQVRUQUNITUVOVF9PVVRCT1gQAhIXChNBVFRBQ0hNRU5UX1dJVEhE'
    'UkFXEAMSEwoPQVRUQUNITUVOVF9MSVNUEAQSEwoPQVRUQUNITUVOVF9PUEVOEAUSEwoPQVRUQU'
    'NITUVOVF9QT0xMEAYSFQoRQVRUQUNITUVOVF9DQU5DRUwQBw==');

@$core.Deprecated('Use attachmentStateDescriptor instead')
const AttachmentState$json = {
  '1': 'AttachmentState',
  '2': [
    {'1': 'ATTACHMENT_UNSET', '2': 0},
    {'1': 'ATTACHMENT_PENDING', '2': 1},
    {'1': 'ATTACHMENT_READY', '2': 2},
    {'1': 'ATTACHMENT_DENIED', '2': 3},
    {'1': 'ATTACHMENT_EXPIRED', '2': 4},
    {'1': 'ATTACHMENT_OFFLINE', '2': 5},
  ],
};

/// Descriptor for `AttachmentState`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List attachmentStateDescriptor = $convert.base64Decode(
    'Cg9BdHRhY2htZW50U3RhdGUSFAoQQVRUQUNITUVOVF9VTlNFVBAAEhYKEkFUVEFDSE1FTlRfUE'
    'VORElORxABEhQKEEFUVEFDSE1FTlRfUkVBRFkQAhIVChFBVFRBQ0hNRU5UX0RFTklFRBADEhYK'
    'EkFUVEFDSE1FTlRfRVhQSVJFRBAEEhYKEkFUVEFDSE1FTlRfT0ZGTElORRAF');

@$core.Deprecated('Use accessActionDescriptor instead')
const AccessAction$json = {
  '1': 'AccessAction',
  '2': [
    {'1': 'ACCESS_UNKNOWN', '2': 0},
    {'1': 'ACCESS_LIST', '2': 1},
    {'1': 'ACCESS_PREPARE', '2': 2},
    {'1': 'ACCESS_ALLOW', '2': 3},
    {'1': 'ACCESS_REFUSE', '2': 4},
    {'1': 'ACCESS_CANCEL', '2': 5},
    {'1': 'ACCESS_REVOKE', '2': 6},
    {'1': 'ACCESS_REVEAL', '2': 7},
    {'1': 'ACCESS_ACKNOWLEDGE', '2': 8},
  ],
};

/// Descriptor for `AccessAction`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List accessActionDescriptor = $convert.base64Decode(
    'CgxBY2Nlc3NBY3Rpb24SEgoOQUNDRVNTX1VOS05PV04QABIPCgtBQ0NFU1NfTElTVBABEhIKDk'
    'FDQ0VTU19QUkVQQVJFEAISEAoMQUNDRVNTX0FMTE9XEAMSEQoNQUNDRVNTX1JFRlVTRRAEEhEK'
    'DUFDQ0VTU19DQU5DRUwQBRIRCg1BQ0NFU1NfUkVWT0tFEAYSEQoNQUNDRVNTX1JFVkVBTBAHEh'
    'YKEkFDQ0VTU19BQ0tOT1dMRURHRRAI');

@$core.Deprecated('Use accessKindDescriptor instead')
const AccessKind$json = {
  '1': 'AccessKind',
  '2': [
    {'1': 'ACCESS_UNSPECIFIED', '2': 0},
    {'1': 'ACCESS_READ', '2': 1},
    {'1': 'ACCESS_WRITE', '2': 2},
    {'1': 'ACCESS_REMOVE', '2': 3},
    {'1': 'ACCESS_COUNT', '2': 4},
    {'1': 'ACCESS_SORT', '2': 5},
    {'1': 'ACCESS_WEB', '2': 6},
  ],
};

/// Descriptor for `AccessKind`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List accessKindDescriptor = $convert.base64Decode(
    'CgpBY2Nlc3NLaW5kEhYKEkFDQ0VTU19VTlNQRUNJRklFRBAAEg8KC0FDQ0VTU19SRUFEEAESEA'
    'oMQUNDRVNTX1dSSVRFEAISEQoNQUNDRVNTX1JFTU9WRRADEhAKDEFDQ0VTU19DT1VOVBAEEg8K'
    'C0FDQ0VTU19TT1JUEAUSDgoKQUNDRVNTX1dFQhAG');

@$core.Deprecated('Use accessPhaseDescriptor instead')
const AccessPhase$json = {
  '1': 'AccessPhase',
  '2': [
    {'1': 'ACCESS_UNSET', '2': 0},
    {'1': 'ACCESS_PENDING', '2': 1},
    {'1': 'ACCESS_RUNNING', '2': 2},
    {'1': 'ACCESS_READY', '2': 3},
    {'1': 'ACCESS_REFUSED', '2': 4},
    {'1': 'ACCESS_CANCELLED', '2': 5},
    {'1': 'ACCESS_REVOKED', '2': 6},
    {'1': 'ACCESS_EXPIRED', '2': 7},
    {'1': 'ACCESS_FAILED', '2': 8},
    {'1': 'ACCESS_INTERRUPTED', '2': 9},
    {'1': 'ACCESS_RECONCILED', '2': 10},
    {'1': 'ACCESS_CONSUMED', '2': 11},
  ],
};

/// Descriptor for `AccessPhase`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List accessPhaseDescriptor = $convert.base64Decode(
    'CgtBY2Nlc3NQaGFzZRIQCgxBQ0NFU1NfVU5TRVQQABISCg5BQ0NFU1NfUEVORElORxABEhIKDk'
    'FDQ0VTU19SVU5OSU5HEAISEAoMQUNDRVNTX1JFQURZEAMSEgoOQUNDRVNTX1JFRlVTRUQQBBIU'
    'ChBBQ0NFU1NfQ0FOQ0VMTEVEEAUSEgoOQUNDRVNTX1JFVk9LRUQQBhISCg5BQ0NFU1NfRVhQSV'
    'JFRBAHEhEKDUFDQ0VTU19GQUlMRUQQCBIWChJBQ0NFU1NfSU5URVJSVVBURUQQCRIVChFBQ0NF'
    'U1NfUkVDT05DSUxFRBAKEhMKD0FDQ0VTU19DT05TVU1FRBAL');

@$core.Deprecated('Use deviceNameActionDescriptor instead')
const DeviceNameAction$json = {
  '1': 'DeviceNameAction',
  '2': [
    {'1': 'CHECK_DEVICE_NAME', '2': 0},
    {'1': 'REQUEST_DEVICE_NAME', '2': 1},
    {'1': 'SET_DEVICE_NAME', '2': 2},
  ],
};

/// Descriptor for `DeviceNameAction`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List deviceNameActionDescriptor = $convert.base64Decode(
    'ChBEZXZpY2VOYW1lQWN0aW9uEhUKEUNIRUNLX0RFVklDRV9OQU1FEAASFwoTUkVRVUVTVF9ERV'
    'ZJQ0VfTkFNRRABEhMKD1NFVF9ERVZJQ0VfTkFNRRAC');

@$core.Deprecated('Use deviceNameStateDescriptor instead')
const DeviceNameState$json = {
  '1': 'DeviceNameState',
  '2': [
    {'1': 'NAME_UNKNOWN', '2': 0},
    {'1': 'NAME_PENDING', '2': 1},
    {'1': 'NAME_READY', '2': 2},
    {'1': 'NAME_CONFLICT', '2': 3},
    {'1': 'NAME_UNAVAILABLE', '2': 4},
    {'1': 'NAME_EXPIRED', '2': 5},
  ],
};

/// Descriptor for `DeviceNameState`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List deviceNameStateDescriptor = $convert.base64Decode(
    'Cg9EZXZpY2VOYW1lU3RhdGUSEAoMTkFNRV9VTktOT1dOEAASEAoMTkFNRV9QRU5ESU5HEAESDg'
    'oKTkFNRV9SRUFEWRACEhEKDU5BTUVfQ09ORkxJQ1QQAxIUChBOQU1FX1VOQVZBSUxBQkxFEAQS'
    'EAoMTkFNRV9FWFBJUkVEEAU=');

@$core.Deprecated('Use harnessActionDescriptor instead')
const HarnessAction$json = {
  '1': 'HarnessAction',
  '2': [
    {'1': 'HARNESS_UNSPECIFIED', '2': 0},
    {'1': 'HARNESS_LIST', '2': 1},
    {'1': 'HARNESS_MOUNT', '2': 2},
    {'1': 'HARNESS_PROBE', '2': 3},
    {'1': 'HARNESS_PAUSE', '2': 4},
    {'1': 'HARNESS_ENABLE', '2': 5},
    {'1': 'HARNESS_REMOVE', '2': 6},
    {'1': 'HARNESS_ASSIGN', '2': 7},
    {'1': 'HARNESS_CREATE_AGENT', '2': 8},
    {'1': 'HARNESS_RENAME_AGENT', '2': 9},
    {'1': 'HARNESS_GRANT', '2': 10},
    {'1': 'HARNESS_REVOKE', '2': 11},
    {'1': 'HARNESS_POLL', '2': 12},
    {'1': 'HARNESS_ACCESS', '2': 13},
  ],
};

/// Descriptor for `HarnessAction`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List harnessActionDescriptor = $convert.base64Decode(
    'Cg1IYXJuZXNzQWN0aW9uEhcKE0hBUk5FU1NfVU5TUEVDSUZJRUQQABIQCgxIQVJORVNTX0xJU1'
    'QQARIRCg1IQVJORVNTX01PVU5UEAISEQoNSEFSTkVTU19QUk9CRRADEhEKDUhBUk5FU1NfUEFV'
    'U0UQBBISCg5IQVJORVNTX0VOQUJMRRAFEhIKDkhBUk5FU1NfUkVNT1ZFEAYSEgoOSEFSTkVTU1'
    '9BU1NJR04QBxIYChRIQVJORVNTX0NSRUFURV9BR0VOVBAIEhgKFEhBUk5FU1NfUkVOQU1FX0FH'
    'RU5UEAkSEQoNSEFSTkVTU19HUkFOVBAKEhIKDkhBUk5FU1NfUkVWT0tFEAsSEAoMSEFSTkVTU1'
    '9QT0xMEAwSEgoOSEFSTkVTU19BQ0NFU1MQDQ==');

@$core.Deprecated('Use harnessStateDescriptor instead')
const HarnessState$json = {
  '1': 'HarnessState',
  '2': [
    {'1': 'HARNESS_UNKNOWN', '2': 0},
    {'1': 'HARNESS_READY', '2': 1},
    {'1': 'HARNESS_PENDING', '2': 2},
    {'1': 'HARNESS_DENIED', '2': 3},
    {'1': 'HARNESS_STALE', '2': 4},
    {'1': 'HARNESS_BUSY', '2': 5},
    {'1': 'HARNESS_EXPIRED', '2': 6},
    {'1': 'HARNESS_UNAVAILABLE', '2': 7},
  ],
};

/// Descriptor for `HarnessState`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List harnessStateDescriptor = $convert.base64Decode(
    'CgxIYXJuZXNzU3RhdGUSEwoPSEFSTkVTU19VTktOT1dOEAASEQoNSEFSTkVTU19SRUFEWRABEh'
    'MKD0hBUk5FU1NfUEVORElORxACEhIKDkhBUk5FU1NfREVOSUVEEAMSEQoNSEFSTkVTU19TVEFM'
    'RRAEEhAKDEhBUk5FU1NfQlVTWRAFEhMKD0hBUk5FU1NfRVhQSVJFRBAGEhcKE0hBUk5FU1NfVU'
    '5BVkFJTEFCTEUQBw==');

@$core.Deprecated('Use inspectionActionDescriptor instead')
const InspectionAction$json = {
  '1': 'InspectionAction',
  '2': [
    {'1': 'CHECK_HOST_STATUS', '2': 0},
    {'1': 'REQUEST_HOST_STATUS', '2': 1},
    {'1': 'SHARE_HOST_STATUS', '2': 2},
    {'1': 'STOP_SHARING_HOST_STATUS', '2': 3},
  ],
};

/// Descriptor for `InspectionAction`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List inspectionActionDescriptor = $convert.base64Decode(
    'ChBJbnNwZWN0aW9uQWN0aW9uEhUKEUNIRUNLX0hPU1RfU1RBVFVTEAASFwoTUkVRVUVTVF9IT1'
    'NUX1NUQVRVUxABEhUKEVNIQVJFX0hPU1RfU1RBVFVTEAISHAoYU1RPUF9TSEFSSU5HX0hPU1Rf'
    'U1RBVFVTEAM=');

@$core.Deprecated('Use inspectionStateDescriptor instead')
const InspectionState$json = {
  '1': 'InspectionState',
  '2': [
    {'1': 'INSPECTION_NONE', '2': 0},
    {'1': 'INSPECTION_PENDING', '2': 1},
    {'1': 'INSPECTION_READY', '2': 2},
    {'1': 'INSPECTION_DENIED', '2': 3},
    {'1': 'INSPECTION_EXPIRED', '2': 4},
  ],
};

/// Descriptor for `InspectionState`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List inspectionStateDescriptor = $convert.base64Decode(
    'Cg9JbnNwZWN0aW9uU3RhdGUSEwoPSU5TUEVDVElPTl9OT05FEAASFgoSSU5TUEVDVElPTl9QRU'
    '5ESU5HEAESFAoQSU5TUEVDVElPTl9SRUFEWRACEhUKEUlOU1BFQ1RJT05fREVOSUVEEAMSFgoS'
    'SU5TUEVDVElPTl9FWFBJUkVEEAQ=');

@$core.Deprecated('Use hostWorkDescriptor instead')
const HostWork$json = {
  '1': 'HostWork',
  '2': [
    {'1': 'WORK_IDLE', '2': 0},
    {'1': 'WORK_TASK', '2': 1},
    {'1': 'WORK_CHAT', '2': 2},
    {'1': 'WORK_GROUP', '2': 3},
    {'1': 'WORK_COLLABORATION', '2': 4},
    {'1': 'WORK_INSTALLING', '2': 5},
  ],
};

/// Descriptor for `HostWork`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List hostWorkDescriptor = $convert.base64Decode(
    'CghIb3N0V29yaxINCglXT1JLX0lETEUQABINCglXT1JLX1RBU0sQARINCglXT1JLX0NIQVQQAh'
    'IOCgpXT1JLX0dST1VQEAMSFgoSV09SS19DT0xMQUJPUkFUSU9OEAQSEwoPV09SS19JTlNUQUxM'
    'SU5HEAU=');

@$core.Deprecated('Use conversationActionDescriptor instead')
const ConversationAction$json = {
  '1': 'ConversationAction',
  '2': [
    {'1': 'READ_CHAT', '2': 0},
    {'1': 'UPDATE_CHAT_RESUME', '2': 180},
    {'1': 'SAVE_AGENT', '2': 1},
    {'1': 'SAVE_GROUP', '2': 2},
    {'1': 'SAVE_DRAFT', '2': 3},
    {'1': 'SEND_CHAT', '2': 4},
    {'1': 'SAVE_PREFERENCES', '2': 5},
    {'1': 'CANCEL_REPLY', '2': 6},
    {'1': 'START_GOAL', '2': 7},
    {'1': 'STOP_GOAL', '2': 8},
    {'1': 'PREPARE_GOAL', '2': 9},
    {'1': 'APPROVE_GOAL', '2': 10},
    {'1': 'DISCARD_GOAL', '2': 11},
    {'1': 'FETCH_AGENT_SETTINGS', '2': 12},
    {'1': 'UPDATE_AGENT_SETTINGS', '2': 13},
    {'1': 'REVISE_GOAL', '2': 14},
    {'1': 'ACCEPT_GOAL', '2': 15},
    {'1': 'ADJUST_GOAL', '2': 16},
    {'1': 'TRANSFER_GROUP', '2': 17},
    {'1': 'SET_TASK_SYNC', '2': 18},
    {'1': 'CHECK_TASK_COPIES', '2': 19},
    {'1': 'DELETE_TASK_COPIES', '2': 20},
    {'1': 'SOURCE_FACT', '2': 21},
    {'1': 'SAVE_FACT', '2': 22},
    {'1': 'REMOVE_FACT', '2': 23},
    {'1': 'SEARCH_CHAT', '2': 24},
    {'1': 'SET_GROUP_MEMO_ENABLED', '2': 25},
    {'1': 'SAVE_GROUP_MEMO_MAIN', '2': 26},
    {'1': 'SAVE_GROUP_MEMO_WORK', '2': 27},
    {'1': 'READ_GROUP_MEMO_DOC', '2': 28},
    {'1': 'SAVE_AGENT_TOOL_POLICY', '2': 29},
    {'1': 'SET_DEVICE_TOOL_PERMISSION', '2': 30},
    {'1': 'DECIDE_AGENT_TOOL', '2': 31},
    {'1': 'SET_GROUP_MEMORY', '2': 140},
    {'1': 'SEND_CITATION', '2': 141},
  ],
};

/// Descriptor for `ConversationAction`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List conversationActionDescriptor = $convert.base64Decode(
    'ChJDb252ZXJzYXRpb25BY3Rpb24SDQoJUkVBRF9DSEFUEAASFwoSVVBEQVRFX0NIQVRfUkVTVU'
    '1FELQBEg4KClNBVkVfQUdFTlQQARIOCgpTQVZFX0dST1VQEAISDgoKU0FWRV9EUkFGVBADEg0K'
    'CVNFTkRfQ0hBVBAEEhQKEFNBVkVfUFJFRkVSRU5DRVMQBRIQCgxDQU5DRUxfUkVQTFkQBhIOCg'
    'pTVEFSVF9HT0FMEAcSDQoJU1RPUF9HT0FMEAgSEAoMUFJFUEFSRV9HT0FMEAkSEAoMQVBQUk9W'
    'RV9HT0FMEAoSEAoMRElTQ0FSRF9HT0FMEAsSGAoURkVUQ0hfQUdFTlRfU0VUVElOR1MQDBIZCh'
    'VVUERBVEVfQUdFTlRfU0VUVElOR1MQDRIPCgtSRVZJU0VfR09BTBAOEg8KC0FDQ0VQVF9HT0FM'
    'EA8SDwoLQURKVVNUX0dPQUwQEBISCg5UUkFOU0ZFUl9HUk9VUBAREhEKDVNFVF9UQVNLX1NZTk'
    'MQEhIVChFDSEVDS19UQVNLX0NPUElFUxATEhYKEkRFTEVURV9UQVNLX0NPUElFUxAUEg8KC1NP'
    'VVJDRV9GQUNUEBUSDQoJU0FWRV9GQUNUEBYSDwoLUkVNT1ZFX0ZBQ1QQFxIPCgtTRUFSQ0hfQ0'
    'hBVBAYEhoKFlNFVF9HUk9VUF9NRU1PX0VOQUJMRUQQGRIYChRTQVZFX0dST1VQX01FTU9fTUFJ'
    'ThAaEhgKFFNBVkVfR1JPVVBfTUVNT19XT1JLEBsSFwoTUkVBRF9HUk9VUF9NRU1PX0RPQxAcEh'
    'oKFlNBVkVfQUdFTlRfVE9PTF9QT0xJQ1kQHRIeChpTRVRfREVWSUNFX1RPT0xfUEVSTUlTU0lP'
    'ThAeEhUKEURFQ0lERV9BR0VOVF9UT09MEB8SFQoQU0VUX0dST1VQX01FTU9SWRCMARISCg1TRU'
    '5EX0NJVEFUSU9OEI0B');

@$core.Deprecated('Use chatBackendDescriptor instead')
const ChatBackend$json = {
  '1': 'ChatBackend',
  '2': [
    {'1': 'DEVICE_DEFAULT', '2': 0},
    {'1': 'DEVICE_GGUF', '2': 1},
    {'1': 'DEVICE_API', '2': 2},
  ],
};

/// Descriptor for `ChatBackend`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List chatBackendDescriptor = $convert.base64Decode(
    'CgtDaGF0QmFja2VuZBISCg5ERVZJQ0VfREVGQVVMVBAAEg8KC0RFVklDRV9HR1VGEAESDgoKRE'
    'VWSUNFX0FQSRAC');

@$core.Deprecated('Use agentSettingsStateDescriptor instead')
const AgentSettingsState$json = {
  '1': 'AgentSettingsState',
  '2': [
    {'1': 'SETTINGS_PENDING', '2': 0},
    {'1': 'SETTINGS_READ_ONLY', '2': 1},
    {'1': 'SETTINGS_EDITABLE', '2': 2},
    {'1': 'SETTINGS_SAVED', '2': 3},
    {'1': 'SETTINGS_CONFLICT', '2': 4},
    {'1': 'SETTINGS_EXPIRED', '2': 5},
  ],
};

/// Descriptor for `AgentSettingsState`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List agentSettingsStateDescriptor = $convert.base64Decode(
    'ChJBZ2VudFNldHRpbmdzU3RhdGUSFAoQU0VUVElOR1NfUEVORElORxAAEhYKElNFVFRJTkdTX1'
    'JFQURfT05MWRABEhUKEVNFVFRJTkdTX0VESVRBQkxFEAISEgoOU0VUVElOR1NfU0FWRUQQAxIV'
    'ChFTRVRUSU5HU19DT05GTElDVBAEEhQKEFNFVFRJTkdTX0VYUElSRUQQBQ==');

@$core.Deprecated('Use chatStateDescriptor instead')
const ChatState$json = {
  '1': 'ChatState',
  '2': [
    {'1': 'POSTED', '2': 0},
    {'1': 'GENERATING', '2': 1},
    {'1': 'REPLY_FAILED', '2': 2},
    {'1': 'REPLY_STOPPED', '2': 3},
    {'1': 'REMOTE_PENDING', '2': 4},
    {'1': 'PUBLISHING', '2': 5},
  ],
};

/// Descriptor for `ChatState`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List chatStateDescriptor = $convert.base64Decode(
    'CglDaGF0U3RhdGUSCgoGUE9TVEVEEAASDgoKR0VORVJBVElORxABEhAKDFJFUExZX0ZBSUxFRB'
    'ACEhEKDVJFUExZX1NUT1BQRUQQAxISCg5SRU1PVEVfUEVORElORxAEEg4KClBVQkxJU0hJTkcQ'
    'BQ==');

@$core.Deprecated('Use factKindDescriptor instead')
const FactKind$json = {
  '1': 'FactKind',
  '2': [
    {'1': 'FACT_NOTE', '2': 0},
    {'1': 'FACT_PREFERENCE', '2': 1},
    {'1': 'FACT_DECISION', '2': 2},
    {'1': 'FACT_TODO', '2': 3},
  ],
};

/// Descriptor for `FactKind`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List factKindDescriptor = $convert.base64Decode(
    'CghGYWN0S2luZBINCglGQUNUX05PVEUQABITCg9GQUNUX1BSRUZFUkVOQ0UQARIRCg1GQUNUX0'
    'RFQ0lTSU9OEAISDQoJRkFDVF9UT0RPEAM=');

@$core.Deprecated('Use citationStateDescriptor instead')
const CitationState$json = {
  '1': 'CitationState',
  '2': [
    {'1': 'NOT_CITED', '2': 0},
    {'1': 'CITED_SNAPSHOT', '2': 1},
    {'1': 'CITED_CHANGED', '2': 2},
    {'1': 'CITED_DELETED', '2': 3},
  ],
};

/// Descriptor for `CitationState`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List citationStateDescriptor = $convert.base64Decode(
    'Cg1DaXRhdGlvblN0YXRlEg0KCU5PVF9DSVRFRBAAEhIKDkNJVEVEX1NOQVBTSE9UEAESEQoNQ0'
    'lURURfQ0hBTkdFRBACEhEKDUNJVEVEX0RFTEVURUQQAw==');

@$core.Deprecated('Use agentToolModeDescriptor instead')
const AgentToolMode$json = {
  '1': 'AgentToolMode',
  '2': [
    {'1': 'AGENT_TOOL_MODE_UNSPECIFIED', '2': 0},
    {'1': 'ASK', '2': 1},
    {'1': 'AUTO', '2': 2},
    {'1': 'FULL', '2': 3},
  ],
};

/// Descriptor for `AgentToolMode`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List agentToolModeDescriptor = $convert.base64Decode(
    'Cg1BZ2VudFRvb2xNb2RlEh8KG0FHRU5UX1RPT0xfTU9ERV9VTlNQRUNJRklFRBAAEgcKA0FTSx'
    'ABEggKBEFVVE8QAhIICgRGVUxMEAM=');

@$core.Deprecated('Use goalStateDescriptor instead')
const GoalState$json = {
  '1': 'GoalState',
  '2': [
    {'1': 'GOAL_ACTIVE', '2': 0},
    {'1': 'GOAL_SUCCEEDED', '2': 1},
    {'1': 'GOAL_FAILED', '2': 2},
    {'1': 'GOAL_STOPPED', '2': 3},
  ],
};

/// Descriptor for `GoalState`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List goalStateDescriptor = $convert.base64Decode(
    'CglHb2FsU3RhdGUSDwoLR09BTF9BQ1RJVkUQABISCg5HT0FMX1NVQ0NFRURFRBABEg8KC0dPQU'
    'xfRkFJTEVEEAISEAoMR09BTF9TVE9QUEVEEAM=');

@$core.Deprecated('Use goalRoleDescriptor instead')
const GoalRole$json = {
  '1': 'GoalRole',
  '2': [
    {'1': 'GOAL_PLAN', '2': 0},
    {'1': 'GOAL_CONTRIBUTE', '2': 1},
    {'1': 'GOAL_SYNTHESIZE', '2': 2},
  ],
};

/// Descriptor for `GoalRole`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List goalRoleDescriptor = $convert.base64Decode(
    'CghHb2FsUm9sZRINCglHT0FMX1BMQU4QABITCg9HT0FMX0NPTlRSSUJVVEUQARITCg9HT0FMX1'
    'NZTlRIRVNJWkUQAg==');

@$core.Deprecated('Use dispatchStateDescriptor instead')
const DispatchState$json = {
  '1': 'DispatchState',
  '2': [
    {'1': 'DISPATCH_WAITING', '2': 0},
    {'1': 'DISPATCH_RETURNED', '2': 1},
    {'1': 'DISPATCH_FAILED', '2': 2},
    {'1': 'DISPATCH_TIMEOUT', '2': 3},
    {'1': 'DISPATCH_RETIRED', '2': 4},
  ],
};

/// Descriptor for `DispatchState`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List dispatchStateDescriptor = $convert.base64Decode(
    'Cg1EaXNwYXRjaFN0YXRlEhQKEERJU1BBVENIX1dBSVRJTkcQABIVChFESVNQQVRDSF9SRVRVUk'
    '5FRBABEhMKD0RJU1BBVENIX0ZBSUxFRBACEhQKEERJU1BBVENIX1RJTUVPVVQQAxIUChBESVNQ'
    'QVRDSF9SRVRJUkVEEAQ=');

@$core.Deprecated('Use deviceActivityDescriptor instead')
const DeviceActivity$json = {
  '1': 'DeviceActivity',
  '2': [
    {'1': 'ACTIVITY_UNKNOWN', '2': 0},
    {'1': 'ACTIVITY_IDLE', '2': 1},
    {'1': 'ACTIVITY_BUSY', '2': 2},
    {'1': 'ACTIVITY_SUSPENDING', '2': 3},
  ],
};

/// Descriptor for `DeviceActivity`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List deviceActivityDescriptor = $convert.base64Decode(
    'Cg5EZXZpY2VBY3Rpdml0eRIUChBBQ1RJVklUWV9VTktOT1dOEAASEQoNQUNUSVZJVFlfSURMRR'
    'ABEhEKDUFDVElWSVRZX0JVU1kQAhIXChNBQ1RJVklUWV9TVVNQRU5ESU5HEAM=');

@$core.Deprecated('Use linkActionDescriptor instead')
const LinkAction$json = {
  '1': 'LinkAction',
  '2': [
    {'1': 'LINK_UNSPECIFIED', '2': 0},
    {'1': 'LINK_OPEN', '2': 1},
    {'1': 'LINK_DIRECTORY', '2': 2},
    {'1': 'LINK_RECEIVE', '2': 3},
    {'1': 'LINK_TICK', '2': 4},
    {'1': 'LINK_SENT', '2': 5},
    {'1': 'LINK_CLOSE', '2': 6},
    {'1': 'LINK_DIRECTORY_PAUSED', '2': 7},
    {'1': 'LINK_LIVE', '2': 8},
    {'1': 'LINK_POLL_LIVE', '2': 9},
    {'1': 'LINK_RESET_LIVE', '2': 10},
    {'1': 'LINK_NEAR_MATCH', '2': 160},
    {'1': 'LINK_NEAR_OPEN', '2': 161},
    {'1': 'LINK_NEAR_FRAME', '2': 162},
    {'1': 'LINK_NEAR_STOP', '2': 163},
  ],
};

/// Descriptor for `LinkAction`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List linkActionDescriptor = $convert.base64Decode(
    'CgpMaW5rQWN0aW9uEhQKEExJTktfVU5TUEVDSUZJRUQQABINCglMSU5LX09QRU4QARISCg5MSU'
    '5LX0RJUkVDVE9SWRACEhAKDExJTktfUkVDRUlWRRADEg0KCUxJTktfVElDSxAEEg0KCUxJTktf'
    'U0VOVBAFEg4KCkxJTktfQ0xPU0UQBhIZChVMSU5LX0RJUkVDVE9SWV9QQVVTRUQQBxINCglMSU'
    '5LX0xJVkUQCBISCg5MSU5LX1BPTExfTElWRRAJEhMKD0xJTktfUkVTRVRfTElWRRAKEhQKD0xJ'
    'TktfTkVBUl9NQVRDSBCgARITCg5MSU5LX05FQVJfT1BFThChARIUCg9MSU5LX05FQVJfRlJBTU'
    'UQogESEwoOTElOS19ORUFSX1NUT1AQowE=');

@$core.Deprecated('Use modelActionDescriptor instead')
const ModelAction$json = {
  '1': 'ModelAction',
  '2': [
    {'1': 'MODEL_NONE', '2': 0},
    {'1': 'MODEL_ACCESS', '2': 1},
    {'1': 'MODEL_ALLOW', '2': 2},
    {'1': 'MODEL_REVOKE', '2': 3},
    {'1': 'MODEL_POLL', '2': 4},
    {'1': 'MODEL_READ', '2': 5},
    {'1': 'MODEL_INSTALL', '2': 6},
    {'1': 'MODEL_USE_LOCAL', '2': 7},
    {'1': 'MODEL_USE_API', '2': 8},
    {'1': 'MODEL_STOP', '2': 9},
  ],
};

/// Descriptor for `ModelAction`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List modelActionDescriptor = $convert.base64Decode(
    'CgtNb2RlbEFjdGlvbhIOCgpNT0RFTF9OT05FEAASEAoMTU9ERUxfQUNDRVNTEAESDwoLTU9ERU'
    'xfQUxMT1cQAhIQCgxNT0RFTF9SRVZPS0UQAxIOCgpNT0RFTF9QT0xMEAQSDgoKTU9ERUxfUkVB'
    'RBAFEhEKDU1PREVMX0lOU1RBTEwQBhITCg9NT0RFTF9VU0VfTE9DQUwQBxIRCg1NT0RFTF9VU0'
    'VfQVBJEAgSDgoKTU9ERUxfU1RPUBAJ');

@$core.Deprecated('Use modelStateDescriptor instead')
const ModelState$json = {
  '1': 'ModelState',
  '2': [
    {'1': 'MODEL_UNKNOWN', '2': 0},
    {'1': 'MODEL_PENDING', '2': 1},
    {'1': 'MODEL_ALLOWED', '2': 2},
    {'1': 'MODEL_DENIED', '2': 3},
    {'1': 'MODEL_EXPIRED', '2': 4},
    {'1': 'MODEL_CHANGED', '2': 5},
    {'1': 'MODEL_APPLIED', '2': 6},
    {'1': 'MODEL_FAILED', '2': 7},
  ],
};

/// Descriptor for `ModelState`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List modelStateDescriptor = $convert.base64Decode(
    'CgpNb2RlbFN0YXRlEhEKDU1PREVMX1VOS05PV04QABIRCg1NT0RFTF9QRU5ESU5HEAESEQoNTU'
    '9ERUxfQUxMT1dFRBACEhAKDE1PREVMX0RFTklFRBADEhEKDU1PREVMX0VYUElSRUQQBBIRCg1N'
    'T0RFTF9DSEFOR0VEEAUSEQoNTU9ERUxfQVBQTElFRBAGEhAKDE1PREVMX0ZBSUxFRBAH');

@$core.Deprecated('Use archiveControlDescriptor instead')
const ArchiveControl$json = {
  '1': 'ArchiveControl',
  '2': [
    {
      '1': 'action',
      '3': 1,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.ArchiveAction',
      '10': 'action'
    },
    {'1': 'owner', '3': 2, '4': 1, '5': 9, '10': 'owner'},
    {'1': 'path', '3': 3, '4': 1, '5': 9, '10': 'path'},
    {'1': 'archive_id', '3': 4, '4': 1, '5': 9, '10': 'archiveId'},
    {'1': 'recovery_code', '3': 5, '4': 1, '5': 9, '10': 'recoveryCode'},
    {'1': 'new_code', '3': 6, '4': 1, '5': 9, '10': 'newCode'},
    {'1': 'offset', '3': 7, '4': 1, '5': 13, '10': 'offset'},
    {'1': 'retire_origin', '3': 8, '4': 1, '5': 8, '10': 'retireOrigin'},
  ],
};

/// Descriptor for `ArchiveControl`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List archiveControlDescriptor = $convert.base64Decode(
    'Cg5BcmNoaXZlQ29udHJvbBI4CgZhY3Rpb24YASABKA4yIC5vbmFnZW50cy5sb2NhbC52My5Bcm'
    'NoaXZlQWN0aW9uUgZhY3Rpb24SFAoFb3duZXIYAiABKAlSBW93bmVyEhIKBHBhdGgYAyABKAlS'
    'BHBhdGgSHQoKYXJjaGl2ZV9pZBgEIAEoCVIJYXJjaGl2ZUlkEiMKDXJlY292ZXJ5X2NvZGUYBS'
    'ABKAlSDHJlY292ZXJ5Q29kZRIZCghuZXdfY29kZRgGIAEoCVIHbmV3Q29kZRIWCgZvZmZzZXQY'
    'ByABKA1SBm9mZnNldBIjCg1yZXRpcmVfb3JpZ2luGAggASgIUgxyZXRpcmVPcmlnaW4=');

@$core.Deprecated('Use archiveEntryDescriptor instead')
const ArchiveEntry$json = {
  '1': 'ArchiveEntry',
  '2': [
    {'1': 'kind', '3': 1, '4': 1, '5': 9, '10': 'kind'},
    {'1': 'thread', '3': 2, '4': 1, '5': 9, '10': 'thread'},
    {'1': 'title', '3': 3, '4': 1, '5': 9, '10': 'title'},
    {'1': 'body', '3': 4, '4': 1, '5': 9, '10': 'body'},
    {'1': 'member', '3': 5, '4': 1, '5': 9, '10': 'member'},
    {'1': 'sequence', '3': 6, '4': 1, '5': 13, '10': 'sequence'},
    {'1': 'goal_id', '3': 7, '4': 1, '5': 9, '10': 'goalId'},
    {'1': 'version', '3': 8, '4': 1, '5': 13, '10': 'version'},
    {'1': 'created', '3': 9, '4': 1, '5': 13, '10': 'created'},
  ],
};

/// Descriptor for `ArchiveEntry`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List archiveEntryDescriptor = $convert.base64Decode(
    'CgxBcmNoaXZlRW50cnkSEgoEa2luZBgBIAEoCVIEa2luZBIWCgZ0aHJlYWQYAiABKAlSBnRocm'
    'VhZBIUCgV0aXRsZRgDIAEoCVIFdGl0bGUSEgoEYm9keRgEIAEoCVIEYm9keRIWCgZtZW1iZXIY'
    'BSABKAlSBm1lbWJlchIaCghzZXF1ZW5jZRgGIAEoDVIIc2VxdWVuY2USFwoHZ29hbF9pZBgHIA'
    'EoCVIGZ29hbElkEhgKB3ZlcnNpb24YCCABKA1SB3ZlcnNpb24SGAoHY3JlYXRlZBgJIAEoDVIH'
    'Y3JlYXRlZA==');

@$core.Deprecated('Use archiveContentsDescriptor instead')
const ArchiveContents$json = {
  '1': 'ArchiveContents',
  '2': [
    {
      '1': 'entries',
      '3': 1,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.ArchiveEntry',
      '10': 'entries'
    },
  ],
};

/// Descriptor for `ArchiveContents`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List archiveContentsDescriptor = $convert.base64Decode(
    'Cg9BcmNoaXZlQ29udGVudHMSOQoHZW50cmllcxgBIAMoCzIfLm9uYWdlbnRzLmxvY2FsLnYzLk'
    'FyY2hpdmVFbnRyeVIHZW50cmllcw==');

@$core.Deprecated('Use archiveResultDescriptor instead')
const ArchiveResult$json = {
  '1': 'ArchiveResult',
  '2': [
    {'1': 'archive_id', '3': 1, '4': 1, '5': 9, '10': 'archiveId'},
    {
      '1': 'entries',
      '3': 2,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.ArchiveEntry',
      '10': 'entries'
    },
    {'1': 'total', '3': 3, '4': 1, '5': 13, '10': 'total'},
    {'1': 'restored_ids', '3': 4, '4': 3, '5': 9, '10': 'restoredIds'},
    {'1': 'origin_device', '3': 5, '4': 1, '5': 9, '10': 'originDevice'},
    {'1': 'can_retire_origin', '3': 6, '4': 1, '5': 8, '10': 'canRetireOrigin'},
  ],
};

/// Descriptor for `ArchiveResult`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List archiveResultDescriptor = $convert.base64Decode(
    'Cg1BcmNoaXZlUmVzdWx0Eh0KCmFyY2hpdmVfaWQYASABKAlSCWFyY2hpdmVJZBI5CgdlbnRyaW'
    'VzGAIgAygLMh8ub25hZ2VudHMubG9jYWwudjMuQXJjaGl2ZUVudHJ5UgdlbnRyaWVzEhQKBXRv'
    'dGFsGAMgASgNUgV0b3RhbBIhCgxyZXN0b3JlZF9pZHMYBCADKAlSC3Jlc3RvcmVkSWRzEiMKDW'
    '9yaWdpbl9kZXZpY2UYBSABKAlSDG9yaWdpbkRldmljZRIqChFjYW5fcmV0aXJlX29yaWdpbhgG'
    'IAEoCFIPY2FuUmV0aXJlT3JpZ2lu');

@$core.Deprecated('Use commandDescriptor instead')
const Command$json = {
  '1': 'Command',
  '2': [
    {
      '1': 'archive',
      '3': 220,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.ArchiveControl',
      '10': 'archive'
    },
    {
      '1': 'execution_limits',
      '3': 102,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.InferenceRunLimits',
      '10': 'executionLimits'
    },
    {
      '1': 'queue_control',
      '3': 101,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.InferenceQueueControl',
      '10': 'queueControl'
    },
    {'1': 'version', '3': 1, '4': 1, '5': 13, '10': 'version'},
    {'1': 'command_id', '3': 2, '4': 1, '5': 9, '10': 'commandId'},
    {
      '1': 'operation',
      '3': 3,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.Operation',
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
      '6': '.onagents.local.v3.Member',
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
      '6': '.onagents.local.v3.Team',
      '10': 'team'
    },
    {'1': 'request_input', '3': 13, '4': 1, '5': 8, '10': 'requestInput'},
    {
      '1': 'ui_event',
      '3': 14,
      '4': 1,
      '5': 11,
      '6': '.onagents.ui.v1.UiEvent',
      '10': 'uiEvent'
    },
    {'1': 'continue_from', '3': 15, '4': 1, '5': 13, '10': 'continueFrom'},
    {'1': 'device_id', '3': 16, '4': 1, '5': 9, '10': 'deviceId'},
    {
      '1': 'hosts',
      '3': 17,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.HostControl',
      '10': 'hosts'
    },
    {
      '1': 'conversation',
      '3': 18,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.ConversationCommand',
      '10': 'conversation'
    },
    {
      '1': 'account_link',
      '3': 19,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.LinkFrame',
      '10': 'accountLink'
    },
    {
      '1': 'inspection',
      '3': 20,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.InspectionCommand',
      '10': 'inspection'
    },
    {
      '1': 'tools',
      '3': 21,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.TaskTools',
      '10': 'tools'
    },
    {
      '1': 'expected_recipient',
      '3': 22,
      '4': 1,
      '5': 9,
      '10': 'expectedRecipient'
    },
    {
      '1': 'device_name',
      '3': 23,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.DeviceNameCommand',
      '10': 'deviceName'
    },
    {
      '1': 'harness',
      '3': 150,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.HarnessCommand',
      '10': 'harness'
    },
    {
      '1': 'device_models',
      '3': 240,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.ModelCommand',
      '10': 'deviceModels'
    },
    {
      '1': 'tool_access',
      '3': 260,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.ToolAccessCommand',
      '10': 'toolAccess'
    },
    {
      '1': 'attachment',
      '3': 270,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.AttachmentCommand',
      '10': 'attachment'
    },
    {'1': 'model_bookmark', '3': 280, '4': 1, '5': 12, '10': 'modelBookmark'},
  ],
  '9': [
    {'1': 100, '2': 101},
  ],
};

/// Descriptor for `Command`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List commandDescriptor = $convert.base64Decode(
    'CgdDb21tYW5kEjwKB2FyY2hpdmUY3AEgASgLMiEub25hZ2VudHMubG9jYWwudjMuQXJjaGl2ZU'
    'NvbnRyb2xSB2FyY2hpdmUSUAoQZXhlY3V0aW9uX2xpbWl0cxhmIAEoCzIlLm9uYWdlbnRzLmxv'
    'Y2FsLnYzLkluZmVyZW5jZVJ1bkxpbWl0c1IPZXhlY3V0aW9uTGltaXRzEk0KDXF1ZXVlX2Nvbn'
    'Ryb2wYZSABKAsyKC5vbmFnZW50cy5sb2NhbC52My5JbmZlcmVuY2VRdWV1ZUNvbnRyb2xSDHF1'
    'ZXVlQ29udHJvbBIYCgd2ZXJzaW9uGAEgASgNUgd2ZXJzaW9uEh0KCmNvbW1hbmRfaWQYAiABKA'
    'lSCWNvbW1hbmRJZBI6CglvcGVyYXRpb24YAyABKA4yHC5vbmFnZW50cy5sb2NhbC52My5PcGVy'
    'YXRpb25SCW9wZXJhdGlvbhIXCgd0YXNrX2lkGAQgASgNUgZ0YXNrSWQSGgoIcmV2aXNpb24YBS'
    'ABKA1SCHJldmlzaW9uEiMKDWRyYWZ0X3ZlcnNpb24YBiABKA1SDGRyYWZ0VmVyc2lvbhIxCgZt'
    'ZW1iZXIYByABKAsyGS5vbmFnZW50cy5sb2NhbC52My5NZW1iZXJSBm1lbWJlchISCgR0ZXh0GA'
    'ggASgJUgR0ZXh0EhQKBXBhdGhzGAkgAygJUgVwYXRocxIWCgZvZmZzZXQYCiABKA1SBm9mZnNl'
    'dBIrChFleHBlY3RlZF9hY3Rpdml0eRgLIAEoCVIQZXhwZWN0ZWRBY3Rpdml0eRIrCgR0ZWFtGA'
    'wgASgLMhcub25hZ2VudHMubG9jYWwudjMuVGVhbVIEdGVhbRIjCg1yZXF1ZXN0X2lucHV0GA0g'
    'ASgIUgxyZXF1ZXN0SW5wdXQSMgoIdWlfZXZlbnQYDiABKAsyFy5vbmFnZW50cy51aS52MS5VaU'
    'V2ZW50Ugd1aUV2ZW50EiMKDWNvbnRpbnVlX2Zyb20YDyABKA1SDGNvbnRpbnVlRnJvbRIbCglk'
    'ZXZpY2VfaWQYECABKAlSCGRldmljZUlkEjQKBWhvc3RzGBEgASgLMh4ub25hZ2VudHMubG9jYW'
    'wudjMuSG9zdENvbnRyb2xSBWhvc3RzEkoKDGNvbnZlcnNhdGlvbhgSIAEoCzImLm9uYWdlbnRz'
    'LmxvY2FsLnYzLkNvbnZlcnNhdGlvbkNvbW1hbmRSDGNvbnZlcnNhdGlvbhI/CgxhY2NvdW50X2'
    'xpbmsYEyABKAsyHC5vbmFnZW50cy5sb2NhbC52My5MaW5rRnJhbWVSC2FjY291bnRMaW5rEkQK'
    'Cmluc3BlY3Rpb24YFCABKAsyJC5vbmFnZW50cy5sb2NhbC52My5JbnNwZWN0aW9uQ29tbWFuZF'
    'IKaW5zcGVjdGlvbhIyCgV0b29scxgVIAEoCzIcLm9uYWdlbnRzLmxvY2FsLnYzLlRhc2tUb29s'
    'c1IFdG9vbHMSLQoSZXhwZWN0ZWRfcmVjaXBpZW50GBYgASgJUhFleHBlY3RlZFJlY2lwaWVudB'
    'JFCgtkZXZpY2VfbmFtZRgXIAEoCzIkLm9uYWdlbnRzLmxvY2FsLnYzLkRldmljZU5hbWVDb21t'
    'YW5kUgpkZXZpY2VOYW1lEjwKB2hhcm5lc3MYlgEgASgLMiEub25hZ2VudHMubG9jYWwudjMuSG'
    'FybmVzc0NvbW1hbmRSB2hhcm5lc3MSRQoNZGV2aWNlX21vZGVscxjwASABKAsyHy5vbmFnZW50'
    'cy5sb2NhbC52My5Nb2RlbENvbW1hbmRSDGRldmljZU1vZGVscxJGCgt0b29sX2FjY2VzcxiEAi'
    'ABKAsyJC5vbmFnZW50cy5sb2NhbC52My5Ub29sQWNjZXNzQ29tbWFuZFIKdG9vbEFjY2VzcxJF'
    'CgphdHRhY2htZW50GI4CIAEoCzIkLm9uYWdlbnRzLmxvY2FsLnYzLkF0dGFjaG1lbnRDb21tYW'
    '5kUgphdHRhY2htZW50EiYKDm1vZGVsX2Jvb2ttYXJrGJgCIAEoDFINbW9kZWxCb29rbWFya0oE'
    'CGQQZQ==');

@$core.Deprecated('Use hostControlDescriptor instead')
const HostControl$json = {
  '1': 'HostControl',
  '2': [
    {
      '1': 'action',
      '3': 1,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.HostAction',
      '10': 'action'
    },
    {'1': 'expected_change', '3': 2, '4': 1, '5': 9, '10': 'expectedChange'},
    {'1': 'host_id', '3': 3, '4': 1, '5': 9, '10': 'hostId'},
    {'1': 'invitation', '3': 4, '4': 1, '5': 9, '10': 'invitation'},
    {'1': 'address', '3': 5, '4': 1, '5': 9, '10': 'address'},
    {
      '1': 'collaboration',
      '3': 6,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.CollaborationControl',
      '10': 'collaboration'
    },
  ],
};

/// Descriptor for `HostControl`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List hostControlDescriptor = $convert.base64Decode(
    'CgtIb3N0Q29udHJvbBI1CgZhY3Rpb24YASABKA4yHS5vbmFnZW50cy5sb2NhbC52My5Ib3N0QW'
    'N0aW9uUgZhY3Rpb24SJwoPZXhwZWN0ZWRfY2hhbmdlGAIgASgJUg5leHBlY3RlZENoYW5nZRIX'
    'Cgdob3N0X2lkGAMgASgJUgZob3N0SWQSHgoKaW52aXRhdGlvbhgEIAEoCVIKaW52aXRhdGlvbh'
    'IYCgdhZGRyZXNzGAUgASgJUgdhZGRyZXNzEk0KDWNvbGxhYm9yYXRpb24YBiABKAsyJy5vbmFn'
    'ZW50cy5sb2NhbC52My5Db2xsYWJvcmF0aW9uQ29udHJvbFINY29sbGFib3JhdGlvbg==');

@$core.Deprecated('Use linkedHostDescriptor instead')
const LinkedHost$json = {
  '1': 'LinkedHost',
  '2': [
    {'1': 'host_id', '3': 1, '4': 1, '5': 9, '10': 'hostId'},
    {'1': 'name', '3': 2, '4': 1, '5': 9, '10': 'name'},
    {'1': 'platform', '3': 3, '4': 1, '5': 9, '10': 'platform'},
    {'1': 'online', '3': 4, '4': 1, '5': 8, '10': 'online'},
    {'1': 'model_ready', '3': 5, '4': 1, '5': 8, '10': 'modelReady'},
  ],
};

/// Descriptor for `LinkedHost`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List linkedHostDescriptor = $convert.base64Decode(
    'CgpMaW5rZWRIb3N0EhcKB2hvc3RfaWQYASABKAlSBmhvc3RJZBISCgRuYW1lGAIgASgJUgRuYW'
    '1lEhoKCHBsYXRmb3JtGAMgASgJUghwbGF0Zm9ybRIWCgZvbmxpbmUYBCABKAhSBm9ubGluZRIf'
    'Cgttb2RlbF9yZWFkeRgFIAEoCFIKbW9kZWxSZWFkeQ==');

@$core.Deprecated('Use hostDirectoryDescriptor instead')
const HostDirectory$json = {
  '1': 'HostDirectory',
  '2': [
    {'1': 'host_id', '3': 1, '4': 1, '5': 9, '10': 'hostId'},
    {
      '1': 'role',
      '3': 2,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.HostRole',
      '10': 'role'
    },
    {'1': 'space_id', '3': 3, '4': 1, '5': 9, '10': 'spaceId'},
    {'1': 'manager_id', '3': 4, '4': 1, '5': 9, '10': 'managerId'},
    {'1': 'trust_version', '3': 5, '4': 1, '5': 13, '10': 'trustVersion'},
    {'1': 'change', '3': 6, '4': 1, '5': 9, '10': 'change'},
    {'1': 'paused', '3': 7, '4': 1, '5': 8, '10': 'paused'},
    {
      '1': 'peers',
      '3': 8,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.LinkedHost',
      '10': 'peers'
    },
    {'1': 'invitation', '3': 9, '4': 1, '5': 9, '10': 'invitation'},
    {'1': 'seconds_left', '3': 10, '4': 1, '5': 13, '10': 'secondsLeft'},
    {
      '1': 'pending',
      '3': 11,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.LinkedHost',
      '10': 'pending'
    },
    {'1': 'notice', '3': 12, '4': 1, '5': 9, '10': 'notice'},
    {'1': 'manager_address', '3': 13, '4': 1, '5': 9, '10': 'managerAddress'},
    {'1': 'checking_address', '3': 14, '4': 1, '5': 9, '10': 'checkingAddress'},
    {
      '1': 'collaboration',
      '3': 15,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.Collaboration',
      '10': 'collaboration'
    },
    {
      '1': 'link_issue',
      '3': 16,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.HostLinkIssue',
      '10': 'linkIssue'
    },
    {
      '1': 'supports_link_retry',
      '3': 17,
      '4': 1,
      '5': 8,
      '10': 'supportsLinkRetry'
    },
    {
      '1': 'supports_manager_retirement',
      '3': 285,
      '4': 1,
      '5': 8,
      '10': 'supportsManagerRetirement'
    },
    {
      '1': 'requires_manual_pairing',
      '3': 286,
      '4': 1,
      '5': 8,
      '10': 'requiresManualPairing'
    },
    {
      '1': 'retired_manager_id',
      '3': 287,
      '4': 1,
      '5': 9,
      '10': 'retiredManagerId'
    },
    {
      '1': 'supports_manager_recovery',
      '3': 288,
      '4': 1,
      '5': 8,
      '10': 'supportsManagerRecovery'
    },
    {
      '1': 'recovery_manager_id',
      '3': 289,
      '4': 1,
      '5': 9,
      '10': 'recoveryManagerId'
    },
  ],
};

/// Descriptor for `HostDirectory`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List hostDirectoryDescriptor = $convert.base64Decode(
    'Cg1Ib3N0RGlyZWN0b3J5EhcKB2hvc3RfaWQYASABKAlSBmhvc3RJZBIvCgRyb2xlGAIgASgOMh'
    'sub25hZ2VudHMubG9jYWwudjMuSG9zdFJvbGVSBHJvbGUSGQoIc3BhY2VfaWQYAyABKAlSB3Nw'
    'YWNlSWQSHQoKbWFuYWdlcl9pZBgEIAEoCVIJbWFuYWdlcklkEiMKDXRydXN0X3ZlcnNpb24YBS'
    'ABKA1SDHRydXN0VmVyc2lvbhIWCgZjaGFuZ2UYBiABKAlSBmNoYW5nZRIWCgZwYXVzZWQYByAB'
    'KAhSBnBhdXNlZBIzCgVwZWVycxgIIAMoCzIdLm9uYWdlbnRzLmxvY2FsLnYzLkxpbmtlZEhvc3'
    'RSBXBlZXJzEh4KCmludml0YXRpb24YCSABKAlSCmludml0YXRpb24SIQoMc2Vjb25kc19sZWZ0'
    'GAogASgNUgtzZWNvbmRzTGVmdBI3CgdwZW5kaW5nGAsgASgLMh0ub25hZ2VudHMubG9jYWwudj'
    'MuTGlua2VkSG9zdFIHcGVuZGluZxIWCgZub3RpY2UYDCABKAlSBm5vdGljZRInCg9tYW5hZ2Vy'
    'X2FkZHJlc3MYDSABKAlSDm1hbmFnZXJBZGRyZXNzEikKEGNoZWNraW5nX2FkZHJlc3MYDiABKA'
    'lSD2NoZWNraW5nQWRkcmVzcxJGCg1jb2xsYWJvcmF0aW9uGA8gASgLMiAub25hZ2VudHMubG9j'
    'YWwudjMuQ29sbGFib3JhdGlvblINY29sbGFib3JhdGlvbhI/CgpsaW5rX2lzc3VlGBAgASgOMi'
    'Aub25hZ2VudHMubG9jYWwudjMuSG9zdExpbmtJc3N1ZVIJbGlua0lzc3VlEi4KE3N1cHBvcnRz'
    'X2xpbmtfcmV0cnkYESABKAhSEXN1cHBvcnRzTGlua1JldHJ5Ej8KG3N1cHBvcnRzX21hbmFnZX'
    'JfcmV0aXJlbWVudBidAiABKAhSGXN1cHBvcnRzTWFuYWdlclJldGlyZW1lbnQSNwoXcmVxdWly'
    'ZXNfbWFudWFsX3BhaXJpbmcYngIgASgIUhVyZXF1aXJlc01hbnVhbFBhaXJpbmcSLQoScmV0aX'
    'JlZF9tYW5hZ2VyX2lkGJ8CIAEoCVIQcmV0aXJlZE1hbmFnZXJJZBI7ChlzdXBwb3J0c19tYW5h'
    'Z2VyX3JlY292ZXJ5GKACIAEoCFIXc3VwcG9ydHNNYW5hZ2VyUmVjb3ZlcnkSLwoTcmVjb3Zlcn'
    'lfbWFuYWdlcl9pZBihAiABKAlSEXJlY292ZXJ5TWFuYWdlcklk');

@$core.Deprecated('Use collaborationControlDescriptor instead')
const CollaborationControl$json = {
  '1': 'CollaborationControl',
  '2': [
    {
      '1': 'action',
      '3': 1,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.CollaborationAction',
      '10': 'action'
    },
    {'1': 'slot', '3': 2, '4': 1, '5': 9, '10': 'slot'},
    {'1': 'origin', '3': 3, '4': 1, '5': 9, '10': 'origin'},
    {'1': 'target', '3': 4, '4': 1, '5': 9, '10': 'target'},
    {'1': 'text', '3': 5, '4': 1, '5': 9, '10': 'text'},
    {'1': 'id', '3': 6, '4': 1, '5': 9, '10': 'id'},
    {'1': 'revision', '3': 7, '4': 1, '5': 13, '10': 'revision'},
  ],
};

/// Descriptor for `CollaborationControl`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List collaborationControlDescriptor = $convert.base64Decode(
    'ChRDb2xsYWJvcmF0aW9uQ29udHJvbBI+CgZhY3Rpb24YASABKA4yJi5vbmFnZW50cy5sb2NhbC'
    '52My5Db2xsYWJvcmF0aW9uQWN0aW9uUgZhY3Rpb24SEgoEc2xvdBgCIAEoCVIEc2xvdBIWCgZv'
    'cmlnaW4YAyABKAlSBm9yaWdpbhIWCgZ0YXJnZXQYBCABKAlSBnRhcmdldBISCgR0ZXh0GAUgAS'
    'gJUgR0ZXh0Eg4KAmlkGAYgASgJUgJpZBIaCghyZXZpc2lvbhgHIAEoDVIIcmV2aXNpb24=');

@$core.Deprecated('Use agentCardDescriptor instead')
const AgentCard$json = {
  '1': 'AgentCard',
  '2': [
    {'1': 'address', '3': 1, '4': 1, '5': 9, '10': 'address'},
    {'1': 'host_id', '3': 2, '4': 1, '5': 9, '10': 'hostId'},
    {'1': 'name', '3': 3, '4': 1, '5': 9, '10': 'name'},
    {'1': 'avatar', '3': 4, '4': 1, '5': 13, '10': 'avatar'},
    {'1': 'slot', '3': 5, '4': 1, '5': 9, '10': 'slot'},
    {'1': 'group', '3': 6, '4': 1, '5': 9, '10': 'group'},
  ],
};

/// Descriptor for `AgentCard`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List agentCardDescriptor = $convert.base64Decode(
    'CglBZ2VudENhcmQSGAoHYWRkcmVzcxgBIAEoCVIHYWRkcmVzcxIXCgdob3N0X2lkGAIgASgJUg'
    'Zob3N0SWQSEgoEbmFtZRgDIAEoCVIEbmFtZRIWCgZhdmF0YXIYBCABKA1SBmF2YXRhchISCgRz'
    'bG90GAUgASgJUgRzbG90EhQKBWdyb3VwGAYgASgJUgVncm91cA==');

@$core.Deprecated('Use deliveryDescriptor instead')
const Delivery$json = {
  '1': 'Delivery',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 9, '10': 'id'},
    {'1': 'revision', '3': 2, '4': 1, '5': 13, '10': 'revision'},
    {'1': 'outgoing', '3': 3, '4': 1, '5': 8, '10': 'outgoing'},
    {'1': 'work', '3': 4, '4': 1, '5': 8, '10': 'work'},
    {
      '1': 'phase',
      '3': 5,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.DeliveryPhase',
      '10': 'phase'
    },
    {'1': 'peer_id', '3': 6, '4': 1, '5': 9, '10': 'peerId'},
    {'1': 'peer_name', '3': 7, '4': 1, '5': 9, '10': 'peerName'},
    {'1': 'local_agent', '3': 8, '4': 1, '5': 9, '10': 'localAgent'},
    {'1': 'peer_agent', '3': 9, '4': 1, '5': 9, '10': 'peerAgent'},
    {'1': 'created_at', '3': 10, '4': 1, '5': 13, '10': 'createdAt'},
    {'1': 'expires_at', '3': 11, '4': 1, '5': 13, '10': 'expiresAt'},
    {'1': 'preview', '3': 12, '4': 1, '5': 9, '10': 'preview'},
    {'1': 'reachable', '3': 13, '4': 1, '5': 8, '10': 'reachable'},
    {'1': 'local_address', '3': 14, '4': 1, '5': 9, '10': 'localAddress'},
    {'1': 'peer_address', '3': 15, '4': 1, '5': 9, '10': 'peerAddress'},
  ],
};

/// Descriptor for `Delivery`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List deliveryDescriptor = $convert.base64Decode(
    'CghEZWxpdmVyeRIOCgJpZBgBIAEoCVICaWQSGgoIcmV2aXNpb24YAiABKA1SCHJldmlzaW9uEh'
    'oKCG91dGdvaW5nGAMgASgIUghvdXRnb2luZxISCgR3b3JrGAQgASgIUgR3b3JrEjYKBXBoYXNl'
    'GAUgASgOMiAub25hZ2VudHMubG9jYWwudjMuRGVsaXZlcnlQaGFzZVIFcGhhc2USFwoHcGVlcl'
    '9pZBgGIAEoCVIGcGVlcklkEhsKCXBlZXJfbmFtZRgHIAEoCVIIcGVlck5hbWUSHwoLbG9jYWxf'
    'YWdlbnQYCCABKAlSCmxvY2FsQWdlbnQSHQoKcGVlcl9hZ2VudBgJIAEoCVIJcGVlckFnZW50Eh'
    '0KCmNyZWF0ZWRfYXQYCiABKA1SCWNyZWF0ZWRBdBIdCgpleHBpcmVzX2F0GAsgASgNUglleHBp'
    'cmVzQXQSGAoHcHJldmlldxgMIAEoCVIHcHJldmlldxIcCglyZWFjaGFibGUYDSABKAhSCXJlYW'
    'NoYWJsZRIjCg1sb2NhbF9hZGRyZXNzGA4gASgJUgxsb2NhbEFkZHJlc3MSIQoMcGVlcl9hZGRy'
    'ZXNzGA8gASgJUgtwZWVyQWRkcmVzcw==');

@$core.Deprecated('Use deliveryDetailDescriptor instead')
const DeliveryDetail$json = {
  '1': 'DeliveryDetail',
  '2': [
    {
      '1': 'delivery',
      '3': 1,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.Delivery',
      '10': 'delivery'
    },
    {'1': 'text', '3': 2, '4': 1, '5': 9, '10': 'text'},
    {'1': 'result', '3': 3, '4': 1, '5': 9, '10': 'result'},
  ],
};

/// Descriptor for `DeliveryDetail`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List deliveryDetailDescriptor = $convert.base64Decode(
    'Cg5EZWxpdmVyeURldGFpbBI3CghkZWxpdmVyeRgBIAEoCzIbLm9uYWdlbnRzLmxvY2FsLnYzLk'
    'RlbGl2ZXJ5UghkZWxpdmVyeRISCgR0ZXh0GAIgASgJUgR0ZXh0EhYKBnJlc3VsdBgDIAEoCVIG'
    'cmVzdWx0');

@$core.Deprecated('Use collaborationDescriptor instead')
const Collaboration$json = {
  '1': 'Collaboration',
  '2': [
    {
      '1': 'local',
      '3': 1,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.AgentCard',
      '10': 'local'
    },
    {
      '1': 'peers',
      '3': 2,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.AgentCard',
      '10': 'peers'
    },
    {
      '1': 'entries',
      '3': 3,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.Delivery',
      '10': 'entries'
    },
    {
      '1': 'detail',
      '3': 4,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.DeliveryDetail',
      '10': 'detail'
    },
    {'1': 'notice', '3': 5, '4': 1, '5': 9, '10': 'notice'},
    {'1': 'connected', '3': 6, '4': 1, '5': 8, '10': 'connected'},
    {'1': 'active_id', '3': 7, '4': 1, '5': 9, '10': 'activeId'},
  ],
};

/// Descriptor for `Collaboration`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List collaborationDescriptor = $convert.base64Decode(
    'Cg1Db2xsYWJvcmF0aW9uEjIKBWxvY2FsGAEgAygLMhwub25hZ2VudHMubG9jYWwudjMuQWdlbn'
    'RDYXJkUgVsb2NhbBIyCgVwZWVycxgCIAMoCzIcLm9uYWdlbnRzLmxvY2FsLnYzLkFnZW50Q2Fy'
    'ZFIFcGVlcnMSNQoHZW50cmllcxgDIAMoCzIbLm9uYWdlbnRzLmxvY2FsLnYzLkRlbGl2ZXJ5Ug'
    'dlbnRyaWVzEjkKBmRldGFpbBgEIAEoCzIhLm9uYWdlbnRzLmxvY2FsLnYzLkRlbGl2ZXJ5RGV0'
    'YWlsUgZkZXRhaWwSFgoGbm90aWNlGAUgASgJUgZub3RpY2USHAoJY29ubmVjdGVkGAYgASgIUg'
    'ljb25uZWN0ZWQSGwoJYWN0aXZlX2lkGAcgASgJUghhY3RpdmVJZA==');

@$core.Deprecated('Use deviceProfileDescriptor instead')
const DeviceProfile$json = {
  '1': 'DeviceProfile',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 9, '10': 'id'},
    {'1': 'name', '3': 2, '4': 1, '5': 9, '10': 'name'},
    {'1': 'platform', '3': 3, '4': 1, '5': 9, '10': 'platform'},
    {'1': 'architecture', '3': 4, '4': 1, '5': 9, '10': 'architecture'},
    {'1': 'revision', '3': 5, '4': 1, '5': 13, '10': 'revision'},
  ],
};

/// Descriptor for `DeviceProfile`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List deviceProfileDescriptor = $convert.base64Decode(
    'Cg1EZXZpY2VQcm9maWxlEg4KAmlkGAEgASgJUgJpZBISCgRuYW1lGAIgASgJUgRuYW1lEhoKCH'
    'BsYXRmb3JtGAMgASgJUghwbGF0Zm9ybRIiCgxhcmNoaXRlY3R1cmUYBCABKAlSDGFyY2hpdGVj'
    'dHVyZRIaCghyZXZpc2lvbhgFIAEoDVIIcmV2aXNpb24=');

@$core.Deprecated('Use nearbyDeviceDescriptor instead')
const NearbyDevice$json = {
  '1': 'NearbyDevice',
  '2': [
    {'1': 'name', '3': 1, '4': 1, '5': 9, '10': 'name'},
    {'1': 'platform', '3': 2, '4': 1, '5': 9, '10': 'platform'},
    {'1': 'token', '3': 3, '4': 1, '5': 9, '10': 'token'},
  ],
};

/// Descriptor for `NearbyDevice`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List nearbyDeviceDescriptor = $convert.base64Decode(
    'CgxOZWFyYnlEZXZpY2USEgoEbmFtZRgBIAEoCVIEbmFtZRIaCghwbGF0Zm9ybRgCIAEoCVIIcG'
    'xhdGZvcm0SFAoFdG9rZW4YAyABKAlSBXRva2Vu');

@$core.Deprecated('Use discoveryViewDescriptor instead')
const DiscoveryView$json = {
  '1': 'DiscoveryView',
  '2': [
    {'1': 'activity_id', '3': 1, '4': 1, '5': 9, '10': 'activityId'},
    {'1': 'seconds_left', '3': 2, '4': 1, '5': 13, '10': 'secondsLeft'},
    {
      '1': 'nearby',
      '3': 3,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.NearbyDevice',
      '10': 'nearby'
    },
  ],
};

/// Descriptor for `DiscoveryView`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List discoveryViewDescriptor = $convert.base64Decode(
    'Cg1EaXNjb3ZlcnlWaWV3Eh8KC2FjdGl2aXR5X2lkGAEgASgJUgphY3Rpdml0eUlkEiEKDHNlY2'
    '9uZHNfbGVmdBgCIAEoDVILc2Vjb25kc0xlZnQSNwoGbmVhcmJ5GAMgAygLMh8ub25hZ2VudHMu'
    'bG9jYWwudjMuTmVhcmJ5RGV2aWNlUgZuZWFyYnk=');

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
      '6': '.onagents.local.v3.Member',
      '10': 'editor'
    },
    {
      '1': 'researcher',
      '3': 5,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.Member',
      '10': 'researcher'
    },
    {
      '1': 'reviewer',
      '3': 6,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.Member',
      '10': 'reviewer'
    },
  ],
};

/// Descriptor for `Team`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List teamDescriptor = $convert.base64Decode(
    'CgRUZWFtEg4KAmlkGAEgASgNUgJpZBIaCghyZXZpc2lvbhgCIAEoDVIIcmV2aXNpb24SEgoEbm'
    'FtZRgDIAEoCVIEbmFtZRIxCgZlZGl0b3IYBCABKAsyGS5vbmFnZW50cy5sb2NhbC52My5NZW1i'
    'ZXJSBmVkaXRvchI5CgpyZXNlYXJjaGVyGAUgASgLMhkub25hZ2VudHMubG9jYWwudjMuTWVtYm'
    'VyUgpyZXNlYXJjaGVyEjUKCHJldmlld2VyGAYgASgLMhkub25hZ2VudHMubG9jYWwudjMuTWVt'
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
      '6': '.onagents.local.v3.Step',
      '10': 'step'
    },
    {'1': 'text', '3': 2, '4': 1, '5': 9, '10': 'text'},
    {
      '1': 'citations',
      '3': 3,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.Citation',
      '10': 'citations'
    },
    {'1': 'input_tokens', '3': 4, '4': 1, '5': 13, '10': 'inputTokens'},
    {'1': 'output_tokens', '3': 5, '4': 1, '5': 13, '10': 'outputTokens'},
  ],
};

/// Descriptor for `Turn`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List turnDescriptor = $convert.base64Decode(
    'CgRUdXJuEisKBHN0ZXAYASABKA4yFy5vbmFnZW50cy5sb2NhbC52My5TdGVwUgRzdGVwEhIKBH'
    'RleHQYAiABKAlSBHRleHQSOQoJY2l0YXRpb25zGAMgAygLMhsub25hZ2VudHMubG9jYWwudjMu'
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
      '6': '.onagents.local.v3.Stage',
      '10': 'stage'
    },
    {'1': 'revision', '3': 4, '4': 1, '5': 13, '10': 'revision'},
    {'1': 'created', '3': 5, '4': 1, '5': 13, '10': 'created'},
    {'1': 'member_name', '3': 6, '4': 1, '5': 9, '10': 'memberName'},
    {'1': 'team_id', '3': 7, '4': 1, '5': 13, '10': 'teamId'},
    {'1': 'team_name', '3': 8, '4': 1, '5': 9, '10': 'teamName'},
    {'1': 'session_id', '3': 9, '4': 1, '5': 13, '10': 'sessionId'},
  ],
};

/// Descriptor for `TaskRow`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List taskRowDescriptor = $convert.base64Decode(
    'CgdUYXNrUm93Eg4KAmlkGAEgASgNUgJpZBISCgRnb2FsGAIgASgJUgRnb2FsEi4KBXN0YWdlGA'
    'MgASgOMhgub25hZ2VudHMubG9jYWwudjMuU3RhZ2VSBXN0YWdlEhoKCHJldmlzaW9uGAQgASgN'
    'UghyZXZpc2lvbhIYCgdjcmVhdGVkGAUgASgNUgdjcmVhdGVkEh8KC21lbWJlcl9uYW1lGAYgAS'
    'gJUgptZW1iZXJOYW1lEhcKB3RlYW1faWQYByABKA1SBnRlYW1JZBIbCgl0ZWFtX25hbWUYCCAB'
    'KAlSCHRlYW1OYW1lEh0KCnNlc3Npb25faWQYCSABKA1SCXNlc3Npb25JZA==');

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
      '6': '.onagents.local.v3.Turn',
      '10': 'turns'
    },
  ],
};

/// Descriptor for `Draft`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List draftDescriptor = $convert.base64Decode(
    'CgVEcmFmdBIYCgd2ZXJzaW9uGAEgASgNUgd2ZXJzaW9uEhIKBHRleHQYAiABKAlSBHRleHQSIA'
    'oLaW5zdHJ1Y3Rpb24YAyABKAlSC2luc3RydWN0aW9uEiEKDGlucHV0X3Rva2VucxgEIAEoDVIL'
    'aW5wdXRUb2tlbnMSIwoNb3V0cHV0X3Rva2VucxgFIAEoDVIMb3V0cHV0VG9rZW5zEhgKB2NyZW'
    'F0ZWQYBiABKA1SB2NyZWF0ZWQSLQoFdHVybnMYByADKAsyFy5vbmFnZW50cy5sb2NhbC52My5U'
    'dXJuUgV0dXJucw==');

@$core.Deprecated('Use interactionDescriptor instead')
const Interaction$json = {
  '1': 'Interaction',
  '2': [
    {
      '1': 'surface',
      '3': 1,
      '4': 1,
      '5': 11,
      '6': '.onagents.ui.v1.UiSurface',
      '10': 'surface'
    },
    {
      '1': 'response',
      '3': 2,
      '4': 1,
      '5': 11,
      '6': '.onagents.ui.v1.UiEvent',
      '10': 'response'
    },
    {'1': 'input_tokens', '3': 3, '4': 1, '5': 13, '10': 'inputTokens'},
    {'1': 'output_tokens', '3': 4, '4': 1, '5': 13, '10': 'outputTokens'},
  ],
};

/// Descriptor for `Interaction`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List interactionDescriptor = $convert.base64Decode(
    'CgtJbnRlcmFjdGlvbhIzCgdzdXJmYWNlGAEgASgLMhkub25hZ2VudHMudWkudjEuVWlTdXJmYW'
    'NlUgdzdXJmYWNlEjMKCHJlc3BvbnNlGAIgASgLMhcub25hZ2VudHMudWkudjEuVWlFdmVudFII'
    'cmVzcG9uc2USIQoMaW5wdXRfdG9rZW5zGAMgASgNUgtpbnB1dFRva2VucxIjCg1vdXRwdXRfdG'
    '9rZW5zGAQgASgNUgxvdXRwdXRUb2tlbnM=');

@$core.Deprecated('Use sessionEventDescriptor instead')
const SessionEvent$json = {
  '1': 'SessionEvent',
  '2': [
    {'1': 'sequence', '3': 1, '4': 1, '5': 13, '10': 'sequence'},
    {'1': 'task_id', '3': 2, '4': 1, '5': 13, '10': 'taskId'},
    {'1': 'revision', '3': 3, '4': 1, '5': 13, '10': 'revision'},
    {
      '1': 'kind',
      '3': 4,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.SessionEventKind',
      '10': 'kind'
    },
    {
      '1': 'step',
      '3': 5,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.Step',
      '10': 'step'
    },
    {'1': 'created', '3': 6, '4': 1, '5': 13, '10': 'created'},
    {'1': 'attempt', '3': 7, '4': 1, '5': 13, '10': 'attempt'},
    {'1': 'draft_version', '3': 8, '4': 1, '5': 13, '10': 'draftVersion'},
  ],
};

/// Descriptor for `SessionEvent`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List sessionEventDescriptor = $convert.base64Decode(
    'CgxTZXNzaW9uRXZlbnQSGgoIc2VxdWVuY2UYASABKA1SCHNlcXVlbmNlEhcKB3Rhc2tfaWQYAi'
    'ABKA1SBnRhc2tJZBIaCghyZXZpc2lvbhgDIAEoDVIIcmV2aXNpb24SNwoEa2luZBgEIAEoDjIj'
    'Lm9uYWdlbnRzLmxvY2FsLnYzLlNlc3Npb25FdmVudEtpbmRSBGtpbmQSKwoEc3RlcBgFIAEoDj'
    'IXLm9uYWdlbnRzLmxvY2FsLnYzLlN0ZXBSBHN0ZXASGAoHY3JlYXRlZBgGIAEoDVIHY3JlYXRl'
    'ZBIYCgdhdHRlbXB0GAcgASgNUgdhdHRlbXB0EiMKDWRyYWZ0X3ZlcnNpb24YCCABKA1SDGRyYW'
    'Z0VmVyc2lvbg==');

@$core.Deprecated('Use sessionViewDescriptor instead')
const SessionView$json = {
  '1': 'SessionView',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 13, '10': 'id'},
    {'1': 'latest_task', '3': 2, '4': 1, '5': 13, '10': 'latestTask'},
    {'1': 'accepted_turns', '3': 3, '4': 1, '5': 13, '10': 'acceptedTurns'},
    {'1': 'compacted_turns', '3': 4, '4': 1, '5': 13, '10': 'compactedTurns'},
    {'1': 'sequence', '3': 5, '4': 1, '5': 13, '10': 'sequence'},
    {
      '1': 'recent_events',
      '3': 6,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.SessionEvent',
      '10': 'recentEvents'
    },
    {'1': 'can_continue', '3': 7, '4': 1, '5': 8, '10': 'canContinue'},
  ],
};

/// Descriptor for `SessionView`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List sessionViewDescriptor = $convert.base64Decode(
    'CgtTZXNzaW9uVmlldxIOCgJpZBgBIAEoDVICaWQSHwoLbGF0ZXN0X3Rhc2sYAiABKA1SCmxhdG'
    'VzdFRhc2sSJQoOYWNjZXB0ZWRfdHVybnMYAyABKA1SDWFjY2VwdGVkVHVybnMSJwoPY29tcGFj'
    'dGVkX3R1cm5zGAQgASgNUg5jb21wYWN0ZWRUdXJucxIaCghzZXF1ZW5jZRgFIAEoDVIIc2VxdW'
    'VuY2USRAoNcmVjZW50X2V2ZW50cxgGIAMoCzIfLm9uYWdlbnRzLmxvY2FsLnYzLlNlc3Npb25F'
    'dmVudFIMcmVjZW50RXZlbnRzEiEKDGNhbl9jb250aW51ZRgHIAEoCFILY2FuQ29udGludWU=');

@$core.Deprecated('Use taskToolsDescriptor instead')
const TaskTools$json = {
  '1': 'TaskTools',
  '2': [
    {'1': 'calculation', '3': 1, '4': 1, '5': 8, '10': 'calculation'},
    {'1': 'documents', '3': 2, '4': 1, '5': 8, '10': 'documents'},
  ],
};

/// Descriptor for `TaskTools`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List taskToolsDescriptor = $convert.base64Decode(
    'CglUYXNrVG9vbHMSIAoLY2FsY3VsYXRpb24YASABKAhSC2NhbGN1bGF0aW9uEhwKCWRvY3VtZW'
    '50cxgCIAEoCFIJZG9jdW1lbnRz');

@$core.Deprecated('Use toolEventDescriptor instead')
const ToolEvent$json = {
  '1': 'ToolEvent',
  '2': [
    {
      '1': 'kind',
      '3': 1,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.ToolKind',
      '10': 'kind'
    },
    {
      '1': 'outcome',
      '3': 2,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.ToolOutcome',
      '10': 'outcome'
    },
    {'1': 'revision', '3': 3, '4': 1, '5': 13, '10': 'revision'},
    {'1': 'attempt', '3': 4, '4': 1, '5': 13, '10': 'attempt'},
    {'1': 'created', '3': 5, '4': 1, '5': 13, '10': 'created'},
    {'1': 'elapsed_ms', '3': 6, '4': 1, '5': 13, '10': 'elapsedMs'},
    {'1': 'document', '3': 7, '4': 1, '5': 13, '10': 'document'},
    {'1': 'input_tokens', '3': 8, '4': 1, '5': 13, '10': 'inputTokens'},
    {'1': 'output_tokens', '3': 9, '4': 1, '5': 13, '10': 'outputTokens'},
  ],
};

/// Descriptor for `ToolEvent`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List toolEventDescriptor = $convert.base64Decode(
    'CglUb29sRXZlbnQSLwoEa2luZBgBIAEoDjIbLm9uYWdlbnRzLmxvY2FsLnYzLlRvb2xLaW5kUg'
    'RraW5kEjgKB291dGNvbWUYAiABKA4yHi5vbmFnZW50cy5sb2NhbC52My5Ub29sT3V0Y29tZVIH'
    'b3V0Y29tZRIaCghyZXZpc2lvbhgDIAEoDVIIcmV2aXNpb24SGAoHYXR0ZW1wdBgEIAEoDVIHYX'
    'R0ZW1wdBIYCgdjcmVhdGVkGAUgASgNUgdjcmVhdGVkEh0KCmVsYXBzZWRfbXMYBiABKA1SCWVs'
    'YXBzZWRNcxIaCghkb2N1bWVudBgHIAEoDVIIZG9jdW1lbnQSIQoMaW5wdXRfdG9rZW5zGAggAS'
    'gNUgtpbnB1dFRva2VucxIjCg1vdXRwdXRfdG9rZW5zGAkgASgNUgxvdXRwdXRUb2tlbnM=');

@$core.Deprecated('Use taskDescriptor instead')
const Task$json = {
  '1': 'Task',
  '2': [
    {
      '1': 'row',
      '3': 1,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.TaskRow',
      '10': 'row'
    },
    {
      '1': 'member',
      '3': 2,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.Member',
      '10': 'member'
    },
    {
      '1': 'sources',
      '3': 3,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.Source',
      '10': 'sources'
    },
    {
      '1': 'drafts',
      '3': 4,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.Draft',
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
      '6': '.onagents.local.v3.Team',
      '10': 'team'
    },
    {
      '1': 'step',
      '3': 10,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.Step',
      '10': 'step'
    },
    {
      '1': 'turns',
      '3': 11,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.Turn',
      '10': 'turns'
    },
    {'1': 'budget_exhausted', '3': 12, '4': 1, '5': 8, '10': 'budgetExhausted'},
    {
      '1': 'execution_device',
      '3': 14,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.DeviceProfile',
      '10': 'executionDevice'
    },
    {
      '1': 'interaction',
      '3': 13,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.Interaction',
      '10': 'interaction'
    },
    {
      '1': 'tools',
      '3': 15,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.TaskTools',
      '10': 'tools'
    },
    {
      '1': 'tool_events',
      '3': 16,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.ToolEvent',
      '10': 'toolEvents'
    },
  ],
};

/// Descriptor for `Task`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List taskDescriptor = $convert.base64Decode(
    'CgRUYXNrEiwKA3JvdxgBIAEoCzIaLm9uYWdlbnRzLmxvY2FsLnYzLlRhc2tSb3dSA3JvdxIxCg'
    'ZtZW1iZXIYAiABKAsyGS5vbmFnZW50cy5sb2NhbC52My5NZW1iZXJSBm1lbWJlchIzCgdzb3Vy'
    'Y2VzGAMgAygLMhkub25hZ2VudHMubG9jYWwudjMuU291cmNlUgdzb3VyY2VzEjAKBmRyYWZ0cx'
    'gEIAMoCzIYLm9uYWdlbnRzLmxvY2FsLnYzLkRyYWZ0UgZkcmFmdHMSIAoLaW5zdHJ1Y3Rpb24Y'
    'BSABKAlSC2luc3RydWN0aW9uEhQKBWVycm9yGAYgASgJUgVlcnJvchIaCghhdHRlbXB0cxgHIA'
    'EoDVIIYXR0ZW1wdHMSGAoHcGFydGlhbBgIIAEoCVIHcGFydGlhbBIrCgR0ZWFtGAkgASgLMhcu'
    'b25hZ2VudHMubG9jYWwudjMuVGVhbVIEdGVhbRIrCgRzdGVwGAogASgOMhcub25hZ2VudHMubG'
    '9jYWwudjMuU3RlcFIEc3RlcBItCgV0dXJucxgLIAMoCzIXLm9uYWdlbnRzLmxvY2FsLnYzLlR1'
    'cm5SBXR1cm5zEikKEGJ1ZGdldF9leGhhdXN0ZWQYDCABKAhSD2J1ZGdldEV4aGF1c3RlZBJLCh'
    'BleGVjdXRpb25fZGV2aWNlGA4gASgLMiAub25hZ2VudHMubG9jYWwudjMuRGV2aWNlUHJvZmls'
    'ZVIPZXhlY3V0aW9uRGV2aWNlEkAKC2ludGVyYWN0aW9uGA0gASgLMh4ub25hZ2VudHMubG9jYW'
    'wudjMuSW50ZXJhY3Rpb25SC2ludGVyYWN0aW9uEjIKBXRvb2xzGA8gASgLMhwub25hZ2VudHMu'
    'bG9jYWwudjMuVGFza1Rvb2xzUgV0b29scxI9Cgt0b29sX2V2ZW50cxgQIAMoCzIcLm9uYWdlbn'
    'RzLmxvY2FsLnYzLlRvb2xFdmVudFIKdG9vbEV2ZW50cw==');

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
      '6': '.onagents.local.v3.InstallStage',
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
    'NpemUYAyABKA1SBHNpemUSNQoFc3RhZ2UYBCABKA4yHy5vbmFnZW50cy5sb2NhbC52My5JbnN0'
    'YWxsU3RhZ2VSBXN0YWdlEhoKCHJlY2VpdmVkGAUgASgNUghyZWNlaXZlZBIUCgVlcnJvchgGIA'
    'EoCVIFZXJyb3ISGQoIZGlza19taWIYByABKA1SB2Rpc2tNaWISHQoKbWVtb3J5X21pYhgIIAEo'
    'DVIJbWVtb3J5TWliEi4KE3JlcXVpcmVkX21lbW9yeV9taWIYCSABKA1SEXJlcXVpcmVkTWVtb3'
    'J5TWliEhYKBmVuZ2luZRgKIAEoCFIGZW5naW5lEhsKCWZpbGVfbmFtZRgLIAEoCVIIZmlsZU5h'
    'bWU=');

@$core.Deprecated('Use hostCapabilitiesDescriptor instead')
const HostCapabilities$json = {
  '1': 'HostCapabilities',
  '2': [
    {'1': 'account_backup', '3': 220, '4': 1, '5': 8, '10': 'accountBackup'},
    {'1': 'inference', '3': 1, '4': 1, '5': 8, '10': 'inference'},
    {'1': 'model_management', '3': 2, '4': 1, '5': 8, '10': 'modelManagement'},
    {'1': 'nearby_discovery', '3': 3, '4': 1, '5': 8, '10': 'nearbyDiscovery'},
    {'1': 'conversations', '3': 4, '4': 1, '5': 8, '10': 'conversations'},
    {'1': 'account_link', '3': 5, '4': 1, '5': 8, '10': 'accountLink'},
    {'1': 'host_inspection', '3': 6, '4': 1, '5': 8, '10': 'hostInspection'},
    {'1': 'task_tools', '3': 7, '4': 1, '5': 8, '10': 'taskTools'},
    {'1': 'device_only', '3': 8, '4': 1, '5': 8, '10': 'deviceOnly'},
    {'1': 'device_naming', '3': 9, '4': 1, '5': 8, '10': 'deviceNaming'},
    {'1': 'model_control', '3': 240, '4': 1, '5': 8, '10': 'modelControl'},
    {
      '1': 'device_attachments',
      '3': 270,
      '4': 1,
      '5': 8,
      '10': 'deviceAttachments'
    },
    {'1': 'scoped_tools', '3': 260, '4': 1, '5': 8, '10': 'scopedTools'},
    {
      '1': 'harness_management',
      '3': 150,
      '4': 1,
      '5': 8,
      '10': 'harnessManagement'
    },
  ],
};

/// Descriptor for `HostCapabilities`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List hostCapabilitiesDescriptor = $convert.base64Decode(
    'ChBIb3N0Q2FwYWJpbGl0aWVzEiYKDmFjY291bnRfYmFja3VwGNwBIAEoCFINYWNjb3VudEJhY2'
    't1cBIcCglpbmZlcmVuY2UYASABKAhSCWluZmVyZW5jZRIpChBtb2RlbF9tYW5hZ2VtZW50GAIg'
    'ASgIUg9tb2RlbE1hbmFnZW1lbnQSKQoQbmVhcmJ5X2Rpc2NvdmVyeRgDIAEoCFIPbmVhcmJ5RG'
    'lzY292ZXJ5EiQKDWNvbnZlcnNhdGlvbnMYBCABKAhSDWNvbnZlcnNhdGlvbnMSIQoMYWNjb3Vu'
    'dF9saW5rGAUgASgIUgthY2NvdW50TGluaxInCg9ob3N0X2luc3BlY3Rpb24YBiABKAhSDmhvc3'
    'RJbnNwZWN0aW9uEh0KCnRhc2tfdG9vbHMYByABKAhSCXRhc2tUb29scxIfCgtkZXZpY2Vfb25s'
    'eRgIIAEoCFIKZGV2aWNlT25seRIjCg1kZXZpY2VfbmFtaW5nGAkgASgIUgxkZXZpY2VOYW1pbm'
    'cSJAoNbW9kZWxfY29udHJvbBjwASABKAhSDG1vZGVsQ29udHJvbBIuChJkZXZpY2VfYXR0YWNo'
    'bWVudHMYjgIgASgIUhFkZXZpY2VBdHRhY2htZW50cxIiCgxzY29wZWRfdG9vbHMYhAIgASgIUg'
    'tzY29wZWRUb29scxIuChJoYXJuZXNzX21hbmFnZW1lbnQYlgEgASgIUhFoYXJuZXNzTWFuYWdl'
    'bWVudA==');

@$core.Deprecated('Use taskRecipientDescriptor instead')
const TaskRecipient$json = {
  '1': 'TaskRecipient',
  '2': [
    {'1': 'binding', '3': 1, '4': 1, '5': 9, '10': 'binding'},
    {'1': 'label', '3': 2, '4': 1, '5': 9, '10': 'label'},
    {'1': 'external', '3': 3, '4': 1, '5': 8, '10': 'external'},
  ],
};

/// Descriptor for `TaskRecipient`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List taskRecipientDescriptor = $convert.base64Decode(
    'Cg1UYXNrUmVjaXBpZW50EhgKB2JpbmRpbmcYASABKAlSB2JpbmRpbmcSFAoFbGFiZWwYAiABKA'
    'lSBWxhYmVsEhoKCGV4dGVybmFsGAMgASgIUghleHRlcm5hbA==');

@$core.Deprecated('Use inferenceUsageEntryDescriptor instead')
const InferenceUsageEntry$json = {
  '1': 'InferenceUsageEntry',
  '2': [
    {'1': 'task', '3': 1, '4': 1, '5': 9, '10': 'task'},
    {'1': 'member', '3': 2, '4': 1, '5': 9, '10': 'member'},
    {'1': 'model', '3': 3, '4': 1, '5': 9, '10': 'model'},
    {'1': 'external', '3': 4, '4': 1, '5': 8, '10': 'external'},
    {'1': 'calls', '3': 5, '4': 1, '5': 13, '10': 'calls'},
    {'1': 'input_tokens', '3': 6, '4': 1, '5': 4, '10': 'inputTokens'},
    {'1': 'output_tokens', '3': 7, '4': 1, '5': 4, '10': 'outputTokens'},
    {'1': 'missing_usage', '3': 8, '4': 1, '5': 13, '10': 'missingUsage'},
    {'1': 'member_id', '3': 9, '4': 1, '5': 9, '10': 'memberId'},
    {'1': 'model_id', '3': 10, '4': 1, '5': 9, '10': 'modelId'},
  ],
};

/// Descriptor for `InferenceUsageEntry`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List inferenceUsageEntryDescriptor = $convert.base64Decode(
    'ChNJbmZlcmVuY2VVc2FnZUVudHJ5EhIKBHRhc2sYASABKAlSBHRhc2sSFgoGbWVtYmVyGAIgAS'
    'gJUgZtZW1iZXISFAoFbW9kZWwYAyABKAlSBW1vZGVsEhoKCGV4dGVybmFsGAQgASgIUghleHRl'
    'cm5hbBIUCgVjYWxscxgFIAEoDVIFY2FsbHMSIQoMaW5wdXRfdG9rZW5zGAYgASgEUgtpbnB1dF'
    'Rva2VucxIjCg1vdXRwdXRfdG9rZW5zGAcgASgEUgxvdXRwdXRUb2tlbnMSIwoNbWlzc2luZ191'
    'c2FnZRgIIAEoDVIMbWlzc2luZ1VzYWdlEhsKCW1lbWJlcl9pZBgJIAEoCVIIbWVtYmVySWQSGQ'
    'oIbW9kZWxfaWQYCiABKAlSB21vZGVsSWQ=');

@$core.Deprecated('Use inferenceQueueControlDescriptor instead')
const InferenceQueueControl$json = {
  '1': 'InferenceQueueControl',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 9, '10': 'id'},
    {'1': 'revision', '3': 2, '4': 1, '5': 13, '10': 'revision'},
    {'1': 'cancel', '3': 3, '4': 1, '5': 8, '10': 'cancel'},
    {
      '1': 'limits',
      '3': 4,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.InferenceRunLimits',
      '10': 'limits'
    },
    {'1': 'confirm', '3': 5, '4': 1, '5': 8, '10': 'confirm'},
    {'1': 'recipient', '3': 6, '4': 1, '5': 9, '10': 'recipient'},
  ],
};

/// Descriptor for `InferenceQueueControl`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List inferenceQueueControlDescriptor = $convert.base64Decode(
    'ChVJbmZlcmVuY2VRdWV1ZUNvbnRyb2wSDgoCaWQYASABKAlSAmlkEhoKCHJldmlzaW9uGAIgAS'
    'gNUghyZXZpc2lvbhIWCgZjYW5jZWwYAyABKAhSBmNhbmNlbBI9CgZsaW1pdHMYBCABKAsyJS5v'
    'bmFnZW50cy5sb2NhbC52My5JbmZlcmVuY2VSdW5MaW1pdHNSBmxpbWl0cxIYCgdjb25maXJtGA'
    'UgASgIUgdjb25maXJtEhwKCXJlY2lwaWVudBgGIAEoCVIJcmVjaXBpZW50');

@$core.Deprecated('Use inferenceQueueRowDescriptor instead')
const InferenceQueueRow$json = {
  '1': 'InferenceQueueRow',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 9, '10': 'id'},
    {'1': 'label', '3': 2, '4': 1, '5': 9, '10': 'label'},
    {'1': 'revision', '3': 3, '4': 1, '5': 13, '10': 'revision'},
    {'1': 'paused', '3': 4, '4': 1, '5': 8, '10': 'paused'},
    {'1': 'reason', '3': 5, '4': 1, '5': 9, '10': 'reason'},
    {
      '1': 'limits',
      '3': 6,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.InferenceRunLimits',
      '10': 'limits'
    },
    {'1': 'calls', '3': 7, '4': 1, '5': 13, '10': 'calls'},
    {'1': 'task_id', '3': 8, '4': 1, '5': 13, '10': 'taskId'},
    {'1': 'ended', '3': 9, '4': 1, '5': 8, '10': 'ended'},
  ],
};

/// Descriptor for `InferenceQueueRow`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List inferenceQueueRowDescriptor = $convert.base64Decode(
    'ChFJbmZlcmVuY2VRdWV1ZVJvdxIOCgJpZBgBIAEoCVICaWQSFAoFbGFiZWwYAiABKAlSBWxhYm'
    'VsEhoKCHJldmlzaW9uGAMgASgNUghyZXZpc2lvbhIWCgZwYXVzZWQYBCABKAhSBnBhdXNlZBIW'
    'CgZyZWFzb24YBSABKAlSBnJlYXNvbhI9CgZsaW1pdHMYBiABKAsyJS5vbmFnZW50cy5sb2NhbC'
    '52My5JbmZlcmVuY2VSdW5MaW1pdHNSBmxpbWl0cxIUCgVjYWxscxgHIAEoDVIFY2FsbHMSFwoH'
    'dGFza19pZBgIIAEoDVIGdGFza0lkEhQKBWVuZGVkGAkgASgIUgVlbmRlZA==');

@$core.Deprecated('Use localInferenceQueueDescriptor instead')
const LocalInferenceQueue$json = {
  '1': 'LocalInferenceQueue',
  '2': [
    {
      '1': 'rows',
      '3': 1,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.InferenceQueueRow',
      '10': 'rows'
    },
  ],
};

/// Descriptor for `LocalInferenceQueue`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List localInferenceQueueDescriptor = $convert.base64Decode(
    'ChNMb2NhbEluZmVyZW5jZVF1ZXVlEjgKBHJvd3MYASADKAsyJC5vbmFnZW50cy5sb2NhbC52My'
    '5JbmZlcmVuY2VRdWV1ZVJvd1IEcm93cw==');

@$core.Deprecated('Use snapshotDescriptor instead')
const Snapshot$json = {
  '1': 'Snapshot',
  '2': [
    {
      '1': 'inference_queue',
      '3': 101,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.LocalInferenceQueue',
      '10': 'inferenceQueue'
    },
    {
      '1': 'inference_usage',
      '3': 100,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.InferenceUsageEntry',
      '10': 'inferenceUsage'
    },
    {
      '1': 'member',
      '3': 1,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.Member',
      '10': 'member'
    },
    {
      '1': 'model',
      '3': 2,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.Model',
      '10': 'model'
    },
    {
      '1': 'history',
      '3': 3,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.TaskRow',
      '10': 'history'
    },
    {'1': 'total', '3': 4, '4': 1, '5': 13, '10': 'total'},
    {'1': 'busy_task', '3': 5, '4': 1, '5': 13, '10': 'busyTask'},
    {
      '1': 'selected',
      '3': 6,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.Task',
      '10': 'selected'
    },
    {'1': 'activity_id', '3': 7, '4': 1, '5': 9, '10': 'activityId'},
    {
      '1': 'teams',
      '3': 8,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.Team',
      '10': 'teams'
    },
    {
      '1': 'pending_by_team',
      '3': 9,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.Snapshot.PendingByTeamEntry',
      '10': 'pendingByTeam'
    },
    {
      '1': 'session',
      '3': 10,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.SessionView',
      '10': 'session'
    },
    {
      '1': 'discovery',
      '3': 12,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.DiscoveryView',
      '10': 'discovery'
    },
    {
      '1': 'device',
      '3': 11,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.DeviceProfile',
      '10': 'device'
    },
    {
      '1': 'capabilities',
      '3': 13,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.HostCapabilities',
      '10': 'capabilities'
    },
    {
      '1': 'hosts',
      '3': 14,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.HostDirectory',
      '10': 'hosts'
    },
    {
      '1': 'local_model',
      '3': 15,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.Model',
      '10': 'localModel'
    },
    {'1': 'api_ready', '3': 16, '4': 1, '5': 8, '10': 'apiReady'},
    {'1': 'api_default', '3': 17, '4': 1, '5': 8, '10': 'apiDefault'},
    {
      '1': 'task_recipient',
      '3': 18,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.TaskRecipient',
      '10': 'taskRecipient'
    },
    {
      '1': 'acp',
      '3': 19,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.AcpService',
      '10': 'acp'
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
    'CghTbmFwc2hvdBJPCg9pbmZlcmVuY2VfcXVldWUYZSABKAsyJi5vbmFnZW50cy5sb2NhbC52My'
    '5Mb2NhbEluZmVyZW5jZVF1ZXVlUg5pbmZlcmVuY2VRdWV1ZRJPCg9pbmZlcmVuY2VfdXNhZ2UY'
    'ZCADKAsyJi5vbmFnZW50cy5sb2NhbC52My5JbmZlcmVuY2VVc2FnZUVudHJ5Ug5pbmZlcmVuY2'
    'VVc2FnZRIxCgZtZW1iZXIYASABKAsyGS5vbmFnZW50cy5sb2NhbC52My5NZW1iZXJSBm1lbWJl'
    'chIuCgVtb2RlbBgCIAEoCzIYLm9uYWdlbnRzLmxvY2FsLnYzLk1vZGVsUgVtb2RlbBI0CgdoaX'
    'N0b3J5GAMgAygLMhoub25hZ2VudHMubG9jYWwudjMuVGFza1Jvd1IHaGlzdG9yeRIUCgV0b3Rh'
    'bBgEIAEoDVIFdG90YWwSGwoJYnVzeV90YXNrGAUgASgNUghidXN5VGFzaxIzCghzZWxlY3RlZB'
    'gGIAEoCzIXLm9uYWdlbnRzLmxvY2FsLnYzLlRhc2tSCHNlbGVjdGVkEh8KC2FjdGl2aXR5X2lk'
    'GAcgASgJUgphY3Rpdml0eUlkEi0KBXRlYW1zGAggAygLMhcub25hZ2VudHMubG9jYWwudjMuVG'
    'VhbVIFdGVhbXMSVgoPcGVuZGluZ19ieV90ZWFtGAkgAygLMi4ub25hZ2VudHMubG9jYWwudjMu'
    'U25hcHNob3QuUGVuZGluZ0J5VGVhbUVudHJ5Ug1wZW5kaW5nQnlUZWFtEjgKB3Nlc3Npb24YCi'
    'ABKAsyHi5vbmFnZW50cy5sb2NhbC52My5TZXNzaW9uVmlld1IHc2Vzc2lvbhI+CglkaXNjb3Zl'
    'cnkYDCABKAsyIC5vbmFnZW50cy5sb2NhbC52My5EaXNjb3ZlcnlWaWV3UglkaXNjb3ZlcnkSOA'
    'oGZGV2aWNlGAsgASgLMiAub25hZ2VudHMubG9jYWwudjMuRGV2aWNlUHJvZmlsZVIGZGV2aWNl'
    'EkcKDGNhcGFiaWxpdGllcxgNIAEoCzIjLm9uYWdlbnRzLmxvY2FsLnYzLkhvc3RDYXBhYmlsaX'
    'RpZXNSDGNhcGFiaWxpdGllcxI2CgVob3N0cxgOIAEoCzIgLm9uYWdlbnRzLmxvY2FsLnYzLkhv'
    'c3REaXJlY3RvcnlSBWhvc3RzEjkKC2xvY2FsX21vZGVsGA8gASgLMhgub25hZ2VudHMubG9jYW'
    'wudjMuTW9kZWxSCmxvY2FsTW9kZWwSGwoJYXBpX3JlYWR5GBAgASgIUghhcGlSZWFkeRIfCgth'
    'cGlfZGVmYXVsdBgRIAEoCFIKYXBpRGVmYXVsdBJHCg50YXNrX3JlY2lwaWVudBgSIAEoCzIgLm'
    '9uYWdlbnRzLmxvY2FsLnYzLlRhc2tSZWNpcGllbnRSDXRhc2tSZWNpcGllbnQSLwoDYWNwGBMg'
    'ASgLMh0ub25hZ2VudHMubG9jYWwudjMuQWNwU2VydmljZVIDYWNwGkAKElBlbmRpbmdCeVRlYW'
    '1FbnRyeRIQCgNrZXkYASABKA1SA2tleRIUCgV2YWx1ZRgCIAEoDVIFdmFsdWU6AjgB');

@$core.Deprecated('Use replyDescriptor instead')
const Reply$json = {
  '1': 'Reply',
  '2': [
    {
      '1': 'archive',
      '3': 220,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.ArchiveResult',
      '10': 'archive'
    },
    {'1': 'version', '3': 1, '4': 1, '5': 13, '10': 'version'},
    {'1': 'error', '3': 2, '4': 1, '5': 9, '10': 'error'},
    {
      '1': 'snapshot',
      '3': 3,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.Snapshot',
      '10': 'snapshot'
    },
    {'1': 'stopping', '3': 4, '4': 1, '5': 8, '10': 'stopping'},
    {
      '1': 'conversation',
      '3': 5,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.ConversationView',
      '10': 'conversation'
    },
    {
      '1': 'account_link',
      '3': 6,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.LinkState',
      '10': 'accountLink'
    },
    {
      '1': 'inspection',
      '3': 7,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.InspectionResult',
      '10': 'inspection'
    },
    {
      '1': 'device_name',
      '3': 8,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.DeviceNameResult',
      '10': 'deviceName'
    },
    {
      '1': 'harness',
      '3': 150,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.HarnessDirectory',
      '10': 'harness'
    },
    {
      '1': 'device_models',
      '3': 240,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.ModelReport',
      '10': 'deviceModels'
    },
    {
      '1': 'tool_access',
      '3': 260,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.ToolAccessReply',
      '10': 'toolAccess'
    },
    {
      '1': 'attachment',
      '3': 270,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.AttachmentReply',
      '10': 'attachment'
    },
  ],
};

/// Descriptor for `Reply`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List replyDescriptor = $convert.base64Decode(
    'CgVSZXBseRI7CgdhcmNoaXZlGNwBIAEoCzIgLm9uYWdlbnRzLmxvY2FsLnYzLkFyY2hpdmVSZX'
    'N1bHRSB2FyY2hpdmUSGAoHdmVyc2lvbhgBIAEoDVIHdmVyc2lvbhIUCgVlcnJvchgCIAEoCVIF'
    'ZXJyb3ISNwoIc25hcHNob3QYAyABKAsyGy5vbmFnZW50cy5sb2NhbC52My5TbmFwc2hvdFIIc2'
    '5hcHNob3QSGgoIc3RvcHBpbmcYBCABKAhSCHN0b3BwaW5nEkcKDGNvbnZlcnNhdGlvbhgFIAEo'
    'CzIjLm9uYWdlbnRzLmxvY2FsLnYzLkNvbnZlcnNhdGlvblZpZXdSDGNvbnZlcnNhdGlvbhI/Cg'
    'xhY2NvdW50X2xpbmsYBiABKAsyHC5vbmFnZW50cy5sb2NhbC52My5MaW5rU3RhdGVSC2FjY291'
    'bnRMaW5rEkMKCmluc3BlY3Rpb24YByABKAsyIy5vbmFnZW50cy5sb2NhbC52My5JbnNwZWN0aW'
    '9uUmVzdWx0UgppbnNwZWN0aW9uEkQKC2RldmljZV9uYW1lGAggASgLMiMub25hZ2VudHMubG9j'
    'YWwudjMuRGV2aWNlTmFtZVJlc3VsdFIKZGV2aWNlTmFtZRI+CgdoYXJuZXNzGJYBIAEoCzIjLm'
    '9uYWdlbnRzLmxvY2FsLnYzLkhhcm5lc3NEaXJlY3RvcnlSB2hhcm5lc3MSRAoNZGV2aWNlX21v'
    'ZGVscxjwASABKAsyHi5vbmFnZW50cy5sb2NhbC52My5Nb2RlbFJlcG9ydFIMZGV2aWNlTW9kZW'
    'xzEkQKC3Rvb2xfYWNjZXNzGIQCIAEoCzIiLm9uYWdlbnRzLmxvY2FsLnYzLlRvb2xBY2Nlc3NS'
    'ZXBseVIKdG9vbEFjY2VzcxJDCgphdHRhY2htZW50GI4CIAEoCzIiLm9uYWdlbnRzLmxvY2FsLn'
    'YzLkF0dGFjaG1lbnRSZXBseVIKYXR0YWNobWVudA==');

@$core.Deprecated('Use attachmentCommandDescriptor instead')
const AttachmentCommand$json = {
  '1': 'AttachmentCommand',
  '2': [
    {'1': 'owner', '3': 1, '4': 1, '5': 9, '10': 'owner'},
    {'1': 'device_id', '3': 2, '4': 1, '5': 9, '10': 'deviceId'},
    {'1': 'host_id', '3': 3, '4': 1, '5': 9, '10': 'hostId'},
    {
      '1': 'action',
      '3': 4,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.AttachmentAction',
      '10': 'action'
    },
    {'1': 'request_id', '3': 5, '4': 1, '5': 9, '10': 'requestId'},
    {'1': 'id', '3': 6, '4': 1, '5': 9, '10': 'id'},
    {'1': 'revision', '3': 7, '4': 1, '5': 13, '10': 'revision'},
    {
      '1': 'source',
      '3': 8,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.ToolAccessCommand',
      '10': 'source'
    },
  ],
};

/// Descriptor for `AttachmentCommand`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List attachmentCommandDescriptor = $convert.base64Decode(
    'ChFBdHRhY2htZW50Q29tbWFuZBIUCgVvd25lchgBIAEoCVIFb3duZXISGwoJZGV2aWNlX2lkGA'
    'IgASgJUghkZXZpY2VJZBIXCgdob3N0X2lkGAMgASgJUgZob3N0SWQSOwoGYWN0aW9uGAQgASgO'
    'MiMub25hZ2VudHMubG9jYWwudjMuQXR0YWNobWVudEFjdGlvblIGYWN0aW9uEh0KCnJlcXVlc3'
    'RfaWQYBSABKAlSCXJlcXVlc3RJZBIOCgJpZBgGIAEoCVICaWQSGgoIcmV2aXNpb24YByABKA1S'
    'CHJldmlzaW9uEjwKBnNvdXJjZRgIIAEoCzIkLm9uYWdlbnRzLmxvY2FsLnYzLlRvb2xBY2Nlc3'
    'NDb21tYW5kUgZzb3VyY2U=');

@$core.Deprecated('Use attachmentCardDescriptor instead')
const AttachmentCard$json = {
  '1': 'AttachmentCard',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 9, '10': 'id'},
    {'1': 'revision', '3': 2, '4': 1, '5': 13, '10': 'revision'},
    {'1': 'name', '3': 3, '4': 1, '5': 9, '10': 'name'},
    {'1': 'media_type', '3': 4, '4': 1, '5': 9, '10': 'mediaType'},
    {'1': 'bytes', '3': 5, '4': 1, '5': 13, '10': 'bytes'},
    {'1': 'expires', '3': 6, '4': 1, '5': 13, '10': 'expires'},
    {
      '1': 'kind',
      '3': 7,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.AccessKind',
      '10': 'kind'
    },
  ],
};

/// Descriptor for `AttachmentCard`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List attachmentCardDescriptor = $convert.base64Decode(
    'Cg5BdHRhY2htZW50Q2FyZBIOCgJpZBgBIAEoCVICaWQSGgoIcmV2aXNpb24YAiABKA1SCHJldm'
    'lzaW9uEhIKBG5hbWUYAyABKAlSBG5hbWUSHQoKbWVkaWFfdHlwZRgEIAEoCVIJbWVkaWFUeXBl'
    'EhQKBWJ5dGVzGAUgASgNUgVieXRlcxIYCgdleHBpcmVzGAYgASgNUgdleHBpcmVzEjEKBGtpbm'
    'QYByABKA4yHS5vbmFnZW50cy5sb2NhbC52My5BY2Nlc3NLaW5kUgRraW5k');

@$core.Deprecated('Use attachmentReplyDescriptor instead')
const AttachmentReply$json = {
  '1': 'AttachmentReply',
  '2': [
    {
      '1': 'state',
      '3': 1,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.AttachmentState',
      '10': 'state'
    },
    {
      '1': 'cards',
      '3': 2,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.AttachmentCard',
      '10': 'cards'
    },
    {'1': 'request_id', '3': 3, '4': 1, '5': 9, '10': 'requestId'},
    {'1': 'content', '3': 4, '4': 1, '5': 12, '10': 'content'},
    {'1': 'lease_seconds', '3': 5, '4': 1, '5': 13, '10': 'leaseSeconds'},
  ],
};

/// Descriptor for `AttachmentReply`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List attachmentReplyDescriptor = $convert.base64Decode(
    'Cg9BdHRhY2htZW50UmVwbHkSOAoFc3RhdGUYASABKA4yIi5vbmFnZW50cy5sb2NhbC52My5BdH'
    'RhY2htZW50U3RhdGVSBXN0YXRlEjcKBWNhcmRzGAIgAygLMiEub25hZ2VudHMubG9jYWwudjMu'
    'QXR0YWNobWVudENhcmRSBWNhcmRzEh0KCnJlcXVlc3RfaWQYAyABKAlSCXJlcXVlc3RJZBIYCg'
    'djb250ZW50GAQgASgMUgdjb250ZW50EiMKDWxlYXNlX3NlY29uZHMYBSABKA1SDGxlYXNlU2Vj'
    'b25kcw==');

@$core.Deprecated('Use toolAccessCommandDescriptor instead')
const ToolAccessCommand$json = {
  '1': 'ToolAccessCommand',
  '2': [
    {'1': 'owner', '3': 1, '4': 1, '5': 9, '10': 'owner'},
    {'1': 'agent_id', '3': 2, '4': 1, '5': 9, '10': 'agentId'},
    {'1': 'task_id', '3': 3, '4': 1, '5': 13, '10': 'taskId'},
    {'1': 'revision', '3': 4, '4': 1, '5': 13, '10': 'revision'},
    {
      '1': 'action',
      '3': 5,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.AccessAction',
      '10': 'action'
    },
    {'1': 'receipt', '3': 6, '4': 1, '5': 9, '10': 'receipt'},
    {
      '1': 'kind',
      '3': 7,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.AccessKind',
      '10': 'kind'
    },
    {'1': 'directory', '3': 8, '4': 1, '5': 9, '10': 'directory'},
    {'1': 'target', '3': 9, '4': 1, '5': 9, '10': 'target'},
    {'1': 'text', '3': 10, '4': 1, '5': 9, '10': 'text'},
    {'1': 'seconds', '3': 11, '4': 1, '5': 13, '10': 'seconds'},
    {
      '1': 'directory_bookmark',
      '3': 12,
      '4': 1,
      '5': 12,
      '10': 'directoryBookmark'
    },
    {'1': 'file_bookmark', '3': 13, '4': 1, '5': 12, '10': 'fileBookmark'},
  ],
};

/// Descriptor for `ToolAccessCommand`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List toolAccessCommandDescriptor = $convert.base64Decode(
    'ChFUb29sQWNjZXNzQ29tbWFuZBIUCgVvd25lchgBIAEoCVIFb3duZXISGQoIYWdlbnRfaWQYAi'
    'ABKAlSB2FnZW50SWQSFwoHdGFza19pZBgDIAEoDVIGdGFza0lkEhoKCHJldmlzaW9uGAQgASgN'
    'UghyZXZpc2lvbhI3CgZhY3Rpb24YBSABKA4yHy5vbmFnZW50cy5sb2NhbC52My5BY2Nlc3NBY3'
    'Rpb25SBmFjdGlvbhIYCgdyZWNlaXB0GAYgASgJUgdyZWNlaXB0EjEKBGtpbmQYByABKA4yHS5v'
    'bmFnZW50cy5sb2NhbC52My5BY2Nlc3NLaW5kUgRraW5kEhwKCWRpcmVjdG9yeRgIIAEoCVIJZG'
    'lyZWN0b3J5EhYKBnRhcmdldBgJIAEoCVIGdGFyZ2V0EhIKBHRleHQYCiABKAlSBHRleHQSGAoH'
    'c2Vjb25kcxgLIAEoDVIHc2Vjb25kcxItChJkaXJlY3RvcnlfYm9va21hcmsYDCABKAxSEWRpcm'
    'VjdG9yeUJvb2ttYXJrEiMKDWZpbGVfYm9va21hcmsYDSABKAxSDGZpbGVCb29rbWFyaw==');

@$core.Deprecated('Use accessReceiptDescriptor instead')
const AccessReceipt$json = {
  '1': 'AccessReceipt',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 9, '10': 'id'},
    {
      '1': 'kind',
      '3': 2,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.AccessKind',
      '10': 'kind'
    },
    {
      '1': 'phase',
      '3': 3,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.AccessPhase',
      '10': 'phase'
    },
    {'1': 'created', '3': 4, '4': 1, '5': 13, '10': 'created'},
    {'1': 'expires', '3': 5, '4': 1, '5': 13, '10': 'expires'},
    {'1': 'actor', '3': 6, '4': 1, '5': 9, '10': 'actor'},
    {'1': 'target', '3': 7, '4': 1, '5': 9, '10': 'target'},
    {'1': 'location', '3': 8, '4': 1, '5': 9, '10': 'location'},
    {'1': 'impact', '3': 9, '4': 1, '5': 9, '10': 'impact'},
    {'1': 'recipient', '3': 10, '4': 1, '5': 9, '10': 'recipient'},
    {'1': 'bytes', '3': 11, '4': 1, '5': 13, '10': 'bytes'},
    {'1': 'seconds', '3': 12, '4': 1, '5': 13, '10': 'seconds'},
    {'1': 'timeout_seconds', '3': 13, '4': 1, '5': 13, '10': 'timeoutSeconds'},
    {'1': 'command', '3': 14, '4': 1, '5': 9, '10': 'command'},
    {'1': 'recovery', '3': 15, '4': 1, '5': 9, '10': 'recovery'},
    {'1': 'issue', '3': 16, '4': 1, '5': 9, '10': 'issue'},
    {'1': 'revision', '3': 17, '4': 1, '5': 13, '10': 'revision'},
  ],
};

/// Descriptor for `AccessReceipt`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List accessReceiptDescriptor = $convert.base64Decode(
    'Cg1BY2Nlc3NSZWNlaXB0Eg4KAmlkGAEgASgJUgJpZBIxCgRraW5kGAIgASgOMh0ub25hZ2VudH'
    'MubG9jYWwudjMuQWNjZXNzS2luZFIEa2luZBI0CgVwaGFzZRgDIAEoDjIeLm9uYWdlbnRzLmxv'
    'Y2FsLnYzLkFjY2Vzc1BoYXNlUgVwaGFzZRIYCgdjcmVhdGVkGAQgASgNUgdjcmVhdGVkEhgKB2'
    'V4cGlyZXMYBSABKA1SB2V4cGlyZXMSFAoFYWN0b3IYBiABKAlSBWFjdG9yEhYKBnRhcmdldBgH'
    'IAEoCVIGdGFyZ2V0EhoKCGxvY2F0aW9uGAggASgJUghsb2NhdGlvbhIWCgZpbXBhY3QYCSABKA'
    'lSBmltcGFjdBIcCglyZWNpcGllbnQYCiABKAlSCXJlY2lwaWVudBIUCgVieXRlcxgLIAEoDVIF'
    'Ynl0ZXMSGAoHc2Vjb25kcxgMIAEoDVIHc2Vjb25kcxInCg90aW1lb3V0X3NlY29uZHMYDSABKA'
    '1SDnRpbWVvdXRTZWNvbmRzEhgKB2NvbW1hbmQYDiABKAlSB2NvbW1hbmQSGgoIcmVjb3ZlcnkY'
    'DyABKAlSCHJlY292ZXJ5EhQKBWlzc3VlGBAgASgJUgVpc3N1ZRIaCghyZXZpc2lvbhgRIAEoDV'
    'IIcmV2aXNpb24=');

@$core.Deprecated('Use toolAccessReplyDescriptor instead')
const ToolAccessReply$json = {
  '1': 'ToolAccessReply',
  '2': [
    {'1': 'workspace', '3': 1, '4': 1, '5': 9, '10': 'workspace'},
    {
      '1': 'items',
      '3': 2,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.AccessReceipt',
      '10': 'items'
    },
    {'1': 'receipt', '3': 3, '4': 1, '5': 9, '10': 'receipt'},
    {'1': 'media_type', '3': 4, '4': 1, '5': 9, '10': 'mediaType'},
    {'1': 'content', '3': 5, '4': 1, '5': 12, '10': 'content'},
  ],
};

/// Descriptor for `ToolAccessReply`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List toolAccessReplyDescriptor = $convert.base64Decode(
    'Cg9Ub29sQWNjZXNzUmVwbHkSHAoJd29ya3NwYWNlGAEgASgJUgl3b3Jrc3BhY2USNgoFaXRlbX'
    'MYAiADKAsyIC5vbmFnZW50cy5sb2NhbC52My5BY2Nlc3NSZWNlaXB0UgVpdGVtcxIYCgdyZWNl'
    'aXB0GAMgASgJUgdyZWNlaXB0Eh0KCm1lZGlhX3R5cGUYBCABKAlSCW1lZGlhVHlwZRIYCgdjb2'
    '50ZW50GAUgASgMUgdjb250ZW50');

@$core.Deprecated('Use deviceNameCommandDescriptor instead')
const DeviceNameCommand$json = {
  '1': 'DeviceNameCommand',
  '2': [
    {'1': 'owner', '3': 1, '4': 1, '5': 9, '10': 'owner'},
    {'1': 'device_id', '3': 2, '4': 1, '5': 9, '10': 'deviceId'},
    {'1': 'host_id', '3': 3, '4': 1, '5': 9, '10': 'hostId'},
    {
      '1': 'action',
      '3': 4,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.DeviceNameAction',
      '10': 'action'
    },
    {'1': 'revision', '3': 5, '4': 1, '5': 13, '10': 'revision'},
    {'1': 'name', '3': 6, '4': 1, '5': 9, '10': 'name'},
    {'1': 'request_id', '3': 7, '4': 1, '5': 9, '10': 'requestId'},
  ],
};

/// Descriptor for `DeviceNameCommand`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List deviceNameCommandDescriptor = $convert.base64Decode(
    'ChFEZXZpY2VOYW1lQ29tbWFuZBIUCgVvd25lchgBIAEoCVIFb3duZXISGwoJZGV2aWNlX2lkGA'
    'IgASgJUghkZXZpY2VJZBIXCgdob3N0X2lkGAMgASgJUgZob3N0SWQSOwoGYWN0aW9uGAQgASgO'
    'MiMub25hZ2VudHMubG9jYWwudjMuRGV2aWNlTmFtZUFjdGlvblIGYWN0aW9uEhoKCHJldmlzaW'
    '9uGAUgASgNUghyZXZpc2lvbhISCgRuYW1lGAYgASgJUgRuYW1lEh0KCnJlcXVlc3RfaWQYByAB'
    'KAlSCXJlcXVlc3RJZA==');

@$core.Deprecated('Use deviceNameResultDescriptor instead')
const DeviceNameResult$json = {
  '1': 'DeviceNameResult',
  '2': [
    {'1': 'device_id', '3': 1, '4': 1, '5': 9, '10': 'deviceId'},
    {'1': 'request_id', '3': 2, '4': 1, '5': 9, '10': 'requestId'},
    {
      '1': 'state',
      '3': 3,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.DeviceNameState',
      '10': 'state'
    },
    {'1': 'revision', '3': 4, '4': 1, '5': 13, '10': 'revision'},
    {'1': 'name', '3': 5, '4': 1, '5': 9, '10': 'name'},
  ],
};

/// Descriptor for `DeviceNameResult`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List deviceNameResultDescriptor = $convert.base64Decode(
    'ChBEZXZpY2VOYW1lUmVzdWx0EhsKCWRldmljZV9pZBgBIAEoCVIIZGV2aWNlSWQSHQoKcmVxdW'
    'VzdF9pZBgCIAEoCVIJcmVxdWVzdElkEjgKBXN0YXRlGAMgASgOMiIub25hZ2VudHMubG9jYWwu'
    'djMuRGV2aWNlTmFtZVN0YXRlUgVzdGF0ZRIaCghyZXZpc2lvbhgEIAEoDVIIcmV2aXNpb24SEg'
    'oEbmFtZRgFIAEoCVIEbmFtZQ==');

@$core.Deprecated('Use harnessCommandDescriptor instead')
const HarnessCommand$json = {
  '1': 'HarnessCommand',
  '2': [
    {'1': 'owner', '3': 1, '4': 1, '5': 9, '10': 'owner'},
    {'1': 'device_id', '3': 2, '4': 1, '5': 9, '10': 'deviceId'},
    {'1': 'host_id', '3': 3, '4': 1, '5': 9, '10': 'hostId'},
    {
      '1': 'action',
      '3': 4,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.HarnessAction',
      '10': 'action'
    },
    {'1': 'revision', '3': 5, '4': 1, '5': 13, '10': 'revision'},
    {'1': 'harness_id', '3': 6, '4': 1, '5': 9, '10': 'harnessId'},
    {'1': 'agent_id', '3': 7, '4': 1, '5': 9, '10': 'agentId'},
    {'1': 'name', '3': 8, '4': 1, '5': 9, '10': 'name'},
    {'1': 'request_id', '3': 9, '4': 1, '5': 9, '10': 'requestId'},
    {'1': 'grant', '3': 10, '4': 1, '5': 9, '10': 'grant'},
  ],
};

/// Descriptor for `HarnessCommand`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List harnessCommandDescriptor = $convert.base64Decode(
    'Cg5IYXJuZXNzQ29tbWFuZBIUCgVvd25lchgBIAEoCVIFb3duZXISGwoJZGV2aWNlX2lkGAIgAS'
    'gJUghkZXZpY2VJZBIXCgdob3N0X2lkGAMgASgJUgZob3N0SWQSOAoGYWN0aW9uGAQgASgOMiAu'
    'b25hZ2VudHMubG9jYWwudjMuSGFybmVzc0FjdGlvblIGYWN0aW9uEhoKCHJldmlzaW9uGAUgAS'
    'gNUghyZXZpc2lvbhIdCgpoYXJuZXNzX2lkGAYgASgJUgloYXJuZXNzSWQSGQoIYWdlbnRfaWQY'
    'ByABKAlSB2FnZW50SWQSEgoEbmFtZRgIIAEoCVIEbmFtZRIdCgpyZXF1ZXN0X2lkGAkgASgJUg'
    'lyZXF1ZXN0SWQSFAoFZ3JhbnQYCiABKAlSBWdyYW50');

@$core.Deprecated('Use harnessEntryDescriptor instead')
const HarnessEntry$json = {
  '1': 'HarnessEntry',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 9, '10': 'id'},
    {'1': 'enabled', '3': 2, '4': 1, '5': 8, '10': 'enabled'},
    {'1': 'available', '3': 3, '4': 1, '5': 8, '10': 'available'},
    {
      '1': 'service',
      '3': 4,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.AcpService',
      '10': 'service'
    },
    {'1': 'checked_at', '3': 5, '4': 1, '5': 13, '10': 'checkedAt'},
    {'1': 'busy', '3': 6, '4': 1, '5': 8, '10': 'busy'},
    {'1': 'connected', '3': 7, '4': 1, '5': 8, '10': 'connected'},
  ],
};

/// Descriptor for `HarnessEntry`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List harnessEntryDescriptor = $convert.base64Decode(
    'CgxIYXJuZXNzRW50cnkSDgoCaWQYASABKAlSAmlkEhgKB2VuYWJsZWQYAiABKAhSB2VuYWJsZW'
    'QSHAoJYXZhaWxhYmxlGAMgASgIUglhdmFpbGFibGUSNwoHc2VydmljZRgEIAEoCzIdLm9uYWdl'
    'bnRzLmxvY2FsLnYzLkFjcFNlcnZpY2VSB3NlcnZpY2USHQoKY2hlY2tlZF9hdBgFIAEoDVIJY2'
    'hlY2tlZEF0EhIKBGJ1c3kYBiABKAhSBGJ1c3kSHAoJY29ubmVjdGVkGAcgASgIUgljb25uZWN0'
    'ZWQ=');

@$core.Deprecated('Use managedAgentDescriptor instead')
const ManagedAgent$json = {
  '1': 'ManagedAgent',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 9, '10': 'id'},
    {'1': 'name', '3': 2, '4': 1, '5': 9, '10': 'name'},
    {'1': 'avatar', '3': 3, '4': 1, '5': 13, '10': 'avatar'},
    {'1': 'harness_id', '3': 4, '4': 1, '5': 9, '10': 'harnessId'},
    {'1': 'editable', '3': 5, '4': 1, '5': 8, '10': 'editable'},
    {'1': 'listed', '3': 6, '4': 1, '5': 8, '10': 'listed'},
  ],
};

/// Descriptor for `ManagedAgent`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List managedAgentDescriptor = $convert.base64Decode(
    'CgxNYW5hZ2VkQWdlbnQSDgoCaWQYASABKAlSAmlkEhIKBG5hbWUYAiABKAlSBG5hbWUSFgoGYX'
    'ZhdGFyGAMgASgNUgZhdmF0YXISHQoKaGFybmVzc19pZBgEIAEoCVIJaGFybmVzc0lkEhoKCGVk'
    'aXRhYmxlGAUgASgIUghlZGl0YWJsZRIWCgZsaXN0ZWQYBiABKAhSBmxpc3RlZA==');

@$core.Deprecated('Use harnessDirectoryDescriptor instead')
const HarnessDirectory$json = {
  '1': 'HarnessDirectory',
  '2': [
    {
      '1': 'state',
      '3': 1,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.HarnessState',
      '10': 'state'
    },
    {'1': 'revision', '3': 2, '4': 1, '5': 13, '10': 'revision'},
    {
      '1': 'entries',
      '3': 3,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.HarnessEntry',
      '10': 'entries'
    },
    {
      '1': 'agents',
      '3': 4,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.ManagedAgent',
      '10': 'agents'
    },
    {'1': 'installable', '3': 5, '4': 3, '5': 9, '10': 'installable'},
    {'1': 'seconds', '3': 6, '4': 1, '5': 13, '10': 'seconds'},
    {'1': 'request_id', '3': 7, '4': 1, '5': 9, '10': 'requestId'},
    {'1': 'grant', '3': 8, '4': 1, '5': 9, '10': 'grant'},
  ],
};

/// Descriptor for `HarnessDirectory`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List harnessDirectoryDescriptor = $convert.base64Decode(
    'ChBIYXJuZXNzRGlyZWN0b3J5EjUKBXN0YXRlGAEgASgOMh8ub25hZ2VudHMubG9jYWwudjMuSG'
    'FybmVzc1N0YXRlUgVzdGF0ZRIaCghyZXZpc2lvbhgCIAEoDVIIcmV2aXNpb24SOQoHZW50cmll'
    'cxgDIAMoCzIfLm9uYWdlbnRzLmxvY2FsLnYzLkhhcm5lc3NFbnRyeVIHZW50cmllcxI3CgZhZ2'
    'VudHMYBCADKAsyHy5vbmFnZW50cy5sb2NhbC52My5NYW5hZ2VkQWdlbnRSBmFnZW50cxIgCgtp'
    'bnN0YWxsYWJsZRgFIAMoCVILaW5zdGFsbGFibGUSGAoHc2Vjb25kcxgGIAEoDVIHc2Vjb25kcx'
    'IdCgpyZXF1ZXN0X2lkGAcgASgJUglyZXF1ZXN0SWQSFAoFZ3JhbnQYCCABKAlSBWdyYW50');

@$core.Deprecated('Use inspectionCommandDescriptor instead')
const InspectionCommand$json = {
  '1': 'InspectionCommand',
  '2': [
    {'1': 'owner', '3': 1, '4': 1, '5': 9, '10': 'owner'},
    {'1': 'device_id', '3': 2, '4': 1, '5': 9, '10': 'deviceId'},
    {'1': 'host_id', '3': 3, '4': 1, '5': 9, '10': 'hostId'},
    {
      '1': 'action',
      '3': 4,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.InspectionAction',
      '10': 'action'
    },
  ],
};

/// Descriptor for `InspectionCommand`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List inspectionCommandDescriptor = $convert.base64Decode(
    'ChFJbnNwZWN0aW9uQ29tbWFuZBIUCgVvd25lchgBIAEoCVIFb3duZXISGwoJZGV2aWNlX2lkGA'
    'IgASgJUghkZXZpY2VJZBIXCgdob3N0X2lkGAMgASgJUgZob3N0SWQSOwoGYWN0aW9uGAQgASgO'
    'MiMub25hZ2VudHMubG9jYWwudjMuSW5zcGVjdGlvbkFjdGlvblIGYWN0aW9u');

@$core.Deprecated('Use acpServiceDescriptor instead')
const AcpService$json = {
  '1': 'AcpService',
  '2': [
    {'1': 'name', '3': 1, '4': 1, '5': 9, '10': 'name'},
    {'1': 'title', '3': 2, '4': 1, '5': 9, '10': 'title'},
    {'1': 'version', '3': 3, '4': 1, '5': 9, '10': 'version'},
    {'1': 'protocol_version', '3': 4, '4': 1, '5': 13, '10': 'protocolVersion'},
    {'1': 'transport', '3': 5, '4': 1, '5': 9, '10': 'transport'},
    {'1': 'text_prompt', '3': 6, '4': 1, '5': 8, '10': 'textPrompt'},
    {'1': 'cancellation', '3': 7, '4': 1, '5': 8, '10': 'cancellation'},
    {'1': 'model_ready', '3': 8, '4': 1, '5': 8, '10': 'modelReady'},
    {
      '1': 'supported_protocol_versions',
      '3': 9,
      '4': 3,
      '5': 13,
      '10': 'supportedProtocolVersions'
    },
  ],
};

/// Descriptor for `AcpService`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List acpServiceDescriptor = $convert.base64Decode(
    'CgpBY3BTZXJ2aWNlEhIKBG5hbWUYASABKAlSBG5hbWUSFAoFdGl0bGUYAiABKAlSBXRpdGxlEh'
    'gKB3ZlcnNpb24YAyABKAlSB3ZlcnNpb24SKQoQcHJvdG9jb2xfdmVyc2lvbhgEIAEoDVIPcHJv'
    'dG9jb2xWZXJzaW9uEhwKCXRyYW5zcG9ydBgFIAEoCVIJdHJhbnNwb3J0Eh8KC3RleHRfcHJvbX'
    'B0GAYgASgIUgp0ZXh0UHJvbXB0EiIKDGNhbmNlbGxhdGlvbhgHIAEoCFIMY2FuY2VsbGF0aW9u'
    'Eh8KC21vZGVsX3JlYWR5GAggASgIUgptb2RlbFJlYWR5Ej4KG3N1cHBvcnRlZF9wcm90b2NvbF'
    '92ZXJzaW9ucxgJIAMoDVIZc3VwcG9ydGVkUHJvdG9jb2xWZXJzaW9ucw==');

@$core.Deprecated('Use hostReportDescriptor instead')
const HostReport$json = {
  '1': 'HostReport',
  '2': [
    {'1': 'default_model', '3': 1, '4': 1, '5': 9, '10': 'defaultModel'},
    {'1': 'api_default', '3': 2, '4': 1, '5': 8, '10': 'apiDefault'},
    {'1': 'api_configured', '3': 3, '4': 1, '5': 8, '10': 'apiConfigured'},
    {'1': 'local_supported', '3': 4, '4': 1, '5': 8, '10': 'localSupported'},
    {'1': 'local_ready', '3': 5, '4': 1, '5': 8, '10': 'localReady'},
    {
      '1': 'work',
      '3': 6,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.HostWork',
      '10': 'work'
    },
    {
      '1': 'acp',
      '3': 7,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.AcpService',
      '10': 'acp'
    },
  ],
};

/// Descriptor for `HostReport`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List hostReportDescriptor = $convert.base64Decode(
    'CgpIb3N0UmVwb3J0EiMKDWRlZmF1bHRfbW9kZWwYASABKAlSDGRlZmF1bHRNb2RlbBIfCgthcG'
    'lfZGVmYXVsdBgCIAEoCFIKYXBpRGVmYXVsdBIlCg5hcGlfY29uZmlndXJlZBgDIAEoCFINYXBp'
    'Q29uZmlndXJlZBInCg9sb2NhbF9zdXBwb3J0ZWQYBCABKAhSDmxvY2FsU3VwcG9ydGVkEh8KC2'
    'xvY2FsX3JlYWR5GAUgASgIUgpsb2NhbFJlYWR5Ei8KBHdvcmsYBiABKA4yGy5vbmFnZW50cy5s'
    'b2NhbC52My5Ib3N0V29ya1IEd29yaxIvCgNhY3AYByABKAsyHS5vbmFnZW50cy5sb2NhbC52My'
    '5BY3BTZXJ2aWNlUgNhY3A=');

@$core.Deprecated('Use inspectionResultDescriptor instead')
const InspectionResult$json = {
  '1': 'InspectionResult',
  '2': [
    {'1': 'device_id', '3': 1, '4': 1, '5': 9, '10': 'deviceId'},
    {'1': 'share_seconds', '3': 2, '4': 1, '5': 13, '10': 'shareSeconds'},
    {'1': 'request_id', '3': 3, '4': 1, '5': 9, '10': 'requestId'},
    {
      '1': 'state',
      '3': 4,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.InspectionState',
      '10': 'state'
    },
    {
      '1': 'report',
      '3': 5,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.HostReport',
      '10': 'report'
    },
    {'1': 'fresh_seconds', '3': 6, '4': 1, '5': 13, '10': 'freshSeconds'},
  ],
};

/// Descriptor for `InspectionResult`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List inspectionResultDescriptor = $convert.base64Decode(
    'ChBJbnNwZWN0aW9uUmVzdWx0EhsKCWRldmljZV9pZBgBIAEoCVIIZGV2aWNlSWQSIwoNc2hhcm'
    'Vfc2Vjb25kcxgCIAEoDVIMc2hhcmVTZWNvbmRzEh0KCnJlcXVlc3RfaWQYAyABKAlSCXJlcXVl'
    'c3RJZBI4CgVzdGF0ZRgEIAEoDjIiLm9uYWdlbnRzLmxvY2FsLnYzLkluc3BlY3Rpb25TdGF0ZV'
    'IFc3RhdGUSNQoGcmVwb3J0GAUgASgLMh0ub25hZ2VudHMubG9jYWwudjMuSG9zdFJlcG9ydFIG'
    'cmVwb3J0EiMKDWZyZXNoX3NlY29uZHMYBiABKA1SDGZyZXNoU2Vjb25kcw==');

@$core.Deprecated('Use chatAgentDescriptor instead')
const ChatAgent$json = {
  '1': 'ChatAgent',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 9, '10': 'id'},
    {'1': 'revision', '3': 2, '4': 1, '5': 13, '10': 'revision'},
    {
      '1': 'member',
      '3': 3,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.Member',
      '10': 'member'
    },
    {'1': 'role', '3': 4, '4': 1, '5': 9, '10': 'role'},
    {
      '1': 'backend',
      '3': 5,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.ChatBackend',
      '10': 'backend'
    },
    {'1': 'style', '3': 6, '4': 1, '5': 9, '10': 'style'},
    {
      '1': 'hidden_from_account',
      '3': 7,
      '4': 1,
      '5': 8,
      '9': 0,
      '10': 'hiddenFromAccount',
      '17': true
    },
    {
      '1': 'allow_remote_settings',
      '3': 8,
      '4': 1,
      '5': 8,
      '9': 1,
      '10': 'allowRemoteSettings',
      '17': true
    },
    {
      '1': 'tuning',
      '3': 9,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.AgentTuning',
      '10': 'tuning'
    },
    {'1': 'harness_id', '3': 150, '4': 1, '5': 9, '10': 'harnessId'},
  ],
  '8': [
    {'1': '_hidden_from_account'},
    {'1': '_allow_remote_settings'},
  ],
};

/// Descriptor for `ChatAgent`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List chatAgentDescriptor = $convert.base64Decode(
    'CglDaGF0QWdlbnQSDgoCaWQYASABKAlSAmlkEhoKCHJldmlzaW9uGAIgASgNUghyZXZpc2lvbh'
    'IxCgZtZW1iZXIYAyABKAsyGS5vbmFnZW50cy5sb2NhbC52My5NZW1iZXJSBm1lbWJlchISCgRy'
    'b2xlGAQgASgJUgRyb2xlEjgKB2JhY2tlbmQYBSABKA4yHi5vbmFnZW50cy5sb2NhbC52My5DaG'
    'F0QmFja2VuZFIHYmFja2VuZBIUCgVzdHlsZRgGIAEoCVIFc3R5bGUSMwoTaGlkZGVuX2Zyb21f'
    'YWNjb3VudBgHIAEoCEgAUhFoaWRkZW5Gcm9tQWNjb3VudIgBARI3ChVhbGxvd19yZW1vdGVfc2'
    'V0dGluZ3MYCCABKAhIAVITYWxsb3dSZW1vdGVTZXR0aW5nc4gBARI2CgZ0dW5pbmcYCSABKAsy'
    'Hi5vbmFnZW50cy5sb2NhbC52My5BZ2VudFR1bmluZ1IGdHVuaW5nEh4KCmhhcm5lc3NfaWQYlg'
    'EgASgJUgloYXJuZXNzSWRCFgoUX2hpZGRlbl9mcm9tX2FjY291bnRCGAoWX2FsbG93X3JlbW90'
    'ZV9zZXR0aW5ncw==');

@$core.Deprecated('Use agentTuningDescriptor instead')
const AgentTuning$json = {
  '1': 'AgentTuning',
  '2': [
    {'1': 'model_id', '3': 1, '4': 1, '5': 9, '10': 'modelId'},
    {
      '1': 'temperature_tenths',
      '3': 2,
      '4': 1,
      '5': 13,
      '10': 'temperatureTenths'
    },
    {'1': 'max_output', '3': 3, '4': 1, '5': 13, '10': 'maxOutput'},
    {'1': 'max_input', '3': 4, '4': 1, '5': 13, '10': 'maxInput'},
    {'1': 'api', '3': 5, '4': 1, '5': 8, '10': 'api'},
  ],
};

/// Descriptor for `AgentTuning`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List agentTuningDescriptor = $convert.base64Decode(
    'CgtBZ2VudFR1bmluZxIZCghtb2RlbF9pZBgBIAEoCVIHbW9kZWxJZBItChJ0ZW1wZXJhdHVyZV'
    '90ZW50aHMYAiABKA1SEXRlbXBlcmF0dXJlVGVudGhzEh0KCm1heF9vdXRwdXQYAyABKA1SCW1h'
    'eE91dHB1dBIbCgltYXhfaW5wdXQYBCABKA1SCG1heElucHV0EhAKA2FwaRgFIAEoCFIDYXBp');

@$core.Deprecated('Use chatModelLimitsDescriptor instead')
const ChatModelLimits$json = {
  '1': 'ChatModelLimits',
  '2': [
    {
      '1': 'initial',
      '3': 1,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.AgentTuning',
      '10': 'initial'
    },
    {'1': 'input_ceiling', '3': 2, '4': 1, '5': 13, '10': 'inputCeiling'},
    {'1': 'output_ceiling', '3': 3, '4': 1, '5': 13, '10': 'outputCeiling'},
    {'1': 'name', '3': 4, '4': 1, '5': 9, '10': 'name'},
  ],
};

/// Descriptor for `ChatModelLimits`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List chatModelLimitsDescriptor = $convert.base64Decode(
    'Cg9DaGF0TW9kZWxMaW1pdHMSOAoHaW5pdGlhbBgBIAEoCzIeLm9uYWdlbnRzLmxvY2FsLnYzLk'
    'FnZW50VHVuaW5nUgdpbml0aWFsEiMKDWlucHV0X2NlaWxpbmcYAiABKA1SDGlucHV0Q2VpbGlu'
    'ZxIlCg5vdXRwdXRfY2VpbGluZxgDIAEoDVINb3V0cHV0Q2VpbGluZxISCgRuYW1lGAQgASgJUg'
    'RuYW1l');

@$core.Deprecated('Use chatModelOptionsDescriptor instead')
const ChatModelOptions$json = {
  '1': 'ChatModelOptions',
  '2': [
    {
      '1': 'local',
      '3': 1,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.ChatModelLimits',
      '10': 'local'
    },
    {
      '1': 'api',
      '3': 2,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.ChatModelLimits',
      '10': 'api'
    },
    {'1': 'api_default', '3': 3, '4': 1, '5': 8, '10': 'apiDefault'},
  ],
};

/// Descriptor for `ChatModelOptions`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List chatModelOptionsDescriptor = $convert.base64Decode(
    'ChBDaGF0TW9kZWxPcHRpb25zEjgKBWxvY2FsGAEgASgLMiIub25hZ2VudHMubG9jYWwudjMuQ2'
    'hhdE1vZGVsTGltaXRzUgVsb2NhbBI0CgNhcGkYAiABKAsyIi5vbmFnZW50cy5sb2NhbC52My5D'
    'aGF0TW9kZWxMaW1pdHNSA2FwaRIfCgthcGlfZGVmYXVsdBgDIAEoCFIKYXBpRGVmYXVsdA==');

@$core.Deprecated('Use agentSettingsDescriptor instead')
const AgentSettings$json = {
  '1': 'AgentSettings',
  '2': [
    {'1': 'revision', '3': 1, '4': 1, '5': 13, '10': 'revision'},
    {'1': 'name', '3': 2, '4': 1, '5': 9, '10': 'name'},
    {'1': 'style', '3': 3, '4': 1, '5': 9, '10': 'style'},
  ],
};

/// Descriptor for `AgentSettings`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List agentSettingsDescriptor = $convert.base64Decode(
    'Cg1BZ2VudFNldHRpbmdzEhoKCHJldmlzaW9uGAEgASgNUghyZXZpc2lvbhISCgRuYW1lGAIgAS'
    'gJUgRuYW1lEhQKBXN0eWxlGAMgASgJUgVzdHlsZQ==');

@$core.Deprecated('Use agentSettingsResultDescriptor instead')
const AgentSettingsResult$json = {
  '1': 'AgentSettingsResult',
  '2': [
    {'1': 'request_id', '3': 1, '4': 1, '5': 9, '10': 'requestId'},
    {
      '1': 'state',
      '3': 2,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.AgentSettingsState',
      '10': 'state'
    },
    {
      '1': 'value',
      '3': 3,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.AgentSettings',
      '10': 'value'
    },
  ],
};

/// Descriptor for `AgentSettingsResult`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List agentSettingsResultDescriptor = $convert.base64Decode(
    'ChNBZ2VudFNldHRpbmdzUmVzdWx0Eh0KCnJlcXVlc3RfaWQYASABKAlSCXJlcXVlc3RJZBI7Cg'
    'VzdGF0ZRgCIAEoDjIlLm9uYWdlbnRzLmxvY2FsLnYzLkFnZW50U2V0dGluZ3NTdGF0ZVIFc3Rh'
    'dGUSNgoFdmFsdWUYAyABKAsyIC5vbmFnZW50cy5sb2NhbC52My5BZ2VudFNldHRpbmdzUgV2YW'
    'x1ZQ==');

@$core.Deprecated('Use chatGroupDescriptor instead')
const ChatGroup$json = {
  '1': 'ChatGroup',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 9, '10': 'id'},
    {'1': 'revision', '3': 2, '4': 1, '5': 13, '10': 'revision'},
    {'1': 'name', '3': 3, '4': 1, '5': 9, '10': 'name'},
    {'1': 'agent_ids', '3': 4, '4': 3, '5': 9, '10': 'agentIds'},
    {'1': 'lead', '3': 5, '4': 1, '5': 9, '10': 'lead'},
    {'1': 'home_device_id', '3': 6, '4': 1, '5': 9, '10': 'homeDeviceId'},
    {'1': 'archived', '3': 7, '4': 1, '5': 8, '10': 'archived'},
    {
      '1': 'participants',
      '3': 8,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.AccountAgent',
      '10': 'participants'
    },
    {'1': 'controllers', '3': 9, '4': 3, '5': 9, '10': 'controllers'},
  ],
};

/// Descriptor for `ChatGroup`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List chatGroupDescriptor = $convert.base64Decode(
    'CglDaGF0R3JvdXASDgoCaWQYASABKAlSAmlkEhoKCHJldmlzaW9uGAIgASgNUghyZXZpc2lvbh'
    'ISCgRuYW1lGAMgASgJUgRuYW1lEhsKCWFnZW50X2lkcxgEIAMoCVIIYWdlbnRJZHMSEgoEbGVh'
    'ZBgFIAEoCVIEbGVhZBIkCg5ob21lX2RldmljZV9pZBgGIAEoCVIMaG9tZURldmljZUlkEhoKCG'
    'FyY2hpdmVkGAcgASgIUghhcmNoaXZlZBJDCgxwYXJ0aWNpcGFudHMYCCADKAsyHy5vbmFnZW50'
    'cy5sb2NhbC52My5BY2NvdW50QWdlbnRSDHBhcnRpY2lwYW50cxIgCgtjb250cm9sbGVycxgJIA'
    'MoCVILY29udHJvbGxlcnM=');

@$core.Deprecated('Use chatPreferencesDescriptor instead')
const ChatPreferences$json = {
  '1': 'ChatPreferences',
  '2': [
    {'1': 'display_name', '3': 1, '4': 1, '5': 9, '10': 'displayName'},
    {'1': 'enter_newline', '3': 2, '4': 1, '5': 8, '10': 'enterNewline'},
    {'1': 'compact', '3': 3, '4': 1, '5': 8, '10': 'compact'},
    {'1': 'hide_badges', '3': 4, '4': 1, '5': 8, '10': 'hideBadges'},
    {'1': 'large_text', '3': 5, '4': 1, '5': 8, '10': 'largeText'},
  ],
};

/// Descriptor for `ChatPreferences`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List chatPreferencesDescriptor = $convert.base64Decode(
    'Cg9DaGF0UHJlZmVyZW5jZXMSIQoMZGlzcGxheV9uYW1lGAEgASgJUgtkaXNwbGF5TmFtZRIjCg'
    '1lbnRlcl9uZXdsaW5lGAIgASgIUgxlbnRlck5ld2xpbmUSGAoHY29tcGFjdBgDIAEoCFIHY29t'
    'cGFjdBIfCgtoaWRlX2JhZGdlcxgEIAEoCFIKaGlkZUJhZGdlcxIdCgpsYXJnZV90ZXh0GAUgAS'
    'gIUglsYXJnZVRleHQ=');

@$core.Deprecated('Use resumeEditDescriptor instead')
const ResumeEdit$json = {
  '1': 'ResumeEdit',
  '2': [
    {'1': 'operation', '3': 1, '4': 1, '5': 9, '10': 'operation'},
    {'1': 'allow_drafts', '3': 2, '4': 1, '5': 8, '10': 'allowDrafts'},
    {'1': 'kind', '3': 3, '4': 1, '5': 9, '10': 'kind'},
    {'1': 'revision', '3': 4, '4': 1, '5': 9, '10': 'revision'},
    {'1': 'keep', '3': 5, '4': 1, '5': 9, '10': 'keep'},
    {'1': 'message', '3': 6, '4': 1, '5': 13, '10': 'message'},
  ],
};

/// Descriptor for `ResumeEdit`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List resumeEditDescriptor = $convert.base64Decode(
    'CgpSZXN1bWVFZGl0EhwKCW9wZXJhdGlvbhgBIAEoCVIJb3BlcmF0aW9uEiEKDGFsbG93X2RyYW'
    'Z0cxgCIAEoCFILYWxsb3dEcmFmdHMSEgoEa2luZBgDIAEoCVIEa2luZBIaCghyZXZpc2lvbhgE'
    'IAEoCVIIcmV2aXNpb24SEgoEa2VlcBgFIAEoCVIEa2VlcBIYCgdtZXNzYWdlGAYgASgNUgdtZX'
    'NzYWdl');

@$core.Deprecated('Use resumeChoiceDescriptor instead')
const ResumeChoice$json = {
  '1': 'ResumeChoice',
  '2': [
    {'1': 'version', '3': 1, '4': 1, '5': 9, '10': 'version'},
    {'1': 'device', '3': 2, '4': 1, '5': 9, '10': 'device'},
    {'1': 'value', '3': 3, '4': 1, '5': 9, '10': 'value'},
  ],
};

/// Descriptor for `ResumeChoice`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List resumeChoiceDescriptor = $convert.base64Decode(
    'CgxSZXN1bWVDaG9pY2USGAoHdmVyc2lvbhgBIAEoCVIHdmVyc2lvbhIWCgZkZXZpY2UYAiABKA'
    'lSBmRldmljZRIUCgV2YWx1ZRgDIAEoCVIFdmFsdWU=');

@$core.Deprecated('Use resumeConflictDescriptor instead')
const ResumeConflict$json = {
  '1': 'ResumeConflict',
  '2': [
    {'1': 'kind', '3': 1, '4': 1, '5': 9, '10': 'kind'},
    {'1': 'revision', '3': 2, '4': 1, '5': 9, '10': 'revision'},
    {
      '1': 'choices',
      '3': 3,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.ResumeChoice',
      '10': 'choices'
    },
  ],
};

/// Descriptor for `ResumeConflict`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List resumeConflictDescriptor = $convert.base64Decode(
    'Cg5SZXN1bWVDb25mbGljdBISCgRraW5kGAEgASgJUgRraW5kEhoKCHJldmlzaW9uGAIgASgJUg'
    'hyZXZpc2lvbhI5CgdjaG9pY2VzGAMgAygLMh8ub25hZ2VudHMubG9jYWwudjMuUmVzdW1lQ2hv'
    'aWNlUgdjaG9pY2Vz');

@$core.Deprecated('Use chatResumeViewDescriptor instead')
const ChatResumeView$json = {
  '1': 'ChatResumeView',
  '2': [
    {'1': 'drafts_enabled', '3': 1, '4': 1, '5': 8, '10': 'draftsEnabled'},
    {'1': 'draft_base', '3': 2, '4': 1, '5': 9, '10': 'draftBase'},
    {
      '1': 'anchor',
      '3': 3,
      '4': 1,
      '5': 13,
      '9': 0,
      '10': 'anchor',
      '17': true
    },
    {
      '1': 'conflicts',
      '3': 4,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.ResumeConflict',
      '10': 'conflicts'
    },
    {
      '1': 'selection_version',
      '3': 5,
      '4': 1,
      '5': 9,
      '10': 'selectionVersion'
    },
    {'1': 'state_version', '3': 6, '4': 1, '5': 9, '10': 'stateVersion'},
  ],
  '8': [
    {'1': '_anchor'},
  ],
};

/// Descriptor for `ChatResumeView`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List chatResumeViewDescriptor = $convert.base64Decode(
    'Cg5DaGF0UmVzdW1lVmlldxIlCg5kcmFmdHNfZW5hYmxlZBgBIAEoCFINZHJhZnRzRW5hYmxlZB'
    'IdCgpkcmFmdF9iYXNlGAIgASgJUglkcmFmdEJhc2USGwoGYW5jaG9yGAMgASgNSABSBmFuY2hv'
    'cogBARI/Cgljb25mbGljdHMYBCADKAsyIS5vbmFnZW50cy5sb2NhbC52My5SZXN1bWVDb25mbG'
    'ljdFIJY29uZmxpY3RzEisKEXNlbGVjdGlvbl92ZXJzaW9uGAUgASgJUhBzZWxlY3Rpb25WZXJz'
    'aW9uEiMKDXN0YXRlX3ZlcnNpb24YBiABKAlSDHN0YXRlVmVyc2lvbkIJCgdfYW5jaG9y');

@$core.Deprecated('Use conversationCommandDescriptor instead')
const ConversationCommand$json = {
  '1': 'ConversationCommand',
  '2': [
    {
      '1': 'resume_edit',
      '3': 180,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.ResumeEdit',
      '10': 'resumeEdit'
    },
    {
      '1': 'resume_draft_base',
      '3': 181,
      '4': 1,
      '5': 9,
      '9': 0,
      '10': 'resumeDraftBase',
      '17': true
    },
    {
      '1': 'execution_limits',
      '3': 100,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.InferenceRunLimits',
      '10': 'executionLimits'
    },
    {
      '1': 'action',
      '3': 1,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.ConversationAction',
      '10': 'action'
    },
    {'1': 'owner', '3': 2, '4': 1, '5': 9, '10': 'owner'},
    {'1': 'thread', '3': 3, '4': 1, '5': 9, '10': 'thread'},
    {
      '1': 'agent',
      '3': 4,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.ChatAgent',
      '10': 'agent'
    },
    {
      '1': 'group',
      '3': 5,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.ChatGroup',
      '10': 'group'
    },
    {'1': 'text', '3': 6, '4': 1, '5': 9, '10': 'text'},
    {'1': 'target', '3': 7, '4': 1, '5': 9, '10': 'target'},
    {'1': 'before', '3': 8, '4': 1, '5': 13, '10': 'before'},
    {
      '1': 'preferences',
      '3': 9,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.ChatPreferences',
      '10': 'preferences'
    },
    {'1': 'pending', '3': 10, '4': 1, '5': 13, '10': 'pending'},
    {'1': 'goal_id', '3': 11, '4': 1, '5': 9, '10': 'goalId'},
    {
      '1': 'goal_options',
      '3': 12,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.GoalOptions',
      '10': 'goalOptions'
    },
    {
      '1': 'answer',
      '3': 13,
      '4': 1,
      '5': 11,
      '6': '.onagents.ui.v1.UiEvent',
      '10': 'answer'
    },
    {'1': 'allow_files', '3': 14, '4': 1, '5': 8, '10': 'allowFiles'},
    {'1': 'skip_questions', '3': 15, '4': 1, '5': 8, '10': 'skipQuestions'},
    {
      '1': 'settings',
      '3': 16,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.AgentSettings',
      '10': 'settings'
    },
    {
      '1': 'visible_through',
      '3': 17,
      '4': 1,
      '5': 13,
      '9': 1,
      '10': 'visibleThrough',
      '17': true
    },
    {'1': 'goal_version', '3': 18, '4': 1, '5': 13, '10': 'goalVersion'},
    {'1': 'allow_consult', '3': 19, '4': 1, '5': 8, '10': 'allowConsult'},
    {
      '1': 'adjustment',
      '3': 20,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.GoalAdjustment',
      '10': 'adjustment'
    },
    {'1': 'group_revision', '3': 21, '4': 1, '5': 13, '10': 'groupRevision'},
    {
      '1': 'task_sync',
      '3': 22,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.TaskSyncPolicy',
      '10': 'taskSync'
    },
    {
      '1': 'confirm_task_upload',
      '3': 23,
      '4': 1,
      '5': 8,
      '10': 'confirmTaskUpload'
    },
    {'1': 'copy_review_id', '3': 24, '4': 1, '5': 9, '10': 'copyReviewId'},
    {
      '1': 'fact',
      '3': 25,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.FactEdit',
      '10': 'fact'
    },
    {
      '1': 'fact_selection',
      '3': 26,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.FactSelection',
      '10': 'factSelection'
    },
    {
      '1': 'search',
      '3': 27,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.ChatSearch',
      '10': 'search'
    },
    {'1': 'edit_tuning', '3': 28, '4': 1, '5': 8, '10': 'editTuning'},
    {
      '1': 'group_memory',
      '3': 140,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.GroupMemory',
      '10': 'groupMemory'
    },
    {
      '1': 'citation',
      '3': 141,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.CitationSelection',
      '10': 'citation'
    },
    {
      '1': 'memo_main',
      '3': 190,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.GroupMemoMainEdit',
      '10': 'memoMain'
    },
    {
      '1': 'memo_work',
      '3': 191,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.GroupMemoWorkEdit',
      '10': 'memoWork'
    },
    {'1': 'memo_doc_id', '3': 192, '4': 1, '5': 9, '10': 'memoDocId'},
    {'1': 'memo_enabled', '3': 193, '4': 1, '5': 8, '10': 'memoEnabled'},
    {
      '1': 'tool_policy',
      '3': 194,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.AgentToolPolicy',
      '10': 'toolPolicy'
    },
    {
      '1': 'tool_permission',
      '3': 195,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.DeviceToolPermission',
      '10': 'toolPermission'
    },
    {'1': 'tool_approval_id', '3': 196, '4': 1, '5': 9, '10': 'toolApprovalId'},
    {
      '1': 'agent_directory_bookmark',
      '3': 198,
      '4': 1,
      '5': 12,
      '10': 'agentDirectoryBookmark'
    },
    {'1': 'approve_tool', '3': 197, '4': 1, '5': 8, '10': 'approveTool'},
  ],
  '8': [
    {'1': '_resume_draft_base'},
    {'1': '_visible_through'},
  ],
};

/// Descriptor for `ConversationCommand`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List conversationCommandDescriptor = $convert.base64Decode(
    'ChNDb252ZXJzYXRpb25Db21tYW5kEj8KC3Jlc3VtZV9lZGl0GLQBIAEoCzIdLm9uYWdlbnRzLm'
    'xvY2FsLnYzLlJlc3VtZUVkaXRSCnJlc3VtZUVkaXQSMAoRcmVzdW1lX2RyYWZ0X2Jhc2UYtQEg'
    'ASgJSABSD3Jlc3VtZURyYWZ0QmFzZYgBARJQChBleGVjdXRpb25fbGltaXRzGGQgASgLMiUub2'
    '5hZ2VudHMubG9jYWwudjMuSW5mZXJlbmNlUnVuTGltaXRzUg9leGVjdXRpb25MaW1pdHMSPQoG'
    'YWN0aW9uGAEgASgOMiUub25hZ2VudHMubG9jYWwudjMuQ29udmVyc2F0aW9uQWN0aW9uUgZhY3'
    'Rpb24SFAoFb3duZXIYAiABKAlSBW93bmVyEhYKBnRocmVhZBgDIAEoCVIGdGhyZWFkEjIKBWFn'
    'ZW50GAQgASgLMhwub25hZ2VudHMubG9jYWwudjMuQ2hhdEFnZW50UgVhZ2VudBIyCgVncm91cB'
    'gFIAEoCzIcLm9uYWdlbnRzLmxvY2FsLnYzLkNoYXRHcm91cFIFZ3JvdXASEgoEdGV4dBgGIAEo'
    'CVIEdGV4dBIWCgZ0YXJnZXQYByABKAlSBnRhcmdldBIWCgZiZWZvcmUYCCABKA1SBmJlZm9yZR'
    'JECgtwcmVmZXJlbmNlcxgJIAEoCzIiLm9uYWdlbnRzLmxvY2FsLnYzLkNoYXRQcmVmZXJlbmNl'
    'c1ILcHJlZmVyZW5jZXMSGAoHcGVuZGluZxgKIAEoDVIHcGVuZGluZxIXCgdnb2FsX2lkGAsgAS'
    'gJUgZnb2FsSWQSQQoMZ29hbF9vcHRpb25zGAwgASgLMh4ub25hZ2VudHMubG9jYWwudjMuR29h'
    'bE9wdGlvbnNSC2dvYWxPcHRpb25zEi8KBmFuc3dlchgNIAEoCzIXLm9uYWdlbnRzLnVpLnYxLl'
    'VpRXZlbnRSBmFuc3dlchIfCgthbGxvd19maWxlcxgOIAEoCFIKYWxsb3dGaWxlcxIlCg5za2lw'
    'X3F1ZXN0aW9ucxgPIAEoCFINc2tpcFF1ZXN0aW9ucxI8CghzZXR0aW5ncxgQIAEoCzIgLm9uYW'
    'dlbnRzLmxvY2FsLnYzLkFnZW50U2V0dGluZ3NSCHNldHRpbmdzEiwKD3Zpc2libGVfdGhyb3Vn'
    'aBgRIAEoDUgBUg52aXNpYmxlVGhyb3VnaIgBARIhCgxnb2FsX3ZlcnNpb24YEiABKA1SC2dvYW'
    'xWZXJzaW9uEiMKDWFsbG93X2NvbnN1bHQYEyABKAhSDGFsbG93Q29uc3VsdBJBCgphZGp1c3Rt'
    'ZW50GBQgASgLMiEub25hZ2VudHMubG9jYWwudjMuR29hbEFkanVzdG1lbnRSCmFkanVzdG1lbn'
    'QSJQoOZ3JvdXBfcmV2aXNpb24YFSABKA1SDWdyb3VwUmV2aXNpb24SPgoJdGFza19zeW5jGBYg'
    'ASgLMiEub25hZ2VudHMubG9jYWwudjMuVGFza1N5bmNQb2xpY3lSCHRhc2tTeW5jEi4KE2Nvbm'
    'Zpcm1fdGFza191cGxvYWQYFyABKAhSEWNvbmZpcm1UYXNrVXBsb2FkEiQKDmNvcHlfcmV2aWV3'
    'X2lkGBggASgJUgxjb3B5UmV2aWV3SWQSLwoEZmFjdBgZIAEoCzIbLm9uYWdlbnRzLmxvY2FsLn'
    'YzLkZhY3RFZGl0UgRmYWN0EkcKDmZhY3Rfc2VsZWN0aW9uGBogASgLMiAub25hZ2VudHMubG9j'
    'YWwudjMuRmFjdFNlbGVjdGlvblINZmFjdFNlbGVjdGlvbhI1CgZzZWFyY2gYGyABKAsyHS5vbm'
    'FnZW50cy5sb2NhbC52My5DaGF0U2VhcmNoUgZzZWFyY2gSHwoLZWRpdF90dW5pbmcYHCABKAhS'
    'CmVkaXRUdW5pbmcSQgoMZ3JvdXBfbWVtb3J5GIwBIAEoCzIeLm9uYWdlbnRzLmxvY2FsLnYzLk'
    'dyb3VwTWVtb3J5Ugtncm91cE1lbW9yeRJBCghjaXRhdGlvbhiNASABKAsyJC5vbmFnZW50cy5s'
    'b2NhbC52My5DaXRhdGlvblNlbGVjdGlvblIIY2l0YXRpb24SQgoJbWVtb19tYWluGL4BIAEoCz'
    'IkLm9uYWdlbnRzLmxvY2FsLnYzLkdyb3VwTWVtb01haW5FZGl0UghtZW1vTWFpbhJCCgltZW1v'
    'X3dvcmsYvwEgASgLMiQub25hZ2VudHMubG9jYWwudjMuR3JvdXBNZW1vV29ya0VkaXRSCG1lbW'
    '9Xb3JrEh8KC21lbW9fZG9jX2lkGMABIAEoCVIJbWVtb0RvY0lkEiIKDG1lbW9fZW5hYmxlZBjB'
    'ASABKAhSC21lbW9FbmFibGVkEkQKC3Rvb2xfcG9saWN5GMIBIAEoCzIiLm9uYWdlbnRzLmxvY2'
    'FsLnYzLkFnZW50VG9vbFBvbGljeVIKdG9vbFBvbGljeRJRCg90b29sX3Blcm1pc3Npb24YwwEg'
    'ASgLMicub25hZ2VudHMubG9jYWwudjMuRGV2aWNlVG9vbFBlcm1pc3Npb25SDnRvb2xQZXJtaX'
    'NzaW9uEikKEHRvb2xfYXBwcm92YWxfaWQYxAEgASgJUg50b29sQXBwcm92YWxJZBI5ChhhZ2Vu'
    'dF9kaXJlY3RvcnlfYm9va21hcmsYxgEgASgMUhZhZ2VudERpcmVjdG9yeUJvb2ttYXJrEiIKDG'
    'FwcHJvdmVfdG9vbBjFASABKAhSC2FwcHJvdmVUb29sQhQKEl9yZXN1bWVfZHJhZnRfYmFzZUIS'
    'ChBfdmlzaWJsZV90aHJvdWdo');

@$core.Deprecated('Use taskCopyReviewDescriptor instead')
const TaskCopyReview$json = {
  '1': 'TaskCopyReview',
  '2': [
    {'1': 'request_id', '3': 1, '4': 1, '5': 9, '10': 'requestId'},
    {'1': 'pending', '3': 2, '4': 1, '5': 8, '10': 'pending'},
    {'1': 'sessions', '3': 3, '4': 1, '5': 13, '10': 'sessions'},
    {'1': 'events', '3': 4, '4': 1, '5': 13, '10': 'events'},
    {'1': 'deleted', '3': 5, '4': 1, '5': 8, '10': 'deleted'},
    {'1': 'error', '3': 6, '4': 1, '5': 9, '10': 'error'},
    {'1': 'review_id', '3': 7, '4': 1, '5': 9, '10': 'reviewId'},
    {'1': 'recheck_required', '3': 8, '4': 1, '5': 8, '10': 'recheckRequired'},
  ],
};

/// Descriptor for `TaskCopyReview`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List taskCopyReviewDescriptor = $convert.base64Decode(
    'Cg5UYXNrQ29weVJldmlldxIdCgpyZXF1ZXN0X2lkGAEgASgJUglyZXF1ZXN0SWQSGAoHcGVuZG'
    'luZxgCIAEoCFIHcGVuZGluZxIaCghzZXNzaW9ucxgDIAEoDVIIc2Vzc2lvbnMSFgoGZXZlbnRz'
    'GAQgASgNUgZldmVudHMSGAoHZGVsZXRlZBgFIAEoCFIHZGVsZXRlZBIUCgVlcnJvchgGIAEoCV'
    'IFZXJyb3ISGwoJcmV2aWV3X2lkGAcgASgJUghyZXZpZXdJZBIpChByZWNoZWNrX3JlcXVpcmVk'
    'GAggASgIUg9yZWNoZWNrUmVxdWlyZWQ=');

@$core.Deprecated('Use taskSyncPolicyDescriptor instead')
const TaskSyncPolicy$json = {
  '1': 'TaskSyncPolicy',
  '2': [
    {'1': 'binding', '3': 1, '4': 1, '5': 9, '10': 'binding'},
    {'1': 'revision', '3': 2, '4': 1, '5': 13, '10': 'revision'},
    {'1': 'enabled', '3': 3, '4': 1, '5': 8, '10': 'enabled'},
    {'1': 'device_only', '3': 4, '4': 1, '5': 8, '10': 'deviceOnly'},
  ],
};

/// Descriptor for `TaskSyncPolicy`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List taskSyncPolicyDescriptor = $convert.base64Decode(
    'Cg5UYXNrU3luY1BvbGljeRIYCgdiaW5kaW5nGAEgASgJUgdiaW5kaW5nEhoKCHJldmlzaW9uGA'
    'IgASgNUghyZXZpc2lvbhIYCgdlbmFibGVkGAMgASgIUgdlbmFibGVkEh8KC2RldmljZV9vbmx5'
    'GAQgASgIUgpkZXZpY2VPbmx5');

@$core.Deprecated('Use factEditDescriptor instead')
const FactEdit$json = {
  '1': 'FactEdit',
  '2': [
    {'1': 'revision', '3': 1, '4': 1, '5': 13, '10': 'revision'},
    {'1': 'id', '3': 2, '4': 1, '5': 13, '10': 'id'},
    {'1': 'source', '3': 3, '4': 1, '5': 13, '10': 'source'},
    {
      '1': 'kind',
      '3': 4,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.FactKind',
      '10': 'kind'
    },
    {'1': 'title', '3': 5, '4': 1, '5': 9, '10': 'title'},
    {'1': 'text', '3': 6, '4': 1, '5': 9, '10': 'text'},
  ],
};

/// Descriptor for `FactEdit`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List factEditDescriptor = $convert.base64Decode(
    'CghGYWN0RWRpdBIaCghyZXZpc2lvbhgBIAEoDVIIcmV2aXNpb24SDgoCaWQYAiABKA1SAmlkEh'
    'YKBnNvdXJjZRgDIAEoDVIGc291cmNlEi8KBGtpbmQYBCABKA4yGy5vbmFnZW50cy5sb2NhbC52'
    'My5GYWN0S2luZFIEa2luZBIUCgV0aXRsZRgFIAEoCVIFdGl0bGUSEgoEdGV4dBgGIAEoCVIEdG'
    'V4dA==');

@$core.Deprecated('Use savedFactDescriptor instead')
const SavedFact$json = {
  '1': 'SavedFact',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 13, '10': 'id'},
    {'1': 'source', '3': 2, '4': 1, '5': 13, '10': 'source'},
    {'1': 'source_created', '3': 3, '4': 1, '5': 13, '10': 'sourceCreated'},
    {'1': 'updated', '3': 4, '4': 1, '5': 13, '10': 'updated'},
    {
      '1': 'kind',
      '3': 5,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.FactKind',
      '10': 'kind'
    },
    {'1': 'title', '3': 6, '4': 1, '5': 9, '10': 'title'},
    {'1': 'text', '3': 7, '4': 1, '5': 9, '10': 'text'},
  ],
};

/// Descriptor for `SavedFact`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List savedFactDescriptor = $convert.base64Decode(
    'CglTYXZlZEZhY3QSDgoCaWQYASABKA1SAmlkEhYKBnNvdXJjZRgCIAEoDVIGc291cmNlEiUKDn'
    'NvdXJjZV9jcmVhdGVkGAMgASgNUg1zb3VyY2VDcmVhdGVkEhgKB3VwZGF0ZWQYBCABKA1SB3Vw'
    'ZGF0ZWQSLwoEa2luZBgFIAEoDjIbLm9uYWdlbnRzLmxvY2FsLnYzLkZhY3RLaW5kUgRraW5kEh'
    'QKBXRpdGxlGAYgASgJUgV0aXRsZRISCgR0ZXh0GAcgASgJUgR0ZXh0');

@$core.Deprecated('Use factSelectionDescriptor instead')
const FactSelection$json = {
  '1': 'FactSelection',
  '2': [
    {'1': 'revision', '3': 1, '4': 1, '5': 13, '10': 'revision'},
    {'1': 'ids', '3': 2, '4': 3, '5': 13, '10': 'ids'},
    {'1': 'recipient', '3': 3, '4': 1, '5': 9, '10': 'recipient'},
    {'1': 'agent_revision', '3': 4, '4': 1, '5': 13, '10': 'agentRevision'},
  ],
};

/// Descriptor for `FactSelection`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List factSelectionDescriptor = $convert.base64Decode(
    'Cg1GYWN0U2VsZWN0aW9uEhoKCHJldmlzaW9uGAEgASgNUghyZXZpc2lvbhIQCgNpZHMYAiADKA'
    '1SA2lkcxIcCglyZWNpcGllbnQYAyABKAlSCXJlY2lwaWVudBIlCg5hZ2VudF9yZXZpc2lvbhgE'
    'IAEoDVINYWdlbnRSZXZpc2lvbg==');

@$core.Deprecated('Use factBookDescriptor instead')
const FactBook$json = {
  '1': 'FactBook',
  '2': [
    {'1': 'revision', '3': 1, '4': 1, '5': 13, '10': 'revision'},
    {
      '1': 'entries',
      '3': 2,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.SavedFact',
      '10': 'entries'
    },
    {
      '1': 'suggestions',
      '3': 3,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.SavedFact',
      '10': 'suggestions'
    },
    {
      '1': 'original',
      '3': 4,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.ChatMessage',
      '10': 'original'
    },
    {
      '1': 'recipient',
      '3': 5,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.TaskRecipient',
      '10': 'recipient'
    },
    {'1': 'excluded_through', '3': 6, '4': 1, '5': 13, '10': 'excludedThrough'},
  ],
};

/// Descriptor for `FactBook`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List factBookDescriptor = $convert.base64Decode(
    'CghGYWN0Qm9vaxIaCghyZXZpc2lvbhgBIAEoDVIIcmV2aXNpb24SNgoHZW50cmllcxgCIAMoCz'
    'IcLm9uYWdlbnRzLmxvY2FsLnYzLlNhdmVkRmFjdFIHZW50cmllcxI+CgtzdWdnZXN0aW9ucxgD'
    'IAMoCzIcLm9uYWdlbnRzLmxvY2FsLnYzLlNhdmVkRmFjdFILc3VnZ2VzdGlvbnMSOgoIb3JpZ2'
    'luYWwYBCABKAsyHi5vbmFnZW50cy5sb2NhbC52My5DaGF0TWVzc2FnZVIIb3JpZ2luYWwSPgoJ'
    'cmVjaXBpZW50GAUgASgLMiAub25hZ2VudHMubG9jYWwudjMuVGFza1JlY2lwaWVudFIJcmVjaX'
    'BpZW50EikKEGV4Y2x1ZGVkX3Rocm91Z2gYBiABKA1SD2V4Y2x1ZGVkVGhyb3VnaA==');

@$core.Deprecated('Use chatMessageDescriptor instead')
const ChatMessage$json = {
  '1': 'ChatMessage',
  '2': [
    {'1': 'sequence', '3': 1, '4': 1, '5': 13, '10': 'sequence'},
    {'1': 'created', '3': 2, '4': 1, '5': 13, '10': 'created'},
    {'1': 'author', '3': 3, '4': 1, '5': 9, '10': 'author'},
    {'1': 'name', '3': 4, '4': 1, '5': 9, '10': 'name'},
    {'1': 'avatar', '3': 5, '4': 1, '5': 13, '10': 'avatar'},
    {'1': 'text', '3': 6, '4': 1, '5': 9, '10': 'text'},
    {
      '1': 'state',
      '3': 7,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.ChatState',
      '10': 'state'
    },
    {'1': 'target', '3': 8, '4': 1, '5': 9, '10': 'target'},
    {'1': 'result_goal_id', '3': 9, '4': 1, '5': 9, '10': 'resultGoalId'},
    {'1': 'result_version', '3': 10, '4': 1, '5': 13, '10': 'resultVersion'},
    {
      '1': 'citation_state',
      '3': 141,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.CitationState',
      '10': 'citationState'
    },
    {'1': 'memo_summary', '3': 142, '4': 1, '5': 9, '10': 'memoSummary'},
    {
      '1': 'rate_limit_detail',
      '3': 143,
      '4': 1,
      '5': 9,
      '10': 'rateLimitDetail'
    },
  ],
};

/// Descriptor for `ChatMessage`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List chatMessageDescriptor = $convert.base64Decode(
    'CgtDaGF0TWVzc2FnZRIaCghzZXF1ZW5jZRgBIAEoDVIIc2VxdWVuY2USGAoHY3JlYXRlZBgCIA'
    'EoDVIHY3JlYXRlZBIWCgZhdXRob3IYAyABKAlSBmF1dGhvchISCgRuYW1lGAQgASgJUgRuYW1l'
    'EhYKBmF2YXRhchgFIAEoDVIGYXZhdGFyEhIKBHRleHQYBiABKAlSBHRleHQSMgoFc3RhdGUYBy'
    'ABKA4yHC5vbmFnZW50cy5sb2NhbC52My5DaGF0U3RhdGVSBXN0YXRlEhYKBnRhcmdldBgIIAEo'
    'CVIGdGFyZ2V0EiQKDnJlc3VsdF9nb2FsX2lkGAkgASgJUgxyZXN1bHRHb2FsSWQSJQoOcmVzdW'
    'x0X3ZlcnNpb24YCiABKA1SDXJlc3VsdFZlcnNpb24SSAoOY2l0YXRpb25fc3RhdGUYjQEgASgO'
    'MiAub25hZ2VudHMubG9jYWwudjMuQ2l0YXRpb25TdGF0ZVINY2l0YXRpb25TdGF0ZRIiCgxtZW'
    '1vX3N1bW1hcnkYjgEgASgJUgttZW1vU3VtbWFyeRIrChFyYXRlX2xpbWl0X2RldGFpbBiPASAB'
    'KAlSD3JhdGVMaW1pdERldGFpbA==');

@$core.Deprecated('Use citationSelectionDescriptor instead')
const CitationSelection$json = {
  '1': 'CitationSelection',
  '2': [
    {
      '1': 'source',
      '3': 1,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.ChatSearch',
      '10': 'source'
    },
    {'1': 'stamp', '3': 2, '4': 1, '5': 12, '10': 'stamp'},
    {'1': 'revision', '3': 3, '4': 1, '5': 13, '10': 'revision'},
    {'1': 'recipient', '3': 4, '4': 1, '5': 9, '10': 'recipient'},
    {
      '1': 'remote',
      '3': 5,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.AccountAgent',
      '10': 'remote'
    },
  ],
};

/// Descriptor for `CitationSelection`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List citationSelectionDescriptor = $convert.base64Decode(
    'ChFDaXRhdGlvblNlbGVjdGlvbhI1CgZzb3VyY2UYASABKAsyHS5vbmFnZW50cy5sb2NhbC52My'
    '5DaGF0U2VhcmNoUgZzb3VyY2USFAoFc3RhbXAYAiABKAxSBXN0YW1wEhoKCHJldmlzaW9uGAMg'
    'ASgNUghyZXZpc2lvbhIcCglyZWNpcGllbnQYBCABKAlSCXJlY2lwaWVudBI3CgZyZW1vdGUYBS'
    'ABKAsyHy5vbmFnZW50cy5sb2NhbC52My5BY2NvdW50QWdlbnRSBnJlbW90ZQ==');

@$core.Deprecated('Use chatSearchDescriptor instead')
const ChatSearch$json = {
  '1': 'ChatSearch',
  '2': [
    {'1': 'text', '3': 1, '4': 1, '5': 9, '10': 'text'},
    {'1': 'thread', '3': 2, '4': 1, '5': 9, '10': 'thread'},
    {'1': 'device_id', '3': 3, '4': 1, '5': 9, '10': 'deviceId'},
    {'1': 'author', '3': 4, '4': 1, '5': 9, '9': 0, '10': 'author', '17': true},
    {'1': 'since', '3': 5, '4': 1, '5': 13, '10': 'since'},
    {'1': 'until', '3': 6, '4': 1, '5': 13, '10': 'until'},
    {'1': 'before', '3': 7, '4': 1, '5': 13, '10': 'before'},
    {'1': 'related', '3': 8, '4': 1, '5': 8, '10': 'related'},
    {'1': 'source', '3': 9, '4': 1, '5': 13, '10': 'source'},
  ],
  '8': [
    {'1': '_author'},
  ],
};

/// Descriptor for `ChatSearch`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List chatSearchDescriptor = $convert.base64Decode(
    'CgpDaGF0U2VhcmNoEhIKBHRleHQYASABKAlSBHRleHQSFgoGdGhyZWFkGAIgASgJUgZ0aHJlYW'
    'QSGwoJZGV2aWNlX2lkGAMgASgJUghkZXZpY2VJZBIbCgZhdXRob3IYBCABKAlIAFIGYXV0aG9y'
    'iAEBEhQKBXNpbmNlGAUgASgNUgVzaW5jZRIUCgV1bnRpbBgGIAEoDVIFdW50aWwSFgoGYmVmb3'
    'JlGAcgASgNUgZiZWZvcmUSGAoHcmVsYXRlZBgIIAEoCFIHcmVsYXRlZBIWCgZzb3VyY2UYCSAB'
    'KA1SBnNvdXJjZUIJCgdfYXV0aG9y');

@$core.Deprecated('Use chatSearchHitDescriptor instead')
const ChatSearchHit$json = {
  '1': 'ChatSearchHit',
  '2': [
    {'1': 'thread', '3': 1, '4': 1, '5': 9, '10': 'thread'},
    {'1': 'title', '3': 2, '4': 1, '5': 9, '10': 'title'},
    {'1': 'device_id', '3': 3, '4': 1, '5': 9, '10': 'deviceId'},
    {
      '1': 'message',
      '3': 4,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.ChatMessage',
      '10': 'message'
    },
    {'1': 'related', '3': 5, '4': 1, '5': 8, '10': 'related'},
    {'1': 'truncated', '3': 6, '4': 1, '5': 8, '10': 'truncated'},
    {'1': 'citation_stamp', '3': 141, '4': 1, '5': 12, '10': 'citationStamp'},
    {'1': 'citation_text', '3': 142, '4': 1, '5': 9, '10': 'citationText'},
  ],
};

/// Descriptor for `ChatSearchHit`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List chatSearchHitDescriptor = $convert.base64Decode(
    'Cg1DaGF0U2VhcmNoSGl0EhYKBnRocmVhZBgBIAEoCVIGdGhyZWFkEhQKBXRpdGxlGAIgASgJUg'
    'V0aXRsZRIbCglkZXZpY2VfaWQYAyABKAlSCGRldmljZUlkEjgKB21lc3NhZ2UYBCABKAsyHi5v'
    'bmFnZW50cy5sb2NhbC52My5DaGF0TWVzc2FnZVIHbWVzc2FnZRIYCgdyZWxhdGVkGAUgASgIUg'
    'dyZWxhdGVkEhwKCXRydW5jYXRlZBgGIAEoCFIJdHJ1bmNhdGVkEiYKDmNpdGF0aW9uX3N0YW1w'
    'GI0BIAEoDFINY2l0YXRpb25TdGFtcBIkCg1jaXRhdGlvbl90ZXh0GI4BIAEoCVIMY2l0YXRpb2'
    '5UZXh0');

@$core.Deprecated('Use chatSearchResultsDescriptor instead')
const ChatSearchResults$json = {
  '1': 'ChatSearchResults',
  '2': [
    {
      '1': 'hits',
      '3': 1,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.ChatSearchHit',
      '10': 'hits'
    },
    {'1': 'before', '3': 2, '4': 1, '5': 13, '10': 'before'},
  ],
};

/// Descriptor for `ChatSearchResults`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List chatSearchResultsDescriptor = $convert.base64Decode(
    'ChFDaGF0U2VhcmNoUmVzdWx0cxI0CgRoaXRzGAEgAygLMiAub25hZ2VudHMubG9jYWwudjMuQ2'
    'hhdFNlYXJjaEhpdFIEaGl0cxIWCgZiZWZvcmUYAiABKA1SBmJlZm9yZQ==');

@$core.Deprecated('Use conversationViewDescriptor instead')
const ConversationView$json = {
  '1': 'ConversationView',
  '2': [
    {
      '1': 'chat_resume',
      '3': 180,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.ChatResumeView',
      '10': 'chatResume'
    },
    {
      '1': 'supports_inference_queue',
      '3': 101,
      '4': 1,
      '5': 8,
      '10': 'supportsInferenceQueue'
    },
    {
      '1': 'group_queue',
      '3': 102,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.GroupInferenceSlot',
      '10': 'groupQueue'
    },
    {
      '1': 'inference_usage',
      '3': 100,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.InferenceUsageEntry',
      '10': 'inferenceUsage'
    },
    {
      '1': 'agents',
      '3': 1,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.ChatAgent',
      '10': 'agents'
    },
    {
      '1': 'groups',
      '3': 2,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.ChatGroup',
      '10': 'groups'
    },
    {'1': 'thread', '3': 3, '4': 1, '5': 9, '10': 'thread'},
    {
      '1': 'messages',
      '3': 4,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.ChatMessage',
      '10': 'messages'
    },
    {'1': 'draft', '3': 5, '4': 1, '5': 9, '10': 'draft'},
    {'1': 'has_more', '3': 6, '4': 1, '5': 8, '10': 'hasMore'},
    {
      '1': 'preferences',
      '3': 7,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.ChatPreferences',
      '10': 'preferences'
    },
    {'1': 'busy_thread', '3': 8, '4': 1, '5': 9, '10': 'busyThread'},
    {'1': 'pending', '3': 9, '4': 1, '5': 13, '10': 'pending'},
    {'1': 'partial', '3': 10, '4': 1, '5': 9, '10': 'partial'},
    {
      '1': 'unread',
      '3': 11,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.ConversationView.UnreadEntry',
      '10': 'unread'
    },
    {'1': 'last_thread', '3': 12, '4': 1, '5': 9, '10': 'lastThread'},
    {
      '1': 'account_directory',
      '3': 13,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.AccountDirectory',
      '10': 'accountDirectory'
    },
    {
      '1': 'remote_agent',
      '3': 14,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.AccountAgent',
      '10': 'remoteAgent'
    },
    {
      '1': 'goal',
      '3': 15,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.ChatGoal',
      '10': 'goal'
    },
    {
      '1': 'review',
      '3': 16,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.GoalReview',
      '10': 'review'
    },
    {
      '1': 'supports_goal_review',
      '3': 17,
      '4': 1,
      '5': 8,
      '10': 'supportsGoalReview'
    },
    {
      '1': 'supports_account_visibility',
      '3': 18,
      '4': 1,
      '5': 8,
      '10': 'supportsAccountVisibility'
    },
    {
      '1': 'supports_remote_settings',
      '3': 19,
      '4': 1,
      '5': 8,
      '10': 'supportsRemoteSettings'
    },
    {
      '1': 'remote_settings',
      '3': 20,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.AgentSettingsResult',
      '10': 'remoteSettings'
    },
    {
      '1': 'group_tails',
      '3': 21,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.ConversationView.GroupTailsEntry',
      '10': 'groupTails'
    },
    {
      '1': 'supports_group_controllers',
      '3': 22,
      '4': 1,
      '5': 8,
      '10': 'supportsGroupControllers'
    },
    {
      '1': 'supports_goal_controls',
      '3': 23,
      '4': 1,
      '5': 8,
      '10': 'supportsGoalControls'
    },
    {
      '1': 'supports_group_transfer',
      '3': 24,
      '4': 1,
      '5': 8,
      '10': 'supportsGroupTransfer'
    },
    {
      '1': 'transfer',
      '3': 25,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.GroupTransfer',
      '10': 'transfer'
    },
    {
      '1': 'task_sync',
      '3': 26,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.TaskSyncPolicy',
      '10': 'taskSync'
    },
    {
      '1': 'task_copies',
      '3': 27,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.TaskCopyReview',
      '10': 'taskCopies'
    },
    {
      '1': 'facts',
      '3': 28,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.FactBook',
      '10': 'facts'
    },
    {
      '1': 'search_results',
      '3': 29,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.ChatSearchResults',
      '10': 'searchResults'
    },
    {'1': 'supports_search', '3': 30, '4': 1, '5': 8, '10': 'supportsSearch'},
    {
      '1': 'model_options',
      '3': 31,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.ChatModelOptions',
      '10': 'modelOptions'
    },
    {'1': 'device_only', '3': 32, '4': 1, '5': 8, '10': 'deviceOnly'},
    {'1': 'queued_messages', '3': 33, '4': 3, '5': 13, '10': 'queuedMessages'},
    {
      '1': 'group_memory',
      '3': 140,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.GroupMemory',
      '10': 'groupMemory'
    },
    {
      '1': 'group_memo',
      '3': 190,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.GroupMemoView',
      '10': 'groupMemo'
    },
    {
      '1': 'memo_doc_detail',
      '3': 191,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.GroupMemoWorkDetail',
      '10': 'memoDocDetail'
    },
    {'1': 'supports_memo', '3': 192, '4': 1, '5': 8, '10': 'supportsMemo'},
    {
      '1': 'tool_policy',
      '3': 193,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.AgentToolPolicy',
      '10': 'toolPolicy'
    },
    {
      '1': 'tool_permission',
      '3': 194,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.DeviceToolPermission',
      '10': 'toolPermission'
    },
    {
      '1': 'supports_agent_tools',
      '3': 195,
      '4': 1,
      '5': 8,
      '10': 'supportsAgentTools'
    },
    {
      '1': 'tool_approval',
      '3': 196,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.AgentToolApproval',
      '10': 'toolApproval'
    },
    {
      '1': 'supports_tool_approval',
      '3': 197,
      '4': 1,
      '5': 8,
      '10': 'supportsToolApproval'
    },
    {
      '1': 'available_harnesses',
      '3': 150,
      '4': 3,
      '5': 9,
      '10': 'availableHarnesses'
    },
    {'1': 'harness_count', '3': 151, '4': 1, '5': 13, '10': 'harnessCount'},
  ],
  '3': [
    ConversationView_UnreadEntry$json,
    ConversationView_GroupTailsEntry$json
  ],
};

@$core.Deprecated('Use conversationViewDescriptor instead')
const ConversationView_UnreadEntry$json = {
  '1': 'UnreadEntry',
  '2': [
    {'1': 'key', '3': 1, '4': 1, '5': 9, '10': 'key'},
    {'1': 'value', '3': 2, '4': 1, '5': 13, '10': 'value'},
  ],
  '7': {'7': true},
};

@$core.Deprecated('Use conversationViewDescriptor instead')
const ConversationView_GroupTailsEntry$json = {
  '1': 'GroupTailsEntry',
  '2': [
    {'1': 'key', '3': 1, '4': 1, '5': 9, '10': 'key'},
    {'1': 'value', '3': 2, '4': 1, '5': 13, '10': 'value'},
  ],
  '7': {'7': true},
};

/// Descriptor for `ConversationView`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List conversationViewDescriptor = $convert.base64Decode(
    'ChBDb252ZXJzYXRpb25WaWV3EkMKC2NoYXRfcmVzdW1lGLQBIAEoCzIhLm9uYWdlbnRzLmxvY2'
    'FsLnYzLkNoYXRSZXN1bWVWaWV3UgpjaGF0UmVzdW1lEjgKGHN1cHBvcnRzX2luZmVyZW5jZV9x'
    'dWV1ZRhlIAEoCFIWc3VwcG9ydHNJbmZlcmVuY2VRdWV1ZRJGCgtncm91cF9xdWV1ZRhmIAMoCz'
    'IlLm9uYWdlbnRzLmxvY2FsLnYzLkdyb3VwSW5mZXJlbmNlU2xvdFIKZ3JvdXBRdWV1ZRJPCg9p'
    'bmZlcmVuY2VfdXNhZ2UYZCADKAsyJi5vbmFnZW50cy5sb2NhbC52My5JbmZlcmVuY2VVc2FnZU'
    'VudHJ5Ug5pbmZlcmVuY2VVc2FnZRI0CgZhZ2VudHMYASADKAsyHC5vbmFnZW50cy5sb2NhbC52'
    'My5DaGF0QWdlbnRSBmFnZW50cxI0CgZncm91cHMYAiADKAsyHC5vbmFnZW50cy5sb2NhbC52My'
    '5DaGF0R3JvdXBSBmdyb3VwcxIWCgZ0aHJlYWQYAyABKAlSBnRocmVhZBI6CghtZXNzYWdlcxgE'
    'IAMoCzIeLm9uYWdlbnRzLmxvY2FsLnYzLkNoYXRNZXNzYWdlUghtZXNzYWdlcxIUCgVkcmFmdB'
    'gFIAEoCVIFZHJhZnQSGQoIaGFzX21vcmUYBiABKAhSB2hhc01vcmUSRAoLcHJlZmVyZW5jZXMY'
    'ByABKAsyIi5vbmFnZW50cy5sb2NhbC52My5DaGF0UHJlZmVyZW5jZXNSC3ByZWZlcmVuY2VzEh'
    '8KC2J1c3lfdGhyZWFkGAggASgJUgpidXN5VGhyZWFkEhgKB3BlbmRpbmcYCSABKA1SB3BlbmRp'
    'bmcSGAoHcGFydGlhbBgKIAEoCVIHcGFydGlhbBJHCgZ1bnJlYWQYCyADKAsyLy5vbmFnZW50cy'
    '5sb2NhbC52My5Db252ZXJzYXRpb25WaWV3LlVucmVhZEVudHJ5UgZ1bnJlYWQSHwoLbGFzdF90'
    'aHJlYWQYDCABKAlSCmxhc3RUaHJlYWQSUAoRYWNjb3VudF9kaXJlY3RvcnkYDSABKAsyIy5vbm'
    'FnZW50cy5sb2NhbC52My5BY2NvdW50RGlyZWN0b3J5UhBhY2NvdW50RGlyZWN0b3J5EkIKDHJl'
    'bW90ZV9hZ2VudBgOIAEoCzIfLm9uYWdlbnRzLmxvY2FsLnYzLkFjY291bnRBZ2VudFILcmVtb3'
    'RlQWdlbnQSLwoEZ29hbBgPIAEoCzIbLm9uYWdlbnRzLmxvY2FsLnYzLkNoYXRHb2FsUgRnb2Fs'
    'EjUKBnJldmlldxgQIAEoCzIdLm9uYWdlbnRzLmxvY2FsLnYzLkdvYWxSZXZpZXdSBnJldmlldx'
    'IwChRzdXBwb3J0c19nb2FsX3JldmlldxgRIAEoCFISc3VwcG9ydHNHb2FsUmV2aWV3Ej4KG3N1'
    'cHBvcnRzX2FjY291bnRfdmlzaWJpbGl0eRgSIAEoCFIZc3VwcG9ydHNBY2NvdW50VmlzaWJpbG'
    'l0eRI4ChhzdXBwb3J0c19yZW1vdGVfc2V0dGluZ3MYEyABKAhSFnN1cHBvcnRzUmVtb3RlU2V0'
    'dGluZ3MSTwoPcmVtb3RlX3NldHRpbmdzGBQgASgLMiYub25hZ2VudHMubG9jYWwudjMuQWdlbn'
    'RTZXR0aW5nc1Jlc3VsdFIOcmVtb3RlU2V0dGluZ3MSVAoLZ3JvdXBfdGFpbHMYFSADKAsyMy5v'
    'bmFnZW50cy5sb2NhbC52My5Db252ZXJzYXRpb25WaWV3Lkdyb3VwVGFpbHNFbnRyeVIKZ3JvdX'
    'BUYWlscxI8ChpzdXBwb3J0c19ncm91cF9jb250cm9sbGVycxgWIAEoCFIYc3VwcG9ydHNHcm91'
    'cENvbnRyb2xsZXJzEjQKFnN1cHBvcnRzX2dvYWxfY29udHJvbHMYFyABKAhSFHN1cHBvcnRzR2'
    '9hbENvbnRyb2xzEjYKF3N1cHBvcnRzX2dyb3VwX3RyYW5zZmVyGBggASgIUhVzdXBwb3J0c0dy'
    'b3VwVHJhbnNmZXISPAoIdHJhbnNmZXIYGSABKAsyIC5vbmFnZW50cy5sb2NhbC52My5Hcm91cF'
    'RyYW5zZmVyUgh0cmFuc2ZlchI+Cgl0YXNrX3N5bmMYGiABKAsyIS5vbmFnZW50cy5sb2NhbC52'
    'My5UYXNrU3luY1BvbGljeVIIdGFza1N5bmMSQgoLdGFza19jb3BpZXMYGyABKAsyIS5vbmFnZW'
    '50cy5sb2NhbC52My5UYXNrQ29weVJldmlld1IKdGFza0NvcGllcxIxCgVmYWN0cxgcIAEoCzIb'
    'Lm9uYWdlbnRzLmxvY2FsLnYzLkZhY3RCb29rUgVmYWN0cxJLCg5zZWFyY2hfcmVzdWx0cxgdIA'
    'EoCzIkLm9uYWdlbnRzLmxvY2FsLnYzLkNoYXRTZWFyY2hSZXN1bHRzUg1zZWFyY2hSZXN1bHRz'
    'EicKD3N1cHBvcnRzX3NlYXJjaBgeIAEoCFIOc3VwcG9ydHNTZWFyY2gSSAoNbW9kZWxfb3B0aW'
    '9ucxgfIAEoCzIjLm9uYWdlbnRzLmxvY2FsLnYzLkNoYXRNb2RlbE9wdGlvbnNSDG1vZGVsT3B0'
    'aW9ucxIfCgtkZXZpY2Vfb25seRggIAEoCFIKZGV2aWNlT25seRInCg9xdWV1ZWRfbWVzc2FnZX'
    'MYISADKA1SDnF1ZXVlZE1lc3NhZ2VzEkIKDGdyb3VwX21lbW9yeRiMASABKAsyHi5vbmFnZW50'
    'cy5sb2NhbC52My5Hcm91cE1lbW9yeVILZ3JvdXBNZW1vcnkSQAoKZ3JvdXBfbWVtbxi+ASABKA'
    'syIC5vbmFnZW50cy5sb2NhbC52My5Hcm91cE1lbW9WaWV3Uglncm91cE1lbW8STwoPbWVtb19k'
    'b2NfZGV0YWlsGL8BIAEoCzImLm9uYWdlbnRzLmxvY2FsLnYzLkdyb3VwTWVtb1dvcmtEZXRhaW'
    'xSDW1lbW9Eb2NEZXRhaWwSJAoNc3VwcG9ydHNfbWVtbxjAASABKAhSDHN1cHBvcnRzTWVtbxJE'
    'Cgt0b29sX3BvbGljeRjBASABKAsyIi5vbmFnZW50cy5sb2NhbC52My5BZ2VudFRvb2xQb2xpY3'
    'lSCnRvb2xQb2xpY3kSUQoPdG9vbF9wZXJtaXNzaW9uGMIBIAEoCzInLm9uYWdlbnRzLmxvY2Fs'
    'LnYzLkRldmljZVRvb2xQZXJtaXNzaW9uUg50b29sUGVybWlzc2lvbhIxChRzdXBwb3J0c19hZ2'
    'VudF90b29scxjDASABKAhSEnN1cHBvcnRzQWdlbnRUb29scxJKCg10b29sX2FwcHJvdmFsGMQB'
    'IAEoCzIkLm9uYWdlbnRzLmxvY2FsLnYzLkFnZW50VG9vbEFwcHJvdmFsUgx0b29sQXBwcm92YW'
    'wSNQoWc3VwcG9ydHNfdG9vbF9hcHByb3ZhbBjFASABKAhSFHN1cHBvcnRzVG9vbEFwcHJvdmFs'
    'EjAKE2F2YWlsYWJsZV9oYXJuZXNzZXMYlgEgAygJUhJhdmFpbGFibGVIYXJuZXNzZXMSJAoNaG'
    'FybmVzc19jb3VudBiXASABKA1SDGhhcm5lc3NDb3VudBo5CgtVbnJlYWRFbnRyeRIQCgNrZXkY'
    'ASABKAlSA2tleRIUCgV2YWx1ZRgCIAEoDVIFdmFsdWU6AjgBGj0KD0dyb3VwVGFpbHNFbnRyeR'
    'IQCgNrZXkYASABKAlSA2tleRIUCgV2YWx1ZRgCIAEoDVIFdmFsdWU6AjgB');

@$core.Deprecated('Use groupTransferDescriptor instead')
const GroupTransfer$json = {
  '1': 'GroupTransfer',
  '2': [
    {'1': 'device_id', '3': 1, '4': 1, '5': 9, '10': 'deviceId'},
    {'1': 'revision', '3': 2, '4': 1, '5': 13, '10': 'revision'},
    {'1': 'expires', '3': 3, '4': 1, '5': 13, '10': 'expires'},
    {'1': 'committed', '3': 4, '4': 1, '5': 8, '10': 'committed'},
    {'1': 'expired', '3': 5, '4': 1, '5': 8, '10': 'expired'},
    {'1': 'confirmed', '3': 6, '4': 1, '5': 13, '10': 'confirmed'},
    {'1': 'devices', '3': 7, '4': 1, '5': 13, '10': 'devices'},
  ],
};

/// Descriptor for `GroupTransfer`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List groupTransferDescriptor = $convert.base64Decode(
    'Cg1Hcm91cFRyYW5zZmVyEhsKCWRldmljZV9pZBgBIAEoCVIIZGV2aWNlSWQSGgoIcmV2aXNpb2'
    '4YAiABKA1SCHJldmlzaW9uEhgKB2V4cGlyZXMYAyABKA1SB2V4cGlyZXMSHAoJY29tbWl0dGVk'
    'GAQgASgIUgljb21taXR0ZWQSGAoHZXhwaXJlZBgFIAEoCFIHZXhwaXJlZBIcCgljb25maXJtZW'
    'QYBiABKA1SCWNvbmZpcm1lZBIYCgdkZXZpY2VzGAcgASgNUgdkZXZpY2Vz');

@$core.Deprecated('Use groupMemoryDescriptor instead')
const GroupMemory$json = {
  '1': 'GroupMemory',
  '2': [
    {'1': 'group_revision', '3': 1, '4': 1, '5': 13, '10': 'groupRevision'},
    {'1': 'revision', '3': 2, '4': 1, '5': 13, '10': 'revision'},
    {'1': 'text', '3': 3, '4': 1, '5': 9, '10': 'text'},
  ],
};

/// Descriptor for `GroupMemory`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List groupMemoryDescriptor = $convert.base64Decode(
    'CgtHcm91cE1lbW9yeRIlCg5ncm91cF9yZXZpc2lvbhgBIAEoDVINZ3JvdXBSZXZpc2lvbhIaCg'
    'hyZXZpc2lvbhgCIAEoDVIIcmV2aXNpb24SEgoEdGV4dBgDIAEoCVIEdGV4dA==');

@$core.Deprecated('Use agentToolApprovalDescriptor instead')
const AgentToolApproval$json = {
  '1': 'AgentToolApproval',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 9, '10': 'id'},
    {'1': 'agent_name', '3': 2, '4': 1, '5': 9, '10': 'agentName'},
    {'1': 'request', '3': 3, '4': 1, '5': 9, '10': 'request'},
    {'1': 'root_dir', '3': 4, '4': 1, '5': 9, '10': 'rootDir'},
    {'1': 'target_device_id', '3': 5, '4': 1, '5': 9, '10': 'targetDeviceId'},
    {'1': 'remote_origin', '3': 6, '4': 1, '5': 8, '10': 'remoteOrigin'},
  ],
};

/// Descriptor for `AgentToolApproval`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List agentToolApprovalDescriptor = $convert.base64Decode(
    'ChFBZ2VudFRvb2xBcHByb3ZhbBIOCgJpZBgBIAEoCVICaWQSHQoKYWdlbnRfbmFtZRgCIAEoCV'
    'IJYWdlbnROYW1lEhgKB3JlcXVlc3QYAyABKAlSB3JlcXVlc3QSGQoIcm9vdF9kaXIYBCABKAlS'
    'B3Jvb3REaXISKAoQdGFyZ2V0X2RldmljZV9pZBgFIAEoCVIOdGFyZ2V0RGV2aWNlSWQSIwoNcm'
    'Vtb3RlX29yaWdpbhgGIAEoCFIMcmVtb3RlT3JpZ2lu');

@$core.Deprecated('Use agentToolPolicyDescriptor instead')
const AgentToolPolicy$json = {
  '1': 'AgentToolPolicy',
  '2': [
    {'1': 'enabled', '3': 1, '4': 1, '5': 8, '10': 'enabled'},
    {'1': 'allow_shell', '3': 2, '4': 1, '5': 8, '10': 'allowShell'},
    {'1': 'allow_write', '3': 3, '4': 1, '5': 8, '10': 'allowWrite'},
    {'1': 'root_dir', '3': 4, '4': 1, '5': 9, '10': 'rootDir'},
    {
      '1': 'mode',
      '3': 6,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.AgentToolMode',
      '10': 'mode'
    },
    {'1': 'target_device_id', '3': 5, '4': 1, '5': 9, '10': 'targetDeviceId'},
  ],
};

/// Descriptor for `AgentToolPolicy`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List agentToolPolicyDescriptor = $convert.base64Decode(
    'Cg9BZ2VudFRvb2xQb2xpY3kSGAoHZW5hYmxlZBgBIAEoCFIHZW5hYmxlZBIfCgthbGxvd19zaG'
    'VsbBgCIAEoCFIKYWxsb3dTaGVsbBIfCgthbGxvd193cml0ZRgDIAEoCFIKYWxsb3dXcml0ZRIZ'
    'Cghyb290X2RpchgEIAEoCVIHcm9vdERpchI0CgRtb2RlGAYgASgOMiAub25hZ2VudHMubG9jYW'
    'wudjMuQWdlbnRUb29sTW9kZVIEbW9kZRIoChB0YXJnZXRfZGV2aWNlX2lkGAUgASgJUg50YXJn'
    'ZXREZXZpY2VJZA==');

@$core.Deprecated('Use deviceToolPermissionDescriptor instead')
const DeviceToolPermission$json = {
  '1': 'DeviceToolPermission',
  '2': [
    {'1': 'allow_remote', '3': 1, '4': 1, '5': 8, '10': 'allowRemote'},
    {'1': 'allow_shell', '3': 2, '4': 1, '5': 8, '10': 'allowShell'},
    {'1': 'allow_write', '3': 3, '4': 1, '5': 8, '10': 'allowWrite'},
    {'1': 'root_dir', '3': 4, '4': 1, '5': 9, '10': 'rootDir'},
  ],
};

/// Descriptor for `DeviceToolPermission`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List deviceToolPermissionDescriptor = $convert.base64Decode(
    'ChREZXZpY2VUb29sUGVybWlzc2lvbhIhCgxhbGxvd19yZW1vdGUYASABKAhSC2FsbG93UmVtb3'
    'RlEh8KC2FsbG93X3NoZWxsGAIgASgIUgphbGxvd1NoZWxsEh8KC2FsbG93X3dyaXRlGAMgASgI'
    'UgphbGxvd1dyaXRlEhkKCHJvb3RfZGlyGAQgASgJUgdyb290RGly');

@$core.Deprecated('Use groupMemoMainEditDescriptor instead')
const GroupMemoMainEdit$json = {
  '1': 'GroupMemoMainEdit',
  '2': [
    {'1': 'text', '3': 1, '4': 1, '5': 9, '10': 'text'},
    {'1': 'base_rev', '3': 2, '4': 1, '5': 13, '10': 'baseRev'},
  ],
};

/// Descriptor for `GroupMemoMainEdit`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List groupMemoMainEditDescriptor = $convert.base64Decode(
    'ChFHcm91cE1lbW9NYWluRWRpdBISCgR0ZXh0GAEgASgJUgR0ZXh0EhkKCGJhc2VfcmV2GAIgAS'
    'gNUgdiYXNlUmV2');

@$core.Deprecated('Use groupMemoWorkEditDescriptor instead')
const GroupMemoWorkEdit$json = {
  '1': 'GroupMemoWorkEdit',
  '2': [
    {'1': 'doc_id', '3': 1, '4': 1, '5': 9, '10': 'docId'},
    {'1': 'title', '3': 2, '4': 1, '5': 9, '10': 'title'},
    {'1': 'status', '3': 3, '4': 1, '5': 9, '10': 'status'},
    {'1': 'plan', '3': 4, '4': 1, '5': 9, '10': 'plan'},
    {'1': 'progress', '3': 5, '4': 1, '5': 9, '10': 'progress'},
    {'1': 'owner_agent', '3': 6, '4': 1, '5': 9, '10': 'ownerAgent'},
    {'1': 'base_rev', '3': 7, '4': 1, '5': 13, '10': 'baseRev'},
    {'1': 'archived', '3': 8, '4': 1, '5': 8, '10': 'archived'},
    {'1': 'add_comment', '3': 9, '4': 1, '5': 9, '10': 'addComment'},
    {'1': 'link_seq', '3': 10, '4': 1, '5': 13, '10': 'linkSeq'},
  ],
};

/// Descriptor for `GroupMemoWorkEdit`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List groupMemoWorkEditDescriptor = $convert.base64Decode(
    'ChFHcm91cE1lbW9Xb3JrRWRpdBIVCgZkb2NfaWQYASABKAlSBWRvY0lkEhQKBXRpdGxlGAIgAS'
    'gJUgV0aXRsZRIWCgZzdGF0dXMYAyABKAlSBnN0YXR1cxISCgRwbGFuGAQgASgJUgRwbGFuEhoK'
    'CHByb2dyZXNzGAUgASgJUghwcm9ncmVzcxIfCgtvd25lcl9hZ2VudBgGIAEoCVIKb3duZXJBZ2'
    'VudBIZCghiYXNlX3JldhgHIAEoDVIHYmFzZVJldhIaCghhcmNoaXZlZBgIIAEoCFIIYXJjaGl2'
    'ZWQSHwoLYWRkX2NvbW1lbnQYCSABKAlSCmFkZENvbW1lbnQSGQoIbGlua19zZXEYCiABKA1SB2'
    'xpbmtTZXE=');

@$core.Deprecated('Use groupMemoWorkSummaryDescriptor instead')
const GroupMemoWorkSummary$json = {
  '1': 'GroupMemoWorkSummary',
  '2': [
    {'1': 'doc_id', '3': 1, '4': 1, '5': 9, '10': 'docId'},
    {'1': 'owner_agent', '3': 2, '4': 1, '5': 9, '10': 'ownerAgent'},
    {'1': 'owner_name', '3': 3, '4': 1, '5': 9, '10': 'ownerName'},
    {'1': 'title', '3': 4, '4': 1, '5': 9, '10': 'title'},
    {'1': 'status', '3': 5, '4': 1, '5': 9, '10': 'status'},
    {'1': 'plan_excerpt', '3': 6, '4': 1, '5': 9, '10': 'planExcerpt'},
    {'1': 'progress', '3': 7, '4': 1, '5': 9, '10': 'progress'},
    {'1': 'revision', '3': 8, '4': 1, '5': 13, '10': 'revision'},
    {'1': 'updated_at', '3': 9, '4': 1, '5': 13, '10': 'updatedAt'},
    {'1': 'archived', '3': 10, '4': 1, '5': 8, '10': 'archived'},
    {'1': 'comment_count', '3': 11, '4': 1, '5': 13, '10': 'commentCount'},
    {'1': 'link_count', '3': 12, '4': 1, '5': 13, '10': 'linkCount'},
  ],
};

/// Descriptor for `GroupMemoWorkSummary`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List groupMemoWorkSummaryDescriptor = $convert.base64Decode(
    'ChRHcm91cE1lbW9Xb3JrU3VtbWFyeRIVCgZkb2NfaWQYASABKAlSBWRvY0lkEh8KC293bmVyX2'
    'FnZW50GAIgASgJUgpvd25lckFnZW50Eh0KCm93bmVyX25hbWUYAyABKAlSCW93bmVyTmFtZRIU'
    'CgV0aXRsZRgEIAEoCVIFdGl0bGUSFgoGc3RhdHVzGAUgASgJUgZzdGF0dXMSIQoMcGxhbl9leG'
    'NlcnB0GAYgASgJUgtwbGFuRXhjZXJwdBIaCghwcm9ncmVzcxgHIAEoCVIIcHJvZ3Jlc3MSGgoI'
    'cmV2aXNpb24YCCABKA1SCHJldmlzaW9uEh0KCnVwZGF0ZWRfYXQYCSABKA1SCXVwZGF0ZWRBdB'
    'IaCghhcmNoaXZlZBgKIAEoCFIIYXJjaGl2ZWQSIwoNY29tbWVudF9jb3VudBgLIAEoDVIMY29t'
    'bWVudENvdW50Eh0KCmxpbmtfY291bnQYDCABKA1SCWxpbmtDb3VudA==');

@$core.Deprecated('Use groupMemoLinkDescriptor instead')
const GroupMemoLink$json = {
  '1': 'GroupMemoLink',
  '2': [
    {'1': 'kind', '3': 1, '4': 1, '5': 9, '10': 'kind'},
    {'1': 'seq', '3': 2, '4': 1, '5': 13, '10': 'seq'},
    {'1': 'goal_id', '3': 3, '4': 1, '5': 9, '10': 'goalId'},
    {'1': 'version', '3': 4, '4': 1, '5': 13, '10': 'version'},
    {'1': 'label', '3': 5, '4': 1, '5': 9, '10': 'label'},
    {'1': 'excerpt', '3': 6, '4': 1, '5': 9, '10': 'excerpt'},
  ],
};

/// Descriptor for `GroupMemoLink`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List groupMemoLinkDescriptor = $convert.base64Decode(
    'Cg1Hcm91cE1lbW9MaW5rEhIKBGtpbmQYASABKAlSBGtpbmQSEAoDc2VxGAIgASgNUgNzZXESFw'
    'oHZ29hbF9pZBgDIAEoCVIGZ29hbElkEhgKB3ZlcnNpb24YBCABKA1SB3ZlcnNpb24SFAoFbGFi'
    'ZWwYBSABKAlSBWxhYmVsEhgKB2V4Y2VycHQYBiABKAlSB2V4Y2VycHQ=');

@$core.Deprecated('Use groupMemoLogEntryDescriptor instead')
const GroupMemoLogEntry$json = {
  '1': 'GroupMemoLogEntry',
  '2': [
    {'1': 'memo_rev', '3': 1, '4': 1, '5': 13, '10': 'memoRev'},
    {'1': 'actor_name', '3': 2, '4': 1, '5': 9, '10': 'actorName'},
    {'1': 'action', '3': 3, '4': 1, '5': 9, '10': 'action'},
    {'1': 'detail', '3': 4, '4': 1, '5': 9, '10': 'detail'},
    {'1': 'created', '3': 5, '4': 1, '5': 13, '10': 'created'},
    {'1': 'ok', '3': 6, '4': 1, '5': 8, '10': 'ok'},
  ],
};

/// Descriptor for `GroupMemoLogEntry`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List groupMemoLogEntryDescriptor = $convert.base64Decode(
    'ChFHcm91cE1lbW9Mb2dFbnRyeRIZCghtZW1vX3JldhgBIAEoDVIHbWVtb1JldhIdCgphY3Rvcl'
    '9uYW1lGAIgASgJUglhY3Rvck5hbWUSFgoGYWN0aW9uGAMgASgJUgZhY3Rpb24SFgoGZGV0YWls'
    'GAQgASgJUgZkZXRhaWwSGAoHY3JlYXRlZBgFIAEoDVIHY3JlYXRlZBIOCgJvaxgGIAEoCFICb2'
    's=');

@$core.Deprecated('Use groupMemoViewDescriptor instead')
const GroupMemoView$json = {
  '1': 'GroupMemoView',
  '2': [
    {'1': 'enabled', '3': 1, '4': 1, '5': 8, '10': 'enabled'},
    {'1': 'board_rev', '3': 2, '4': 1, '5': 13, '10': 'boardRev'},
    {'1': 'main_rev', '3': 3, '4': 1, '5': 13, '10': 'mainRev'},
    {'1': 'main_text', '3': 4, '4': 1, '5': 9, '10': 'mainText'},
    {
      '1': 'docs',
      '3': 5,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.GroupMemoWorkSummary',
      '10': 'docs'
    },
    {
      '1': 'recent_log',
      '3': 6,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.GroupMemoLogEntry',
      '10': 'recentLog'
    },
    {'1': 'writable', '3': 7, '4': 1, '5': 8, '10': 'writable'},
    {'1': 'pending_request', '3': 8, '4': 1, '5': 9, '10': 'pendingRequest'},
  ],
};

/// Descriptor for `GroupMemoView`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List groupMemoViewDescriptor = $convert.base64Decode(
    'Cg1Hcm91cE1lbW9WaWV3EhgKB2VuYWJsZWQYASABKAhSB2VuYWJsZWQSGwoJYm9hcmRfcmV2GA'
    'IgASgNUghib2FyZFJldhIZCghtYWluX3JldhgDIAEoDVIHbWFpblJldhIbCgltYWluX3RleHQY'
    'BCABKAlSCG1haW5UZXh0EjsKBGRvY3MYBSADKAsyJy5vbmFnZW50cy5sb2NhbC52My5Hcm91cE'
    '1lbW9Xb3JrU3VtbWFyeVIEZG9jcxJDCgpyZWNlbnRfbG9nGAYgAygLMiQub25hZ2VudHMubG9j'
    'YWwudjMuR3JvdXBNZW1vTG9nRW50cnlSCXJlY2VudExvZxIaCgh3cml0YWJsZRgHIAEoCFIId3'
    'JpdGFibGUSJwoPcGVuZGluZ19yZXF1ZXN0GAggASgJUg5wZW5kaW5nUmVxdWVzdA==');

@$core.Deprecated('Use groupMemoWorkDetailDescriptor instead')
const GroupMemoWorkDetail$json = {
  '1': 'GroupMemoWorkDetail',
  '2': [
    {'1': 'doc_id', '3': 1, '4': 1, '5': 9, '10': 'docId'},
    {'1': 'owner_agent', '3': 2, '4': 1, '5': 9, '10': 'ownerAgent'},
    {'1': 'title', '3': 3, '4': 1, '5': 9, '10': 'title'},
    {'1': 'status', '3': 4, '4': 1, '5': 9, '10': 'status'},
    {'1': 'plan', '3': 5, '4': 1, '5': 9, '10': 'plan'},
    {'1': 'progress', '3': 6, '4': 1, '5': 9, '10': 'progress'},
    {'1': 'notes', '3': 7, '4': 1, '5': 9, '10': 'notes'},
    {'1': 'revision', '3': 8, '4': 1, '5': 13, '10': 'revision'},
    {'1': 'updated_at', '3': 9, '4': 1, '5': 13, '10': 'updatedAt'},
    {'1': 'archived', '3': 10, '4': 1, '5': 8, '10': 'archived'},
    {
      '1': 'links',
      '3': 11,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.GroupMemoLink',
      '10': 'links'
    },
  ],
};

/// Descriptor for `GroupMemoWorkDetail`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List groupMemoWorkDetailDescriptor = $convert.base64Decode(
    'ChNHcm91cE1lbW9Xb3JrRGV0YWlsEhUKBmRvY19pZBgBIAEoCVIFZG9jSWQSHwoLb3duZXJfYW'
    'dlbnQYAiABKAlSCm93bmVyQWdlbnQSFAoFdGl0bGUYAyABKAlSBXRpdGxlEhYKBnN0YXR1cxgE'
    'IAEoCVIGc3RhdHVzEhIKBHBsYW4YBSABKAlSBHBsYW4SGgoIcHJvZ3Jlc3MYBiABKAlSCHByb2'
    'dyZXNzEhQKBW5vdGVzGAcgASgJUgVub3RlcxIaCghyZXZpc2lvbhgIIAEoDVIIcmV2aXNpb24S'
    'HQoKdXBkYXRlZF9hdBgJIAEoDVIJdXBkYXRlZEF0EhoKCGFyY2hpdmVkGAogASgIUghhcmNoaX'
    'ZlZBI2CgVsaW5rcxgLIAMoCzIgLm9uYWdlbnRzLmxvY2FsLnYzLkdyb3VwTWVtb0xpbmtSBWxp'
    'bmtz');

@$core.Deprecated('Use inferenceRunLimitsDescriptor instead')
const InferenceRunLimits$json = {
  '1': 'InferenceRunLimits',
  '2': [
    {'1': 'calls', '3': 1, '4': 1, '5': 13, '10': 'calls'},
    {'1': 'seconds', '3': 2, '4': 1, '5': 13, '10': 'seconds'},
    {
      '1': 'external_usd_cents',
      '3': 3,
      '4': 1,
      '5': 13,
      '9': 0,
      '10': 'externalUsdCents',
      '17': true
    },
    {'1': 'urgent', '3': 4, '4': 1, '5': 8, '10': 'urgent'},
  ],
  '8': [
    {'1': '_external_usd_cents'},
  ],
};

/// Descriptor for `InferenceRunLimits`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List inferenceRunLimitsDescriptor = $convert.base64Decode(
    'ChJJbmZlcmVuY2VSdW5MaW1pdHMSFAoFY2FsbHMYASABKA1SBWNhbGxzEhgKB3NlY29uZHMYAi'
    'ABKA1SB3NlY29uZHMSMQoSZXh0ZXJuYWxfdXNkX2NlbnRzGAMgASgNSABSEGV4dGVybmFsVXNk'
    'Q2VudHOIAQESFgoGdXJnZW50GAQgASgIUgZ1cmdlbnRCFQoTX2V4dGVybmFsX3VzZF9jZW50cw'
    '==');

@$core.Deprecated('Use groupInferenceSlotDescriptor instead')
const GroupInferenceSlot$json = {
  '1': 'GroupInferenceSlot',
  '2': [
    {'1': 'goal_id', '3': 6, '4': 1, '5': 9, '10': 'goalId'},
    {'1': 'generation', '3': 7, '4': 1, '5': 13, '10': 'generation'},
    {'1': 'thread', '3': 1, '4': 1, '5': 9, '10': 'thread'},
    {'1': 'objective', '3': 2, '4': 1, '5': 9, '10': 'objective'},
    {'1': 'urgent', '3': 3, '4': 1, '5': 8, '10': 'urgent'},
    {'1': 'running', '3': 4, '4': 1, '5': 8, '10': 'running'},
    {'1': 'paused', '3': 5, '4': 1, '5': 8, '10': 'paused'},
  ],
};

/// Descriptor for `GroupInferenceSlot`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List groupInferenceSlotDescriptor = $convert.base64Decode(
    'ChJHcm91cEluZmVyZW5jZVNsb3QSFwoHZ29hbF9pZBgGIAEoCVIGZ29hbElkEh4KCmdlbmVyYX'
    'Rpb24YByABKA1SCmdlbmVyYXRpb24SFgoGdGhyZWFkGAEgASgJUgZ0aHJlYWQSHAoJb2JqZWN0'
    'aXZlGAIgASgJUglvYmplY3RpdmUSFgoGdXJnZW50GAMgASgIUgZ1cmdlbnQSGAoHcnVubmluZx'
    'gEIAEoCFIHcnVubmluZxIWCgZwYXVzZWQYBSABKAhSBnBhdXNlZA==');

@$core.Deprecated('Use goalOptionsDescriptor instead')
const GoalOptions$json = {
  '1': 'GoalOptions',
  '2': [
    {'1': 'ask', '3': 1, '4': 1, '5': 8, '10': 'ask'},
    {'1': 'recall', '3': 2, '4': 1, '5': 8, '10': 'recall'},
    {'1': 'paths', '3': 3, '4': 3, '5': 9, '10': 'paths'},
    {
      '1': 'group_memory_revision',
      '3': 140,
      '4': 1,
      '5': 13,
      '10': 'groupMemoryRevision'
    },
  ],
};

/// Descriptor for `GoalOptions`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List goalOptionsDescriptor = $convert.base64Decode(
    'CgtHb2FsT3B0aW9ucxIQCgNhc2sYASABKAhSA2FzaxIWCgZyZWNhbGwYAiABKAhSBnJlY2FsbB'
    'IUCgVwYXRocxgDIAMoCVIFcGF0aHMSMwoVZ3JvdXBfbWVtb3J5X3JldmlzaW9uGIwBIAEoDVIT'
    'Z3JvdXBNZW1vcnlSZXZpc2lvbg==');

@$core.Deprecated('Use goalReviewDescriptor instead')
const GoalReview$json = {
  '1': 'GoalReview',
  '2': [
    {
      '1': 'execution_limits',
      '3': 100,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.InferenceRunLimits',
      '10': 'executionLimits'
    },
    {'1': 'id', '3': 1, '4': 1, '5': 9, '10': 'id'},
    {'1': 'objective', '3': 2, '4': 1, '5': 9, '10': 'objective'},
    {'1': 'group_revision', '3': 3, '4': 1, '5': 13, '10': 'groupRevision'},
    {'1': 'expires', '3': 4, '4': 1, '5': 13, '10': 'expires'},
    {
      '1': 'sources',
      '3': 5,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.Source',
      '10': 'sources'
    },
    {'1': 'recall', '3': 6, '4': 1, '5': 8, '10': 'recall'},
    {'1': 'memory', '3': 7, '4': 1, '5': 9, '10': 'memory'},
    {'1': 'designer', '3': 8, '4': 1, '5': 9, '10': 'designer'},
    {'1': 'designing', '3': 9, '4': 1, '5': 8, '10': 'designing'},
    {
      '1': 'surface',
      '3': 10,
      '4': 1,
      '5': 11,
      '6': '.onagents.ui.v1.UiSurface',
      '10': 'surface'
    },
    {'1': 'error', '3': 11, '4': 1, '5': 9, '10': 'error'},
    {'1': 'allow_consult', '3': 12, '4': 1, '5': 8, '10': 'allowConsult'},
    {
      '1': 'group_memory',
      '3': 140,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.GroupMemory',
      '10': 'groupMemory'
    },
  ],
};

/// Descriptor for `GoalReview`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List goalReviewDescriptor = $convert.base64Decode(
    'CgpHb2FsUmV2aWV3ElAKEGV4ZWN1dGlvbl9saW1pdHMYZCABKAsyJS5vbmFnZW50cy5sb2NhbC'
    '52My5JbmZlcmVuY2VSdW5MaW1pdHNSD2V4ZWN1dGlvbkxpbWl0cxIOCgJpZBgBIAEoCVICaWQS'
    'HAoJb2JqZWN0aXZlGAIgASgJUglvYmplY3RpdmUSJQoOZ3JvdXBfcmV2aXNpb24YAyABKA1SDW'
    'dyb3VwUmV2aXNpb24SGAoHZXhwaXJlcxgEIAEoDVIHZXhwaXJlcxIzCgdzb3VyY2VzGAUgAygL'
    'Mhkub25hZ2VudHMubG9jYWwudjMuU291cmNlUgdzb3VyY2VzEhYKBnJlY2FsbBgGIAEoCFIGcm'
    'VjYWxsEhYKBm1lbW9yeRgHIAEoCVIGbWVtb3J5EhoKCGRlc2lnbmVyGAggASgJUghkZXNpZ25l'
    'chIcCglkZXNpZ25pbmcYCSABKAhSCWRlc2lnbmluZxIzCgdzdXJmYWNlGAogASgLMhkub25hZ2'
    'VudHMudWkudjEuVWlTdXJmYWNlUgdzdXJmYWNlEhQKBWVycm9yGAsgASgJUgVlcnJvchIjCg1h'
    'bGxvd19jb25zdWx0GAwgASgIUgxhbGxvd0NvbnN1bHQSQgoMZ3JvdXBfbWVtb3J5GIwBIAEoCz'
    'IeLm9uYWdlbnRzLmxvY2FsLnYzLkdyb3VwTWVtb3J5Ugtncm91cE1lbW9yeQ==');

@$core.Deprecated('Use goalStepDescriptor instead')
const GoalStep$json = {
  '1': 'GoalStep',
  '2': [
    {'1': 'member_id', '3': 1, '4': 1, '5': 9, '10': 'memberId'},
    {'1': 'name', '3': 2, '4': 1, '5': 9, '10': 'name'},
    {
      '1': 'role',
      '3': 3,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.GoalRole',
      '10': 'role'
    },
    {'1': 'assignment', '3': 4, '4': 1, '5': 9, '10': 'assignment'},
    {'1': 'result_seq', '3': 5, '4': 1, '5': 13, '10': 'resultSeq'},
    {'1': 'requires', '3': 6, '4': 3, '5': 13, '10': 'requires'},
    {'1': 'pending_seq', '3': 7, '4': 1, '5': 13, '10': 'pendingSeq'},
    {'1': 'attempts', '3': 8, '4': 1, '5': 13, '10': 'attempts'},
    {
      '1': 'dispatches',
      '3': 9,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.GoalDispatch',
      '10': 'dispatches'
    },
    {
      '1': 'contract',
      '3': 10,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.GoalStepContract',
      '10': 'contract'
    },
  ],
};

/// Descriptor for `GoalStep`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List goalStepDescriptor = $convert.base64Decode(
    'CghHb2FsU3RlcBIbCgltZW1iZXJfaWQYASABKAlSCG1lbWJlcklkEhIKBG5hbWUYAiABKAlSBG'
    '5hbWUSLwoEcm9sZRgDIAEoDjIbLm9uYWdlbnRzLmxvY2FsLnYzLkdvYWxSb2xlUgRyb2xlEh4K'
    'CmFzc2lnbm1lbnQYBCABKAlSCmFzc2lnbm1lbnQSHQoKcmVzdWx0X3NlcRgFIAEoDVIJcmVzdW'
    'x0U2VxEhoKCHJlcXVpcmVzGAYgAygNUghyZXF1aXJlcxIfCgtwZW5kaW5nX3NlcRgHIAEoDVIK'
    'cGVuZGluZ1NlcRIaCghhdHRlbXB0cxgIIAEoDVIIYXR0ZW1wdHMSPwoKZGlzcGF0Y2hlcxgJIA'
    'MoCzIfLm9uYWdlbnRzLmxvY2FsLnYzLkdvYWxEaXNwYXRjaFIKZGlzcGF0Y2hlcxI/Cghjb250'
    'cmFjdBgKIAEoCzIjLm9uYWdlbnRzLmxvY2FsLnYzLkdvYWxTdGVwQ29udHJhY3RSCGNvbnRyYW'
    'N0');

@$core.Deprecated('Use goalStepContractDescriptor instead')
const GoalStepContract$json = {
  '1': 'GoalStepContract',
  '2': [
    {
      '1': 'dependencies_only',
      '3': 1,
      '4': 1,
      '5': 8,
      '10': 'dependenciesOnly'
    },
    {'1': 'completion', '3': 2, '4': 1, '5': 9, '10': 'completion'},
  ],
};

/// Descriptor for `GoalStepContract`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List goalStepContractDescriptor = $convert.base64Decode(
    'ChBHb2FsU3RlcENvbnRyYWN0EisKEWRlcGVuZGVuY2llc19vbmx5GAEgASgIUhBkZXBlbmRlbm'
    'NpZXNPbmx5Eh4KCmNvbXBsZXRpb24YAiABKAlSCmNvbXBsZXRpb24=');

@$core.Deprecated('Use goalDispatchDescriptor instead')
const GoalDispatch$json = {
  '1': 'GoalDispatch',
  '2': [
    {'1': 'sequence', '3': 1, '4': 1, '5': 13, '10': 'sequence'},
    {'1': 'member_id', '3': 2, '4': 1, '5': 9, '10': 'memberId'},
    {'1': 'name', '3': 3, '4': 1, '5': 9, '10': 'name'},
    {'1': 'started', '3': 4, '4': 1, '5': 13, '10': 'started'},
    {'1': 'deadline', '3': 5, '4': 1, '5': 13, '10': 'deadline'},
    {'1': 'finished', '3': 6, '4': 1, '5': 13, '10': 'finished'},
    {
      '1': 'state',
      '3': 7,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.DispatchState',
      '10': 'state'
    },
  ],
};

/// Descriptor for `GoalDispatch`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List goalDispatchDescriptor = $convert.base64Decode(
    'CgxHb2FsRGlzcGF0Y2gSGgoIc2VxdWVuY2UYASABKA1SCHNlcXVlbmNlEhsKCW1lbWJlcl9pZB'
    'gCIAEoCVIIbWVtYmVySWQSEgoEbmFtZRgDIAEoCVIEbmFtZRIYCgdzdGFydGVkGAQgASgNUgdz'
    'dGFydGVkEhoKCGRlYWRsaW5lGAUgASgNUghkZWFkbGluZRIaCghmaW5pc2hlZBgGIAEoDVIIZm'
    'luaXNoZWQSNgoFc3RhdGUYByABKA4yIC5vbmFnZW50cy5sb2NhbC52My5EaXNwYXRjaFN0YXRl'
    'UgVzdGF0ZQ==');

@$core.Deprecated('Use goalConsultationDescriptor instead')
const GoalConsultation$json = {
  '1': 'GoalConsultation',
  '2': [
    {'1': 'asker', '3': 1, '4': 1, '5': 13, '10': 'asker'},
    {'1': 'helper_id', '3': 2, '4': 1, '5': 9, '10': 'helperId'},
    {'1': 'question', '3': 3, '4': 1, '5': 9, '10': 'question'},
    {'1': 'question_seq', '3': 4, '4': 1, '5': 13, '10': 'questionSeq'},
    {'1': 'answer_seq', '3': 5, '4': 1, '5': 13, '10': 'answerSeq'},
  ],
};

/// Descriptor for `GoalConsultation`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List goalConsultationDescriptor = $convert.base64Decode(
    'ChBHb2FsQ29uc3VsdGF0aW9uEhQKBWFza2VyGAEgASgNUgVhc2tlchIbCgloZWxwZXJfaWQYAi'
    'ABKAlSCGhlbHBlcklkEhoKCHF1ZXN0aW9uGAMgASgJUghxdWVzdGlvbhIhCgxxdWVzdGlvbl9z'
    'ZXEYBCABKA1SC3F1ZXN0aW9uU2VxEh0KCmFuc3dlcl9zZXEYBSABKA1SCWFuc3dlclNlcQ==');

@$core.Deprecated('Use goalAdjustmentDescriptor instead')
const GoalAdjustment$json = {
  '1': 'GoalAdjustment',
  '2': [
    {'1': 'confirm_limits', '3': 101, '4': 1, '5': 8, '10': 'confirmLimits'},
    {
      '1': 'execution_limits',
      '3': 100,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.InferenceRunLimits',
      '10': 'executionLimits'
    },
    {'1': 'generation', '3': 1, '4': 1, '5': 13, '10': 'generation'},
    {'1': 'resume', '3': 2, '4': 1, '5': 8, '10': 'resume'},
    {'1': 'confirm_cost', '3': 3, '4': 1, '5': 8, '10': 'confirmCost'},
    {'1': 'step', '3': 4, '4': 1, '5': 13, '10': 'step'},
    {'1': 'target', '3': 5, '4': 1, '5': 9, '10': 'target'},
    {'1': 'assignment', '3': 6, '4': 1, '5': 9, '10': 'assignment'},
    {
      '1': 'contract',
      '3': 7,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.GoalStepContract',
      '10': 'contract'
    },
  ],
};

/// Descriptor for `GoalAdjustment`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List goalAdjustmentDescriptor = $convert.base64Decode(
    'Cg5Hb2FsQWRqdXN0bWVudBIlCg5jb25maXJtX2xpbWl0cxhlIAEoCFINY29uZmlybUxpbWl0cx'
    'JQChBleGVjdXRpb25fbGltaXRzGGQgASgLMiUub25hZ2VudHMubG9jYWwudjMuSW5mZXJlbmNl'
    'UnVuTGltaXRzUg9leGVjdXRpb25MaW1pdHMSHgoKZ2VuZXJhdGlvbhgBIAEoDVIKZ2VuZXJhdG'
    'lvbhIWCgZyZXN1bWUYAiABKAhSBnJlc3VtZRIhCgxjb25maXJtX2Nvc3QYAyABKAhSC2NvbmZp'
    'cm1Db3N0EhIKBHN0ZXAYBCABKA1SBHN0ZXASFgoGdGFyZ2V0GAUgASgJUgZ0YXJnZXQSHgoKYX'
    'NzaWdubWVudBgGIAEoCVIKYXNzaWdubWVudBI/Cghjb250cmFjdBgHIAEoCzIjLm9uYWdlbnRz'
    'LmxvY2FsLnYzLkdvYWxTdGVwQ29udHJhY3RSCGNvbnRyYWN0');

@$core.Deprecated('Use goalEditionDescriptor instead')
const GoalEdition$json = {
  '1': 'GoalEdition',
  '2': [
    {'1': 'result_seq', '3': 1, '4': 1, '5': 13, '10': 'resultSeq'},
    {'1': 'request', '3': 2, '4': 1, '5': 9, '10': 'request'},
    {'1': 'body', '3': 3, '4': 1, '5': 9, '10': 'body'},
  ],
};

/// Descriptor for `GoalEdition`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List goalEditionDescriptor = $convert.base64Decode(
    'CgtHb2FsRWRpdGlvbhIdCgpyZXN1bHRfc2VxGAEgASgNUglyZXN1bHRTZXESGAoHcmVxdWVzdB'
    'gCIAEoCVIHcmVxdWVzdBISCgRib2R5GAMgASgJUgRib2R5');

@$core.Deprecated('Use chatGoalDescriptor instead')
const ChatGoal$json = {
  '1': 'ChatGoal',
  '2': [
    {
      '1': 'preparation_calls',
      '3': 101,
      '4': 1,
      '5': 13,
      '9': 0,
      '10': 'preparationCalls',
      '17': true
    },
    {
      '1': 'execution_limits',
      '3': 100,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.InferenceRunLimits',
      '10': 'executionLimits'
    },
    {'1': 'id', '3': 1, '4': 1, '5': 9, '10': 'id'},
    {'1': 'objective', '3': 2, '4': 1, '5': 9, '10': 'objective'},
    {
      '1': 'state',
      '3': 3,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.GoalState',
      '10': 'state'
    },
    {
      '1': 'steps',
      '3': 4,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.GoalStep',
      '10': 'steps'
    },
    {'1': 'current', '3': 5, '4': 1, '5': 13, '10': 'current'},
    {'1': 'error', '3': 6, '4': 1, '5': 9, '10': 'error'},
    {'1': 'started', '3': 7, '4': 1, '5': 13, '10': 'started'},
    {'1': 'deadline', '3': 8, '4': 1, '5': 13, '10': 'deadline'},
    {'1': 'group_revision', '3': 9, '4': 1, '5': 13, '10': 'groupRevision'},
    {
      '1': 'editions',
      '3': 10,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.GoalEdition',
      '10': 'editions'
    },
    {'1': 'accepted', '3': 11, '4': 1, '5': 8, '10': 'accepted'},
    {'1': 'revision_request', '3': 12, '4': 1, '5': 9, '10': 'revisionRequest'},
    {'1': 'allow_consult', '3': 13, '4': 1, '5': 8, '10': 'allowConsult'},
    {
      '1': 'consultation',
      '3': 14,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.GoalConsultation',
      '10': 'consultation'
    },
    {'1': 'paused', '3': 15, '4': 1, '5': 8, '10': 'paused'},
    {'1': 'generation', '3': 16, '4': 1, '5': 13, '10': 'generation'},
    {'1': 'resumes', '3': 17, '4': 1, '5': 13, '10': 'resumes'},
    {'1': 'objective_seq', '3': 18, '4': 1, '5': 13, '10': 'objectiveSeq'},
  ],
  '8': [
    {'1': '_preparation_calls'},
  ],
};

/// Descriptor for `ChatGoal`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List chatGoalDescriptor = $convert.base64Decode(
    'CghDaGF0R29hbBIwChFwcmVwYXJhdGlvbl9jYWxscxhlIAEoDUgAUhBwcmVwYXJhdGlvbkNhbG'
    'xziAEBElAKEGV4ZWN1dGlvbl9saW1pdHMYZCABKAsyJS5vbmFnZW50cy5sb2NhbC52My5JbmZl'
    'cmVuY2VSdW5MaW1pdHNSD2V4ZWN1dGlvbkxpbWl0cxIOCgJpZBgBIAEoCVICaWQSHAoJb2JqZW'
    'N0aXZlGAIgASgJUglvYmplY3RpdmUSMgoFc3RhdGUYAyABKA4yHC5vbmFnZW50cy5sb2NhbC52'
    'My5Hb2FsU3RhdGVSBXN0YXRlEjEKBXN0ZXBzGAQgAygLMhsub25hZ2VudHMubG9jYWwudjMuR2'
    '9hbFN0ZXBSBXN0ZXBzEhgKB2N1cnJlbnQYBSABKA1SB2N1cnJlbnQSFAoFZXJyb3IYBiABKAlS'
    'BWVycm9yEhgKB3N0YXJ0ZWQYByABKA1SB3N0YXJ0ZWQSGgoIZGVhZGxpbmUYCCABKA1SCGRlYW'
    'RsaW5lEiUKDmdyb3VwX3JldmlzaW9uGAkgASgNUg1ncm91cFJldmlzaW9uEjoKCGVkaXRpb25z'
    'GAogAygLMh4ub25hZ2VudHMubG9jYWwudjMuR29hbEVkaXRpb25SCGVkaXRpb25zEhoKCGFjY2'
    'VwdGVkGAsgASgIUghhY2NlcHRlZBIpChByZXZpc2lvbl9yZXF1ZXN0GAwgASgJUg9yZXZpc2lv'
    'blJlcXVlc3QSIwoNYWxsb3dfY29uc3VsdBgNIAEoCFIMYWxsb3dDb25zdWx0EkcKDGNvbnN1bH'
    'RhdGlvbhgOIAEoCzIjLm9uYWdlbnRzLmxvY2FsLnYzLkdvYWxDb25zdWx0YXRpb25SDGNvbnN1'
    'bHRhdGlvbhIWCgZwYXVzZWQYDyABKAhSBnBhdXNlZBIeCgpnZW5lcmF0aW9uGBAgASgNUgpnZW'
    '5lcmF0aW9uEhgKB3Jlc3VtZXMYESABKA1SB3Jlc3VtZXMSIwoNb2JqZWN0aXZlX3NlcRgSIAEo'
    'DVIMb2JqZWN0aXZlU2VxQhQKEl9wcmVwYXJhdGlvbl9jYWxscw==');

@$core.Deprecated('Use accountDirectoryDescriptor instead')
const AccountDirectory$json = {
  '1': 'AccountDirectory',
  '2': [
    {'1': 'local_device_id', '3': 1, '4': 1, '5': 9, '10': 'localDeviceId'},
    {
      '1': 'devices',
      '3': 2,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.AccountDevice',
      '10': 'devices'
    },
    {'1': 'ready', '3': 3, '4': 1, '5': 8, '10': 'ready'},
    {'1': 'sync_paused', '3': 4, '4': 1, '5': 8, '10': 'syncPaused'},
  ],
};

/// Descriptor for `AccountDirectory`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List accountDirectoryDescriptor = $convert.base64Decode(
    'ChBBY2NvdW50RGlyZWN0b3J5EiYKD2xvY2FsX2RldmljZV9pZBgBIAEoCVINbG9jYWxEZXZpY2'
    'VJZBI6CgdkZXZpY2VzGAIgAygLMiAub25hZ2VudHMubG9jYWwudjMuQWNjb3VudERldmljZVIH'
    'ZGV2aWNlcxIUCgVyZWFkeRgDIAEoCFIFcmVhZHkSHwoLc3luY19wYXVzZWQYBCABKAhSCnN5bm'
    'NQYXVzZWQ=');

@$core.Deprecated('Use accountDeviceDescriptor instead')
const AccountDevice$json = {
  '1': 'AccountDevice',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 9, '10': 'id'},
    {'1': 'host_id', '3': 2, '4': 1, '5': 9, '10': 'hostId'},
    {'1': 'name', '3': 3, '4': 1, '5': 9, '10': 'name'},
    {'1': 'platform', '3': 4, '4': 1, '5': 9, '10': 'platform'},
    {'1': 'online', '3': 5, '4': 1, '5': 8, '10': 'online'},
    {
      '1': 'agents',
      '3': 6,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.AccountAgent',
      '10': 'agents'
    },
    {'1': 'last_seen_at', '3': 7, '4': 1, '5': 13, '10': 'lastSeenAt'},
    {
      '1': 'activity',
      '3': 8,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.DeviceActivity',
      '10': 'activity'
    },
  ],
};

/// Descriptor for `AccountDevice`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List accountDeviceDescriptor = $convert.base64Decode(
    'Cg1BY2NvdW50RGV2aWNlEg4KAmlkGAEgASgJUgJpZBIXCgdob3N0X2lkGAIgASgJUgZob3N0SW'
    'QSEgoEbmFtZRgDIAEoCVIEbmFtZRIaCghwbGF0Zm9ybRgEIAEoCVIIcGxhdGZvcm0SFgoGb25s'
    'aW5lGAUgASgIUgZvbmxpbmUSNwoGYWdlbnRzGAYgAygLMh8ub25hZ2VudHMubG9jYWwudjMuQW'
    'Njb3VudEFnZW50UgZhZ2VudHMSIAoMbGFzdF9zZWVuX2F0GAcgASgNUgpsYXN0U2VlbkF0Ej0K'
    'CGFjdGl2aXR5GAggASgOMiEub25hZ2VudHMubG9jYWwudjMuRGV2aWNlQWN0aXZpdHlSCGFjdG'
    'l2aXR5');

@$core.Deprecated('Use accountAgentDescriptor instead')
const AccountAgent$json = {
  '1': 'AccountAgent',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 9, '10': 'id'},
    {'1': 'device_id', '3': 2, '4': 1, '5': 9, '10': 'deviceId'},
    {'1': 'name', '3': 3, '4': 1, '5': 9, '10': 'name'},
    {'1': 'avatar', '3': 4, '4': 1, '5': 13, '10': 'avatar'},
  ],
};

/// Descriptor for `AccountAgent`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List accountAgentDescriptor = $convert.base64Decode(
    'CgxBY2NvdW50QWdlbnQSDgoCaWQYASABKAlSAmlkEhsKCWRldmljZV9pZBgCIAEoCVIIZGV2aW'
    'NlSWQSEgoEbmFtZRgDIAEoCVIEbmFtZRIWCgZhdmF0YXIYBCABKA1SBmF2YXRhcg==');

@$core.Deprecated('Use linkFrameDescriptor instead')
const LinkFrame$json = {
  '1': 'LinkFrame',
  '2': [
    {
      '1': 'action',
      '3': 1,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.LinkAction',
      '10': 'action'
    },
    {'1': 'owner', '3': 2, '4': 1, '5': 9, '10': 'owner'},
    {'1': 'lease', '3': 3, '4': 1, '5': 9, '10': 'lease'},
    {'1': 'block', '3': 4, '4': 1, '5': 12, '10': 'block'},
    {'1': 'offset', '3': 5, '4': 1, '5': 13, '10': 'offset'},
    {'1': 'more', '3': 6, '4': 1, '5': 8, '10': 'more'},
    {'1': 'delivery_id', '3': 7, '4': 1, '5': 9, '10': 'deliveryId'},
  ],
};

/// Descriptor for `LinkFrame`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List linkFrameDescriptor = $convert.base64Decode(
    'CglMaW5rRnJhbWUSNQoGYWN0aW9uGAEgASgOMh0ub25hZ2VudHMubG9jYWwudjMuTGlua0FjdG'
    'lvblIGYWN0aW9uEhQKBW93bmVyGAIgASgJUgVvd25lchIUCgVsZWFzZRgDIAEoCVIFbGVhc2US'
    'FAoFYmxvY2sYBCABKAxSBWJsb2NrEhYKBm9mZnNldBgFIAEoDVIGb2Zmc2V0EhIKBG1vcmUYBi'
    'ABKAhSBG1vcmUSHwoLZGVsaXZlcnlfaWQYByABKAlSCmRlbGl2ZXJ5SWQ=');

@$core.Deprecated('Use linkStateDescriptor instead')
const LinkState$json = {
  '1': 'LinkState',
  '2': [
    {'1': 'lease', '3': 1, '4': 1, '5': 9, '10': 'lease'},
    {'1': 'fingerprint', '3': 2, '4': 1, '5': 9, '10': 'fingerprint'},
    {'1': 'public_key', '3': 3, '4': 1, '5': 9, '10': 'publicKey'},
    {'1': 'local_device_id', '3': 4, '4': 1, '5': 9, '10': 'localDeviceId'},
    {'1': 'cursor', '3': 5, '4': 1, '5': 9, '10': 'cursor'},
    {
      '1': 'outgoing',
      '3': 6,
      '4': 3,
      '5': 11,
      '6': '.onagents.local.v3.LinkDelivery',
      '10': 'outgoing'
    },
    {
      '1': 'refresh_directory',
      '3': 7,
      '4': 1,
      '5': 8,
      '10': 'refreshDirectory'
    },
    {'1': 'live_topic', '3': 8, '4': 1, '5': 9, '10': 'liveTopic'},
    {'1': 'iroh_endpoint_id', '3': 10, '4': 1, '5': 9, '10': 'irohEndpointId'},
    {'1': 'iroh_binding_sig', '3': 11, '4': 1, '5': 9, '10': 'irohBindingSig'},
    {'1': 'iroh_key_version', '3': 12, '4': 1, '5': 13, '10': 'irohKeyVersion'},
    {'1': 'iroh_activity', '3': 13, '4': 1, '5': 8, '10': 'irohActivity'},
    {
      '1': 'renamed_device',
      '3': 9,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.DeviceProfile',
      '10': 'renamedDevice'
    },
    {
      '1': 'nearby_peer',
      '3': 160,
      '4': 1,
      '5': 11,
      '6': '.onagents.local.v3.AccountDevice',
      '10': 'nearbyPeer'
    },
    {'1': 'nearby_verified', '3': 161, '4': 1, '5': 8, '10': 'nearbyVerified'},
  ],
};

/// Descriptor for `LinkState`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List linkStateDescriptor = $convert.base64Decode(
    'CglMaW5rU3RhdGUSFAoFbGVhc2UYASABKAlSBWxlYXNlEiAKC2ZpbmdlcnByaW50GAIgASgJUg'
    'tmaW5nZXJwcmludBIdCgpwdWJsaWNfa2V5GAMgASgJUglwdWJsaWNLZXkSJgoPbG9jYWxfZGV2'
    'aWNlX2lkGAQgASgJUg1sb2NhbERldmljZUlkEhYKBmN1cnNvchgFIAEoCVIGY3Vyc29yEjsKCG'
    '91dGdvaW5nGAYgAygLMh8ub25hZ2VudHMubG9jYWwudjMuTGlua0RlbGl2ZXJ5UghvdXRnb2lu'
    'ZxIrChFyZWZyZXNoX2RpcmVjdG9yeRgHIAEoCFIQcmVmcmVzaERpcmVjdG9yeRIdCgpsaXZlX3'
    'RvcGljGAggASgJUglsaXZlVG9waWMSKAoQaXJvaF9lbmRwb2ludF9pZBgKIAEoCVIOaXJvaEVu'
    'ZHBvaW50SWQSKAoQaXJvaF9iaW5kaW5nX3NpZxgLIAEoCVIOaXJvaEJpbmRpbmdTaWcSKAoQaX'
    'JvaF9rZXlfdmVyc2lvbhgMIAEoDVIOaXJvaEtleVZlcnNpb24SIwoNaXJvaF9hY3Rpdml0eRgN'
    'IAEoCFIMaXJvaEFjdGl2aXR5EkcKDnJlbmFtZWRfZGV2aWNlGAkgASgLMiAub25hZ2VudHMubG'
    '9jYWwudjMuRGV2aWNlUHJvZmlsZVINcmVuYW1lZERldmljZRJCCgtuZWFyYnlfcGVlchigASAB'
    'KAsyIC5vbmFnZW50cy5sb2NhbC52My5BY2NvdW50RGV2aWNlUgpuZWFyYnlQZWVyEigKD25lYX'
    'JieV92ZXJpZmllZBihASABKAhSDm5lYXJieVZlcmlmaWVk');

@$core.Deprecated('Use linkDeliveryDescriptor instead')
const LinkDelivery$json = {
  '1': 'LinkDelivery',
  '2': [
    {'1': 'delivery_id', '3': 1, '4': 1, '5': 9, '10': 'deliveryId'},
    {'1': 'to_device_id', '3': 2, '4': 1, '5': 9, '10': 'toDeviceId'},
    {'1': 'kind', '3': 3, '4': 1, '5': 9, '10': 'kind'},
    {'1': 'sealed', '3': 4, '4': 1, '5': 12, '10': 'sealed'},
    {'1': 'ttl', '3': 5, '4': 1, '5': 13, '10': 'ttl'},
    {'1': 'nearby', '3': 160, '4': 1, '5': 8, '10': 'nearby'},
  ],
};

/// Descriptor for `LinkDelivery`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List linkDeliveryDescriptor = $convert.base64Decode(
    'CgxMaW5rRGVsaXZlcnkSHwoLZGVsaXZlcnlfaWQYASABKAlSCmRlbGl2ZXJ5SWQSIAoMdG9fZG'
    'V2aWNlX2lkGAIgASgJUgp0b0RldmljZUlkEhIKBGtpbmQYAyABKAlSBGtpbmQSFgoGc2VhbGVk'
    'GAQgASgMUgZzZWFsZWQSEAoDdHRsGAUgASgNUgN0dGwSFwoGbmVhcmJ5GKABIAEoCFIGbmVhcm'
    'J5');

@$core.Deprecated('Use modelCommandDescriptor instead')
const ModelCommand$json = {
  '1': 'ModelCommand',
  '2': [
    {'1': 'owner', '3': 1, '4': 1, '5': 9, '10': 'owner'},
    {'1': 'device_id', '3': 2, '4': 1, '5': 9, '10': 'deviceId'},
    {'1': 'host_id', '3': 3, '4': 1, '5': 9, '10': 'hostId'},
    {
      '1': 'action',
      '3': 4,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.ModelAction',
      '10': 'action'
    },
    {
      '1': 'scope',
      '3': 5,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.ModelAction',
      '10': 'scope'
    },
    {'1': 'request_id', '3': 6, '4': 1, '5': 9, '10': 'requestId'},
    {'1': 'token', '3': 7, '4': 1, '5': 9, '10': 'token'},
    {'1': 'confirmed', '3': 8, '4': 1, '5': 8, '10': 'confirmed'},
  ],
};

/// Descriptor for `ModelCommand`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List modelCommandDescriptor = $convert.base64Decode(
    'CgxNb2RlbENvbW1hbmQSFAoFb3duZXIYASABKAlSBW93bmVyEhsKCWRldmljZV9pZBgCIAEoCV'
    'IIZGV2aWNlSWQSFwoHaG9zdF9pZBgDIAEoCVIGaG9zdElkEjYKBmFjdGlvbhgEIAEoDjIeLm9u'
    'YWdlbnRzLmxvY2FsLnYzLk1vZGVsQWN0aW9uUgZhY3Rpb24SNAoFc2NvcGUYBSABKA4yHi5vbm'
    'FnZW50cy5sb2NhbC52My5Nb2RlbEFjdGlvblIFc2NvcGUSHQoKcmVxdWVzdF9pZBgGIAEoCVIJ'
    'cmVxdWVzdElkEhQKBXRva2VuGAcgASgJUgV0b2tlbhIcCgljb25maXJtZWQYCCABKAhSCWNvbm'
    'Zpcm1lZA==');

@$core.Deprecated('Use modelReportDescriptor instead')
const ModelReport$json = {
  '1': 'ModelReport',
  '2': [
    {
      '1': 'state',
      '3': 1,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.ModelState',
      '10': 'state'
    },
    {'1': 'request_id', '3': 2, '4': 1, '5': 9, '10': 'requestId'},
    {
      '1': 'scope',
      '3': 3,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.ModelAction',
      '10': 'scope'
    },
    {'1': 'seconds', '3': 4, '4': 1, '5': 13, '10': 'seconds'},
    {'1': 'token', '3': 5, '4': 1, '5': 9, '10': 'token'},
    {'1': 'api_ready', '3': 6, '4': 1, '5': 8, '10': 'apiReady'},
    {'1': 'api_default', '3': 7, '4': 1, '5': 8, '10': 'apiDefault'},
    {'1': 'running', '3': 8, '4': 1, '5': 8, '10': 'running'},
    {'1': 'installing', '3': 9, '4': 1, '5': 8, '10': 'installing'},
    {
      '1': 'stage',
      '3': 10,
      '4': 1,
      '5': 14,
      '6': '.onagents.local.v3.InstallStage',
      '10': 'stage'
    },
    {'1': 'received', '3': 11, '4': 1, '5': 13, '10': 'received'},
    {'1': 'size', '3': 12, '4': 1, '5': 13, '10': 'size'},
    {'1': 'disk_mib', '3': 13, '4': 1, '5': 13, '10': 'diskMib'},
    {'1': 'memory_mib', '3': 14, '4': 1, '5': 13, '10': 'memoryMib'},
    {
      '1': 'required_memory_mib',
      '3': 15,
      '4': 1,
      '5': 13,
      '10': 'requiredMemoryMib'
    },
    {'1': 'can_install', '3': 16, '4': 1, '5': 8, '10': 'canInstall'},
    {'1': 'can_stop', '3': 17, '4': 1, '5': 8, '10': 'canStop'},
    {'1': 'engine', '3': 18, '4': 1, '5': 8, '10': 'engine'},
    {'1': 'usage_ready', '3': 19, '4': 1, '5': 8, '10': 'usageReady'},
    {'1': 'recent_calls', '3': 20, '4': 1, '5': 13, '10': 'recentCalls'},
    {'1': 'input_tokens', '3': 21, '4': 1, '5': 4, '10': 'inputTokens'},
    {'1': 'output_tokens', '3': 22, '4': 1, '5': 4, '10': 'outputTokens'},
    {'1': 'missing_usage', '3': 23, '4': 1, '5': 13, '10': 'missingUsage'},
  ],
};

/// Descriptor for `ModelReport`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List modelReportDescriptor = $convert.base64Decode(
    'CgtNb2RlbFJlcG9ydBIzCgVzdGF0ZRgBIAEoDjIdLm9uYWdlbnRzLmxvY2FsLnYzLk1vZGVsU3'
    'RhdGVSBXN0YXRlEh0KCnJlcXVlc3RfaWQYAiABKAlSCXJlcXVlc3RJZBI0CgVzY29wZRgDIAEo'
    'DjIeLm9uYWdlbnRzLmxvY2FsLnYzLk1vZGVsQWN0aW9uUgVzY29wZRIYCgdzZWNvbmRzGAQgAS'
    'gNUgdzZWNvbmRzEhQKBXRva2VuGAUgASgJUgV0b2tlbhIbCglhcGlfcmVhZHkYBiABKAhSCGFw'
    'aVJlYWR5Eh8KC2FwaV9kZWZhdWx0GAcgASgIUgphcGlEZWZhdWx0EhgKB3J1bm5pbmcYCCABKA'
    'hSB3J1bm5pbmcSHgoKaW5zdGFsbGluZxgJIAEoCFIKaW5zdGFsbGluZxI1CgVzdGFnZRgKIAEo'
    'DjIfLm9uYWdlbnRzLmxvY2FsLnYzLkluc3RhbGxTdGFnZVIFc3RhZ2USGgoIcmVjZWl2ZWQYCy'
    'ABKA1SCHJlY2VpdmVkEhIKBHNpemUYDCABKA1SBHNpemUSGQoIZGlza19taWIYDSABKA1SB2Rp'
    'c2tNaWISHQoKbWVtb3J5X21pYhgOIAEoDVIJbWVtb3J5TWliEi4KE3JlcXVpcmVkX21lbW9yeV'
    '9taWIYDyABKA1SEXJlcXVpcmVkTWVtb3J5TWliEh8KC2Nhbl9pbnN0YWxsGBAgASgIUgpjYW5J'
    'bnN0YWxsEhkKCGNhbl9zdG9wGBEgASgIUgdjYW5TdG9wEhYKBmVuZ2luZRgSIAEoCFIGZW5naW'
    '5lEh8KC3VzYWdlX3JlYWR5GBMgASgIUgp1c2FnZVJlYWR5EiEKDHJlY2VudF9jYWxscxgUIAEo'
    'DVILcmVjZW50Q2FsbHMSIQoMaW5wdXRfdG9rZW5zGBUgASgEUgtpbnB1dFRva2VucxIjCg1vdX'
    'RwdXRfdG9rZW5zGBYgASgEUgxvdXRwdXRUb2tlbnMSIwoNbWlzc2luZ191c2FnZRgXIAEoDVIM'
    'bWlzc2luZ1VzYWdl');
