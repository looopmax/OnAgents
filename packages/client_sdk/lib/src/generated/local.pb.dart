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

import 'package:fixnum/fixnum.dart' as $fixnum;
import 'package:protobuf/protobuf.dart' as $pb;

import 'agent_ui.pb.dart' as $0;
import 'local.pbenum.dart';

export 'package:protobuf/protobuf.dart' show GeneratedMessageGenericExtensions;

export 'local.pbenum.dart';

class ArchiveControl extends $pb.GeneratedMessage {
  factory ArchiveControl({
    ArchiveAction? action,
    $core.String? owner,
    $core.String? path,
    $core.String? archiveId,
    $core.String? recoveryCode,
    $core.String? newCode,
    $core.int? offset,
    $core.bool? retireOrigin,
  }) {
    final result = create();
    if (action != null) result.action = action;
    if (owner != null) result.owner = owner;
    if (path != null) result.path = path;
    if (archiveId != null) result.archiveId = archiveId;
    if (recoveryCode != null) result.recoveryCode = recoveryCode;
    if (newCode != null) result.newCode = newCode;
    if (offset != null) result.offset = offset;
    if (retireOrigin != null) result.retireOrigin = retireOrigin;
    return result;
  }

  ArchiveControl._();

  factory ArchiveControl.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ArchiveControl.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ArchiveControl',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aE<ArchiveAction>(1, _omitFieldNames ? '' : 'action',
        enumValues: ArchiveAction.values)
    ..aOS(2, _omitFieldNames ? '' : 'owner')
    ..aOS(3, _omitFieldNames ? '' : 'path')
    ..aOS(4, _omitFieldNames ? '' : 'archiveId')
    ..aOS(5, _omitFieldNames ? '' : 'recoveryCode')
    ..aOS(6, _omitFieldNames ? '' : 'newCode')
    ..aI(7, _omitFieldNames ? '' : 'offset', fieldType: $pb.PbFieldType.OU3)
    ..aOB(8, _omitFieldNames ? '' : 'retireOrigin')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ArchiveControl clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ArchiveControl copyWith(void Function(ArchiveControl) updates) =>
      super.copyWith((message) => updates(message as ArchiveControl))
          as ArchiveControl;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ArchiveControl create() => ArchiveControl._();
  @$core.override
  ArchiveControl createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ArchiveControl getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ArchiveControl>(create);
  static ArchiveControl? _defaultInstance;

  @$pb.TagNumber(1)
  ArchiveAction get action => $_getN(0);
  @$pb.TagNumber(1)
  set action(ArchiveAction value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasAction() => $_has(0);
  @$pb.TagNumber(1)
  void clearAction() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get owner => $_getSZ(1);
  @$pb.TagNumber(2)
  set owner($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasOwner() => $_has(1);
  @$pb.TagNumber(2)
  void clearOwner() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get path => $_getSZ(2);
  @$pb.TagNumber(3)
  set path($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasPath() => $_has(2);
  @$pb.TagNumber(3)
  void clearPath() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get archiveId => $_getSZ(3);
  @$pb.TagNumber(4)
  set archiveId($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasArchiveId() => $_has(3);
  @$pb.TagNumber(4)
  void clearArchiveId() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get recoveryCode => $_getSZ(4);
  @$pb.TagNumber(5)
  set recoveryCode($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasRecoveryCode() => $_has(4);
  @$pb.TagNumber(5)
  void clearRecoveryCode() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get newCode => $_getSZ(5);
  @$pb.TagNumber(6)
  set newCode($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasNewCode() => $_has(5);
  @$pb.TagNumber(6)
  void clearNewCode() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.int get offset => $_getIZ(6);
  @$pb.TagNumber(7)
  set offset($core.int value) => $_setUnsignedInt32(6, value);
  @$pb.TagNumber(7)
  $core.bool hasOffset() => $_has(6);
  @$pb.TagNumber(7)
  void clearOffset() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.bool get retireOrigin => $_getBF(7);
  @$pb.TagNumber(8)
  set retireOrigin($core.bool value) => $_setBool(7, value);
  @$pb.TagNumber(8)
  $core.bool hasRetireOrigin() => $_has(7);
  @$pb.TagNumber(8)
  void clearRetireOrigin() => $_clearField(8);
}

class ArchiveEntry extends $pb.GeneratedMessage {
  factory ArchiveEntry({
    $core.String? kind,
    $core.String? thread,
    $core.String? title,
    $core.String? body,
    $core.String? member,
    $core.int? sequence,
    $core.String? goalId,
    $core.int? version,
    $core.int? created,
  }) {
    final result = create();
    if (kind != null) result.kind = kind;
    if (thread != null) result.thread = thread;
    if (title != null) result.title = title;
    if (body != null) result.body = body;
    if (member != null) result.member = member;
    if (sequence != null) result.sequence = sequence;
    if (goalId != null) result.goalId = goalId;
    if (version != null) result.version = version;
    if (created != null) result.created = created;
    return result;
  }

  ArchiveEntry._();

  factory ArchiveEntry.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ArchiveEntry.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ArchiveEntry',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'kind')
    ..aOS(2, _omitFieldNames ? '' : 'thread')
    ..aOS(3, _omitFieldNames ? '' : 'title')
    ..aOS(4, _omitFieldNames ? '' : 'body')
    ..aOS(5, _omitFieldNames ? '' : 'member')
    ..aI(6, _omitFieldNames ? '' : 'sequence', fieldType: $pb.PbFieldType.OU3)
    ..aOS(7, _omitFieldNames ? '' : 'goalId')
    ..aI(8, _omitFieldNames ? '' : 'version', fieldType: $pb.PbFieldType.OU3)
    ..aI(9, _omitFieldNames ? '' : 'created', fieldType: $pb.PbFieldType.OU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ArchiveEntry clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ArchiveEntry copyWith(void Function(ArchiveEntry) updates) =>
      super.copyWith((message) => updates(message as ArchiveEntry))
          as ArchiveEntry;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ArchiveEntry create() => ArchiveEntry._();
  @$core.override
  ArchiveEntry createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ArchiveEntry getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ArchiveEntry>(create);
  static ArchiveEntry? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get kind => $_getSZ(0);
  @$pb.TagNumber(1)
  set kind($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasKind() => $_has(0);
  @$pb.TagNumber(1)
  void clearKind() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get thread => $_getSZ(1);
  @$pb.TagNumber(2)
  set thread($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasThread() => $_has(1);
  @$pb.TagNumber(2)
  void clearThread() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get title => $_getSZ(2);
  @$pb.TagNumber(3)
  set title($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasTitle() => $_has(2);
  @$pb.TagNumber(3)
  void clearTitle() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get body => $_getSZ(3);
  @$pb.TagNumber(4)
  set body($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasBody() => $_has(3);
  @$pb.TagNumber(4)
  void clearBody() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get member => $_getSZ(4);
  @$pb.TagNumber(5)
  set member($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasMember() => $_has(4);
  @$pb.TagNumber(5)
  void clearMember() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.int get sequence => $_getIZ(5);
  @$pb.TagNumber(6)
  set sequence($core.int value) => $_setUnsignedInt32(5, value);
  @$pb.TagNumber(6)
  $core.bool hasSequence() => $_has(5);
  @$pb.TagNumber(6)
  void clearSequence() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.String get goalId => $_getSZ(6);
  @$pb.TagNumber(7)
  set goalId($core.String value) => $_setString(6, value);
  @$pb.TagNumber(7)
  $core.bool hasGoalId() => $_has(6);
  @$pb.TagNumber(7)
  void clearGoalId() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.int get version => $_getIZ(7);
  @$pb.TagNumber(8)
  set version($core.int value) => $_setUnsignedInt32(7, value);
  @$pb.TagNumber(8)
  $core.bool hasVersion() => $_has(7);
  @$pb.TagNumber(8)
  void clearVersion() => $_clearField(8);

  @$pb.TagNumber(9)
  $core.int get created => $_getIZ(8);
  @$pb.TagNumber(9)
  set created($core.int value) => $_setUnsignedInt32(8, value);
  @$pb.TagNumber(9)
  $core.bool hasCreated() => $_has(8);
  @$pb.TagNumber(9)
  void clearCreated() => $_clearField(9);
}

class ArchiveContents extends $pb.GeneratedMessage {
  factory ArchiveContents({
    $core.Iterable<ArchiveEntry>? entries,
  }) {
    final result = create();
    if (entries != null) result.entries.addAll(entries);
    return result;
  }

  ArchiveContents._();

  factory ArchiveContents.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ArchiveContents.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ArchiveContents',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..pPM<ArchiveEntry>(1, _omitFieldNames ? '' : 'entries',
        subBuilder: ArchiveEntry.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ArchiveContents clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ArchiveContents copyWith(void Function(ArchiveContents) updates) =>
      super.copyWith((message) => updates(message as ArchiveContents))
          as ArchiveContents;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ArchiveContents create() => ArchiveContents._();
  @$core.override
  ArchiveContents createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ArchiveContents getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ArchiveContents>(create);
  static ArchiveContents? _defaultInstance;

  @$pb.TagNumber(1)
  $pb.PbList<ArchiveEntry> get entries => $_getList(0);
}

class ArchiveResult extends $pb.GeneratedMessage {
  factory ArchiveResult({
    $core.String? archiveId,
    $core.Iterable<ArchiveEntry>? entries,
    $core.int? total,
    $core.Iterable<$core.String>? restoredIds,
    $core.String? originDevice,
    $core.bool? canRetireOrigin,
  }) {
    final result = create();
    if (archiveId != null) result.archiveId = archiveId;
    if (entries != null) result.entries.addAll(entries);
    if (total != null) result.total = total;
    if (restoredIds != null) result.restoredIds.addAll(restoredIds);
    if (originDevice != null) result.originDevice = originDevice;
    if (canRetireOrigin != null) result.canRetireOrigin = canRetireOrigin;
    return result;
  }

  ArchiveResult._();

  factory ArchiveResult.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ArchiveResult.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ArchiveResult',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'archiveId')
    ..pPM<ArchiveEntry>(2, _omitFieldNames ? '' : 'entries',
        subBuilder: ArchiveEntry.create)
    ..aI(3, _omitFieldNames ? '' : 'total', fieldType: $pb.PbFieldType.OU3)
    ..pPS(4, _omitFieldNames ? '' : 'restoredIds')
    ..aOS(5, _omitFieldNames ? '' : 'originDevice')
    ..aOB(6, _omitFieldNames ? '' : 'canRetireOrigin')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ArchiveResult clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ArchiveResult copyWith(void Function(ArchiveResult) updates) =>
      super.copyWith((message) => updates(message as ArchiveResult))
          as ArchiveResult;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ArchiveResult create() => ArchiveResult._();
  @$core.override
  ArchiveResult createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ArchiveResult getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ArchiveResult>(create);
  static ArchiveResult? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get archiveId => $_getSZ(0);
  @$pb.TagNumber(1)
  set archiveId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasArchiveId() => $_has(0);
  @$pb.TagNumber(1)
  void clearArchiveId() => $_clearField(1);

  @$pb.TagNumber(2)
  $pb.PbList<ArchiveEntry> get entries => $_getList(1);

  @$pb.TagNumber(3)
  $core.int get total => $_getIZ(2);
  @$pb.TagNumber(3)
  set total($core.int value) => $_setUnsignedInt32(2, value);
  @$pb.TagNumber(3)
  $core.bool hasTotal() => $_has(2);
  @$pb.TagNumber(3)
  void clearTotal() => $_clearField(3);

  @$pb.TagNumber(4)
  $pb.PbList<$core.String> get restoredIds => $_getList(3);

  @$pb.TagNumber(5)
  $core.String get originDevice => $_getSZ(4);
  @$pb.TagNumber(5)
  set originDevice($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasOriginDevice() => $_has(4);
  @$pb.TagNumber(5)
  void clearOriginDevice() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.bool get canRetireOrigin => $_getBF(5);
  @$pb.TagNumber(6)
  set canRetireOrigin($core.bool value) => $_setBool(5, value);
  @$pb.TagNumber(6)
  $core.bool hasCanRetireOrigin() => $_has(5);
  @$pb.TagNumber(6)
  void clearCanRetireOrigin() => $_clearField(6);
}

class Command extends $pb.GeneratedMessage {
  factory Command({
    $core.int? version,
    $core.String? commandId,
    Operation? operation,
    $core.int? taskId,
    $core.int? revision,
    $core.int? draftVersion,
    Member? member,
    $core.String? text,
    $core.Iterable<$core.String>? paths,
    $core.int? offset,
    $core.String? expectedActivity,
    Team? team,
    $core.bool? requestInput,
    $0.UiEvent? uiEvent,
    $core.int? continueFrom,
    $core.String? deviceId,
    HostControl? hosts,
    ConversationCommand? conversation,
    LinkFrame? accountLink,
    InspectionCommand? inspection,
    TaskTools? tools,
    $core.String? expectedRecipient,
    DeviceNameCommand? deviceName,
    InferenceQueueControl? queueControl,
    InferenceRunLimits? executionLimits,
    HarnessCommand? harness,
    ArchiveControl? archive,
    ModelCommand? deviceModels,
    ToolAccessCommand? toolAccess,
    AttachmentCommand? attachment,
    $core.List<$core.int>? modelBookmark,
  }) {
    final result = create();
    if (version != null) result.version = version;
    if (commandId != null) result.commandId = commandId;
    if (operation != null) result.operation = operation;
    if (taskId != null) result.taskId = taskId;
    if (revision != null) result.revision = revision;
    if (draftVersion != null) result.draftVersion = draftVersion;
    if (member != null) result.member = member;
    if (text != null) result.text = text;
    if (paths != null) result.paths.addAll(paths);
    if (offset != null) result.offset = offset;
    if (expectedActivity != null) result.expectedActivity = expectedActivity;
    if (team != null) result.team = team;
    if (requestInput != null) result.requestInput = requestInput;
    if (uiEvent != null) result.uiEvent = uiEvent;
    if (continueFrom != null) result.continueFrom = continueFrom;
    if (deviceId != null) result.deviceId = deviceId;
    if (hosts != null) result.hosts = hosts;
    if (conversation != null) result.conversation = conversation;
    if (accountLink != null) result.accountLink = accountLink;
    if (inspection != null) result.inspection = inspection;
    if (tools != null) result.tools = tools;
    if (expectedRecipient != null) result.expectedRecipient = expectedRecipient;
    if (deviceName != null) result.deviceName = deviceName;
    if (queueControl != null) result.queueControl = queueControl;
    if (executionLimits != null) result.executionLimits = executionLimits;
    if (harness != null) result.harness = harness;
    if (archive != null) result.archive = archive;
    if (deviceModels != null) result.deviceModels = deviceModels;
    if (toolAccess != null) result.toolAccess = toolAccess;
    if (attachment != null) result.attachment = attachment;
    if (modelBookmark != null) result.modelBookmark = modelBookmark;
    return result;
  }

  Command._();

  factory Command.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory Command.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Command',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aI(1, _omitFieldNames ? '' : 'version', fieldType: $pb.PbFieldType.OU3)
    ..aOS(2, _omitFieldNames ? '' : 'commandId')
    ..aE<Operation>(3, _omitFieldNames ? '' : 'operation',
        enumValues: Operation.values)
    ..aI(4, _omitFieldNames ? '' : 'taskId', fieldType: $pb.PbFieldType.OU3)
    ..aI(5, _omitFieldNames ? '' : 'revision', fieldType: $pb.PbFieldType.OU3)
    ..aI(6, _omitFieldNames ? '' : 'draftVersion',
        fieldType: $pb.PbFieldType.OU3)
    ..aOM<Member>(7, _omitFieldNames ? '' : 'member', subBuilder: Member.create)
    ..aOS(8, _omitFieldNames ? '' : 'text')
    ..pPS(9, _omitFieldNames ? '' : 'paths')
    ..aI(10, _omitFieldNames ? '' : 'offset', fieldType: $pb.PbFieldType.OU3)
    ..aOS(11, _omitFieldNames ? '' : 'expectedActivity')
    ..aOM<Team>(12, _omitFieldNames ? '' : 'team', subBuilder: Team.create)
    ..aOB(13, _omitFieldNames ? '' : 'requestInput')
    ..aOM<$0.UiEvent>(14, _omitFieldNames ? '' : 'uiEvent',
        subBuilder: $0.UiEvent.create)
    ..aI(15, _omitFieldNames ? '' : 'continueFrom',
        fieldType: $pb.PbFieldType.OU3)
    ..aOS(16, _omitFieldNames ? '' : 'deviceId')
    ..aOM<HostControl>(17, _omitFieldNames ? '' : 'hosts',
        subBuilder: HostControl.create)
    ..aOM<ConversationCommand>(18, _omitFieldNames ? '' : 'conversation',
        subBuilder: ConversationCommand.create)
    ..aOM<LinkFrame>(19, _omitFieldNames ? '' : 'accountLink',
        subBuilder: LinkFrame.create)
    ..aOM<InspectionCommand>(20, _omitFieldNames ? '' : 'inspection',
        subBuilder: InspectionCommand.create)
    ..aOM<TaskTools>(21, _omitFieldNames ? '' : 'tools',
        subBuilder: TaskTools.create)
    ..aOS(22, _omitFieldNames ? '' : 'expectedRecipient')
    ..aOM<DeviceNameCommand>(23, _omitFieldNames ? '' : 'deviceName',
        subBuilder: DeviceNameCommand.create)
    ..aOM<InferenceQueueControl>(101, _omitFieldNames ? '' : 'queueControl',
        subBuilder: InferenceQueueControl.create)
    ..aOM<InferenceRunLimits>(102, _omitFieldNames ? '' : 'executionLimits',
        subBuilder: InferenceRunLimits.create)
    ..aOM<HarnessCommand>(150, _omitFieldNames ? '' : 'harness',
        subBuilder: HarnessCommand.create)
    ..aOM<ArchiveControl>(220, _omitFieldNames ? '' : 'archive',
        subBuilder: ArchiveControl.create)
    ..aOM<ModelCommand>(240, _omitFieldNames ? '' : 'deviceModels',
        subBuilder: ModelCommand.create)
    ..aOM<ToolAccessCommand>(260, _omitFieldNames ? '' : 'toolAccess',
        subBuilder: ToolAccessCommand.create)
    ..aOM<AttachmentCommand>(270, _omitFieldNames ? '' : 'attachment',
        subBuilder: AttachmentCommand.create)
    ..a<$core.List<$core.int>>(
        280, _omitFieldNames ? '' : 'modelBookmark', $pb.PbFieldType.OY)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Command clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Command copyWith(void Function(Command) updates) =>
      super.copyWith((message) => updates(message as Command)) as Command;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Command create() => Command._();
  @$core.override
  Command createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static Command getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Command>(create);
  static Command? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get version => $_getIZ(0);
  @$pb.TagNumber(1)
  set version($core.int value) => $_setUnsignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasVersion() => $_has(0);
  @$pb.TagNumber(1)
  void clearVersion() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get commandId => $_getSZ(1);
  @$pb.TagNumber(2)
  set commandId($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasCommandId() => $_has(1);
  @$pb.TagNumber(2)
  void clearCommandId() => $_clearField(2);

  @$pb.TagNumber(3)
  Operation get operation => $_getN(2);
  @$pb.TagNumber(3)
  set operation(Operation value) => $_setField(3, value);
  @$pb.TagNumber(3)
  $core.bool hasOperation() => $_has(2);
  @$pb.TagNumber(3)
  void clearOperation() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.int get taskId => $_getIZ(3);
  @$pb.TagNumber(4)
  set taskId($core.int value) => $_setUnsignedInt32(3, value);
  @$pb.TagNumber(4)
  $core.bool hasTaskId() => $_has(3);
  @$pb.TagNumber(4)
  void clearTaskId() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.int get revision => $_getIZ(4);
  @$pb.TagNumber(5)
  set revision($core.int value) => $_setUnsignedInt32(4, value);
  @$pb.TagNumber(5)
  $core.bool hasRevision() => $_has(4);
  @$pb.TagNumber(5)
  void clearRevision() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.int get draftVersion => $_getIZ(5);
  @$pb.TagNumber(6)
  set draftVersion($core.int value) => $_setUnsignedInt32(5, value);
  @$pb.TagNumber(6)
  $core.bool hasDraftVersion() => $_has(5);
  @$pb.TagNumber(6)
  void clearDraftVersion() => $_clearField(6);

  @$pb.TagNumber(7)
  Member get member => $_getN(6);
  @$pb.TagNumber(7)
  set member(Member value) => $_setField(7, value);
  @$pb.TagNumber(7)
  $core.bool hasMember() => $_has(6);
  @$pb.TagNumber(7)
  void clearMember() => $_clearField(7);
  @$pb.TagNumber(7)
  Member ensureMember() => $_ensure(6);

  @$pb.TagNumber(8)
  $core.String get text => $_getSZ(7);
  @$pb.TagNumber(8)
  set text($core.String value) => $_setString(7, value);
  @$pb.TagNumber(8)
  $core.bool hasText() => $_has(7);
  @$pb.TagNumber(8)
  void clearText() => $_clearField(8);

  @$pb.TagNumber(9)
  $pb.PbList<$core.String> get paths => $_getList(8);

  @$pb.TagNumber(10)
  $core.int get offset => $_getIZ(9);
  @$pb.TagNumber(10)
  set offset($core.int value) => $_setUnsignedInt32(9, value);
  @$pb.TagNumber(10)
  $core.bool hasOffset() => $_has(9);
  @$pb.TagNumber(10)
  void clearOffset() => $_clearField(10);

  @$pb.TagNumber(11)
  $core.String get expectedActivity => $_getSZ(10);
  @$pb.TagNumber(11)
  set expectedActivity($core.String value) => $_setString(10, value);
  @$pb.TagNumber(11)
  $core.bool hasExpectedActivity() => $_has(10);
  @$pb.TagNumber(11)
  void clearExpectedActivity() => $_clearField(11);

  @$pb.TagNumber(12)
  Team get team => $_getN(11);
  @$pb.TagNumber(12)
  set team(Team value) => $_setField(12, value);
  @$pb.TagNumber(12)
  $core.bool hasTeam() => $_has(11);
  @$pb.TagNumber(12)
  void clearTeam() => $_clearField(12);
  @$pb.TagNumber(12)
  Team ensureTeam() => $_ensure(11);

  @$pb.TagNumber(13)
  $core.bool get requestInput => $_getBF(12);
  @$pb.TagNumber(13)
  set requestInput($core.bool value) => $_setBool(12, value);
  @$pb.TagNumber(13)
  $core.bool hasRequestInput() => $_has(12);
  @$pb.TagNumber(13)
  void clearRequestInput() => $_clearField(13);

  @$pb.TagNumber(14)
  $0.UiEvent get uiEvent => $_getN(13);
  @$pb.TagNumber(14)
  set uiEvent($0.UiEvent value) => $_setField(14, value);
  @$pb.TagNumber(14)
  $core.bool hasUiEvent() => $_has(13);
  @$pb.TagNumber(14)
  void clearUiEvent() => $_clearField(14);
  @$pb.TagNumber(14)
  $0.UiEvent ensureUiEvent() => $_ensure(13);

  @$pb.TagNumber(15)
  $core.int get continueFrom => $_getIZ(14);
  @$pb.TagNumber(15)
  set continueFrom($core.int value) => $_setUnsignedInt32(14, value);
  @$pb.TagNumber(15)
  $core.bool hasContinueFrom() => $_has(14);
  @$pb.TagNumber(15)
  void clearContinueFrom() => $_clearField(15);

  @$pb.TagNumber(16)
  $core.String get deviceId => $_getSZ(15);
  @$pb.TagNumber(16)
  set deviceId($core.String value) => $_setString(15, value);
  @$pb.TagNumber(16)
  $core.bool hasDeviceId() => $_has(15);
  @$pb.TagNumber(16)
  void clearDeviceId() => $_clearField(16);

  @$pb.TagNumber(17)
  HostControl get hosts => $_getN(16);
  @$pb.TagNumber(17)
  set hosts(HostControl value) => $_setField(17, value);
  @$pb.TagNumber(17)
  $core.bool hasHosts() => $_has(16);
  @$pb.TagNumber(17)
  void clearHosts() => $_clearField(17);
  @$pb.TagNumber(17)
  HostControl ensureHosts() => $_ensure(16);

  @$pb.TagNumber(18)
  ConversationCommand get conversation => $_getN(17);
  @$pb.TagNumber(18)
  set conversation(ConversationCommand value) => $_setField(18, value);
  @$pb.TagNumber(18)
  $core.bool hasConversation() => $_has(17);
  @$pb.TagNumber(18)
  void clearConversation() => $_clearField(18);
  @$pb.TagNumber(18)
  ConversationCommand ensureConversation() => $_ensure(17);

  @$pb.TagNumber(19)
  LinkFrame get accountLink => $_getN(18);
  @$pb.TagNumber(19)
  set accountLink(LinkFrame value) => $_setField(19, value);
  @$pb.TagNumber(19)
  $core.bool hasAccountLink() => $_has(18);
  @$pb.TagNumber(19)
  void clearAccountLink() => $_clearField(19);
  @$pb.TagNumber(19)
  LinkFrame ensureAccountLink() => $_ensure(18);

  @$pb.TagNumber(20)
  InspectionCommand get inspection => $_getN(19);
  @$pb.TagNumber(20)
  set inspection(InspectionCommand value) => $_setField(20, value);
  @$pb.TagNumber(20)
  $core.bool hasInspection() => $_has(19);
  @$pb.TagNumber(20)
  void clearInspection() => $_clearField(20);
  @$pb.TagNumber(20)
  InspectionCommand ensureInspection() => $_ensure(19);

  @$pb.TagNumber(21)
  TaskTools get tools => $_getN(20);
  @$pb.TagNumber(21)
  set tools(TaskTools value) => $_setField(21, value);
  @$pb.TagNumber(21)
  $core.bool hasTools() => $_has(20);
  @$pb.TagNumber(21)
  void clearTools() => $_clearField(21);
  @$pb.TagNumber(21)
  TaskTools ensureTools() => $_ensure(20);

  @$pb.TagNumber(22)
  $core.String get expectedRecipient => $_getSZ(21);
  @$pb.TagNumber(22)
  set expectedRecipient($core.String value) => $_setString(21, value);
  @$pb.TagNumber(22)
  $core.bool hasExpectedRecipient() => $_has(21);
  @$pb.TagNumber(22)
  void clearExpectedRecipient() => $_clearField(22);

  @$pb.TagNumber(23)
  DeviceNameCommand get deviceName => $_getN(22);
  @$pb.TagNumber(23)
  set deviceName(DeviceNameCommand value) => $_setField(23, value);
  @$pb.TagNumber(23)
  $core.bool hasDeviceName() => $_has(22);
  @$pb.TagNumber(23)
  void clearDeviceName() => $_clearField(23);
  @$pb.TagNumber(23)
  DeviceNameCommand ensureDeviceName() => $_ensure(22);

  @$pb.TagNumber(101)
  InferenceQueueControl get queueControl => $_getN(23);
  @$pb.TagNumber(101)
  set queueControl(InferenceQueueControl value) => $_setField(101, value);
  @$pb.TagNumber(101)
  $core.bool hasQueueControl() => $_has(23);
  @$pb.TagNumber(101)
  void clearQueueControl() => $_clearField(101);
  @$pb.TagNumber(101)
  InferenceQueueControl ensureQueueControl() => $_ensure(23);

  @$pb.TagNumber(102)
  InferenceRunLimits get executionLimits => $_getN(24);
  @$pb.TagNumber(102)
  set executionLimits(InferenceRunLimits value) => $_setField(102, value);
  @$pb.TagNumber(102)
  $core.bool hasExecutionLimits() => $_has(24);
  @$pb.TagNumber(102)
  void clearExecutionLimits() => $_clearField(102);
  @$pb.TagNumber(102)
  InferenceRunLimits ensureExecutionLimits() => $_ensure(24);

  @$pb.TagNumber(150)
  HarnessCommand get harness => $_getN(25);
  @$pb.TagNumber(150)
  set harness(HarnessCommand value) => $_setField(150, value);
  @$pb.TagNumber(150)
  $core.bool hasHarness() => $_has(25);
  @$pb.TagNumber(150)
  void clearHarness() => $_clearField(150);
  @$pb.TagNumber(150)
  HarnessCommand ensureHarness() => $_ensure(25);

  @$pb.TagNumber(220)
  ArchiveControl get archive => $_getN(26);
  @$pb.TagNumber(220)
  set archive(ArchiveControl value) => $_setField(220, value);
  @$pb.TagNumber(220)
  $core.bool hasArchive() => $_has(26);
  @$pb.TagNumber(220)
  void clearArchive() => $_clearField(220);
  @$pb.TagNumber(220)
  ArchiveControl ensureArchive() => $_ensure(26);

  @$pb.TagNumber(240)
  ModelCommand get deviceModels => $_getN(27);
  @$pb.TagNumber(240)
  set deviceModels(ModelCommand value) => $_setField(240, value);
  @$pb.TagNumber(240)
  $core.bool hasDeviceModels() => $_has(27);
  @$pb.TagNumber(240)
  void clearDeviceModels() => $_clearField(240);
  @$pb.TagNumber(240)
  ModelCommand ensureDeviceModels() => $_ensure(27);

  @$pb.TagNumber(260)
  ToolAccessCommand get toolAccess => $_getN(28);
  @$pb.TagNumber(260)
  set toolAccess(ToolAccessCommand value) => $_setField(260, value);
  @$pb.TagNumber(260)
  $core.bool hasToolAccess() => $_has(28);
  @$pb.TagNumber(260)
  void clearToolAccess() => $_clearField(260);
  @$pb.TagNumber(260)
  ToolAccessCommand ensureToolAccess() => $_ensure(28);

  @$pb.TagNumber(270)
  AttachmentCommand get attachment => $_getN(29);
  @$pb.TagNumber(270)
  set attachment(AttachmentCommand value) => $_setField(270, value);
  @$pb.TagNumber(270)
  $core.bool hasAttachment() => $_has(29);
  @$pb.TagNumber(270)
  void clearAttachment() => $_clearField(270);
  @$pb.TagNumber(270)
  AttachmentCommand ensureAttachment() => $_ensure(29);

  @$pb.TagNumber(280)
  $core.List<$core.int> get modelBookmark => $_getN(30);
  @$pb.TagNumber(280)
  set modelBookmark($core.List<$core.int> value) => $_setBytes(30, value);
  @$pb.TagNumber(280)
  $core.bool hasModelBookmark() => $_has(30);
  @$pb.TagNumber(280)
  void clearModelBookmark() => $_clearField(280);
}

class HostControl extends $pb.GeneratedMessage {
  factory HostControl({
    HostAction? action,
    $core.String? expectedChange,
    $core.String? hostId,
    $core.String? invitation,
    $core.String? address,
    CollaborationControl? collaboration,
  }) {
    final result = create();
    if (action != null) result.action = action;
    if (expectedChange != null) result.expectedChange = expectedChange;
    if (hostId != null) result.hostId = hostId;
    if (invitation != null) result.invitation = invitation;
    if (address != null) result.address = address;
    if (collaboration != null) result.collaboration = collaboration;
    return result;
  }

  HostControl._();

  factory HostControl.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory HostControl.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'HostControl',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aE<HostAction>(1, _omitFieldNames ? '' : 'action',
        enumValues: HostAction.values)
    ..aOS(2, _omitFieldNames ? '' : 'expectedChange')
    ..aOS(3, _omitFieldNames ? '' : 'hostId')
    ..aOS(4, _omitFieldNames ? '' : 'invitation')
    ..aOS(5, _omitFieldNames ? '' : 'address')
    ..aOM<CollaborationControl>(6, _omitFieldNames ? '' : 'collaboration',
        subBuilder: CollaborationControl.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  HostControl clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  HostControl copyWith(void Function(HostControl) updates) =>
      super.copyWith((message) => updates(message as HostControl))
          as HostControl;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static HostControl create() => HostControl._();
  @$core.override
  HostControl createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static HostControl getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<HostControl>(create);
  static HostControl? _defaultInstance;

  @$pb.TagNumber(1)
  HostAction get action => $_getN(0);
  @$pb.TagNumber(1)
  set action(HostAction value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasAction() => $_has(0);
  @$pb.TagNumber(1)
  void clearAction() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get expectedChange => $_getSZ(1);
  @$pb.TagNumber(2)
  set expectedChange($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasExpectedChange() => $_has(1);
  @$pb.TagNumber(2)
  void clearExpectedChange() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get hostId => $_getSZ(2);
  @$pb.TagNumber(3)
  set hostId($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasHostId() => $_has(2);
  @$pb.TagNumber(3)
  void clearHostId() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get invitation => $_getSZ(3);
  @$pb.TagNumber(4)
  set invitation($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasInvitation() => $_has(3);
  @$pb.TagNumber(4)
  void clearInvitation() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get address => $_getSZ(4);
  @$pb.TagNumber(5)
  set address($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasAddress() => $_has(4);
  @$pb.TagNumber(5)
  void clearAddress() => $_clearField(5);

  @$pb.TagNumber(6)
  CollaborationControl get collaboration => $_getN(5);
  @$pb.TagNumber(6)
  set collaboration(CollaborationControl value) => $_setField(6, value);
  @$pb.TagNumber(6)
  $core.bool hasCollaboration() => $_has(5);
  @$pb.TagNumber(6)
  void clearCollaboration() => $_clearField(6);
  @$pb.TagNumber(6)
  CollaborationControl ensureCollaboration() => $_ensure(5);
}

class LinkedHost extends $pb.GeneratedMessage {
  factory LinkedHost({
    $core.String? hostId,
    $core.String? name,
    $core.String? platform,
    $core.bool? online,
    $core.bool? modelReady,
  }) {
    final result = create();
    if (hostId != null) result.hostId = hostId;
    if (name != null) result.name = name;
    if (platform != null) result.platform = platform;
    if (online != null) result.online = online;
    if (modelReady != null) result.modelReady = modelReady;
    return result;
  }

  LinkedHost._();

  factory LinkedHost.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory LinkedHost.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'LinkedHost',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'hostId')
    ..aOS(2, _omitFieldNames ? '' : 'name')
    ..aOS(3, _omitFieldNames ? '' : 'platform')
    ..aOB(4, _omitFieldNames ? '' : 'online')
    ..aOB(5, _omitFieldNames ? '' : 'modelReady')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  LinkedHost clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  LinkedHost copyWith(void Function(LinkedHost) updates) =>
      super.copyWith((message) => updates(message as LinkedHost)) as LinkedHost;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static LinkedHost create() => LinkedHost._();
  @$core.override
  LinkedHost createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static LinkedHost getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<LinkedHost>(create);
  static LinkedHost? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get hostId => $_getSZ(0);
  @$pb.TagNumber(1)
  set hostId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasHostId() => $_has(0);
  @$pb.TagNumber(1)
  void clearHostId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get name => $_getSZ(1);
  @$pb.TagNumber(2)
  set name($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasName() => $_has(1);
  @$pb.TagNumber(2)
  void clearName() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get platform => $_getSZ(2);
  @$pb.TagNumber(3)
  set platform($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasPlatform() => $_has(2);
  @$pb.TagNumber(3)
  void clearPlatform() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.bool get online => $_getBF(3);
  @$pb.TagNumber(4)
  set online($core.bool value) => $_setBool(3, value);
  @$pb.TagNumber(4)
  $core.bool hasOnline() => $_has(3);
  @$pb.TagNumber(4)
  void clearOnline() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.bool get modelReady => $_getBF(4);
  @$pb.TagNumber(5)
  set modelReady($core.bool value) => $_setBool(4, value);
  @$pb.TagNumber(5)
  $core.bool hasModelReady() => $_has(4);
  @$pb.TagNumber(5)
  void clearModelReady() => $_clearField(5);
}

class HostDirectory extends $pb.GeneratedMessage {
  factory HostDirectory({
    $core.String? hostId,
    HostRole? role,
    $core.String? spaceId,
    $core.String? managerId,
    $core.int? trustVersion,
    $core.String? change,
    $core.bool? paused,
    $core.Iterable<LinkedHost>? peers,
    $core.String? invitation,
    $core.int? secondsLeft,
    LinkedHost? pending,
    $core.String? notice,
    $core.String? managerAddress,
    $core.String? checkingAddress,
    Collaboration? collaboration,
    HostLinkIssue? linkIssue,
    $core.bool? supportsLinkRetry,
    $core.bool? supportsManagerRetirement,
    $core.bool? requiresManualPairing,
    $core.String? retiredManagerId,
    $core.bool? supportsManagerRecovery,
    $core.String? recoveryManagerId,
  }) {
    final result = create();
    if (hostId != null) result.hostId = hostId;
    if (role != null) result.role = role;
    if (spaceId != null) result.spaceId = spaceId;
    if (managerId != null) result.managerId = managerId;
    if (trustVersion != null) result.trustVersion = trustVersion;
    if (change != null) result.change = change;
    if (paused != null) result.paused = paused;
    if (peers != null) result.peers.addAll(peers);
    if (invitation != null) result.invitation = invitation;
    if (secondsLeft != null) result.secondsLeft = secondsLeft;
    if (pending != null) result.pending = pending;
    if (notice != null) result.notice = notice;
    if (managerAddress != null) result.managerAddress = managerAddress;
    if (checkingAddress != null) result.checkingAddress = checkingAddress;
    if (collaboration != null) result.collaboration = collaboration;
    if (linkIssue != null) result.linkIssue = linkIssue;
    if (supportsLinkRetry != null) result.supportsLinkRetry = supportsLinkRetry;
    if (supportsManagerRetirement != null)
      result.supportsManagerRetirement = supportsManagerRetirement;
    if (requiresManualPairing != null)
      result.requiresManualPairing = requiresManualPairing;
    if (retiredManagerId != null) result.retiredManagerId = retiredManagerId;
    if (supportsManagerRecovery != null)
      result.supportsManagerRecovery = supportsManagerRecovery;
    if (recoveryManagerId != null) result.recoveryManagerId = recoveryManagerId;
    return result;
  }

  HostDirectory._();

  factory HostDirectory.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory HostDirectory.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'HostDirectory',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'hostId')
    ..aE<HostRole>(2, _omitFieldNames ? '' : 'role',
        enumValues: HostRole.values)
    ..aOS(3, _omitFieldNames ? '' : 'spaceId')
    ..aOS(4, _omitFieldNames ? '' : 'managerId')
    ..aI(5, _omitFieldNames ? '' : 'trustVersion',
        fieldType: $pb.PbFieldType.OU3)
    ..aOS(6, _omitFieldNames ? '' : 'change')
    ..aOB(7, _omitFieldNames ? '' : 'paused')
    ..pPM<LinkedHost>(8, _omitFieldNames ? '' : 'peers',
        subBuilder: LinkedHost.create)
    ..aOS(9, _omitFieldNames ? '' : 'invitation')
    ..aI(10, _omitFieldNames ? '' : 'secondsLeft',
        fieldType: $pb.PbFieldType.OU3)
    ..aOM<LinkedHost>(11, _omitFieldNames ? '' : 'pending',
        subBuilder: LinkedHost.create)
    ..aOS(12, _omitFieldNames ? '' : 'notice')
    ..aOS(13, _omitFieldNames ? '' : 'managerAddress')
    ..aOS(14, _omitFieldNames ? '' : 'checkingAddress')
    ..aOM<Collaboration>(15, _omitFieldNames ? '' : 'collaboration',
        subBuilder: Collaboration.create)
    ..aE<HostLinkIssue>(16, _omitFieldNames ? '' : 'linkIssue',
        enumValues: HostLinkIssue.values)
    ..aOB(17, _omitFieldNames ? '' : 'supportsLinkRetry')
    ..aOB(285, _omitFieldNames ? '' : 'supportsManagerRetirement')
    ..aOB(286, _omitFieldNames ? '' : 'requiresManualPairing')
    ..aOS(287, _omitFieldNames ? '' : 'retiredManagerId')
    ..aOB(288, _omitFieldNames ? '' : 'supportsManagerRecovery')
    ..aOS(289, _omitFieldNames ? '' : 'recoveryManagerId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  HostDirectory clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  HostDirectory copyWith(void Function(HostDirectory) updates) =>
      super.copyWith((message) => updates(message as HostDirectory))
          as HostDirectory;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static HostDirectory create() => HostDirectory._();
  @$core.override
  HostDirectory createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static HostDirectory getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<HostDirectory>(create);
  static HostDirectory? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get hostId => $_getSZ(0);
  @$pb.TagNumber(1)
  set hostId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasHostId() => $_has(0);
  @$pb.TagNumber(1)
  void clearHostId() => $_clearField(1);

  @$pb.TagNumber(2)
  HostRole get role => $_getN(1);
  @$pb.TagNumber(2)
  set role(HostRole value) => $_setField(2, value);
  @$pb.TagNumber(2)
  $core.bool hasRole() => $_has(1);
  @$pb.TagNumber(2)
  void clearRole() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get spaceId => $_getSZ(2);
  @$pb.TagNumber(3)
  set spaceId($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasSpaceId() => $_has(2);
  @$pb.TagNumber(3)
  void clearSpaceId() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get managerId => $_getSZ(3);
  @$pb.TagNumber(4)
  set managerId($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasManagerId() => $_has(3);
  @$pb.TagNumber(4)
  void clearManagerId() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.int get trustVersion => $_getIZ(4);
  @$pb.TagNumber(5)
  set trustVersion($core.int value) => $_setUnsignedInt32(4, value);
  @$pb.TagNumber(5)
  $core.bool hasTrustVersion() => $_has(4);
  @$pb.TagNumber(5)
  void clearTrustVersion() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get change => $_getSZ(5);
  @$pb.TagNumber(6)
  set change($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasChange() => $_has(5);
  @$pb.TagNumber(6)
  void clearChange() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.bool get paused => $_getBF(6);
  @$pb.TagNumber(7)
  set paused($core.bool value) => $_setBool(6, value);
  @$pb.TagNumber(7)
  $core.bool hasPaused() => $_has(6);
  @$pb.TagNumber(7)
  void clearPaused() => $_clearField(7);

  @$pb.TagNumber(8)
  $pb.PbList<LinkedHost> get peers => $_getList(7);

  @$pb.TagNumber(9)
  $core.String get invitation => $_getSZ(8);
  @$pb.TagNumber(9)
  set invitation($core.String value) => $_setString(8, value);
  @$pb.TagNumber(9)
  $core.bool hasInvitation() => $_has(8);
  @$pb.TagNumber(9)
  void clearInvitation() => $_clearField(9);

  @$pb.TagNumber(10)
  $core.int get secondsLeft => $_getIZ(9);
  @$pb.TagNumber(10)
  set secondsLeft($core.int value) => $_setUnsignedInt32(9, value);
  @$pb.TagNumber(10)
  $core.bool hasSecondsLeft() => $_has(9);
  @$pb.TagNumber(10)
  void clearSecondsLeft() => $_clearField(10);

  @$pb.TagNumber(11)
  LinkedHost get pending => $_getN(10);
  @$pb.TagNumber(11)
  set pending(LinkedHost value) => $_setField(11, value);
  @$pb.TagNumber(11)
  $core.bool hasPending() => $_has(10);
  @$pb.TagNumber(11)
  void clearPending() => $_clearField(11);
  @$pb.TagNumber(11)
  LinkedHost ensurePending() => $_ensure(10);

  @$pb.TagNumber(12)
  $core.String get notice => $_getSZ(11);
  @$pb.TagNumber(12)
  set notice($core.String value) => $_setString(11, value);
  @$pb.TagNumber(12)
  $core.bool hasNotice() => $_has(11);
  @$pb.TagNumber(12)
  void clearNotice() => $_clearField(12);

  @$pb.TagNumber(13)
  $core.String get managerAddress => $_getSZ(12);
  @$pb.TagNumber(13)
  set managerAddress($core.String value) => $_setString(12, value);
  @$pb.TagNumber(13)
  $core.bool hasManagerAddress() => $_has(12);
  @$pb.TagNumber(13)
  void clearManagerAddress() => $_clearField(13);

  @$pb.TagNumber(14)
  $core.String get checkingAddress => $_getSZ(13);
  @$pb.TagNumber(14)
  set checkingAddress($core.String value) => $_setString(13, value);
  @$pb.TagNumber(14)
  $core.bool hasCheckingAddress() => $_has(13);
  @$pb.TagNumber(14)
  void clearCheckingAddress() => $_clearField(14);

  @$pb.TagNumber(15)
  Collaboration get collaboration => $_getN(14);
  @$pb.TagNumber(15)
  set collaboration(Collaboration value) => $_setField(15, value);
  @$pb.TagNumber(15)
  $core.bool hasCollaboration() => $_has(14);
  @$pb.TagNumber(15)
  void clearCollaboration() => $_clearField(15);
  @$pb.TagNumber(15)
  Collaboration ensureCollaboration() => $_ensure(14);

  @$pb.TagNumber(16)
  HostLinkIssue get linkIssue => $_getN(15);
  @$pb.TagNumber(16)
  set linkIssue(HostLinkIssue value) => $_setField(16, value);
  @$pb.TagNumber(16)
  $core.bool hasLinkIssue() => $_has(15);
  @$pb.TagNumber(16)
  void clearLinkIssue() => $_clearField(16);

  @$pb.TagNumber(17)
  $core.bool get supportsLinkRetry => $_getBF(16);
  @$pb.TagNumber(17)
  set supportsLinkRetry($core.bool value) => $_setBool(16, value);
  @$pb.TagNumber(17)
  $core.bool hasSupportsLinkRetry() => $_has(16);
  @$pb.TagNumber(17)
  void clearSupportsLinkRetry() => $_clearField(17);

  @$pb.TagNumber(285)
  $core.bool get supportsManagerRetirement => $_getBF(17);
  @$pb.TagNumber(285)
  set supportsManagerRetirement($core.bool value) => $_setBool(17, value);
  @$pb.TagNumber(285)
  $core.bool hasSupportsManagerRetirement() => $_has(17);
  @$pb.TagNumber(285)
  void clearSupportsManagerRetirement() => $_clearField(285);

  @$pb.TagNumber(286)
  $core.bool get requiresManualPairing => $_getBF(18);
  @$pb.TagNumber(286)
  set requiresManualPairing($core.bool value) => $_setBool(18, value);
  @$pb.TagNumber(286)
  $core.bool hasRequiresManualPairing() => $_has(18);
  @$pb.TagNumber(286)
  void clearRequiresManualPairing() => $_clearField(286);

  @$pb.TagNumber(287)
  $core.String get retiredManagerId => $_getSZ(19);
  @$pb.TagNumber(287)
  set retiredManagerId($core.String value) => $_setString(19, value);
  @$pb.TagNumber(287)
  $core.bool hasRetiredManagerId() => $_has(19);
  @$pb.TagNumber(287)
  void clearRetiredManagerId() => $_clearField(287);

  @$pb.TagNumber(288)
  $core.bool get supportsManagerRecovery => $_getBF(20);
  @$pb.TagNumber(288)
  set supportsManagerRecovery($core.bool value) => $_setBool(20, value);
  @$pb.TagNumber(288)
  $core.bool hasSupportsManagerRecovery() => $_has(20);
  @$pb.TagNumber(288)
  void clearSupportsManagerRecovery() => $_clearField(288);

  @$pb.TagNumber(289)
  $core.String get recoveryManagerId => $_getSZ(21);
  @$pb.TagNumber(289)
  set recoveryManagerId($core.String value) => $_setString(21, value);
  @$pb.TagNumber(289)
  $core.bool hasRecoveryManagerId() => $_has(21);
  @$pb.TagNumber(289)
  void clearRecoveryManagerId() => $_clearField(289);
}

class CollaborationControl extends $pb.GeneratedMessage {
  factory CollaborationControl({
    CollaborationAction? action,
    $core.String? slot,
    $core.String? origin,
    $core.String? target,
    $core.String? text,
    $core.String? id,
    $core.int? revision,
  }) {
    final result = create();
    if (action != null) result.action = action;
    if (slot != null) result.slot = slot;
    if (origin != null) result.origin = origin;
    if (target != null) result.target = target;
    if (text != null) result.text = text;
    if (id != null) result.id = id;
    if (revision != null) result.revision = revision;
    return result;
  }

  CollaborationControl._();

  factory CollaborationControl.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory CollaborationControl.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'CollaborationControl',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aE<CollaborationAction>(1, _omitFieldNames ? '' : 'action',
        enumValues: CollaborationAction.values)
    ..aOS(2, _omitFieldNames ? '' : 'slot')
    ..aOS(3, _omitFieldNames ? '' : 'origin')
    ..aOS(4, _omitFieldNames ? '' : 'target')
    ..aOS(5, _omitFieldNames ? '' : 'text')
    ..aOS(6, _omitFieldNames ? '' : 'id')
    ..aI(7, _omitFieldNames ? '' : 'revision', fieldType: $pb.PbFieldType.OU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CollaborationControl clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CollaborationControl copyWith(void Function(CollaborationControl) updates) =>
      super.copyWith((message) => updates(message as CollaborationControl))
          as CollaborationControl;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static CollaborationControl create() => CollaborationControl._();
  @$core.override
  CollaborationControl createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static CollaborationControl getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<CollaborationControl>(create);
  static CollaborationControl? _defaultInstance;

  @$pb.TagNumber(1)
  CollaborationAction get action => $_getN(0);
  @$pb.TagNumber(1)
  set action(CollaborationAction value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasAction() => $_has(0);
  @$pb.TagNumber(1)
  void clearAction() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get slot => $_getSZ(1);
  @$pb.TagNumber(2)
  set slot($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasSlot() => $_has(1);
  @$pb.TagNumber(2)
  void clearSlot() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get origin => $_getSZ(2);
  @$pb.TagNumber(3)
  set origin($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasOrigin() => $_has(2);
  @$pb.TagNumber(3)
  void clearOrigin() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get target => $_getSZ(3);
  @$pb.TagNumber(4)
  set target($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasTarget() => $_has(3);
  @$pb.TagNumber(4)
  void clearTarget() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get text => $_getSZ(4);
  @$pb.TagNumber(5)
  set text($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasText() => $_has(4);
  @$pb.TagNumber(5)
  void clearText() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get id => $_getSZ(5);
  @$pb.TagNumber(6)
  set id($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasId() => $_has(5);
  @$pb.TagNumber(6)
  void clearId() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.int get revision => $_getIZ(6);
  @$pb.TagNumber(7)
  set revision($core.int value) => $_setUnsignedInt32(6, value);
  @$pb.TagNumber(7)
  $core.bool hasRevision() => $_has(6);
  @$pb.TagNumber(7)
  void clearRevision() => $_clearField(7);
}

class AgentCard extends $pb.GeneratedMessage {
  factory AgentCard({
    $core.String? address,
    $core.String? hostId,
    $core.String? name,
    $core.int? avatar,
    $core.String? slot,
    $core.String? group,
  }) {
    final result = create();
    if (address != null) result.address = address;
    if (hostId != null) result.hostId = hostId;
    if (name != null) result.name = name;
    if (avatar != null) result.avatar = avatar;
    if (slot != null) result.slot = slot;
    if (group != null) result.group = group;
    return result;
  }

  AgentCard._();

  factory AgentCard.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory AgentCard.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'AgentCard',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'address')
    ..aOS(2, _omitFieldNames ? '' : 'hostId')
    ..aOS(3, _omitFieldNames ? '' : 'name')
    ..aI(4, _omitFieldNames ? '' : 'avatar', fieldType: $pb.PbFieldType.OU3)
    ..aOS(5, _omitFieldNames ? '' : 'slot')
    ..aOS(6, _omitFieldNames ? '' : 'group')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  AgentCard clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  AgentCard copyWith(void Function(AgentCard) updates) =>
      super.copyWith((message) => updates(message as AgentCard)) as AgentCard;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static AgentCard create() => AgentCard._();
  @$core.override
  AgentCard createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static AgentCard getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<AgentCard>(create);
  static AgentCard? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get address => $_getSZ(0);
  @$pb.TagNumber(1)
  set address($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasAddress() => $_has(0);
  @$pb.TagNumber(1)
  void clearAddress() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get hostId => $_getSZ(1);
  @$pb.TagNumber(2)
  set hostId($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasHostId() => $_has(1);
  @$pb.TagNumber(2)
  void clearHostId() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get name => $_getSZ(2);
  @$pb.TagNumber(3)
  set name($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasName() => $_has(2);
  @$pb.TagNumber(3)
  void clearName() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.int get avatar => $_getIZ(3);
  @$pb.TagNumber(4)
  set avatar($core.int value) => $_setUnsignedInt32(3, value);
  @$pb.TagNumber(4)
  $core.bool hasAvatar() => $_has(3);
  @$pb.TagNumber(4)
  void clearAvatar() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get slot => $_getSZ(4);
  @$pb.TagNumber(5)
  set slot($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasSlot() => $_has(4);
  @$pb.TagNumber(5)
  void clearSlot() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get group => $_getSZ(5);
  @$pb.TagNumber(6)
  set group($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasGroup() => $_has(5);
  @$pb.TagNumber(6)
  void clearGroup() => $_clearField(6);
}

class Delivery extends $pb.GeneratedMessage {
  factory Delivery({
    $core.String? id,
    $core.int? revision,
    $core.bool? outgoing,
    $core.bool? work,
    DeliveryPhase? phase,
    $core.String? peerId,
    $core.String? peerName,
    $core.String? localAgent,
    $core.String? peerAgent,
    $core.int? createdAt,
    $core.int? expiresAt,
    $core.String? preview,
    $core.bool? reachable,
    $core.String? localAddress,
    $core.String? peerAddress,
  }) {
    final result = create();
    if (id != null) result.id = id;
    if (revision != null) result.revision = revision;
    if (outgoing != null) result.outgoing = outgoing;
    if (work != null) result.work = work;
    if (phase != null) result.phase = phase;
    if (peerId != null) result.peerId = peerId;
    if (peerName != null) result.peerName = peerName;
    if (localAgent != null) result.localAgent = localAgent;
    if (peerAgent != null) result.peerAgent = peerAgent;
    if (createdAt != null) result.createdAt = createdAt;
    if (expiresAt != null) result.expiresAt = expiresAt;
    if (preview != null) result.preview = preview;
    if (reachable != null) result.reachable = reachable;
    if (localAddress != null) result.localAddress = localAddress;
    if (peerAddress != null) result.peerAddress = peerAddress;
    return result;
  }

  Delivery._();

  factory Delivery.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory Delivery.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Delivery',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'id')
    ..aI(2, _omitFieldNames ? '' : 'revision', fieldType: $pb.PbFieldType.OU3)
    ..aOB(3, _omitFieldNames ? '' : 'outgoing')
    ..aOB(4, _omitFieldNames ? '' : 'work')
    ..aE<DeliveryPhase>(5, _omitFieldNames ? '' : 'phase',
        enumValues: DeliveryPhase.values)
    ..aOS(6, _omitFieldNames ? '' : 'peerId')
    ..aOS(7, _omitFieldNames ? '' : 'peerName')
    ..aOS(8, _omitFieldNames ? '' : 'localAgent')
    ..aOS(9, _omitFieldNames ? '' : 'peerAgent')
    ..aI(10, _omitFieldNames ? '' : 'createdAt', fieldType: $pb.PbFieldType.OU3)
    ..aI(11, _omitFieldNames ? '' : 'expiresAt', fieldType: $pb.PbFieldType.OU3)
    ..aOS(12, _omitFieldNames ? '' : 'preview')
    ..aOB(13, _omitFieldNames ? '' : 'reachable')
    ..aOS(14, _omitFieldNames ? '' : 'localAddress')
    ..aOS(15, _omitFieldNames ? '' : 'peerAddress')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Delivery clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Delivery copyWith(void Function(Delivery) updates) =>
      super.copyWith((message) => updates(message as Delivery)) as Delivery;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Delivery create() => Delivery._();
  @$core.override
  Delivery createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static Delivery getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Delivery>(create);
  static Delivery? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get id => $_getSZ(0);
  @$pb.TagNumber(1)
  set id($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasId() => $_has(0);
  @$pb.TagNumber(1)
  void clearId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.int get revision => $_getIZ(1);
  @$pb.TagNumber(2)
  set revision($core.int value) => $_setUnsignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasRevision() => $_has(1);
  @$pb.TagNumber(2)
  void clearRevision() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.bool get outgoing => $_getBF(2);
  @$pb.TagNumber(3)
  set outgoing($core.bool value) => $_setBool(2, value);
  @$pb.TagNumber(3)
  $core.bool hasOutgoing() => $_has(2);
  @$pb.TagNumber(3)
  void clearOutgoing() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.bool get work => $_getBF(3);
  @$pb.TagNumber(4)
  set work($core.bool value) => $_setBool(3, value);
  @$pb.TagNumber(4)
  $core.bool hasWork() => $_has(3);
  @$pb.TagNumber(4)
  void clearWork() => $_clearField(4);

  @$pb.TagNumber(5)
  DeliveryPhase get phase => $_getN(4);
  @$pb.TagNumber(5)
  set phase(DeliveryPhase value) => $_setField(5, value);
  @$pb.TagNumber(5)
  $core.bool hasPhase() => $_has(4);
  @$pb.TagNumber(5)
  void clearPhase() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get peerId => $_getSZ(5);
  @$pb.TagNumber(6)
  set peerId($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasPeerId() => $_has(5);
  @$pb.TagNumber(6)
  void clearPeerId() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.String get peerName => $_getSZ(6);
  @$pb.TagNumber(7)
  set peerName($core.String value) => $_setString(6, value);
  @$pb.TagNumber(7)
  $core.bool hasPeerName() => $_has(6);
  @$pb.TagNumber(7)
  void clearPeerName() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.String get localAgent => $_getSZ(7);
  @$pb.TagNumber(8)
  set localAgent($core.String value) => $_setString(7, value);
  @$pb.TagNumber(8)
  $core.bool hasLocalAgent() => $_has(7);
  @$pb.TagNumber(8)
  void clearLocalAgent() => $_clearField(8);

  @$pb.TagNumber(9)
  $core.String get peerAgent => $_getSZ(8);
  @$pb.TagNumber(9)
  set peerAgent($core.String value) => $_setString(8, value);
  @$pb.TagNumber(9)
  $core.bool hasPeerAgent() => $_has(8);
  @$pb.TagNumber(9)
  void clearPeerAgent() => $_clearField(9);

  @$pb.TagNumber(10)
  $core.int get createdAt => $_getIZ(9);
  @$pb.TagNumber(10)
  set createdAt($core.int value) => $_setUnsignedInt32(9, value);
  @$pb.TagNumber(10)
  $core.bool hasCreatedAt() => $_has(9);
  @$pb.TagNumber(10)
  void clearCreatedAt() => $_clearField(10);

  @$pb.TagNumber(11)
  $core.int get expiresAt => $_getIZ(10);
  @$pb.TagNumber(11)
  set expiresAt($core.int value) => $_setUnsignedInt32(10, value);
  @$pb.TagNumber(11)
  $core.bool hasExpiresAt() => $_has(10);
  @$pb.TagNumber(11)
  void clearExpiresAt() => $_clearField(11);

  @$pb.TagNumber(12)
  $core.String get preview => $_getSZ(11);
  @$pb.TagNumber(12)
  set preview($core.String value) => $_setString(11, value);
  @$pb.TagNumber(12)
  $core.bool hasPreview() => $_has(11);
  @$pb.TagNumber(12)
  void clearPreview() => $_clearField(12);

  @$pb.TagNumber(13)
  $core.bool get reachable => $_getBF(12);
  @$pb.TagNumber(13)
  set reachable($core.bool value) => $_setBool(12, value);
  @$pb.TagNumber(13)
  $core.bool hasReachable() => $_has(12);
  @$pb.TagNumber(13)
  void clearReachable() => $_clearField(13);

  @$pb.TagNumber(14)
  $core.String get localAddress => $_getSZ(13);
  @$pb.TagNumber(14)
  set localAddress($core.String value) => $_setString(13, value);
  @$pb.TagNumber(14)
  $core.bool hasLocalAddress() => $_has(13);
  @$pb.TagNumber(14)
  void clearLocalAddress() => $_clearField(14);

  @$pb.TagNumber(15)
  $core.String get peerAddress => $_getSZ(14);
  @$pb.TagNumber(15)
  set peerAddress($core.String value) => $_setString(14, value);
  @$pb.TagNumber(15)
  $core.bool hasPeerAddress() => $_has(14);
  @$pb.TagNumber(15)
  void clearPeerAddress() => $_clearField(15);
}

class DeliveryDetail extends $pb.GeneratedMessage {
  factory DeliveryDetail({
    Delivery? delivery,
    $core.String? text,
    $core.String? result,
  }) {
    final result$ = create();
    if (delivery != null) result$.delivery = delivery;
    if (text != null) result$.text = text;
    if (result != null) result$.result = result;
    return result$;
  }

  DeliveryDetail._();

  factory DeliveryDetail.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory DeliveryDetail.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'DeliveryDetail',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOM<Delivery>(1, _omitFieldNames ? '' : 'delivery',
        subBuilder: Delivery.create)
    ..aOS(2, _omitFieldNames ? '' : 'text')
    ..aOS(3, _omitFieldNames ? '' : 'result')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  DeliveryDetail clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  DeliveryDetail copyWith(void Function(DeliveryDetail) updates) =>
      super.copyWith((message) => updates(message as DeliveryDetail))
          as DeliveryDetail;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static DeliveryDetail create() => DeliveryDetail._();
  @$core.override
  DeliveryDetail createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static DeliveryDetail getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<DeliveryDetail>(create);
  static DeliveryDetail? _defaultInstance;

  @$pb.TagNumber(1)
  Delivery get delivery => $_getN(0);
  @$pb.TagNumber(1)
  set delivery(Delivery value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasDelivery() => $_has(0);
  @$pb.TagNumber(1)
  void clearDelivery() => $_clearField(1);
  @$pb.TagNumber(1)
  Delivery ensureDelivery() => $_ensure(0);

  @$pb.TagNumber(2)
  $core.String get text => $_getSZ(1);
  @$pb.TagNumber(2)
  set text($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasText() => $_has(1);
  @$pb.TagNumber(2)
  void clearText() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get result => $_getSZ(2);
  @$pb.TagNumber(3)
  set result($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasResult() => $_has(2);
  @$pb.TagNumber(3)
  void clearResult() => $_clearField(3);
}

class Collaboration extends $pb.GeneratedMessage {
  factory Collaboration({
    $core.Iterable<AgentCard>? local,
    $core.Iterable<AgentCard>? peers,
    $core.Iterable<Delivery>? entries,
    DeliveryDetail? detail,
    $core.String? notice,
    $core.bool? connected,
    $core.String? activeId,
  }) {
    final result = create();
    if (local != null) result.local.addAll(local);
    if (peers != null) result.peers.addAll(peers);
    if (entries != null) result.entries.addAll(entries);
    if (detail != null) result.detail = detail;
    if (notice != null) result.notice = notice;
    if (connected != null) result.connected = connected;
    if (activeId != null) result.activeId = activeId;
    return result;
  }

  Collaboration._();

  factory Collaboration.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory Collaboration.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Collaboration',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..pPM<AgentCard>(1, _omitFieldNames ? '' : 'local',
        subBuilder: AgentCard.create)
    ..pPM<AgentCard>(2, _omitFieldNames ? '' : 'peers',
        subBuilder: AgentCard.create)
    ..pPM<Delivery>(3, _omitFieldNames ? '' : 'entries',
        subBuilder: Delivery.create)
    ..aOM<DeliveryDetail>(4, _omitFieldNames ? '' : 'detail',
        subBuilder: DeliveryDetail.create)
    ..aOS(5, _omitFieldNames ? '' : 'notice')
    ..aOB(6, _omitFieldNames ? '' : 'connected')
    ..aOS(7, _omitFieldNames ? '' : 'activeId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Collaboration clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Collaboration copyWith(void Function(Collaboration) updates) =>
      super.copyWith((message) => updates(message as Collaboration))
          as Collaboration;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Collaboration create() => Collaboration._();
  @$core.override
  Collaboration createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static Collaboration getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<Collaboration>(create);
  static Collaboration? _defaultInstance;

  @$pb.TagNumber(1)
  $pb.PbList<AgentCard> get local => $_getList(0);

  @$pb.TagNumber(2)
  $pb.PbList<AgentCard> get peers => $_getList(1);

  @$pb.TagNumber(3)
  $pb.PbList<Delivery> get entries => $_getList(2);

  @$pb.TagNumber(4)
  DeliveryDetail get detail => $_getN(3);
  @$pb.TagNumber(4)
  set detail(DeliveryDetail value) => $_setField(4, value);
  @$pb.TagNumber(4)
  $core.bool hasDetail() => $_has(3);
  @$pb.TagNumber(4)
  void clearDetail() => $_clearField(4);
  @$pb.TagNumber(4)
  DeliveryDetail ensureDetail() => $_ensure(3);

  @$pb.TagNumber(5)
  $core.String get notice => $_getSZ(4);
  @$pb.TagNumber(5)
  set notice($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasNotice() => $_has(4);
  @$pb.TagNumber(5)
  void clearNotice() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.bool get connected => $_getBF(5);
  @$pb.TagNumber(6)
  set connected($core.bool value) => $_setBool(5, value);
  @$pb.TagNumber(6)
  $core.bool hasConnected() => $_has(5);
  @$pb.TagNumber(6)
  void clearConnected() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.String get activeId => $_getSZ(6);
  @$pb.TagNumber(7)
  set activeId($core.String value) => $_setString(6, value);
  @$pb.TagNumber(7)
  $core.bool hasActiveId() => $_has(6);
  @$pb.TagNumber(7)
  void clearActiveId() => $_clearField(7);
}

/// Private local identity. Never advertised on the network. This identifier
/// is not an authentication credential or a device pairing key.
class DeviceProfile extends $pb.GeneratedMessage {
  factory DeviceProfile({
    $core.String? id,
    $core.String? name,
    $core.String? platform,
    $core.String? architecture,
    $core.int? revision,
  }) {
    final result = create();
    if (id != null) result.id = id;
    if (name != null) result.name = name;
    if (platform != null) result.platform = platform;
    if (architecture != null) result.architecture = architecture;
    if (revision != null) result.revision = revision;
    return result;
  }

  DeviceProfile._();

  factory DeviceProfile.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory DeviceProfile.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'DeviceProfile',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'id')
    ..aOS(2, _omitFieldNames ? '' : 'name')
    ..aOS(3, _omitFieldNames ? '' : 'platform')
    ..aOS(4, _omitFieldNames ? '' : 'architecture')
    ..aI(5, _omitFieldNames ? '' : 'revision', fieldType: $pb.PbFieldType.OU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  DeviceProfile clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  DeviceProfile copyWith(void Function(DeviceProfile) updates) =>
      super.copyWith((message) => updates(message as DeviceProfile))
          as DeviceProfile;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static DeviceProfile create() => DeviceProfile._();
  @$core.override
  DeviceProfile createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static DeviceProfile getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<DeviceProfile>(create);
  static DeviceProfile? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get id => $_getSZ(0);
  @$pb.TagNumber(1)
  set id($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasId() => $_has(0);
  @$pb.TagNumber(1)
  void clearId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get name => $_getSZ(1);
  @$pb.TagNumber(2)
  set name($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasName() => $_has(1);
  @$pb.TagNumber(2)
  void clearName() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get platform => $_getSZ(2);
  @$pb.TagNumber(3)
  set platform($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasPlatform() => $_has(2);
  @$pb.TagNumber(3)
  void clearPlatform() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get architecture => $_getSZ(3);
  @$pb.TagNumber(4)
  set architecture($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasArchitecture() => $_has(3);
  @$pb.TagNumber(4)
  void clearArchitecture() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.int get revision => $_getIZ(4);
  @$pb.TagNumber(5)
  set revision($core.int value) => $_setUnsignedInt32(4, value);
  @$pb.TagNumber(5)
  $core.bool hasRevision() => $_has(4);
  @$pb.TagNumber(5)
  void clearRevision() => $_clearField(5);
}

/// Untrusted, in-memory visibility only. Never usable as an execution target.
class NearbyDevice extends $pb.GeneratedMessage {
  factory NearbyDevice({
    $core.String? name,
    $core.String? platform,
    $core.String? token,
  }) {
    final result = create();
    if (name != null) result.name = name;
    if (platform != null) result.platform = platform;
    if (token != null) result.token = token;
    return result;
  }

  NearbyDevice._();

  factory NearbyDevice.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory NearbyDevice.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'NearbyDevice',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'name')
    ..aOS(2, _omitFieldNames ? '' : 'platform')
    ..aOS(3, _omitFieldNames ? '' : 'token')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  NearbyDevice clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  NearbyDevice copyWith(void Function(NearbyDevice) updates) =>
      super.copyWith((message) => updates(message as NearbyDevice))
          as NearbyDevice;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static NearbyDevice create() => NearbyDevice._();
  @$core.override
  NearbyDevice createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static NearbyDevice getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<NearbyDevice>(create);
  static NearbyDevice? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get name => $_getSZ(0);
  @$pb.TagNumber(1)
  set name($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasName() => $_has(0);
  @$pb.TagNumber(1)
  void clearName() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get platform => $_getSZ(1);
  @$pb.TagNumber(2)
  set platform($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasPlatform() => $_has(1);
  @$pb.TagNumber(2)
  void clearPlatform() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get token => $_getSZ(2);
  @$pb.TagNumber(3)
  set token($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasToken() => $_has(2);
  @$pb.TagNumber(3)
  void clearToken() => $_clearField(3);
}

class DiscoveryView extends $pb.GeneratedMessage {
  factory DiscoveryView({
    $core.String? activityId,
    $core.int? secondsLeft,
    $core.Iterable<NearbyDevice>? nearby,
  }) {
    final result = create();
    if (activityId != null) result.activityId = activityId;
    if (secondsLeft != null) result.secondsLeft = secondsLeft;
    if (nearby != null) result.nearby.addAll(nearby);
    return result;
  }

  DiscoveryView._();

  factory DiscoveryView.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory DiscoveryView.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'DiscoveryView',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'activityId')
    ..aI(2, _omitFieldNames ? '' : 'secondsLeft',
        fieldType: $pb.PbFieldType.OU3)
    ..pPM<NearbyDevice>(3, _omitFieldNames ? '' : 'nearby',
        subBuilder: NearbyDevice.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  DiscoveryView clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  DiscoveryView copyWith(void Function(DiscoveryView) updates) =>
      super.copyWith((message) => updates(message as DiscoveryView))
          as DiscoveryView;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static DiscoveryView create() => DiscoveryView._();
  @$core.override
  DiscoveryView createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static DiscoveryView getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<DiscoveryView>(create);
  static DiscoveryView? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get activityId => $_getSZ(0);
  @$pb.TagNumber(1)
  set activityId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasActivityId() => $_has(0);
  @$pb.TagNumber(1)
  void clearActivityId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.int get secondsLeft => $_getIZ(1);
  @$pb.TagNumber(2)
  set secondsLeft($core.int value) => $_setUnsignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasSecondsLeft() => $_has(1);
  @$pb.TagNumber(2)
  void clearSecondsLeft() => $_clearField(2);

  @$pb.TagNumber(3)
  $pb.PbList<NearbyDevice> get nearby => $_getList(2);
}

class Member extends $pb.GeneratedMessage {
  factory Member({
    $core.String? name,
    $core.String? instructions,
    $core.int? avatar,
  }) {
    final result = create();
    if (name != null) result.name = name;
    if (instructions != null) result.instructions = instructions;
    if (avatar != null) result.avatar = avatar;
    return result;
  }

  Member._();

  factory Member.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory Member.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Member',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'name')
    ..aOS(2, _omitFieldNames ? '' : 'instructions')
    ..aI(3, _omitFieldNames ? '' : 'avatar', fieldType: $pb.PbFieldType.OU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Member clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Member copyWith(void Function(Member) updates) =>
      super.copyWith((message) => updates(message as Member)) as Member;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Member create() => Member._();
  @$core.override
  Member createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static Member getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Member>(create);
  static Member? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get name => $_getSZ(0);
  @$pb.TagNumber(1)
  set name($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasName() => $_has(0);
  @$pb.TagNumber(1)
  void clearName() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get instructions => $_getSZ(1);
  @$pb.TagNumber(2)
  set instructions($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasInstructions() => $_has(1);
  @$pb.TagNumber(2)
  void clearInstructions() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.int get avatar => $_getIZ(2);
  @$pb.TagNumber(3)
  set avatar($core.int value) => $_setUnsignedInt32(2, value);
  @$pb.TagNumber(3)
  $core.bool hasAvatar() => $_has(2);
  @$pb.TagNumber(3)
  void clearAvatar() => $_clearField(3);
}

/// Each team owns its profiles. Reusing a name does not share memory or grants.
class Team extends $pb.GeneratedMessage {
  factory Team({
    $core.int? id,
    $core.int? revision,
    $core.String? name,
    Member? editor,
    Member? researcher,
    Member? reviewer,
  }) {
    final result = create();
    if (id != null) result.id = id;
    if (revision != null) result.revision = revision;
    if (name != null) result.name = name;
    if (editor != null) result.editor = editor;
    if (researcher != null) result.researcher = researcher;
    if (reviewer != null) result.reviewer = reviewer;
    return result;
  }

  Team._();

  factory Team.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory Team.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Team',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aI(1, _omitFieldNames ? '' : 'id', fieldType: $pb.PbFieldType.OU3)
    ..aI(2, _omitFieldNames ? '' : 'revision', fieldType: $pb.PbFieldType.OU3)
    ..aOS(3, _omitFieldNames ? '' : 'name')
    ..aOM<Member>(4, _omitFieldNames ? '' : 'editor', subBuilder: Member.create)
    ..aOM<Member>(5, _omitFieldNames ? '' : 'researcher',
        subBuilder: Member.create)
    ..aOM<Member>(6, _omitFieldNames ? '' : 'reviewer',
        subBuilder: Member.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Team clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Team copyWith(void Function(Team) updates) =>
      super.copyWith((message) => updates(message as Team)) as Team;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Team create() => Team._();
  @$core.override
  Team createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static Team getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Team>(create);
  static Team? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get id => $_getIZ(0);
  @$pb.TagNumber(1)
  set id($core.int value) => $_setUnsignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasId() => $_has(0);
  @$pb.TagNumber(1)
  void clearId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.int get revision => $_getIZ(1);
  @$pb.TagNumber(2)
  set revision($core.int value) => $_setUnsignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasRevision() => $_has(1);
  @$pb.TagNumber(2)
  void clearRevision() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get name => $_getSZ(2);
  @$pb.TagNumber(3)
  set name($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasName() => $_has(2);
  @$pb.TagNumber(3)
  void clearName() => $_clearField(3);

  @$pb.TagNumber(4)
  Member get editor => $_getN(3);
  @$pb.TagNumber(4)
  set editor(Member value) => $_setField(4, value);
  @$pb.TagNumber(4)
  $core.bool hasEditor() => $_has(3);
  @$pb.TagNumber(4)
  void clearEditor() => $_clearField(4);
  @$pb.TagNumber(4)
  Member ensureEditor() => $_ensure(3);

  @$pb.TagNumber(5)
  Member get researcher => $_getN(4);
  @$pb.TagNumber(5)
  set researcher(Member value) => $_setField(5, value);
  @$pb.TagNumber(5)
  $core.bool hasResearcher() => $_has(4);
  @$pb.TagNumber(5)
  void clearResearcher() => $_clearField(5);
  @$pb.TagNumber(5)
  Member ensureResearcher() => $_ensure(4);

  @$pb.TagNumber(6)
  Member get reviewer => $_getN(5);
  @$pb.TagNumber(6)
  set reviewer(Member value) => $_setField(6, value);
  @$pb.TagNumber(6)
  $core.bool hasReviewer() => $_has(5);
  @$pb.TagNumber(6)
  void clearReviewer() => $_clearField(6);
  @$pb.TagNumber(6)
  Member ensureReviewer() => $_ensure(5);
}

class Citation extends $pb.GeneratedMessage {
  factory Citation({
    $core.int? file,
    $core.int? line,
    $core.String? quote,
  }) {
    final result = create();
    if (file != null) result.file = file;
    if (line != null) result.line = line;
    if (quote != null) result.quote = quote;
    return result;
  }

  Citation._();

  factory Citation.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory Citation.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Citation',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aI(1, _omitFieldNames ? '' : 'file', fieldType: $pb.PbFieldType.OU3)
    ..aI(2, _omitFieldNames ? '' : 'line', fieldType: $pb.PbFieldType.OU3)
    ..aOS(3, _omitFieldNames ? '' : 'quote')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Citation clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Citation copyWith(void Function(Citation) updates) =>
      super.copyWith((message) => updates(message as Citation)) as Citation;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Citation create() => Citation._();
  @$core.override
  Citation createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static Citation getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Citation>(create);
  static Citation? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get file => $_getIZ(0);
  @$pb.TagNumber(1)
  set file($core.int value) => $_setUnsignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasFile() => $_has(0);
  @$pb.TagNumber(1)
  void clearFile() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.int get line => $_getIZ(1);
  @$pb.TagNumber(2)
  set line($core.int value) => $_setUnsignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasLine() => $_has(1);
  @$pb.TagNumber(2)
  void clearLine() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get quote => $_getSZ(2);
  @$pb.TagNumber(3)
  set quote($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasQuote() => $_has(2);
  @$pb.TagNumber(3)
  void clearQuote() => $_clearField(3);
}

class Turn extends $pb.GeneratedMessage {
  factory Turn({
    Step? step,
    $core.String? text,
    $core.Iterable<Citation>? citations,
    $core.int? inputTokens,
    $core.int? outputTokens,
  }) {
    final result = create();
    if (step != null) result.step = step;
    if (text != null) result.text = text;
    if (citations != null) result.citations.addAll(citations);
    if (inputTokens != null) result.inputTokens = inputTokens;
    if (outputTokens != null) result.outputTokens = outputTokens;
    return result;
  }

  Turn._();

  factory Turn.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory Turn.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Turn',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aE<Step>(1, _omitFieldNames ? '' : 'step', enumValues: Step.values)
    ..aOS(2, _omitFieldNames ? '' : 'text')
    ..pPM<Citation>(3, _omitFieldNames ? '' : 'citations',
        subBuilder: Citation.create)
    ..aI(4, _omitFieldNames ? '' : 'inputTokens',
        fieldType: $pb.PbFieldType.OU3)
    ..aI(5, _omitFieldNames ? '' : 'outputTokens',
        fieldType: $pb.PbFieldType.OU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Turn clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Turn copyWith(void Function(Turn) updates) =>
      super.copyWith((message) => updates(message as Turn)) as Turn;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Turn create() => Turn._();
  @$core.override
  Turn createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static Turn getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Turn>(create);
  static Turn? _defaultInstance;

  @$pb.TagNumber(1)
  Step get step => $_getN(0);
  @$pb.TagNumber(1)
  set step(Step value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasStep() => $_has(0);
  @$pb.TagNumber(1)
  void clearStep() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get text => $_getSZ(1);
  @$pb.TagNumber(2)
  set text($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasText() => $_has(1);
  @$pb.TagNumber(2)
  void clearText() => $_clearField(2);

  @$pb.TagNumber(3)
  $pb.PbList<Citation> get citations => $_getList(2);

  @$pb.TagNumber(4)
  $core.int get inputTokens => $_getIZ(3);
  @$pb.TagNumber(4)
  set inputTokens($core.int value) => $_setUnsignedInt32(3, value);
  @$pb.TagNumber(4)
  $core.bool hasInputTokens() => $_has(3);
  @$pb.TagNumber(4)
  void clearInputTokens() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.int get outputTokens => $_getIZ(4);
  @$pb.TagNumber(5)
  set outputTokens($core.int value) => $_setUnsignedInt32(4, value);
  @$pb.TagNumber(5)
  $core.bool hasOutputTokens() => $_has(4);
  @$pb.TagNumber(5)
  void clearOutputTokens() => $_clearField(5);
}

class TaskRow extends $pb.GeneratedMessage {
  factory TaskRow({
    $core.int? id,
    $core.String? goal,
    Stage? stage,
    $core.int? revision,
    $core.int? created,
    $core.String? memberName,
    $core.int? teamId,
    $core.String? teamName,
    $core.int? sessionId,
  }) {
    final result = create();
    if (id != null) result.id = id;
    if (goal != null) result.goal = goal;
    if (stage != null) result.stage = stage;
    if (revision != null) result.revision = revision;
    if (created != null) result.created = created;
    if (memberName != null) result.memberName = memberName;
    if (teamId != null) result.teamId = teamId;
    if (teamName != null) result.teamName = teamName;
    if (sessionId != null) result.sessionId = sessionId;
    return result;
  }

  TaskRow._();

  factory TaskRow.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory TaskRow.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'TaskRow',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aI(1, _omitFieldNames ? '' : 'id', fieldType: $pb.PbFieldType.OU3)
    ..aOS(2, _omitFieldNames ? '' : 'goal')
    ..aE<Stage>(3, _omitFieldNames ? '' : 'stage', enumValues: Stage.values)
    ..aI(4, _omitFieldNames ? '' : 'revision', fieldType: $pb.PbFieldType.OU3)
    ..aI(5, _omitFieldNames ? '' : 'created', fieldType: $pb.PbFieldType.OU3)
    ..aOS(6, _omitFieldNames ? '' : 'memberName')
    ..aI(7, _omitFieldNames ? '' : 'teamId', fieldType: $pb.PbFieldType.OU3)
    ..aOS(8, _omitFieldNames ? '' : 'teamName')
    ..aI(9, _omitFieldNames ? '' : 'sessionId', fieldType: $pb.PbFieldType.OU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  TaskRow clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  TaskRow copyWith(void Function(TaskRow) updates) =>
      super.copyWith((message) => updates(message as TaskRow)) as TaskRow;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static TaskRow create() => TaskRow._();
  @$core.override
  TaskRow createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static TaskRow getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<TaskRow>(create);
  static TaskRow? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get id => $_getIZ(0);
  @$pb.TagNumber(1)
  set id($core.int value) => $_setUnsignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasId() => $_has(0);
  @$pb.TagNumber(1)
  void clearId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get goal => $_getSZ(1);
  @$pb.TagNumber(2)
  set goal($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasGoal() => $_has(1);
  @$pb.TagNumber(2)
  void clearGoal() => $_clearField(2);

  @$pb.TagNumber(3)
  Stage get stage => $_getN(2);
  @$pb.TagNumber(3)
  set stage(Stage value) => $_setField(3, value);
  @$pb.TagNumber(3)
  $core.bool hasStage() => $_has(2);
  @$pb.TagNumber(3)
  void clearStage() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.int get revision => $_getIZ(3);
  @$pb.TagNumber(4)
  set revision($core.int value) => $_setUnsignedInt32(3, value);
  @$pb.TagNumber(4)
  $core.bool hasRevision() => $_has(3);
  @$pb.TagNumber(4)
  void clearRevision() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.int get created => $_getIZ(4);
  @$pb.TagNumber(5)
  set created($core.int value) => $_setUnsignedInt32(4, value);
  @$pb.TagNumber(5)
  $core.bool hasCreated() => $_has(4);
  @$pb.TagNumber(5)
  void clearCreated() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get memberName => $_getSZ(5);
  @$pb.TagNumber(6)
  set memberName($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasMemberName() => $_has(5);
  @$pb.TagNumber(6)
  void clearMemberName() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.int get teamId => $_getIZ(6);
  @$pb.TagNumber(7)
  set teamId($core.int value) => $_setUnsignedInt32(6, value);
  @$pb.TagNumber(7)
  $core.bool hasTeamId() => $_has(6);
  @$pb.TagNumber(7)
  void clearTeamId() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.String get teamName => $_getSZ(7);
  @$pb.TagNumber(8)
  set teamName($core.String value) => $_setString(7, value);
  @$pb.TagNumber(8)
  $core.bool hasTeamName() => $_has(7);
  @$pb.TagNumber(8)
  void clearTeamName() => $_clearField(8);

  @$pb.TagNumber(9)
  $core.int get sessionId => $_getIZ(8);
  @$pb.TagNumber(9)
  set sessionId($core.int value) => $_setUnsignedInt32(8, value);
  @$pb.TagNumber(9)
  $core.bool hasSessionId() => $_has(8);
  @$pb.TagNumber(9)
  void clearSessionId() => $_clearField(9);
}

class Source extends $pb.GeneratedMessage {
  factory Source({
    $core.String? path,
    $core.int? bytes,
  }) {
    final result = create();
    if (path != null) result.path = path;
    if (bytes != null) result.bytes = bytes;
    return result;
  }

  Source._();

  factory Source.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory Source.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Source',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'path')
    ..aI(2, _omitFieldNames ? '' : 'bytes', fieldType: $pb.PbFieldType.OU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Source clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Source copyWith(void Function(Source) updates) =>
      super.copyWith((message) => updates(message as Source)) as Source;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Source create() => Source._();
  @$core.override
  Source createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static Source getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Source>(create);
  static Source? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get path => $_getSZ(0);
  @$pb.TagNumber(1)
  set path($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasPath() => $_has(0);
  @$pb.TagNumber(1)
  void clearPath() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.int get bytes => $_getIZ(1);
  @$pb.TagNumber(2)
  set bytes($core.int value) => $_setUnsignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasBytes() => $_has(1);
  @$pb.TagNumber(2)
  void clearBytes() => $_clearField(2);
}

class Draft extends $pb.GeneratedMessage {
  factory Draft({
    $core.int? version,
    $core.String? text,
    $core.String? instruction,
    $core.int? inputTokens,
    $core.int? outputTokens,
    $core.int? created,
    $core.Iterable<Turn>? turns,
  }) {
    final result = create();
    if (version != null) result.version = version;
    if (text != null) result.text = text;
    if (instruction != null) result.instruction = instruction;
    if (inputTokens != null) result.inputTokens = inputTokens;
    if (outputTokens != null) result.outputTokens = outputTokens;
    if (created != null) result.created = created;
    if (turns != null) result.turns.addAll(turns);
    return result;
  }

  Draft._();

  factory Draft.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory Draft.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Draft',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aI(1, _omitFieldNames ? '' : 'version', fieldType: $pb.PbFieldType.OU3)
    ..aOS(2, _omitFieldNames ? '' : 'text')
    ..aOS(3, _omitFieldNames ? '' : 'instruction')
    ..aI(4, _omitFieldNames ? '' : 'inputTokens',
        fieldType: $pb.PbFieldType.OU3)
    ..aI(5, _omitFieldNames ? '' : 'outputTokens',
        fieldType: $pb.PbFieldType.OU3)
    ..aI(6, _omitFieldNames ? '' : 'created', fieldType: $pb.PbFieldType.OU3)
    ..pPM<Turn>(7, _omitFieldNames ? '' : 'turns', subBuilder: Turn.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Draft clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Draft copyWith(void Function(Draft) updates) =>
      super.copyWith((message) => updates(message as Draft)) as Draft;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Draft create() => Draft._();
  @$core.override
  Draft createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static Draft getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Draft>(create);
  static Draft? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get version => $_getIZ(0);
  @$pb.TagNumber(1)
  set version($core.int value) => $_setUnsignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasVersion() => $_has(0);
  @$pb.TagNumber(1)
  void clearVersion() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get text => $_getSZ(1);
  @$pb.TagNumber(2)
  set text($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasText() => $_has(1);
  @$pb.TagNumber(2)
  void clearText() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get instruction => $_getSZ(2);
  @$pb.TagNumber(3)
  set instruction($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasInstruction() => $_has(2);
  @$pb.TagNumber(3)
  void clearInstruction() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.int get inputTokens => $_getIZ(3);
  @$pb.TagNumber(4)
  set inputTokens($core.int value) => $_setUnsignedInt32(3, value);
  @$pb.TagNumber(4)
  $core.bool hasInputTokens() => $_has(3);
  @$pb.TagNumber(4)
  void clearInputTokens() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.int get outputTokens => $_getIZ(4);
  @$pb.TagNumber(5)
  set outputTokens($core.int value) => $_setUnsignedInt32(4, value);
  @$pb.TagNumber(5)
  $core.bool hasOutputTokens() => $_has(4);
  @$pb.TagNumber(5)
  void clearOutputTokens() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.int get created => $_getIZ(5);
  @$pb.TagNumber(6)
  set created($core.int value) => $_setUnsignedInt32(5, value);
  @$pb.TagNumber(6)
  $core.bool hasCreated() => $_has(5);
  @$pb.TagNumber(6)
  void clearCreated() => $_clearField(6);

  @$pb.TagNumber(7)
  $pb.PbList<Turn> get turns => $_getList(6);
}

class Interaction extends $pb.GeneratedMessage {
  factory Interaction({
    $0.UiSurface? surface,
    $0.UiEvent? response,
    $core.int? inputTokens,
    $core.int? outputTokens,
  }) {
    final result = create();
    if (surface != null) result.surface = surface;
    if (response != null) result.response = response;
    if (inputTokens != null) result.inputTokens = inputTokens;
    if (outputTokens != null) result.outputTokens = outputTokens;
    return result;
  }

  Interaction._();

  factory Interaction.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory Interaction.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Interaction',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOM<$0.UiSurface>(1, _omitFieldNames ? '' : 'surface',
        subBuilder: $0.UiSurface.create)
    ..aOM<$0.UiEvent>(2, _omitFieldNames ? '' : 'response',
        subBuilder: $0.UiEvent.create)
    ..aI(3, _omitFieldNames ? '' : 'inputTokens',
        fieldType: $pb.PbFieldType.OU3)
    ..aI(4, _omitFieldNames ? '' : 'outputTokens',
        fieldType: $pb.PbFieldType.OU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Interaction clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Interaction copyWith(void Function(Interaction) updates) =>
      super.copyWith((message) => updates(message as Interaction))
          as Interaction;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Interaction create() => Interaction._();
  @$core.override
  Interaction createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static Interaction getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<Interaction>(create);
  static Interaction? _defaultInstance;

  @$pb.TagNumber(1)
  $0.UiSurface get surface => $_getN(0);
  @$pb.TagNumber(1)
  set surface($0.UiSurface value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasSurface() => $_has(0);
  @$pb.TagNumber(1)
  void clearSurface() => $_clearField(1);
  @$pb.TagNumber(1)
  $0.UiSurface ensureSurface() => $_ensure(0);

  @$pb.TagNumber(2)
  $0.UiEvent get response => $_getN(1);
  @$pb.TagNumber(2)
  set response($0.UiEvent value) => $_setField(2, value);
  @$pb.TagNumber(2)
  $core.bool hasResponse() => $_has(1);
  @$pb.TagNumber(2)
  void clearResponse() => $_clearField(2);
  @$pb.TagNumber(2)
  $0.UiEvent ensureResponse() => $_ensure(1);

  @$pb.TagNumber(3)
  $core.int get inputTokens => $_getIZ(2);
  @$pb.TagNumber(3)
  set inputTokens($core.int value) => $_setUnsignedInt32(2, value);
  @$pb.TagNumber(3)
  $core.bool hasInputTokens() => $_has(2);
  @$pb.TagNumber(3)
  void clearInputTokens() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.int get outputTokens => $_getIZ(3);
  @$pb.TagNumber(4)
  set outputTokens($core.int value) => $_setUnsignedInt32(3, value);
  @$pb.TagNumber(4)
  $core.bool hasOutputTokens() => $_has(3);
  @$pb.TagNumber(4)
  void clearOutputTokens() => $_clearField(4);
}

class SessionEvent extends $pb.GeneratedMessage {
  factory SessionEvent({
    $core.int? sequence,
    $core.int? taskId,
    $core.int? revision,
    SessionEventKind? kind,
    Step? step,
    $core.int? created,
    $core.int? attempt,
    $core.int? draftVersion,
  }) {
    final result = create();
    if (sequence != null) result.sequence = sequence;
    if (taskId != null) result.taskId = taskId;
    if (revision != null) result.revision = revision;
    if (kind != null) result.kind = kind;
    if (step != null) result.step = step;
    if (created != null) result.created = created;
    if (attempt != null) result.attempt = attempt;
    if (draftVersion != null) result.draftVersion = draftVersion;
    return result;
  }

  SessionEvent._();

  factory SessionEvent.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory SessionEvent.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'SessionEvent',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aI(1, _omitFieldNames ? '' : 'sequence', fieldType: $pb.PbFieldType.OU3)
    ..aI(2, _omitFieldNames ? '' : 'taskId', fieldType: $pb.PbFieldType.OU3)
    ..aI(3, _omitFieldNames ? '' : 'revision', fieldType: $pb.PbFieldType.OU3)
    ..aE<SessionEventKind>(4, _omitFieldNames ? '' : 'kind',
        enumValues: SessionEventKind.values)
    ..aE<Step>(5, _omitFieldNames ? '' : 'step', enumValues: Step.values)
    ..aI(6, _omitFieldNames ? '' : 'created', fieldType: $pb.PbFieldType.OU3)
    ..aI(7, _omitFieldNames ? '' : 'attempt', fieldType: $pb.PbFieldType.OU3)
    ..aI(8, _omitFieldNames ? '' : 'draftVersion',
        fieldType: $pb.PbFieldType.OU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SessionEvent clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SessionEvent copyWith(void Function(SessionEvent) updates) =>
      super.copyWith((message) => updates(message as SessionEvent))
          as SessionEvent;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SessionEvent create() => SessionEvent._();
  @$core.override
  SessionEvent createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static SessionEvent getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<SessionEvent>(create);
  static SessionEvent? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get sequence => $_getIZ(0);
  @$pb.TagNumber(1)
  set sequence($core.int value) => $_setUnsignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasSequence() => $_has(0);
  @$pb.TagNumber(1)
  void clearSequence() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.int get taskId => $_getIZ(1);
  @$pb.TagNumber(2)
  set taskId($core.int value) => $_setUnsignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasTaskId() => $_has(1);
  @$pb.TagNumber(2)
  void clearTaskId() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.int get revision => $_getIZ(2);
  @$pb.TagNumber(3)
  set revision($core.int value) => $_setUnsignedInt32(2, value);
  @$pb.TagNumber(3)
  $core.bool hasRevision() => $_has(2);
  @$pb.TagNumber(3)
  void clearRevision() => $_clearField(3);

  @$pb.TagNumber(4)
  SessionEventKind get kind => $_getN(3);
  @$pb.TagNumber(4)
  set kind(SessionEventKind value) => $_setField(4, value);
  @$pb.TagNumber(4)
  $core.bool hasKind() => $_has(3);
  @$pb.TagNumber(4)
  void clearKind() => $_clearField(4);

  @$pb.TagNumber(5)
  Step get step => $_getN(4);
  @$pb.TagNumber(5)
  set step(Step value) => $_setField(5, value);
  @$pb.TagNumber(5)
  $core.bool hasStep() => $_has(4);
  @$pb.TagNumber(5)
  void clearStep() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.int get created => $_getIZ(5);
  @$pb.TagNumber(6)
  set created($core.int value) => $_setUnsignedInt32(5, value);
  @$pb.TagNumber(6)
  $core.bool hasCreated() => $_has(5);
  @$pb.TagNumber(6)
  void clearCreated() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.int get attempt => $_getIZ(6);
  @$pb.TagNumber(7)
  set attempt($core.int value) => $_setUnsignedInt32(6, value);
  @$pb.TagNumber(7)
  $core.bool hasAttempt() => $_has(6);
  @$pb.TagNumber(7)
  void clearAttempt() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.int get draftVersion => $_getIZ(7);
  @$pb.TagNumber(8)
  set draftVersion($core.int value) => $_setUnsignedInt32(7, value);
  @$pb.TagNumber(8)
  $core.bool hasDraftVersion() => $_has(7);
  @$pb.TagNumber(8)
  void clearDraftVersion() => $_clearField(8);
}

class SessionView extends $pb.GeneratedMessage {
  factory SessionView({
    $core.int? id,
    $core.int? latestTask,
    $core.int? acceptedTurns,
    $core.int? compactedTurns,
    $core.int? sequence,
    $core.Iterable<SessionEvent>? recentEvents,
    $core.bool? canContinue,
  }) {
    final result = create();
    if (id != null) result.id = id;
    if (latestTask != null) result.latestTask = latestTask;
    if (acceptedTurns != null) result.acceptedTurns = acceptedTurns;
    if (compactedTurns != null) result.compactedTurns = compactedTurns;
    if (sequence != null) result.sequence = sequence;
    if (recentEvents != null) result.recentEvents.addAll(recentEvents);
    if (canContinue != null) result.canContinue = canContinue;
    return result;
  }

  SessionView._();

  factory SessionView.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory SessionView.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'SessionView',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aI(1, _omitFieldNames ? '' : 'id', fieldType: $pb.PbFieldType.OU3)
    ..aI(2, _omitFieldNames ? '' : 'latestTask', fieldType: $pb.PbFieldType.OU3)
    ..aI(3, _omitFieldNames ? '' : 'acceptedTurns',
        fieldType: $pb.PbFieldType.OU3)
    ..aI(4, _omitFieldNames ? '' : 'compactedTurns',
        fieldType: $pb.PbFieldType.OU3)
    ..aI(5, _omitFieldNames ? '' : 'sequence', fieldType: $pb.PbFieldType.OU3)
    ..pPM<SessionEvent>(6, _omitFieldNames ? '' : 'recentEvents',
        subBuilder: SessionEvent.create)
    ..aOB(7, _omitFieldNames ? '' : 'canContinue')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SessionView clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SessionView copyWith(void Function(SessionView) updates) =>
      super.copyWith((message) => updates(message as SessionView))
          as SessionView;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SessionView create() => SessionView._();
  @$core.override
  SessionView createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static SessionView getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<SessionView>(create);
  static SessionView? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get id => $_getIZ(0);
  @$pb.TagNumber(1)
  set id($core.int value) => $_setUnsignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasId() => $_has(0);
  @$pb.TagNumber(1)
  void clearId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.int get latestTask => $_getIZ(1);
  @$pb.TagNumber(2)
  set latestTask($core.int value) => $_setUnsignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasLatestTask() => $_has(1);
  @$pb.TagNumber(2)
  void clearLatestTask() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.int get acceptedTurns => $_getIZ(2);
  @$pb.TagNumber(3)
  set acceptedTurns($core.int value) => $_setUnsignedInt32(2, value);
  @$pb.TagNumber(3)
  $core.bool hasAcceptedTurns() => $_has(2);
  @$pb.TagNumber(3)
  void clearAcceptedTurns() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.int get compactedTurns => $_getIZ(3);
  @$pb.TagNumber(4)
  set compactedTurns($core.int value) => $_setUnsignedInt32(3, value);
  @$pb.TagNumber(4)
  $core.bool hasCompactedTurns() => $_has(3);
  @$pb.TagNumber(4)
  void clearCompactedTurns() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.int get sequence => $_getIZ(4);
  @$pb.TagNumber(5)
  set sequence($core.int value) => $_setUnsignedInt32(4, value);
  @$pb.TagNumber(5)
  $core.bool hasSequence() => $_has(4);
  @$pb.TagNumber(5)
  void clearSequence() => $_clearField(5);

  @$pb.TagNumber(6)
  $pb.PbList<SessionEvent> get recentEvents => $_getList(5);

  @$pb.TagNumber(7)
  $core.bool get canContinue => $_getBF(6);
  @$pb.TagNumber(7)
  set canContinue($core.bool value) => $_setBool(6, value);
  @$pb.TagNumber(7)
  $core.bool hasCanContinue() => $_has(6);
  @$pb.TagNumber(7)
  void clearCanContinue() => $_clearField(7);
}

/// Frozen for this task. Document access still needs the separate one-use grant.
class TaskTools extends $pb.GeneratedMessage {
  factory TaskTools({
    $core.bool? calculation,
    $core.bool? documents,
  }) {
    final result = create();
    if (calculation != null) result.calculation = calculation;
    if (documents != null) result.documents = documents;
    return result;
  }

  TaskTools._();

  factory TaskTools.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory TaskTools.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'TaskTools',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOB(1, _omitFieldNames ? '' : 'calculation')
    ..aOB(2, _omitFieldNames ? '' : 'documents')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  TaskTools clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  TaskTools copyWith(void Function(TaskTools) updates) =>
      super.copyWith((message) => updates(message as TaskTools)) as TaskTools;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static TaskTools create() => TaskTools._();
  @$core.override
  TaskTools createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static TaskTools getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<TaskTools>(create);
  static TaskTools? _defaultInstance;

  @$pb.TagNumber(1)
  $core.bool get calculation => $_getBF(0);
  @$pb.TagNumber(1)
  set calculation($core.bool value) => $_setBool(0, value);
  @$pb.TagNumber(1)
  $core.bool hasCalculation() => $_has(0);
  @$pb.TagNumber(1)
  void clearCalculation() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.bool get documents => $_getBF(1);
  @$pb.TagNumber(2)
  set documents($core.bool value) => $_setBool(1, value);
  @$pb.TagNumber(2)
  $core.bool hasDocuments() => $_has(1);
  @$pb.TagNumber(2)
  void clearDocuments() => $_clearField(2);
}

/// Local metadata only. Never store parameters, search terms, paths, or tool output here.
class ToolEvent extends $pb.GeneratedMessage {
  factory ToolEvent({
    ToolKind? kind,
    ToolOutcome? outcome,
    $core.int? revision,
    $core.int? attempt,
    $core.int? created,
    $core.int? elapsedMs,
    $core.int? document,
    $core.int? inputTokens,
    $core.int? outputTokens,
  }) {
    final result = create();
    if (kind != null) result.kind = kind;
    if (outcome != null) result.outcome = outcome;
    if (revision != null) result.revision = revision;
    if (attempt != null) result.attempt = attempt;
    if (created != null) result.created = created;
    if (elapsedMs != null) result.elapsedMs = elapsedMs;
    if (document != null) result.document = document;
    if (inputTokens != null) result.inputTokens = inputTokens;
    if (outputTokens != null) result.outputTokens = outputTokens;
    return result;
  }

  ToolEvent._();

  factory ToolEvent.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ToolEvent.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ToolEvent',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aE<ToolKind>(1, _omitFieldNames ? '' : 'kind',
        enumValues: ToolKind.values)
    ..aE<ToolOutcome>(2, _omitFieldNames ? '' : 'outcome',
        enumValues: ToolOutcome.values)
    ..aI(3, _omitFieldNames ? '' : 'revision', fieldType: $pb.PbFieldType.OU3)
    ..aI(4, _omitFieldNames ? '' : 'attempt', fieldType: $pb.PbFieldType.OU3)
    ..aI(5, _omitFieldNames ? '' : 'created', fieldType: $pb.PbFieldType.OU3)
    ..aI(6, _omitFieldNames ? '' : 'elapsedMs', fieldType: $pb.PbFieldType.OU3)
    ..aI(7, _omitFieldNames ? '' : 'document', fieldType: $pb.PbFieldType.OU3)
    ..aI(8, _omitFieldNames ? '' : 'inputTokens',
        fieldType: $pb.PbFieldType.OU3)
    ..aI(9, _omitFieldNames ? '' : 'outputTokens',
        fieldType: $pb.PbFieldType.OU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ToolEvent clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ToolEvent copyWith(void Function(ToolEvent) updates) =>
      super.copyWith((message) => updates(message as ToolEvent)) as ToolEvent;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ToolEvent create() => ToolEvent._();
  @$core.override
  ToolEvent createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ToolEvent getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ToolEvent>(create);
  static ToolEvent? _defaultInstance;

  @$pb.TagNumber(1)
  ToolKind get kind => $_getN(0);
  @$pb.TagNumber(1)
  set kind(ToolKind value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasKind() => $_has(0);
  @$pb.TagNumber(1)
  void clearKind() => $_clearField(1);

  @$pb.TagNumber(2)
  ToolOutcome get outcome => $_getN(1);
  @$pb.TagNumber(2)
  set outcome(ToolOutcome value) => $_setField(2, value);
  @$pb.TagNumber(2)
  $core.bool hasOutcome() => $_has(1);
  @$pb.TagNumber(2)
  void clearOutcome() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.int get revision => $_getIZ(2);
  @$pb.TagNumber(3)
  set revision($core.int value) => $_setUnsignedInt32(2, value);
  @$pb.TagNumber(3)
  $core.bool hasRevision() => $_has(2);
  @$pb.TagNumber(3)
  void clearRevision() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.int get attempt => $_getIZ(3);
  @$pb.TagNumber(4)
  set attempt($core.int value) => $_setUnsignedInt32(3, value);
  @$pb.TagNumber(4)
  $core.bool hasAttempt() => $_has(3);
  @$pb.TagNumber(4)
  void clearAttempt() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.int get created => $_getIZ(4);
  @$pb.TagNumber(5)
  set created($core.int value) => $_setUnsignedInt32(4, value);
  @$pb.TagNumber(5)
  $core.bool hasCreated() => $_has(4);
  @$pb.TagNumber(5)
  void clearCreated() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.int get elapsedMs => $_getIZ(5);
  @$pb.TagNumber(6)
  set elapsedMs($core.int value) => $_setUnsignedInt32(5, value);
  @$pb.TagNumber(6)
  $core.bool hasElapsedMs() => $_has(5);
  @$pb.TagNumber(6)
  void clearElapsedMs() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.int get document => $_getIZ(6);
  @$pb.TagNumber(7)
  set document($core.int value) => $_setUnsignedInt32(6, value);
  @$pb.TagNumber(7)
  $core.bool hasDocument() => $_has(6);
  @$pb.TagNumber(7)
  void clearDocument() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.int get inputTokens => $_getIZ(7);
  @$pb.TagNumber(8)
  set inputTokens($core.int value) => $_setUnsignedInt32(7, value);
  @$pb.TagNumber(8)
  $core.bool hasInputTokens() => $_has(7);
  @$pb.TagNumber(8)
  void clearInputTokens() => $_clearField(8);

  @$pb.TagNumber(9)
  $core.int get outputTokens => $_getIZ(8);
  @$pb.TagNumber(9)
  set outputTokens($core.int value) => $_setUnsignedInt32(8, value);
  @$pb.TagNumber(9)
  $core.bool hasOutputTokens() => $_has(8);
  @$pb.TagNumber(9)
  void clearOutputTokens() => $_clearField(9);
}

class Task extends $pb.GeneratedMessage {
  factory Task({
    TaskRow? row,
    Member? member,
    $core.Iterable<Source>? sources,
    $core.Iterable<Draft>? drafts,
    $core.String? instruction,
    $core.String? error,
    $core.int? attempts,
    $core.String? partial,
    Team? team,
    Step? step,
    $core.Iterable<Turn>? turns,
    $core.bool? budgetExhausted,
    Interaction? interaction,
    DeviceProfile? executionDevice,
    TaskTools? tools,
    $core.Iterable<ToolEvent>? toolEvents,
  }) {
    final result = create();
    if (row != null) result.row = row;
    if (member != null) result.member = member;
    if (sources != null) result.sources.addAll(sources);
    if (drafts != null) result.drafts.addAll(drafts);
    if (instruction != null) result.instruction = instruction;
    if (error != null) result.error = error;
    if (attempts != null) result.attempts = attempts;
    if (partial != null) result.partial = partial;
    if (team != null) result.team = team;
    if (step != null) result.step = step;
    if (turns != null) result.turns.addAll(turns);
    if (budgetExhausted != null) result.budgetExhausted = budgetExhausted;
    if (interaction != null) result.interaction = interaction;
    if (executionDevice != null) result.executionDevice = executionDevice;
    if (tools != null) result.tools = tools;
    if (toolEvents != null) result.toolEvents.addAll(toolEvents);
    return result;
  }

  Task._();

  factory Task.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory Task.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Task',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOM<TaskRow>(1, _omitFieldNames ? '' : 'row', subBuilder: TaskRow.create)
    ..aOM<Member>(2, _omitFieldNames ? '' : 'member', subBuilder: Member.create)
    ..pPM<Source>(3, _omitFieldNames ? '' : 'sources',
        subBuilder: Source.create)
    ..pPM<Draft>(4, _omitFieldNames ? '' : 'drafts', subBuilder: Draft.create)
    ..aOS(5, _omitFieldNames ? '' : 'instruction')
    ..aOS(6, _omitFieldNames ? '' : 'error')
    ..aI(7, _omitFieldNames ? '' : 'attempts', fieldType: $pb.PbFieldType.OU3)
    ..aOS(8, _omitFieldNames ? '' : 'partial')
    ..aOM<Team>(9, _omitFieldNames ? '' : 'team', subBuilder: Team.create)
    ..aE<Step>(10, _omitFieldNames ? '' : 'step', enumValues: Step.values)
    ..pPM<Turn>(11, _omitFieldNames ? '' : 'turns', subBuilder: Turn.create)
    ..aOB(12, _omitFieldNames ? '' : 'budgetExhausted')
    ..aOM<Interaction>(13, _omitFieldNames ? '' : 'interaction',
        subBuilder: Interaction.create)
    ..aOM<DeviceProfile>(14, _omitFieldNames ? '' : 'executionDevice',
        subBuilder: DeviceProfile.create)
    ..aOM<TaskTools>(15, _omitFieldNames ? '' : 'tools',
        subBuilder: TaskTools.create)
    ..pPM<ToolEvent>(16, _omitFieldNames ? '' : 'toolEvents',
        subBuilder: ToolEvent.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Task clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Task copyWith(void Function(Task) updates) =>
      super.copyWith((message) => updates(message as Task)) as Task;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Task create() => Task._();
  @$core.override
  Task createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static Task getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Task>(create);
  static Task? _defaultInstance;

  @$pb.TagNumber(1)
  TaskRow get row => $_getN(0);
  @$pb.TagNumber(1)
  set row(TaskRow value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasRow() => $_has(0);
  @$pb.TagNumber(1)
  void clearRow() => $_clearField(1);
  @$pb.TagNumber(1)
  TaskRow ensureRow() => $_ensure(0);

  @$pb.TagNumber(2)
  Member get member => $_getN(1);
  @$pb.TagNumber(2)
  set member(Member value) => $_setField(2, value);
  @$pb.TagNumber(2)
  $core.bool hasMember() => $_has(1);
  @$pb.TagNumber(2)
  void clearMember() => $_clearField(2);
  @$pb.TagNumber(2)
  Member ensureMember() => $_ensure(1);

  @$pb.TagNumber(3)
  $pb.PbList<Source> get sources => $_getList(2);

  @$pb.TagNumber(4)
  $pb.PbList<Draft> get drafts => $_getList(3);

  @$pb.TagNumber(5)
  $core.String get instruction => $_getSZ(4);
  @$pb.TagNumber(5)
  set instruction($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasInstruction() => $_has(4);
  @$pb.TagNumber(5)
  void clearInstruction() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get error => $_getSZ(5);
  @$pb.TagNumber(6)
  set error($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasError() => $_has(5);
  @$pb.TagNumber(6)
  void clearError() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.int get attempts => $_getIZ(6);
  @$pb.TagNumber(7)
  set attempts($core.int value) => $_setUnsignedInt32(6, value);
  @$pb.TagNumber(7)
  $core.bool hasAttempts() => $_has(6);
  @$pb.TagNumber(7)
  void clearAttempts() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.String get partial => $_getSZ(7);
  @$pb.TagNumber(8)
  set partial($core.String value) => $_setString(7, value);
  @$pb.TagNumber(8)
  $core.bool hasPartial() => $_has(7);
  @$pb.TagNumber(8)
  void clearPartial() => $_clearField(8);

  @$pb.TagNumber(9)
  Team get team => $_getN(8);
  @$pb.TagNumber(9)
  set team(Team value) => $_setField(9, value);
  @$pb.TagNumber(9)
  $core.bool hasTeam() => $_has(8);
  @$pb.TagNumber(9)
  void clearTeam() => $_clearField(9);
  @$pb.TagNumber(9)
  Team ensureTeam() => $_ensure(8);

  @$pb.TagNumber(10)
  Step get step => $_getN(9);
  @$pb.TagNumber(10)
  set step(Step value) => $_setField(10, value);
  @$pb.TagNumber(10)
  $core.bool hasStep() => $_has(9);
  @$pb.TagNumber(10)
  void clearStep() => $_clearField(10);

  @$pb.TagNumber(11)
  $pb.PbList<Turn> get turns => $_getList(10);

  @$pb.TagNumber(12)
  $core.bool get budgetExhausted => $_getBF(11);
  @$pb.TagNumber(12)
  set budgetExhausted($core.bool value) => $_setBool(11, value);
  @$pb.TagNumber(12)
  $core.bool hasBudgetExhausted() => $_has(11);
  @$pb.TagNumber(12)
  void clearBudgetExhausted() => $_clearField(12);

  @$pb.TagNumber(13)
  Interaction get interaction => $_getN(12);
  @$pb.TagNumber(13)
  set interaction(Interaction value) => $_setField(13, value);
  @$pb.TagNumber(13)
  $core.bool hasInteraction() => $_has(12);
  @$pb.TagNumber(13)
  void clearInteraction() => $_clearField(13);
  @$pb.TagNumber(13)
  Interaction ensureInteraction() => $_ensure(12);

  @$pb.TagNumber(14)
  DeviceProfile get executionDevice => $_getN(13);
  @$pb.TagNumber(14)
  set executionDevice(DeviceProfile value) => $_setField(14, value);
  @$pb.TagNumber(14)
  $core.bool hasExecutionDevice() => $_has(13);
  @$pb.TagNumber(14)
  void clearExecutionDevice() => $_clearField(14);
  @$pb.TagNumber(14)
  DeviceProfile ensureExecutionDevice() => $_ensure(13);

  @$pb.TagNumber(15)
  TaskTools get tools => $_getN(14);
  @$pb.TagNumber(15)
  set tools(TaskTools value) => $_setField(15, value);
  @$pb.TagNumber(15)
  $core.bool hasTools() => $_has(14);
  @$pb.TagNumber(15)
  void clearTools() => $_clearField(15);
  @$pb.TagNumber(15)
  TaskTools ensureTools() => $_ensure(14);

  @$pb.TagNumber(16)
  $pb.PbList<ToolEvent> get toolEvents => $_getList(15);
}

class Model extends $pb.GeneratedMessage {
  factory Model({
    $core.String? name,
    $core.String? sha256,
    $core.int? size,
    InstallStage? stage,
    $core.int? received,
    $core.String? error,
    $core.int? diskMib,
    $core.int? memoryMib,
    $core.int? requiredMemoryMib,
    $core.bool? engine,
    $core.String? fileName,
  }) {
    final result = create();
    if (name != null) result.name = name;
    if (sha256 != null) result.sha256 = sha256;
    if (size != null) result.size = size;
    if (stage != null) result.stage = stage;
    if (received != null) result.received = received;
    if (error != null) result.error = error;
    if (diskMib != null) result.diskMib = diskMib;
    if (memoryMib != null) result.memoryMib = memoryMib;
    if (requiredMemoryMib != null) result.requiredMemoryMib = requiredMemoryMib;
    if (engine != null) result.engine = engine;
    if (fileName != null) result.fileName = fileName;
    return result;
  }

  Model._();

  factory Model.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory Model.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Model',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'name')
    ..aOS(2, _omitFieldNames ? '' : 'sha256')
    ..aI(3, _omitFieldNames ? '' : 'size', fieldType: $pb.PbFieldType.OU3)
    ..aE<InstallStage>(4, _omitFieldNames ? '' : 'stage',
        enumValues: InstallStage.values)
    ..aI(5, _omitFieldNames ? '' : 'received', fieldType: $pb.PbFieldType.OU3)
    ..aOS(6, _omitFieldNames ? '' : 'error')
    ..aI(7, _omitFieldNames ? '' : 'diskMib', fieldType: $pb.PbFieldType.OU3)
    ..aI(8, _omitFieldNames ? '' : 'memoryMib', fieldType: $pb.PbFieldType.OU3)
    ..aI(9, _omitFieldNames ? '' : 'requiredMemoryMib',
        fieldType: $pb.PbFieldType.OU3)
    ..aOB(10, _omitFieldNames ? '' : 'engine')
    ..aOS(11, _omitFieldNames ? '' : 'fileName')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Model clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Model copyWith(void Function(Model) updates) =>
      super.copyWith((message) => updates(message as Model)) as Model;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Model create() => Model._();
  @$core.override
  Model createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static Model getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Model>(create);
  static Model? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get name => $_getSZ(0);
  @$pb.TagNumber(1)
  set name($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasName() => $_has(0);
  @$pb.TagNumber(1)
  void clearName() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get sha256 => $_getSZ(1);
  @$pb.TagNumber(2)
  set sha256($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasSha256() => $_has(1);
  @$pb.TagNumber(2)
  void clearSha256() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.int get size => $_getIZ(2);
  @$pb.TagNumber(3)
  set size($core.int value) => $_setUnsignedInt32(2, value);
  @$pb.TagNumber(3)
  $core.bool hasSize() => $_has(2);
  @$pb.TagNumber(3)
  void clearSize() => $_clearField(3);

  @$pb.TagNumber(4)
  InstallStage get stage => $_getN(3);
  @$pb.TagNumber(4)
  set stage(InstallStage value) => $_setField(4, value);
  @$pb.TagNumber(4)
  $core.bool hasStage() => $_has(3);
  @$pb.TagNumber(4)
  void clearStage() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.int get received => $_getIZ(4);
  @$pb.TagNumber(5)
  set received($core.int value) => $_setUnsignedInt32(4, value);
  @$pb.TagNumber(5)
  $core.bool hasReceived() => $_has(4);
  @$pb.TagNumber(5)
  void clearReceived() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get error => $_getSZ(5);
  @$pb.TagNumber(6)
  set error($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasError() => $_has(5);
  @$pb.TagNumber(6)
  void clearError() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.int get diskMib => $_getIZ(6);
  @$pb.TagNumber(7)
  set diskMib($core.int value) => $_setUnsignedInt32(6, value);
  @$pb.TagNumber(7)
  $core.bool hasDiskMib() => $_has(6);
  @$pb.TagNumber(7)
  void clearDiskMib() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.int get memoryMib => $_getIZ(7);
  @$pb.TagNumber(8)
  set memoryMib($core.int value) => $_setUnsignedInt32(7, value);
  @$pb.TagNumber(8)
  $core.bool hasMemoryMib() => $_has(7);
  @$pb.TagNumber(8)
  void clearMemoryMib() => $_clearField(8);

  @$pb.TagNumber(9)
  $core.int get requiredMemoryMib => $_getIZ(8);
  @$pb.TagNumber(9)
  set requiredMemoryMib($core.int value) => $_setUnsignedInt32(8, value);
  @$pb.TagNumber(9)
  $core.bool hasRequiredMemoryMib() => $_has(8);
  @$pb.TagNumber(9)
  void clearRequiredMemoryMib() => $_clearField(9);

  @$pb.TagNumber(10)
  $core.bool get engine => $_getBF(9);
  @$pb.TagNumber(10)
  set engine($core.bool value) => $_setBool(9, value);
  @$pb.TagNumber(10)
  $core.bool hasEngine() => $_has(9);
  @$pb.TagNumber(10)
  void clearEngine() => $_clearField(10);

  @$pb.TagNumber(11)
  $core.String get fileName => $_getSZ(10);
  @$pb.TagNumber(11)
  set fileName($core.String value) => $_setString(10, value);
  @$pb.TagNumber(11)
  $core.bool hasFileName() => $_has(10);
  @$pb.TagNumber(11)
  void clearFileName() => $_clearField(11);
}

/// Supported host integrations, independent of installation or current activity.
/// This guides the UI only. The Harness still checks every command.
class HostCapabilities extends $pb.GeneratedMessage {
  factory HostCapabilities({
    $core.bool? inference,
    $core.bool? modelManagement,
    $core.bool? nearbyDiscovery,
    $core.bool? conversations,
    $core.bool? accountLink,
    $core.bool? hostInspection,
    $core.bool? taskTools,
    $core.bool? deviceOnly,
    $core.bool? deviceNaming,
    $core.bool? harnessManagement,
    $core.bool? accountBackup,
    $core.bool? modelControl,
    $core.bool? scopedTools,
    $core.bool? deviceAttachments,
  }) {
    final result = create();
    if (inference != null) result.inference = inference;
    if (modelManagement != null) result.modelManagement = modelManagement;
    if (nearbyDiscovery != null) result.nearbyDiscovery = nearbyDiscovery;
    if (conversations != null) result.conversations = conversations;
    if (accountLink != null) result.accountLink = accountLink;
    if (hostInspection != null) result.hostInspection = hostInspection;
    if (taskTools != null) result.taskTools = taskTools;
    if (deviceOnly != null) result.deviceOnly = deviceOnly;
    if (deviceNaming != null) result.deviceNaming = deviceNaming;
    if (harnessManagement != null) result.harnessManagement = harnessManagement;
    if (accountBackup != null) result.accountBackup = accountBackup;
    if (modelControl != null) result.modelControl = modelControl;
    if (scopedTools != null) result.scopedTools = scopedTools;
    if (deviceAttachments != null) result.deviceAttachments = deviceAttachments;
    return result;
  }

  HostCapabilities._();

  factory HostCapabilities.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory HostCapabilities.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'HostCapabilities',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOB(1, _omitFieldNames ? '' : 'inference')
    ..aOB(2, _omitFieldNames ? '' : 'modelManagement')
    ..aOB(3, _omitFieldNames ? '' : 'nearbyDiscovery')
    ..aOB(4, _omitFieldNames ? '' : 'conversations')
    ..aOB(5, _omitFieldNames ? '' : 'accountLink')
    ..aOB(6, _omitFieldNames ? '' : 'hostInspection')
    ..aOB(7, _omitFieldNames ? '' : 'taskTools')
    ..aOB(8, _omitFieldNames ? '' : 'deviceOnly')
    ..aOB(9, _omitFieldNames ? '' : 'deviceNaming')
    ..aOB(150, _omitFieldNames ? '' : 'harnessManagement')
    ..aOB(220, _omitFieldNames ? '' : 'accountBackup')
    ..aOB(240, _omitFieldNames ? '' : 'modelControl')
    ..aOB(260, _omitFieldNames ? '' : 'scopedTools')
    ..aOB(270, _omitFieldNames ? '' : 'deviceAttachments')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  HostCapabilities clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  HostCapabilities copyWith(void Function(HostCapabilities) updates) =>
      super.copyWith((message) => updates(message as HostCapabilities))
          as HostCapabilities;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static HostCapabilities create() => HostCapabilities._();
  @$core.override
  HostCapabilities createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static HostCapabilities getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<HostCapabilities>(create);
  static HostCapabilities? _defaultInstance;

  @$pb.TagNumber(1)
  $core.bool get inference => $_getBF(0);
  @$pb.TagNumber(1)
  set inference($core.bool value) => $_setBool(0, value);
  @$pb.TagNumber(1)
  $core.bool hasInference() => $_has(0);
  @$pb.TagNumber(1)
  void clearInference() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.bool get modelManagement => $_getBF(1);
  @$pb.TagNumber(2)
  set modelManagement($core.bool value) => $_setBool(1, value);
  @$pb.TagNumber(2)
  $core.bool hasModelManagement() => $_has(1);
  @$pb.TagNumber(2)
  void clearModelManagement() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.bool get nearbyDiscovery => $_getBF(2);
  @$pb.TagNumber(3)
  set nearbyDiscovery($core.bool value) => $_setBool(2, value);
  @$pb.TagNumber(3)
  $core.bool hasNearbyDiscovery() => $_has(2);
  @$pb.TagNumber(3)
  void clearNearbyDiscovery() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.bool get conversations => $_getBF(3);
  @$pb.TagNumber(4)
  set conversations($core.bool value) => $_setBool(3, value);
  @$pb.TagNumber(4)
  $core.bool hasConversations() => $_has(3);
  @$pb.TagNumber(4)
  void clearConversations() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.bool get accountLink => $_getBF(4);
  @$pb.TagNumber(5)
  set accountLink($core.bool value) => $_setBool(4, value);
  @$pb.TagNumber(5)
  $core.bool hasAccountLink() => $_has(4);
  @$pb.TagNumber(5)
  void clearAccountLink() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.bool get hostInspection => $_getBF(5);
  @$pb.TagNumber(6)
  set hostInspection($core.bool value) => $_setBool(5, value);
  @$pb.TagNumber(6)
  $core.bool hasHostInspection() => $_has(5);
  @$pb.TagNumber(6)
  void clearHostInspection() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.bool get taskTools => $_getBF(6);
  @$pb.TagNumber(7)
  set taskTools($core.bool value) => $_setBool(6, value);
  @$pb.TagNumber(7)
  $core.bool hasTaskTools() => $_has(6);
  @$pb.TagNumber(7)
  void clearTaskTools() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.bool get deviceOnly => $_getBF(7);
  @$pb.TagNumber(8)
  set deviceOnly($core.bool value) => $_setBool(7, value);
  @$pb.TagNumber(8)
  $core.bool hasDeviceOnly() => $_has(7);
  @$pb.TagNumber(8)
  void clearDeviceOnly() => $_clearField(8);

  @$pb.TagNumber(9)
  $core.bool get deviceNaming => $_getBF(8);
  @$pb.TagNumber(9)
  set deviceNaming($core.bool value) => $_setBool(8, value);
  @$pb.TagNumber(9)
  $core.bool hasDeviceNaming() => $_has(8);
  @$pb.TagNumber(9)
  void clearDeviceNaming() => $_clearField(9);

  @$pb.TagNumber(150)
  $core.bool get harnessManagement => $_getBF(9);
  @$pb.TagNumber(150)
  set harnessManagement($core.bool value) => $_setBool(9, value);
  @$pb.TagNumber(150)
  $core.bool hasHarnessManagement() => $_has(9);
  @$pb.TagNumber(150)
  void clearHarnessManagement() => $_clearField(150);

  @$pb.TagNumber(220)
  $core.bool get accountBackup => $_getBF(10);
  @$pb.TagNumber(220)
  set accountBackup($core.bool value) => $_setBool(10, value);
  @$pb.TagNumber(220)
  $core.bool hasAccountBackup() => $_has(10);
  @$pb.TagNumber(220)
  void clearAccountBackup() => $_clearField(220);

  @$pb.TagNumber(240)
  $core.bool get modelControl => $_getBF(11);
  @$pb.TagNumber(240)
  set modelControl($core.bool value) => $_setBool(11, value);
  @$pb.TagNumber(240)
  $core.bool hasModelControl() => $_has(11);
  @$pb.TagNumber(240)
  void clearModelControl() => $_clearField(240);

  @$pb.TagNumber(260)
  $core.bool get scopedTools => $_getBF(12);
  @$pb.TagNumber(260)
  set scopedTools($core.bool value) => $_setBool(12, value);
  @$pb.TagNumber(260)
  $core.bool hasScopedTools() => $_has(12);
  @$pb.TagNumber(260)
  void clearScopedTools() => $_clearField(260);

  @$pb.TagNumber(270)
  $core.bool get deviceAttachments => $_getBF(13);
  @$pb.TagNumber(270)
  set deviceAttachments($core.bool value) => $_setBool(13, value);
  @$pb.TagNumber(270)
  $core.bool hasDeviceAttachments() => $_has(13);
  @$pb.TagNumber(270)
  void clearDeviceAttachments() => $_clearField(270);
}

class TaskRecipient extends $pb.GeneratedMessage {
  factory TaskRecipient({
    $core.String? binding,
    $core.String? label,
    $core.bool? external,
  }) {
    final result = create();
    if (binding != null) result.binding = binding;
    if (label != null) result.label = label;
    if (external != null) result.external = external;
    return result;
  }

  TaskRecipient._();

  factory TaskRecipient.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory TaskRecipient.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'TaskRecipient',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'binding')
    ..aOS(2, _omitFieldNames ? '' : 'label')
    ..aOB(3, _omitFieldNames ? '' : 'external')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  TaskRecipient clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  TaskRecipient copyWith(void Function(TaskRecipient) updates) =>
      super.copyWith((message) => updates(message as TaskRecipient))
          as TaskRecipient;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static TaskRecipient create() => TaskRecipient._();
  @$core.override
  TaskRecipient createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static TaskRecipient getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<TaskRecipient>(create);
  static TaskRecipient? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get binding => $_getSZ(0);
  @$pb.TagNumber(1)
  set binding($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasBinding() => $_has(0);
  @$pb.TagNumber(1)
  void clearBinding() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get label => $_getSZ(1);
  @$pb.TagNumber(2)
  set label($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasLabel() => $_has(1);
  @$pb.TagNumber(2)
  void clearLabel() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.bool get external => $_getBF(2);
  @$pb.TagNumber(3)
  set external($core.bool value) => $_setBool(2, value);
  @$pb.TagNumber(3)
  $core.bool hasExternal() => $_has(2);
  @$pb.TagNumber(3)
  void clearExternal() => $_clearField(3);
}

/// Local model invocation totals. Missing provider usage never becomes estimated billing.
class InferenceUsageEntry extends $pb.GeneratedMessage {
  factory InferenceUsageEntry({
    $core.String? task,
    $core.String? member,
    $core.String? model,
    $core.bool? external,
    $core.int? calls,
    $fixnum.Int64? inputTokens,
    $fixnum.Int64? outputTokens,
    $core.int? missingUsage,
    $core.String? memberId,
    $core.String? modelId,
  }) {
    final result = create();
    if (task != null) result.task = task;
    if (member != null) result.member = member;
    if (model != null) result.model = model;
    if (external != null) result.external = external;
    if (calls != null) result.calls = calls;
    if (inputTokens != null) result.inputTokens = inputTokens;
    if (outputTokens != null) result.outputTokens = outputTokens;
    if (missingUsage != null) result.missingUsage = missingUsage;
    if (memberId != null) result.memberId = memberId;
    if (modelId != null) result.modelId = modelId;
    return result;
  }

  InferenceUsageEntry._();

  factory InferenceUsageEntry.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory InferenceUsageEntry.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'InferenceUsageEntry',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'task')
    ..aOS(2, _omitFieldNames ? '' : 'member')
    ..aOS(3, _omitFieldNames ? '' : 'model')
    ..aOB(4, _omitFieldNames ? '' : 'external')
    ..aI(5, _omitFieldNames ? '' : 'calls', fieldType: $pb.PbFieldType.OU3)
    ..a<$fixnum.Int64>(
        6, _omitFieldNames ? '' : 'inputTokens', $pb.PbFieldType.OU6,
        defaultOrMaker: $fixnum.Int64.ZERO)
    ..a<$fixnum.Int64>(
        7, _omitFieldNames ? '' : 'outputTokens', $pb.PbFieldType.OU6,
        defaultOrMaker: $fixnum.Int64.ZERO)
    ..aI(8, _omitFieldNames ? '' : 'missingUsage',
        fieldType: $pb.PbFieldType.OU3)
    ..aOS(9, _omitFieldNames ? '' : 'memberId')
    ..aOS(10, _omitFieldNames ? '' : 'modelId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  InferenceUsageEntry clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  InferenceUsageEntry copyWith(void Function(InferenceUsageEntry) updates) =>
      super.copyWith((message) => updates(message as InferenceUsageEntry))
          as InferenceUsageEntry;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static InferenceUsageEntry create() => InferenceUsageEntry._();
  @$core.override
  InferenceUsageEntry createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static InferenceUsageEntry getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<InferenceUsageEntry>(create);
  static InferenceUsageEntry? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get task => $_getSZ(0);
  @$pb.TagNumber(1)
  set task($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasTask() => $_has(0);
  @$pb.TagNumber(1)
  void clearTask() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get member => $_getSZ(1);
  @$pb.TagNumber(2)
  set member($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasMember() => $_has(1);
  @$pb.TagNumber(2)
  void clearMember() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get model => $_getSZ(2);
  @$pb.TagNumber(3)
  set model($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasModel() => $_has(2);
  @$pb.TagNumber(3)
  void clearModel() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.bool get external => $_getBF(3);
  @$pb.TagNumber(4)
  set external($core.bool value) => $_setBool(3, value);
  @$pb.TagNumber(4)
  $core.bool hasExternal() => $_has(3);
  @$pb.TagNumber(4)
  void clearExternal() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.int get calls => $_getIZ(4);
  @$pb.TagNumber(5)
  set calls($core.int value) => $_setUnsignedInt32(4, value);
  @$pb.TagNumber(5)
  $core.bool hasCalls() => $_has(4);
  @$pb.TagNumber(5)
  void clearCalls() => $_clearField(5);

  @$pb.TagNumber(6)
  $fixnum.Int64 get inputTokens => $_getI64(5);
  @$pb.TagNumber(6)
  set inputTokens($fixnum.Int64 value) => $_setInt64(5, value);
  @$pb.TagNumber(6)
  $core.bool hasInputTokens() => $_has(5);
  @$pb.TagNumber(6)
  void clearInputTokens() => $_clearField(6);

  @$pb.TagNumber(7)
  $fixnum.Int64 get outputTokens => $_getI64(6);
  @$pb.TagNumber(7)
  set outputTokens($fixnum.Int64 value) => $_setInt64(6, value);
  @$pb.TagNumber(7)
  $core.bool hasOutputTokens() => $_has(6);
  @$pb.TagNumber(7)
  void clearOutputTokens() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.int get missingUsage => $_getIZ(7);
  @$pb.TagNumber(8)
  set missingUsage($core.int value) => $_setUnsignedInt32(7, value);
  @$pb.TagNumber(8)
  $core.bool hasMissingUsage() => $_has(7);
  @$pb.TagNumber(8)
  void clearMissingUsage() => $_clearField(8);

  @$pb.TagNumber(9)
  $core.String get memberId => $_getSZ(8);
  @$pb.TagNumber(9)
  set memberId($core.String value) => $_setString(8, value);
  @$pb.TagNumber(9)
  $core.bool hasMemberId() => $_has(8);
  @$pb.TagNumber(9)
  void clearMemberId() => $_clearField(9);

  @$pb.TagNumber(10)
  $core.String get modelId => $_getSZ(9);
  @$pb.TagNumber(10)
  set modelId($core.String value) => $_setString(9, value);
  @$pb.TagNumber(10)
  $core.bool hasModelId() => $_has(9);
  @$pb.TagNumber(10)
  void clearModelId() => $_clearField(10);
}

class InferenceQueueControl extends $pb.GeneratedMessage {
  factory InferenceQueueControl({
    $core.String? id,
    $core.int? revision,
    $core.bool? cancel,
    InferenceRunLimits? limits,
    $core.bool? confirm,
    $core.String? recipient,
  }) {
    final result = create();
    if (id != null) result.id = id;
    if (revision != null) result.revision = revision;
    if (cancel != null) result.cancel = cancel;
    if (limits != null) result.limits = limits;
    if (confirm != null) result.confirm = confirm;
    if (recipient != null) result.recipient = recipient;
    return result;
  }

  InferenceQueueControl._();

  factory InferenceQueueControl.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory InferenceQueueControl.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'InferenceQueueControl',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'id')
    ..aI(2, _omitFieldNames ? '' : 'revision', fieldType: $pb.PbFieldType.OU3)
    ..aOB(3, _omitFieldNames ? '' : 'cancel')
    ..aOM<InferenceRunLimits>(4, _omitFieldNames ? '' : 'limits',
        subBuilder: InferenceRunLimits.create)
    ..aOB(5, _omitFieldNames ? '' : 'confirm')
    ..aOS(6, _omitFieldNames ? '' : 'recipient')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  InferenceQueueControl clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  InferenceQueueControl copyWith(
          void Function(InferenceQueueControl) updates) =>
      super.copyWith((message) => updates(message as InferenceQueueControl))
          as InferenceQueueControl;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static InferenceQueueControl create() => InferenceQueueControl._();
  @$core.override
  InferenceQueueControl createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static InferenceQueueControl getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<InferenceQueueControl>(create);
  static InferenceQueueControl? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get id => $_getSZ(0);
  @$pb.TagNumber(1)
  set id($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasId() => $_has(0);
  @$pb.TagNumber(1)
  void clearId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.int get revision => $_getIZ(1);
  @$pb.TagNumber(2)
  set revision($core.int value) => $_setUnsignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasRevision() => $_has(1);
  @$pb.TagNumber(2)
  void clearRevision() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.bool get cancel => $_getBF(2);
  @$pb.TagNumber(3)
  set cancel($core.bool value) => $_setBool(2, value);
  @$pb.TagNumber(3)
  $core.bool hasCancel() => $_has(2);
  @$pb.TagNumber(3)
  void clearCancel() => $_clearField(3);

  @$pb.TagNumber(4)
  InferenceRunLimits get limits => $_getN(3);
  @$pb.TagNumber(4)
  set limits(InferenceRunLimits value) => $_setField(4, value);
  @$pb.TagNumber(4)
  $core.bool hasLimits() => $_has(3);
  @$pb.TagNumber(4)
  void clearLimits() => $_clearField(4);
  @$pb.TagNumber(4)
  InferenceRunLimits ensureLimits() => $_ensure(3);

  @$pb.TagNumber(5)
  $core.bool get confirm => $_getBF(4);
  @$pb.TagNumber(5)
  set confirm($core.bool value) => $_setBool(4, value);
  @$pb.TagNumber(5)
  $core.bool hasConfirm() => $_has(4);
  @$pb.TagNumber(5)
  void clearConfirm() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get recipient => $_getSZ(5);
  @$pb.TagNumber(6)
  set recipient($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasRecipient() => $_has(5);
  @$pb.TagNumber(6)
  void clearRecipient() => $_clearField(6);
}

class InferenceQueueRow extends $pb.GeneratedMessage {
  factory InferenceQueueRow({
    $core.String? id,
    $core.String? label,
    $core.int? revision,
    $core.bool? paused,
    $core.String? reason,
    InferenceRunLimits? limits,
    $core.int? calls,
    $core.int? taskId,
    $core.bool? ended,
  }) {
    final result = create();
    if (id != null) result.id = id;
    if (label != null) result.label = label;
    if (revision != null) result.revision = revision;
    if (paused != null) result.paused = paused;
    if (reason != null) result.reason = reason;
    if (limits != null) result.limits = limits;
    if (calls != null) result.calls = calls;
    if (taskId != null) result.taskId = taskId;
    if (ended != null) result.ended = ended;
    return result;
  }

  InferenceQueueRow._();

  factory InferenceQueueRow.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory InferenceQueueRow.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'InferenceQueueRow',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'id')
    ..aOS(2, _omitFieldNames ? '' : 'label')
    ..aI(3, _omitFieldNames ? '' : 'revision', fieldType: $pb.PbFieldType.OU3)
    ..aOB(4, _omitFieldNames ? '' : 'paused')
    ..aOS(5, _omitFieldNames ? '' : 'reason')
    ..aOM<InferenceRunLimits>(6, _omitFieldNames ? '' : 'limits',
        subBuilder: InferenceRunLimits.create)
    ..aI(7, _omitFieldNames ? '' : 'calls', fieldType: $pb.PbFieldType.OU3)
    ..aI(8, _omitFieldNames ? '' : 'taskId', fieldType: $pb.PbFieldType.OU3)
    ..aOB(9, _omitFieldNames ? '' : 'ended')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  InferenceQueueRow clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  InferenceQueueRow copyWith(void Function(InferenceQueueRow) updates) =>
      super.copyWith((message) => updates(message as InferenceQueueRow))
          as InferenceQueueRow;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static InferenceQueueRow create() => InferenceQueueRow._();
  @$core.override
  InferenceQueueRow createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static InferenceQueueRow getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<InferenceQueueRow>(create);
  static InferenceQueueRow? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get id => $_getSZ(0);
  @$pb.TagNumber(1)
  set id($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasId() => $_has(0);
  @$pb.TagNumber(1)
  void clearId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get label => $_getSZ(1);
  @$pb.TagNumber(2)
  set label($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasLabel() => $_has(1);
  @$pb.TagNumber(2)
  void clearLabel() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.int get revision => $_getIZ(2);
  @$pb.TagNumber(3)
  set revision($core.int value) => $_setUnsignedInt32(2, value);
  @$pb.TagNumber(3)
  $core.bool hasRevision() => $_has(2);
  @$pb.TagNumber(3)
  void clearRevision() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.bool get paused => $_getBF(3);
  @$pb.TagNumber(4)
  set paused($core.bool value) => $_setBool(3, value);
  @$pb.TagNumber(4)
  $core.bool hasPaused() => $_has(3);
  @$pb.TagNumber(4)
  void clearPaused() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get reason => $_getSZ(4);
  @$pb.TagNumber(5)
  set reason($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasReason() => $_has(4);
  @$pb.TagNumber(5)
  void clearReason() => $_clearField(5);

  @$pb.TagNumber(6)
  InferenceRunLimits get limits => $_getN(5);
  @$pb.TagNumber(6)
  set limits(InferenceRunLimits value) => $_setField(6, value);
  @$pb.TagNumber(6)
  $core.bool hasLimits() => $_has(5);
  @$pb.TagNumber(6)
  void clearLimits() => $_clearField(6);
  @$pb.TagNumber(6)
  InferenceRunLimits ensureLimits() => $_ensure(5);

  @$pb.TagNumber(7)
  $core.int get calls => $_getIZ(6);
  @$pb.TagNumber(7)
  set calls($core.int value) => $_setUnsignedInt32(6, value);
  @$pb.TagNumber(7)
  $core.bool hasCalls() => $_has(6);
  @$pb.TagNumber(7)
  void clearCalls() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.int get taskId => $_getIZ(7);
  @$pb.TagNumber(8)
  set taskId($core.int value) => $_setUnsignedInt32(7, value);
  @$pb.TagNumber(8)
  $core.bool hasTaskId() => $_has(7);
  @$pb.TagNumber(8)
  void clearTaskId() => $_clearField(8);

  @$pb.TagNumber(9)
  $core.bool get ended => $_getBF(8);
  @$pb.TagNumber(9)
  set ended($core.bool value) => $_setBool(8, value);
  @$pb.TagNumber(9)
  $core.bool hasEnded() => $_has(8);
  @$pb.TagNumber(9)
  void clearEnded() => $_clearField(9);
}

class LocalInferenceQueue extends $pb.GeneratedMessage {
  factory LocalInferenceQueue({
    $core.Iterable<InferenceQueueRow>? rows,
  }) {
    final result = create();
    if (rows != null) result.rows.addAll(rows);
    return result;
  }

  LocalInferenceQueue._();

  factory LocalInferenceQueue.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory LocalInferenceQueue.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'LocalInferenceQueue',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..pPM<InferenceQueueRow>(1, _omitFieldNames ? '' : 'rows',
        subBuilder: InferenceQueueRow.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  LocalInferenceQueue clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  LocalInferenceQueue copyWith(void Function(LocalInferenceQueue) updates) =>
      super.copyWith((message) => updates(message as LocalInferenceQueue))
          as LocalInferenceQueue;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static LocalInferenceQueue create() => LocalInferenceQueue._();
  @$core.override
  LocalInferenceQueue createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static LocalInferenceQueue getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<LocalInferenceQueue>(create);
  static LocalInferenceQueue? _defaultInstance;

  @$pb.TagNumber(1)
  $pb.PbList<InferenceQueueRow> get rows => $_getList(0);
}

class Snapshot extends $pb.GeneratedMessage {
  factory Snapshot({
    Member? member,
    Model? model,
    $core.Iterable<TaskRow>? history,
    $core.int? total,
    $core.int? busyTask,
    Task? selected,
    $core.String? activityId,
    $core.Iterable<Team>? teams,
    $core.Iterable<$core.MapEntry<$core.int, $core.int>>? pendingByTeam,
    SessionView? session,
    DeviceProfile? device,
    DiscoveryView? discovery,
    HostCapabilities? capabilities,
    HostDirectory? hosts,
    Model? localModel,
    $core.bool? apiReady,
    $core.bool? apiDefault,
    TaskRecipient? taskRecipient,
    AcpService? acp,
    $core.Iterable<InferenceUsageEntry>? inferenceUsage,
    LocalInferenceQueue? inferenceQueue,
  }) {
    final result = create();
    if (member != null) result.member = member;
    if (model != null) result.model = model;
    if (history != null) result.history.addAll(history);
    if (total != null) result.total = total;
    if (busyTask != null) result.busyTask = busyTask;
    if (selected != null) result.selected = selected;
    if (activityId != null) result.activityId = activityId;
    if (teams != null) result.teams.addAll(teams);
    if (pendingByTeam != null) result.pendingByTeam.addEntries(pendingByTeam);
    if (session != null) result.session = session;
    if (device != null) result.device = device;
    if (discovery != null) result.discovery = discovery;
    if (capabilities != null) result.capabilities = capabilities;
    if (hosts != null) result.hosts = hosts;
    if (localModel != null) result.localModel = localModel;
    if (apiReady != null) result.apiReady = apiReady;
    if (apiDefault != null) result.apiDefault = apiDefault;
    if (taskRecipient != null) result.taskRecipient = taskRecipient;
    if (acp != null) result.acp = acp;
    if (inferenceUsage != null) result.inferenceUsage.addAll(inferenceUsage);
    if (inferenceQueue != null) result.inferenceQueue = inferenceQueue;
    return result;
  }

  Snapshot._();

  factory Snapshot.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory Snapshot.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Snapshot',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOM<Member>(1, _omitFieldNames ? '' : 'member', subBuilder: Member.create)
    ..aOM<Model>(2, _omitFieldNames ? '' : 'model', subBuilder: Model.create)
    ..pPM<TaskRow>(3, _omitFieldNames ? '' : 'history',
        subBuilder: TaskRow.create)
    ..aI(4, _omitFieldNames ? '' : 'total', fieldType: $pb.PbFieldType.OU3)
    ..aI(5, _omitFieldNames ? '' : 'busyTask', fieldType: $pb.PbFieldType.OU3)
    ..aOM<Task>(6, _omitFieldNames ? '' : 'selected', subBuilder: Task.create)
    ..aOS(7, _omitFieldNames ? '' : 'activityId')
    ..pPM<Team>(8, _omitFieldNames ? '' : 'teams', subBuilder: Team.create)
    ..m<$core.int, $core.int>(9, _omitFieldNames ? '' : 'pendingByTeam',
        entryClassName: 'Snapshot.PendingByTeamEntry',
        keyFieldType: $pb.PbFieldType.OU3,
        valueFieldType: $pb.PbFieldType.OU3,
        packageName: const $pb.PackageName('onagents.local.v3'))
    ..aOM<SessionView>(10, _omitFieldNames ? '' : 'session',
        subBuilder: SessionView.create)
    ..aOM<DeviceProfile>(11, _omitFieldNames ? '' : 'device',
        subBuilder: DeviceProfile.create)
    ..aOM<DiscoveryView>(12, _omitFieldNames ? '' : 'discovery',
        subBuilder: DiscoveryView.create)
    ..aOM<HostCapabilities>(13, _omitFieldNames ? '' : 'capabilities',
        subBuilder: HostCapabilities.create)
    ..aOM<HostDirectory>(14, _omitFieldNames ? '' : 'hosts',
        subBuilder: HostDirectory.create)
    ..aOM<Model>(15, _omitFieldNames ? '' : 'localModel',
        subBuilder: Model.create)
    ..aOB(16, _omitFieldNames ? '' : 'apiReady')
    ..aOB(17, _omitFieldNames ? '' : 'apiDefault')
    ..aOM<TaskRecipient>(18, _omitFieldNames ? '' : 'taskRecipient',
        subBuilder: TaskRecipient.create)
    ..aOM<AcpService>(19, _omitFieldNames ? '' : 'acp',
        subBuilder: AcpService.create)
    ..pPM<InferenceUsageEntry>(100, _omitFieldNames ? '' : 'inferenceUsage',
        subBuilder: InferenceUsageEntry.create)
    ..aOM<LocalInferenceQueue>(101, _omitFieldNames ? '' : 'inferenceQueue',
        subBuilder: LocalInferenceQueue.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Snapshot clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Snapshot copyWith(void Function(Snapshot) updates) =>
      super.copyWith((message) => updates(message as Snapshot)) as Snapshot;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Snapshot create() => Snapshot._();
  @$core.override
  Snapshot createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static Snapshot getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Snapshot>(create);
  static Snapshot? _defaultInstance;

  @$pb.TagNumber(1)
  Member get member => $_getN(0);
  @$pb.TagNumber(1)
  set member(Member value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasMember() => $_has(0);
  @$pb.TagNumber(1)
  void clearMember() => $_clearField(1);
  @$pb.TagNumber(1)
  Member ensureMember() => $_ensure(0);

  @$pb.TagNumber(2)
  Model get model => $_getN(1);
  @$pb.TagNumber(2)
  set model(Model value) => $_setField(2, value);
  @$pb.TagNumber(2)
  $core.bool hasModel() => $_has(1);
  @$pb.TagNumber(2)
  void clearModel() => $_clearField(2);
  @$pb.TagNumber(2)
  Model ensureModel() => $_ensure(1);

  @$pb.TagNumber(3)
  $pb.PbList<TaskRow> get history => $_getList(2);

  @$pb.TagNumber(4)
  $core.int get total => $_getIZ(3);
  @$pb.TagNumber(4)
  set total($core.int value) => $_setUnsignedInt32(3, value);
  @$pb.TagNumber(4)
  $core.bool hasTotal() => $_has(3);
  @$pb.TagNumber(4)
  void clearTotal() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.int get busyTask => $_getIZ(4);
  @$pb.TagNumber(5)
  set busyTask($core.int value) => $_setUnsignedInt32(4, value);
  @$pb.TagNumber(5)
  $core.bool hasBusyTask() => $_has(4);
  @$pb.TagNumber(5)
  void clearBusyTask() => $_clearField(5);

  @$pb.TagNumber(6)
  Task get selected => $_getN(5);
  @$pb.TagNumber(6)
  set selected(Task value) => $_setField(6, value);
  @$pb.TagNumber(6)
  $core.bool hasSelected() => $_has(5);
  @$pb.TagNumber(6)
  void clearSelected() => $_clearField(6);
  @$pb.TagNumber(6)
  Task ensureSelected() => $_ensure(5);

  @$pb.TagNumber(7)
  $core.String get activityId => $_getSZ(6);
  @$pb.TagNumber(7)
  set activityId($core.String value) => $_setString(6, value);
  @$pb.TagNumber(7)
  $core.bool hasActivityId() => $_has(6);
  @$pb.TagNumber(7)
  void clearActivityId() => $_clearField(7);

  @$pb.TagNumber(8)
  $pb.PbList<Team> get teams => $_getList(7);

  @$pb.TagNumber(9)
  $pb.PbMap<$core.int, $core.int> get pendingByTeam => $_getMap(8);

  @$pb.TagNumber(10)
  SessionView get session => $_getN(9);
  @$pb.TagNumber(10)
  set session(SessionView value) => $_setField(10, value);
  @$pb.TagNumber(10)
  $core.bool hasSession() => $_has(9);
  @$pb.TagNumber(10)
  void clearSession() => $_clearField(10);
  @$pb.TagNumber(10)
  SessionView ensureSession() => $_ensure(9);

  @$pb.TagNumber(11)
  DeviceProfile get device => $_getN(10);
  @$pb.TagNumber(11)
  set device(DeviceProfile value) => $_setField(11, value);
  @$pb.TagNumber(11)
  $core.bool hasDevice() => $_has(10);
  @$pb.TagNumber(11)
  void clearDevice() => $_clearField(11);
  @$pb.TagNumber(11)
  DeviceProfile ensureDevice() => $_ensure(10);

  @$pb.TagNumber(12)
  DiscoveryView get discovery => $_getN(11);
  @$pb.TagNumber(12)
  set discovery(DiscoveryView value) => $_setField(12, value);
  @$pb.TagNumber(12)
  $core.bool hasDiscovery() => $_has(11);
  @$pb.TagNumber(12)
  void clearDiscovery() => $_clearField(12);
  @$pb.TagNumber(12)
  DiscoveryView ensureDiscovery() => $_ensure(11);

  @$pb.TagNumber(13)
  HostCapabilities get capabilities => $_getN(12);
  @$pb.TagNumber(13)
  set capabilities(HostCapabilities value) => $_setField(13, value);
  @$pb.TagNumber(13)
  $core.bool hasCapabilities() => $_has(12);
  @$pb.TagNumber(13)
  void clearCapabilities() => $_clearField(13);
  @$pb.TagNumber(13)
  HostCapabilities ensureCapabilities() => $_ensure(12);

  @$pb.TagNumber(14)
  HostDirectory get hosts => $_getN(13);
  @$pb.TagNumber(14)
  set hosts(HostDirectory value) => $_setField(14, value);
  @$pb.TagNumber(14)
  $core.bool hasHosts() => $_has(13);
  @$pb.TagNumber(14)
  void clearHosts() => $_clearField(14);
  @$pb.TagNumber(14)
  HostDirectory ensureHosts() => $_ensure(13);

  @$pb.TagNumber(15)
  Model get localModel => $_getN(14);
  @$pb.TagNumber(15)
  set localModel(Model value) => $_setField(15, value);
  @$pb.TagNumber(15)
  $core.bool hasLocalModel() => $_has(14);
  @$pb.TagNumber(15)
  void clearLocalModel() => $_clearField(15);
  @$pb.TagNumber(15)
  Model ensureLocalModel() => $_ensure(14);

  @$pb.TagNumber(16)
  $core.bool get apiReady => $_getBF(15);
  @$pb.TagNumber(16)
  set apiReady($core.bool value) => $_setBool(15, value);
  @$pb.TagNumber(16)
  $core.bool hasApiReady() => $_has(15);
  @$pb.TagNumber(16)
  void clearApiReady() => $_clearField(16);

  @$pb.TagNumber(17)
  $core.bool get apiDefault => $_getBF(16);
  @$pb.TagNumber(17)
  set apiDefault($core.bool value) => $_setBool(16, value);
  @$pb.TagNumber(17)
  $core.bool hasApiDefault() => $_has(16);
  @$pb.TagNumber(17)
  void clearApiDefault() => $_clearField(17);

  @$pb.TagNumber(18)
  TaskRecipient get taskRecipient => $_getN(17);
  @$pb.TagNumber(18)
  set taskRecipient(TaskRecipient value) => $_setField(18, value);
  @$pb.TagNumber(18)
  $core.bool hasTaskRecipient() => $_has(17);
  @$pb.TagNumber(18)
  void clearTaskRecipient() => $_clearField(18);
  @$pb.TagNumber(18)
  TaskRecipient ensureTaskRecipient() => $_ensure(17);

  @$pb.TagNumber(19)
  AcpService get acp => $_getN(18);
  @$pb.TagNumber(19)
  set acp(AcpService value) => $_setField(19, value);
  @$pb.TagNumber(19)
  $core.bool hasAcp() => $_has(18);
  @$pb.TagNumber(19)
  void clearAcp() => $_clearField(19);
  @$pb.TagNumber(19)
  AcpService ensureAcp() => $_ensure(18);

  @$pb.TagNumber(100)
  $pb.PbList<InferenceUsageEntry> get inferenceUsage => $_getList(19);

  @$pb.TagNumber(101)
  LocalInferenceQueue get inferenceQueue => $_getN(20);
  @$pb.TagNumber(101)
  set inferenceQueue(LocalInferenceQueue value) => $_setField(101, value);
  @$pb.TagNumber(101)
  $core.bool hasInferenceQueue() => $_has(20);
  @$pb.TagNumber(101)
  void clearInferenceQueue() => $_clearField(101);
  @$pb.TagNumber(101)
  LocalInferenceQueue ensureInferenceQueue() => $_ensure(20);
}

class Reply extends $pb.GeneratedMessage {
  factory Reply({
    $core.int? version,
    $core.String? error,
    Snapshot? snapshot,
    $core.bool? stopping,
    ConversationView? conversation,
    LinkState? accountLink,
    InspectionResult? inspection,
    DeviceNameResult? deviceName,
    HarnessDirectory? harness,
    ArchiveResult? archive,
    ModelReport? deviceModels,
    ToolAccessReply? toolAccess,
    AttachmentReply? attachment,
  }) {
    final result = create();
    if (version != null) result.version = version;
    if (error != null) result.error = error;
    if (snapshot != null) result.snapshot = snapshot;
    if (stopping != null) result.stopping = stopping;
    if (conversation != null) result.conversation = conversation;
    if (accountLink != null) result.accountLink = accountLink;
    if (inspection != null) result.inspection = inspection;
    if (deviceName != null) result.deviceName = deviceName;
    if (harness != null) result.harness = harness;
    if (archive != null) result.archive = archive;
    if (deviceModels != null) result.deviceModels = deviceModels;
    if (toolAccess != null) result.toolAccess = toolAccess;
    if (attachment != null) result.attachment = attachment;
    return result;
  }

  Reply._();

  factory Reply.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory Reply.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Reply',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aI(1, _omitFieldNames ? '' : 'version', fieldType: $pb.PbFieldType.OU3)
    ..aOS(2, _omitFieldNames ? '' : 'error')
    ..aOM<Snapshot>(3, _omitFieldNames ? '' : 'snapshot',
        subBuilder: Snapshot.create)
    ..aOB(4, _omitFieldNames ? '' : 'stopping')
    ..aOM<ConversationView>(5, _omitFieldNames ? '' : 'conversation',
        subBuilder: ConversationView.create)
    ..aOM<LinkState>(6, _omitFieldNames ? '' : 'accountLink',
        subBuilder: LinkState.create)
    ..aOM<InspectionResult>(7, _omitFieldNames ? '' : 'inspection',
        subBuilder: InspectionResult.create)
    ..aOM<DeviceNameResult>(8, _omitFieldNames ? '' : 'deviceName',
        subBuilder: DeviceNameResult.create)
    ..aOM<HarnessDirectory>(150, _omitFieldNames ? '' : 'harness',
        subBuilder: HarnessDirectory.create)
    ..aOM<ArchiveResult>(220, _omitFieldNames ? '' : 'archive',
        subBuilder: ArchiveResult.create)
    ..aOM<ModelReport>(240, _omitFieldNames ? '' : 'deviceModels',
        subBuilder: ModelReport.create)
    ..aOM<ToolAccessReply>(260, _omitFieldNames ? '' : 'toolAccess',
        subBuilder: ToolAccessReply.create)
    ..aOM<AttachmentReply>(270, _omitFieldNames ? '' : 'attachment',
        subBuilder: AttachmentReply.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Reply clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Reply copyWith(void Function(Reply) updates) =>
      super.copyWith((message) => updates(message as Reply)) as Reply;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Reply create() => Reply._();
  @$core.override
  Reply createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static Reply getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Reply>(create);
  static Reply? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get version => $_getIZ(0);
  @$pb.TagNumber(1)
  set version($core.int value) => $_setUnsignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasVersion() => $_has(0);
  @$pb.TagNumber(1)
  void clearVersion() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get error => $_getSZ(1);
  @$pb.TagNumber(2)
  set error($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasError() => $_has(1);
  @$pb.TagNumber(2)
  void clearError() => $_clearField(2);

  @$pb.TagNumber(3)
  Snapshot get snapshot => $_getN(2);
  @$pb.TagNumber(3)
  set snapshot(Snapshot value) => $_setField(3, value);
  @$pb.TagNumber(3)
  $core.bool hasSnapshot() => $_has(2);
  @$pb.TagNumber(3)
  void clearSnapshot() => $_clearField(3);
  @$pb.TagNumber(3)
  Snapshot ensureSnapshot() => $_ensure(2);

  @$pb.TagNumber(4)
  $core.bool get stopping => $_getBF(3);
  @$pb.TagNumber(4)
  set stopping($core.bool value) => $_setBool(3, value);
  @$pb.TagNumber(4)
  $core.bool hasStopping() => $_has(3);
  @$pb.TagNumber(4)
  void clearStopping() => $_clearField(4);

  @$pb.TagNumber(5)
  ConversationView get conversation => $_getN(4);
  @$pb.TagNumber(5)
  set conversation(ConversationView value) => $_setField(5, value);
  @$pb.TagNumber(5)
  $core.bool hasConversation() => $_has(4);
  @$pb.TagNumber(5)
  void clearConversation() => $_clearField(5);
  @$pb.TagNumber(5)
  ConversationView ensureConversation() => $_ensure(4);

  @$pb.TagNumber(6)
  LinkState get accountLink => $_getN(5);
  @$pb.TagNumber(6)
  set accountLink(LinkState value) => $_setField(6, value);
  @$pb.TagNumber(6)
  $core.bool hasAccountLink() => $_has(5);
  @$pb.TagNumber(6)
  void clearAccountLink() => $_clearField(6);
  @$pb.TagNumber(6)
  LinkState ensureAccountLink() => $_ensure(5);

  @$pb.TagNumber(7)
  InspectionResult get inspection => $_getN(6);
  @$pb.TagNumber(7)
  set inspection(InspectionResult value) => $_setField(7, value);
  @$pb.TagNumber(7)
  $core.bool hasInspection() => $_has(6);
  @$pb.TagNumber(7)
  void clearInspection() => $_clearField(7);
  @$pb.TagNumber(7)
  InspectionResult ensureInspection() => $_ensure(6);

  @$pb.TagNumber(8)
  DeviceNameResult get deviceName => $_getN(7);
  @$pb.TagNumber(8)
  set deviceName(DeviceNameResult value) => $_setField(8, value);
  @$pb.TagNumber(8)
  $core.bool hasDeviceName() => $_has(7);
  @$pb.TagNumber(8)
  void clearDeviceName() => $_clearField(8);
  @$pb.TagNumber(8)
  DeviceNameResult ensureDeviceName() => $_ensure(7);

  @$pb.TagNumber(150)
  HarnessDirectory get harness => $_getN(8);
  @$pb.TagNumber(150)
  set harness(HarnessDirectory value) => $_setField(150, value);
  @$pb.TagNumber(150)
  $core.bool hasHarness() => $_has(8);
  @$pb.TagNumber(150)
  void clearHarness() => $_clearField(150);
  @$pb.TagNumber(150)
  HarnessDirectory ensureHarness() => $_ensure(8);

  @$pb.TagNumber(220)
  ArchiveResult get archive => $_getN(9);
  @$pb.TagNumber(220)
  set archive(ArchiveResult value) => $_setField(220, value);
  @$pb.TagNumber(220)
  $core.bool hasArchive() => $_has(9);
  @$pb.TagNumber(220)
  void clearArchive() => $_clearField(220);
  @$pb.TagNumber(220)
  ArchiveResult ensureArchive() => $_ensure(9);

  @$pb.TagNumber(240)
  ModelReport get deviceModels => $_getN(10);
  @$pb.TagNumber(240)
  set deviceModels(ModelReport value) => $_setField(240, value);
  @$pb.TagNumber(240)
  $core.bool hasDeviceModels() => $_has(10);
  @$pb.TagNumber(240)
  void clearDeviceModels() => $_clearField(240);
  @$pb.TagNumber(240)
  ModelReport ensureDeviceModels() => $_ensure(10);

  @$pb.TagNumber(260)
  ToolAccessReply get toolAccess => $_getN(11);
  @$pb.TagNumber(260)
  set toolAccess(ToolAccessReply value) => $_setField(260, value);
  @$pb.TagNumber(260)
  $core.bool hasToolAccess() => $_has(11);
  @$pb.TagNumber(260)
  void clearToolAccess() => $_clearField(260);
  @$pb.TagNumber(260)
  ToolAccessReply ensureToolAccess() => $_ensure(11);

  @$pb.TagNumber(270)
  AttachmentReply get attachment => $_getN(12);
  @$pb.TagNumber(270)
  set attachment(AttachmentReply value) => $_setField(270, value);
  @$pb.TagNumber(270)
  $core.bool hasAttachment() => $_has(12);
  @$pb.TagNumber(270)
  void clearAttachment() => $_clearField(270);
  @$pb.TagNumber(270)
  AttachmentReply ensureAttachment() => $_ensure(12);
}

class AttachmentCommand extends $pb.GeneratedMessage {
  factory AttachmentCommand({
    $core.String? owner,
    $core.String? deviceId,
    $core.String? hostId,
    AttachmentAction? action,
    $core.String? requestId,
    $core.String? id,
    $core.int? revision,
    ToolAccessCommand? source,
  }) {
    final result = create();
    if (owner != null) result.owner = owner;
    if (deviceId != null) result.deviceId = deviceId;
    if (hostId != null) result.hostId = hostId;
    if (action != null) result.action = action;
    if (requestId != null) result.requestId = requestId;
    if (id != null) result.id = id;
    if (revision != null) result.revision = revision;
    if (source != null) result.source = source;
    return result;
  }

  AttachmentCommand._();

  factory AttachmentCommand.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory AttachmentCommand.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'AttachmentCommand',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'owner')
    ..aOS(2, _omitFieldNames ? '' : 'deviceId')
    ..aOS(3, _omitFieldNames ? '' : 'hostId')
    ..aE<AttachmentAction>(4, _omitFieldNames ? '' : 'action',
        enumValues: AttachmentAction.values)
    ..aOS(5, _omitFieldNames ? '' : 'requestId')
    ..aOS(6, _omitFieldNames ? '' : 'id')
    ..aI(7, _omitFieldNames ? '' : 'revision', fieldType: $pb.PbFieldType.OU3)
    ..aOM<ToolAccessCommand>(8, _omitFieldNames ? '' : 'source',
        subBuilder: ToolAccessCommand.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  AttachmentCommand clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  AttachmentCommand copyWith(void Function(AttachmentCommand) updates) =>
      super.copyWith((message) => updates(message as AttachmentCommand))
          as AttachmentCommand;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static AttachmentCommand create() => AttachmentCommand._();
  @$core.override
  AttachmentCommand createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static AttachmentCommand getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<AttachmentCommand>(create);
  static AttachmentCommand? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get owner => $_getSZ(0);
  @$pb.TagNumber(1)
  set owner($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasOwner() => $_has(0);
  @$pb.TagNumber(1)
  void clearOwner() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get deviceId => $_getSZ(1);
  @$pb.TagNumber(2)
  set deviceId($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasDeviceId() => $_has(1);
  @$pb.TagNumber(2)
  void clearDeviceId() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get hostId => $_getSZ(2);
  @$pb.TagNumber(3)
  set hostId($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasHostId() => $_has(2);
  @$pb.TagNumber(3)
  void clearHostId() => $_clearField(3);

  @$pb.TagNumber(4)
  AttachmentAction get action => $_getN(3);
  @$pb.TagNumber(4)
  set action(AttachmentAction value) => $_setField(4, value);
  @$pb.TagNumber(4)
  $core.bool hasAction() => $_has(3);
  @$pb.TagNumber(4)
  void clearAction() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get requestId => $_getSZ(4);
  @$pb.TagNumber(5)
  set requestId($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasRequestId() => $_has(4);
  @$pb.TagNumber(5)
  void clearRequestId() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get id => $_getSZ(5);
  @$pb.TagNumber(6)
  set id($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasId() => $_has(5);
  @$pb.TagNumber(6)
  void clearId() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.int get revision => $_getIZ(6);
  @$pb.TagNumber(7)
  set revision($core.int value) => $_setUnsignedInt32(6, value);
  @$pb.TagNumber(7)
  $core.bool hasRevision() => $_has(6);
  @$pb.TagNumber(7)
  void clearRevision() => $_clearField(7);

  @$pb.TagNumber(8)
  ToolAccessCommand get source => $_getN(7);
  @$pb.TagNumber(8)
  set source(ToolAccessCommand value) => $_setField(8, value);
  @$pb.TagNumber(8)
  $core.bool hasSource() => $_has(7);
  @$pb.TagNumber(8)
  void clearSource() => $_clearField(8);
  @$pb.TagNumber(8)
  ToolAccessCommand ensureSource() => $_ensure(7);
}

class AttachmentCard extends $pb.GeneratedMessage {
  factory AttachmentCard({
    $core.String? id,
    $core.int? revision,
    $core.String? name,
    $core.String? mediaType,
    $core.int? bytes,
    $core.int? expires,
    AccessKind? kind,
  }) {
    final result = create();
    if (id != null) result.id = id;
    if (revision != null) result.revision = revision;
    if (name != null) result.name = name;
    if (mediaType != null) result.mediaType = mediaType;
    if (bytes != null) result.bytes = bytes;
    if (expires != null) result.expires = expires;
    if (kind != null) result.kind = kind;
    return result;
  }

  AttachmentCard._();

  factory AttachmentCard.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory AttachmentCard.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'AttachmentCard',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'id')
    ..aI(2, _omitFieldNames ? '' : 'revision', fieldType: $pb.PbFieldType.OU3)
    ..aOS(3, _omitFieldNames ? '' : 'name')
    ..aOS(4, _omitFieldNames ? '' : 'mediaType')
    ..aI(5, _omitFieldNames ? '' : 'bytes', fieldType: $pb.PbFieldType.OU3)
    ..aI(6, _omitFieldNames ? '' : 'expires', fieldType: $pb.PbFieldType.OU3)
    ..aE<AccessKind>(7, _omitFieldNames ? '' : 'kind',
        enumValues: AccessKind.values)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  AttachmentCard clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  AttachmentCard copyWith(void Function(AttachmentCard) updates) =>
      super.copyWith((message) => updates(message as AttachmentCard))
          as AttachmentCard;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static AttachmentCard create() => AttachmentCard._();
  @$core.override
  AttachmentCard createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static AttachmentCard getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<AttachmentCard>(create);
  static AttachmentCard? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get id => $_getSZ(0);
  @$pb.TagNumber(1)
  set id($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasId() => $_has(0);
  @$pb.TagNumber(1)
  void clearId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.int get revision => $_getIZ(1);
  @$pb.TagNumber(2)
  set revision($core.int value) => $_setUnsignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasRevision() => $_has(1);
  @$pb.TagNumber(2)
  void clearRevision() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get name => $_getSZ(2);
  @$pb.TagNumber(3)
  set name($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasName() => $_has(2);
  @$pb.TagNumber(3)
  void clearName() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get mediaType => $_getSZ(3);
  @$pb.TagNumber(4)
  set mediaType($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasMediaType() => $_has(3);
  @$pb.TagNumber(4)
  void clearMediaType() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.int get bytes => $_getIZ(4);
  @$pb.TagNumber(5)
  set bytes($core.int value) => $_setUnsignedInt32(4, value);
  @$pb.TagNumber(5)
  $core.bool hasBytes() => $_has(4);
  @$pb.TagNumber(5)
  void clearBytes() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.int get expires => $_getIZ(5);
  @$pb.TagNumber(6)
  set expires($core.int value) => $_setUnsignedInt32(5, value);
  @$pb.TagNumber(6)
  $core.bool hasExpires() => $_has(5);
  @$pb.TagNumber(6)
  void clearExpires() => $_clearField(6);

  @$pb.TagNumber(7)
  AccessKind get kind => $_getN(6);
  @$pb.TagNumber(7)
  set kind(AccessKind value) => $_setField(7, value);
  @$pb.TagNumber(7)
  $core.bool hasKind() => $_has(6);
  @$pb.TagNumber(7)
  void clearKind() => $_clearField(7);
}

class AttachmentReply extends $pb.GeneratedMessage {
  factory AttachmentReply({
    AttachmentState? state,
    $core.Iterable<AttachmentCard>? cards,
    $core.String? requestId,
    $core.List<$core.int>? content,
    $core.int? leaseSeconds,
  }) {
    final result = create();
    if (state != null) result.state = state;
    if (cards != null) result.cards.addAll(cards);
    if (requestId != null) result.requestId = requestId;
    if (content != null) result.content = content;
    if (leaseSeconds != null) result.leaseSeconds = leaseSeconds;
    return result;
  }

  AttachmentReply._();

  factory AttachmentReply.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory AttachmentReply.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'AttachmentReply',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aE<AttachmentState>(1, _omitFieldNames ? '' : 'state',
        enumValues: AttachmentState.values)
    ..pPM<AttachmentCard>(2, _omitFieldNames ? '' : 'cards',
        subBuilder: AttachmentCard.create)
    ..aOS(3, _omitFieldNames ? '' : 'requestId')
    ..a<$core.List<$core.int>>(
        4, _omitFieldNames ? '' : 'content', $pb.PbFieldType.OY)
    ..aI(5, _omitFieldNames ? '' : 'leaseSeconds',
        fieldType: $pb.PbFieldType.OU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  AttachmentReply clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  AttachmentReply copyWith(void Function(AttachmentReply) updates) =>
      super.copyWith((message) => updates(message as AttachmentReply))
          as AttachmentReply;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static AttachmentReply create() => AttachmentReply._();
  @$core.override
  AttachmentReply createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static AttachmentReply getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<AttachmentReply>(create);
  static AttachmentReply? _defaultInstance;

  @$pb.TagNumber(1)
  AttachmentState get state => $_getN(0);
  @$pb.TagNumber(1)
  set state(AttachmentState value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasState() => $_has(0);
  @$pb.TagNumber(1)
  void clearState() => $_clearField(1);

  @$pb.TagNumber(2)
  $pb.PbList<AttachmentCard> get cards => $_getList(1);

  @$pb.TagNumber(3)
  $core.String get requestId => $_getSZ(2);
  @$pb.TagNumber(3)
  set requestId($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasRequestId() => $_has(2);
  @$pb.TagNumber(3)
  void clearRequestId() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.List<$core.int> get content => $_getN(3);
  @$pb.TagNumber(4)
  set content($core.List<$core.int> value) => $_setBytes(3, value);
  @$pb.TagNumber(4)
  $core.bool hasContent() => $_has(3);
  @$pb.TagNumber(4)
  void clearContent() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.int get leaseSeconds => $_getIZ(4);
  @$pb.TagNumber(5)
  set leaseSeconds($core.int value) => $_setUnsignedInt32(4, value);
  @$pb.TagNumber(5)
  $core.bool hasLeaseSeconds() => $_has(4);
  @$pb.TagNumber(5)
  void clearLeaseSeconds() => $_clearField(5);
}

class ToolAccessCommand extends $pb.GeneratedMessage {
  factory ToolAccessCommand({
    $core.String? owner,
    $core.String? agentId,
    $core.int? taskId,
    $core.int? revision,
    AccessAction? action,
    $core.String? receipt,
    AccessKind? kind,
    $core.String? directory,
    $core.String? target,
    $core.String? text,
    $core.int? seconds,
    $core.List<$core.int>? directoryBookmark,
    $core.List<$core.int>? fileBookmark,
  }) {
    final result = create();
    if (owner != null) result.owner = owner;
    if (agentId != null) result.agentId = agentId;
    if (taskId != null) result.taskId = taskId;
    if (revision != null) result.revision = revision;
    if (action != null) result.action = action;
    if (receipt != null) result.receipt = receipt;
    if (kind != null) result.kind = kind;
    if (directory != null) result.directory = directory;
    if (target != null) result.target = target;
    if (text != null) result.text = text;
    if (seconds != null) result.seconds = seconds;
    if (directoryBookmark != null) result.directoryBookmark = directoryBookmark;
    if (fileBookmark != null) result.fileBookmark = fileBookmark;
    return result;
  }

  ToolAccessCommand._();

  factory ToolAccessCommand.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ToolAccessCommand.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ToolAccessCommand',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'owner')
    ..aOS(2, _omitFieldNames ? '' : 'agentId')
    ..aI(3, _omitFieldNames ? '' : 'taskId', fieldType: $pb.PbFieldType.OU3)
    ..aI(4, _omitFieldNames ? '' : 'revision', fieldType: $pb.PbFieldType.OU3)
    ..aE<AccessAction>(5, _omitFieldNames ? '' : 'action',
        enumValues: AccessAction.values)
    ..aOS(6, _omitFieldNames ? '' : 'receipt')
    ..aE<AccessKind>(7, _omitFieldNames ? '' : 'kind',
        enumValues: AccessKind.values)
    ..aOS(8, _omitFieldNames ? '' : 'directory')
    ..aOS(9, _omitFieldNames ? '' : 'target')
    ..aOS(10, _omitFieldNames ? '' : 'text')
    ..aI(11, _omitFieldNames ? '' : 'seconds', fieldType: $pb.PbFieldType.OU3)
    ..a<$core.List<$core.int>>(
        12, _omitFieldNames ? '' : 'directoryBookmark', $pb.PbFieldType.OY)
    ..a<$core.List<$core.int>>(
        13, _omitFieldNames ? '' : 'fileBookmark', $pb.PbFieldType.OY)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ToolAccessCommand clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ToolAccessCommand copyWith(void Function(ToolAccessCommand) updates) =>
      super.copyWith((message) => updates(message as ToolAccessCommand))
          as ToolAccessCommand;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ToolAccessCommand create() => ToolAccessCommand._();
  @$core.override
  ToolAccessCommand createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ToolAccessCommand getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ToolAccessCommand>(create);
  static ToolAccessCommand? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get owner => $_getSZ(0);
  @$pb.TagNumber(1)
  set owner($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasOwner() => $_has(0);
  @$pb.TagNumber(1)
  void clearOwner() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get agentId => $_getSZ(1);
  @$pb.TagNumber(2)
  set agentId($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasAgentId() => $_has(1);
  @$pb.TagNumber(2)
  void clearAgentId() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.int get taskId => $_getIZ(2);
  @$pb.TagNumber(3)
  set taskId($core.int value) => $_setUnsignedInt32(2, value);
  @$pb.TagNumber(3)
  $core.bool hasTaskId() => $_has(2);
  @$pb.TagNumber(3)
  void clearTaskId() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.int get revision => $_getIZ(3);
  @$pb.TagNumber(4)
  set revision($core.int value) => $_setUnsignedInt32(3, value);
  @$pb.TagNumber(4)
  $core.bool hasRevision() => $_has(3);
  @$pb.TagNumber(4)
  void clearRevision() => $_clearField(4);

  @$pb.TagNumber(5)
  AccessAction get action => $_getN(4);
  @$pb.TagNumber(5)
  set action(AccessAction value) => $_setField(5, value);
  @$pb.TagNumber(5)
  $core.bool hasAction() => $_has(4);
  @$pb.TagNumber(5)
  void clearAction() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get receipt => $_getSZ(5);
  @$pb.TagNumber(6)
  set receipt($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasReceipt() => $_has(5);
  @$pb.TagNumber(6)
  void clearReceipt() => $_clearField(6);

  @$pb.TagNumber(7)
  AccessKind get kind => $_getN(6);
  @$pb.TagNumber(7)
  set kind(AccessKind value) => $_setField(7, value);
  @$pb.TagNumber(7)
  $core.bool hasKind() => $_has(6);
  @$pb.TagNumber(7)
  void clearKind() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.String get directory => $_getSZ(7);
  @$pb.TagNumber(8)
  set directory($core.String value) => $_setString(7, value);
  @$pb.TagNumber(8)
  $core.bool hasDirectory() => $_has(7);
  @$pb.TagNumber(8)
  void clearDirectory() => $_clearField(8);

  @$pb.TagNumber(9)
  $core.String get target => $_getSZ(8);
  @$pb.TagNumber(9)
  set target($core.String value) => $_setString(8, value);
  @$pb.TagNumber(9)
  $core.bool hasTarget() => $_has(8);
  @$pb.TagNumber(9)
  void clearTarget() => $_clearField(9);

  @$pb.TagNumber(10)
  $core.String get text => $_getSZ(9);
  @$pb.TagNumber(10)
  set text($core.String value) => $_setString(9, value);
  @$pb.TagNumber(10)
  $core.bool hasText() => $_has(9);
  @$pb.TagNumber(10)
  void clearText() => $_clearField(10);

  @$pb.TagNumber(11)
  $core.int get seconds => $_getIZ(10);
  @$pb.TagNumber(11)
  set seconds($core.int value) => $_setUnsignedInt32(10, value);
  @$pb.TagNumber(11)
  $core.bool hasSeconds() => $_has(10);
  @$pb.TagNumber(11)
  void clearSeconds() => $_clearField(11);

  @$pb.TagNumber(12)
  $core.List<$core.int> get directoryBookmark => $_getN(11);
  @$pb.TagNumber(12)
  set directoryBookmark($core.List<$core.int> value) => $_setBytes(11, value);
  @$pb.TagNumber(12)
  $core.bool hasDirectoryBookmark() => $_has(11);
  @$pb.TagNumber(12)
  void clearDirectoryBookmark() => $_clearField(12);

  @$pb.TagNumber(13)
  $core.List<$core.int> get fileBookmark => $_getN(12);
  @$pb.TagNumber(13)
  set fileBookmark($core.List<$core.int> value) => $_setBytes(12, value);
  @$pb.TagNumber(13)
  $core.bool hasFileBookmark() => $_has(12);
  @$pb.TagNumber(13)
  void clearFileBookmark() => $_clearField(13);
}

class AccessReceipt extends $pb.GeneratedMessage {
  factory AccessReceipt({
    $core.String? id,
    AccessKind? kind,
    AccessPhase? phase,
    $core.int? created,
    $core.int? expires,
    $core.String? actor,
    $core.String? target,
    $core.String? location,
    $core.String? impact,
    $core.String? recipient,
    $core.int? bytes,
    $core.int? seconds,
    $core.int? timeoutSeconds,
    $core.String? command,
    $core.String? recovery,
    $core.String? issue,
    $core.int? revision,
  }) {
    final result = create();
    if (id != null) result.id = id;
    if (kind != null) result.kind = kind;
    if (phase != null) result.phase = phase;
    if (created != null) result.created = created;
    if (expires != null) result.expires = expires;
    if (actor != null) result.actor = actor;
    if (target != null) result.target = target;
    if (location != null) result.location = location;
    if (impact != null) result.impact = impact;
    if (recipient != null) result.recipient = recipient;
    if (bytes != null) result.bytes = bytes;
    if (seconds != null) result.seconds = seconds;
    if (timeoutSeconds != null) result.timeoutSeconds = timeoutSeconds;
    if (command != null) result.command = command;
    if (recovery != null) result.recovery = recovery;
    if (issue != null) result.issue = issue;
    if (revision != null) result.revision = revision;
    return result;
  }

  AccessReceipt._();

  factory AccessReceipt.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory AccessReceipt.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'AccessReceipt',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'id')
    ..aE<AccessKind>(2, _omitFieldNames ? '' : 'kind',
        enumValues: AccessKind.values)
    ..aE<AccessPhase>(3, _omitFieldNames ? '' : 'phase',
        enumValues: AccessPhase.values)
    ..aI(4, _omitFieldNames ? '' : 'created', fieldType: $pb.PbFieldType.OU3)
    ..aI(5, _omitFieldNames ? '' : 'expires', fieldType: $pb.PbFieldType.OU3)
    ..aOS(6, _omitFieldNames ? '' : 'actor')
    ..aOS(7, _omitFieldNames ? '' : 'target')
    ..aOS(8, _omitFieldNames ? '' : 'location')
    ..aOS(9, _omitFieldNames ? '' : 'impact')
    ..aOS(10, _omitFieldNames ? '' : 'recipient')
    ..aI(11, _omitFieldNames ? '' : 'bytes', fieldType: $pb.PbFieldType.OU3)
    ..aI(12, _omitFieldNames ? '' : 'seconds', fieldType: $pb.PbFieldType.OU3)
    ..aI(13, _omitFieldNames ? '' : 'timeoutSeconds',
        fieldType: $pb.PbFieldType.OU3)
    ..aOS(14, _omitFieldNames ? '' : 'command')
    ..aOS(15, _omitFieldNames ? '' : 'recovery')
    ..aOS(16, _omitFieldNames ? '' : 'issue')
    ..aI(17, _omitFieldNames ? '' : 'revision', fieldType: $pb.PbFieldType.OU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  AccessReceipt clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  AccessReceipt copyWith(void Function(AccessReceipt) updates) =>
      super.copyWith((message) => updates(message as AccessReceipt))
          as AccessReceipt;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static AccessReceipt create() => AccessReceipt._();
  @$core.override
  AccessReceipt createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static AccessReceipt getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<AccessReceipt>(create);
  static AccessReceipt? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get id => $_getSZ(0);
  @$pb.TagNumber(1)
  set id($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasId() => $_has(0);
  @$pb.TagNumber(1)
  void clearId() => $_clearField(1);

  @$pb.TagNumber(2)
  AccessKind get kind => $_getN(1);
  @$pb.TagNumber(2)
  set kind(AccessKind value) => $_setField(2, value);
  @$pb.TagNumber(2)
  $core.bool hasKind() => $_has(1);
  @$pb.TagNumber(2)
  void clearKind() => $_clearField(2);

  @$pb.TagNumber(3)
  AccessPhase get phase => $_getN(2);
  @$pb.TagNumber(3)
  set phase(AccessPhase value) => $_setField(3, value);
  @$pb.TagNumber(3)
  $core.bool hasPhase() => $_has(2);
  @$pb.TagNumber(3)
  void clearPhase() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.int get created => $_getIZ(3);
  @$pb.TagNumber(4)
  set created($core.int value) => $_setUnsignedInt32(3, value);
  @$pb.TagNumber(4)
  $core.bool hasCreated() => $_has(3);
  @$pb.TagNumber(4)
  void clearCreated() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.int get expires => $_getIZ(4);
  @$pb.TagNumber(5)
  set expires($core.int value) => $_setUnsignedInt32(4, value);
  @$pb.TagNumber(5)
  $core.bool hasExpires() => $_has(4);
  @$pb.TagNumber(5)
  void clearExpires() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get actor => $_getSZ(5);
  @$pb.TagNumber(6)
  set actor($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasActor() => $_has(5);
  @$pb.TagNumber(6)
  void clearActor() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.String get target => $_getSZ(6);
  @$pb.TagNumber(7)
  set target($core.String value) => $_setString(6, value);
  @$pb.TagNumber(7)
  $core.bool hasTarget() => $_has(6);
  @$pb.TagNumber(7)
  void clearTarget() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.String get location => $_getSZ(7);
  @$pb.TagNumber(8)
  set location($core.String value) => $_setString(7, value);
  @$pb.TagNumber(8)
  $core.bool hasLocation() => $_has(7);
  @$pb.TagNumber(8)
  void clearLocation() => $_clearField(8);

  @$pb.TagNumber(9)
  $core.String get impact => $_getSZ(8);
  @$pb.TagNumber(9)
  set impact($core.String value) => $_setString(8, value);
  @$pb.TagNumber(9)
  $core.bool hasImpact() => $_has(8);
  @$pb.TagNumber(9)
  void clearImpact() => $_clearField(9);

  @$pb.TagNumber(10)
  $core.String get recipient => $_getSZ(9);
  @$pb.TagNumber(10)
  set recipient($core.String value) => $_setString(9, value);
  @$pb.TagNumber(10)
  $core.bool hasRecipient() => $_has(9);
  @$pb.TagNumber(10)
  void clearRecipient() => $_clearField(10);

  @$pb.TagNumber(11)
  $core.int get bytes => $_getIZ(10);
  @$pb.TagNumber(11)
  set bytes($core.int value) => $_setUnsignedInt32(10, value);
  @$pb.TagNumber(11)
  $core.bool hasBytes() => $_has(10);
  @$pb.TagNumber(11)
  void clearBytes() => $_clearField(11);

  @$pb.TagNumber(12)
  $core.int get seconds => $_getIZ(11);
  @$pb.TagNumber(12)
  set seconds($core.int value) => $_setUnsignedInt32(11, value);
  @$pb.TagNumber(12)
  $core.bool hasSeconds() => $_has(11);
  @$pb.TagNumber(12)
  void clearSeconds() => $_clearField(12);

  @$pb.TagNumber(13)
  $core.int get timeoutSeconds => $_getIZ(12);
  @$pb.TagNumber(13)
  set timeoutSeconds($core.int value) => $_setUnsignedInt32(12, value);
  @$pb.TagNumber(13)
  $core.bool hasTimeoutSeconds() => $_has(12);
  @$pb.TagNumber(13)
  void clearTimeoutSeconds() => $_clearField(13);

  @$pb.TagNumber(14)
  $core.String get command => $_getSZ(13);
  @$pb.TagNumber(14)
  set command($core.String value) => $_setString(13, value);
  @$pb.TagNumber(14)
  $core.bool hasCommand() => $_has(13);
  @$pb.TagNumber(14)
  void clearCommand() => $_clearField(14);

  @$pb.TagNumber(15)
  $core.String get recovery => $_getSZ(14);
  @$pb.TagNumber(15)
  set recovery($core.String value) => $_setString(14, value);
  @$pb.TagNumber(15)
  $core.bool hasRecovery() => $_has(14);
  @$pb.TagNumber(15)
  void clearRecovery() => $_clearField(15);

  @$pb.TagNumber(16)
  $core.String get issue => $_getSZ(15);
  @$pb.TagNumber(16)
  set issue($core.String value) => $_setString(15, value);
  @$pb.TagNumber(16)
  $core.bool hasIssue() => $_has(15);
  @$pb.TagNumber(16)
  void clearIssue() => $_clearField(16);

  @$pb.TagNumber(17)
  $core.int get revision => $_getIZ(16);
  @$pb.TagNumber(17)
  set revision($core.int value) => $_setUnsignedInt32(16, value);
  @$pb.TagNumber(17)
  $core.bool hasRevision() => $_has(16);
  @$pb.TagNumber(17)
  void clearRevision() => $_clearField(17);
}

class ToolAccessReply extends $pb.GeneratedMessage {
  factory ToolAccessReply({
    $core.String? workspace,
    $core.Iterable<AccessReceipt>? items,
    $core.String? receipt,
    $core.String? mediaType,
    $core.List<$core.int>? content,
  }) {
    final result = create();
    if (workspace != null) result.workspace = workspace;
    if (items != null) result.items.addAll(items);
    if (receipt != null) result.receipt = receipt;
    if (mediaType != null) result.mediaType = mediaType;
    if (content != null) result.content = content;
    return result;
  }

  ToolAccessReply._();

  factory ToolAccessReply.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ToolAccessReply.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ToolAccessReply',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'workspace')
    ..pPM<AccessReceipt>(2, _omitFieldNames ? '' : 'items',
        subBuilder: AccessReceipt.create)
    ..aOS(3, _omitFieldNames ? '' : 'receipt')
    ..aOS(4, _omitFieldNames ? '' : 'mediaType')
    ..a<$core.List<$core.int>>(
        5, _omitFieldNames ? '' : 'content', $pb.PbFieldType.OY)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ToolAccessReply clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ToolAccessReply copyWith(void Function(ToolAccessReply) updates) =>
      super.copyWith((message) => updates(message as ToolAccessReply))
          as ToolAccessReply;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ToolAccessReply create() => ToolAccessReply._();
  @$core.override
  ToolAccessReply createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ToolAccessReply getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ToolAccessReply>(create);
  static ToolAccessReply? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get workspace => $_getSZ(0);
  @$pb.TagNumber(1)
  set workspace($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasWorkspace() => $_has(0);
  @$pb.TagNumber(1)
  void clearWorkspace() => $_clearField(1);

  @$pb.TagNumber(2)
  $pb.PbList<AccessReceipt> get items => $_getList(1);

  @$pb.TagNumber(3)
  $core.String get receipt => $_getSZ(2);
  @$pb.TagNumber(3)
  set receipt($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasReceipt() => $_has(2);
  @$pb.TagNumber(3)
  void clearReceipt() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get mediaType => $_getSZ(3);
  @$pb.TagNumber(4)
  set mediaType($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasMediaType() => $_has(3);
  @$pb.TagNumber(4)
  void clearMediaType() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.List<$core.int> get content => $_getN(4);
  @$pb.TagNumber(5)
  set content($core.List<$core.int> value) => $_setBytes(4, value);
  @$pb.TagNumber(5)
  $core.bool hasContent() => $_has(4);
  @$pb.TagNumber(5)
  void clearContent() => $_clearField(5);
}

class DeviceNameCommand extends $pb.GeneratedMessage {
  factory DeviceNameCommand({
    $core.String? owner,
    $core.String? deviceId,
    $core.String? hostId,
    DeviceNameAction? action,
    $core.int? revision,
    $core.String? name,
    $core.String? requestId,
  }) {
    final result = create();
    if (owner != null) result.owner = owner;
    if (deviceId != null) result.deviceId = deviceId;
    if (hostId != null) result.hostId = hostId;
    if (action != null) result.action = action;
    if (revision != null) result.revision = revision;
    if (name != null) result.name = name;
    if (requestId != null) result.requestId = requestId;
    return result;
  }

  DeviceNameCommand._();

  factory DeviceNameCommand.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory DeviceNameCommand.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'DeviceNameCommand',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'owner')
    ..aOS(2, _omitFieldNames ? '' : 'deviceId')
    ..aOS(3, _omitFieldNames ? '' : 'hostId')
    ..aE<DeviceNameAction>(4, _omitFieldNames ? '' : 'action',
        enumValues: DeviceNameAction.values)
    ..aI(5, _omitFieldNames ? '' : 'revision', fieldType: $pb.PbFieldType.OU3)
    ..aOS(6, _omitFieldNames ? '' : 'name')
    ..aOS(7, _omitFieldNames ? '' : 'requestId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  DeviceNameCommand clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  DeviceNameCommand copyWith(void Function(DeviceNameCommand) updates) =>
      super.copyWith((message) => updates(message as DeviceNameCommand))
          as DeviceNameCommand;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static DeviceNameCommand create() => DeviceNameCommand._();
  @$core.override
  DeviceNameCommand createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static DeviceNameCommand getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<DeviceNameCommand>(create);
  static DeviceNameCommand? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get owner => $_getSZ(0);
  @$pb.TagNumber(1)
  set owner($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasOwner() => $_has(0);
  @$pb.TagNumber(1)
  void clearOwner() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get deviceId => $_getSZ(1);
  @$pb.TagNumber(2)
  set deviceId($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasDeviceId() => $_has(1);
  @$pb.TagNumber(2)
  void clearDeviceId() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get hostId => $_getSZ(2);
  @$pb.TagNumber(3)
  set hostId($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasHostId() => $_has(2);
  @$pb.TagNumber(3)
  void clearHostId() => $_clearField(3);

  @$pb.TagNumber(4)
  DeviceNameAction get action => $_getN(3);
  @$pb.TagNumber(4)
  set action(DeviceNameAction value) => $_setField(4, value);
  @$pb.TagNumber(4)
  $core.bool hasAction() => $_has(3);
  @$pb.TagNumber(4)
  void clearAction() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.int get revision => $_getIZ(4);
  @$pb.TagNumber(5)
  set revision($core.int value) => $_setUnsignedInt32(4, value);
  @$pb.TagNumber(5)
  $core.bool hasRevision() => $_has(4);
  @$pb.TagNumber(5)
  void clearRevision() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get name => $_getSZ(5);
  @$pb.TagNumber(6)
  set name($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasName() => $_has(5);
  @$pb.TagNumber(6)
  void clearName() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.String get requestId => $_getSZ(6);
  @$pb.TagNumber(7)
  set requestId($core.String value) => $_setString(6, value);
  @$pb.TagNumber(7)
  $core.bool hasRequestId() => $_has(6);
  @$pb.TagNumber(7)
  void clearRequestId() => $_clearField(7);
}

class DeviceNameResult extends $pb.GeneratedMessage {
  factory DeviceNameResult({
    $core.String? deviceId,
    $core.String? requestId,
    DeviceNameState? state,
    $core.int? revision,
    $core.String? name,
  }) {
    final result = create();
    if (deviceId != null) result.deviceId = deviceId;
    if (requestId != null) result.requestId = requestId;
    if (state != null) result.state = state;
    if (revision != null) result.revision = revision;
    if (name != null) result.name = name;
    return result;
  }

  DeviceNameResult._();

  factory DeviceNameResult.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory DeviceNameResult.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'DeviceNameResult',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'deviceId')
    ..aOS(2, _omitFieldNames ? '' : 'requestId')
    ..aE<DeviceNameState>(3, _omitFieldNames ? '' : 'state',
        enumValues: DeviceNameState.values)
    ..aI(4, _omitFieldNames ? '' : 'revision', fieldType: $pb.PbFieldType.OU3)
    ..aOS(5, _omitFieldNames ? '' : 'name')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  DeviceNameResult clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  DeviceNameResult copyWith(void Function(DeviceNameResult) updates) =>
      super.copyWith((message) => updates(message as DeviceNameResult))
          as DeviceNameResult;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static DeviceNameResult create() => DeviceNameResult._();
  @$core.override
  DeviceNameResult createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static DeviceNameResult getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<DeviceNameResult>(create);
  static DeviceNameResult? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get deviceId => $_getSZ(0);
  @$pb.TagNumber(1)
  set deviceId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasDeviceId() => $_has(0);
  @$pb.TagNumber(1)
  void clearDeviceId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get requestId => $_getSZ(1);
  @$pb.TagNumber(2)
  set requestId($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasRequestId() => $_has(1);
  @$pb.TagNumber(2)
  void clearRequestId() => $_clearField(2);

  @$pb.TagNumber(3)
  DeviceNameState get state => $_getN(2);
  @$pb.TagNumber(3)
  set state(DeviceNameState value) => $_setField(3, value);
  @$pb.TagNumber(3)
  $core.bool hasState() => $_has(2);
  @$pb.TagNumber(3)
  void clearState() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.int get revision => $_getIZ(3);
  @$pb.TagNumber(4)
  set revision($core.int value) => $_setUnsignedInt32(3, value);
  @$pb.TagNumber(4)
  $core.bool hasRevision() => $_has(3);
  @$pb.TagNumber(4)
  void clearRevision() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get name => $_getSZ(4);
  @$pb.TagNumber(5)
  set name($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasName() => $_has(4);
  @$pb.TagNumber(5)
  void clearName() => $_clearField(5);
}

class HarnessCommand extends $pb.GeneratedMessage {
  factory HarnessCommand({
    $core.String? owner,
    $core.String? deviceId,
    $core.String? hostId,
    HarnessAction? action,
    $core.int? revision,
    $core.String? harnessId,
    $core.String? agentId,
    $core.String? name,
    $core.String? requestId,
    $core.String? grant,
  }) {
    final result = create();
    if (owner != null) result.owner = owner;
    if (deviceId != null) result.deviceId = deviceId;
    if (hostId != null) result.hostId = hostId;
    if (action != null) result.action = action;
    if (revision != null) result.revision = revision;
    if (harnessId != null) result.harnessId = harnessId;
    if (agentId != null) result.agentId = agentId;
    if (name != null) result.name = name;
    if (requestId != null) result.requestId = requestId;
    if (grant != null) result.grant = grant;
    return result;
  }

  HarnessCommand._();

  factory HarnessCommand.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory HarnessCommand.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'HarnessCommand',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'owner')
    ..aOS(2, _omitFieldNames ? '' : 'deviceId')
    ..aOS(3, _omitFieldNames ? '' : 'hostId')
    ..aE<HarnessAction>(4, _omitFieldNames ? '' : 'action',
        enumValues: HarnessAction.values)
    ..aI(5, _omitFieldNames ? '' : 'revision', fieldType: $pb.PbFieldType.OU3)
    ..aOS(6, _omitFieldNames ? '' : 'harnessId')
    ..aOS(7, _omitFieldNames ? '' : 'agentId')
    ..aOS(8, _omitFieldNames ? '' : 'name')
    ..aOS(9, _omitFieldNames ? '' : 'requestId')
    ..aOS(10, _omitFieldNames ? '' : 'grant')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  HarnessCommand clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  HarnessCommand copyWith(void Function(HarnessCommand) updates) =>
      super.copyWith((message) => updates(message as HarnessCommand))
          as HarnessCommand;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static HarnessCommand create() => HarnessCommand._();
  @$core.override
  HarnessCommand createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static HarnessCommand getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<HarnessCommand>(create);
  static HarnessCommand? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get owner => $_getSZ(0);
  @$pb.TagNumber(1)
  set owner($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasOwner() => $_has(0);
  @$pb.TagNumber(1)
  void clearOwner() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get deviceId => $_getSZ(1);
  @$pb.TagNumber(2)
  set deviceId($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasDeviceId() => $_has(1);
  @$pb.TagNumber(2)
  void clearDeviceId() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get hostId => $_getSZ(2);
  @$pb.TagNumber(3)
  set hostId($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasHostId() => $_has(2);
  @$pb.TagNumber(3)
  void clearHostId() => $_clearField(3);

  @$pb.TagNumber(4)
  HarnessAction get action => $_getN(3);
  @$pb.TagNumber(4)
  set action(HarnessAction value) => $_setField(4, value);
  @$pb.TagNumber(4)
  $core.bool hasAction() => $_has(3);
  @$pb.TagNumber(4)
  void clearAction() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.int get revision => $_getIZ(4);
  @$pb.TagNumber(5)
  set revision($core.int value) => $_setUnsignedInt32(4, value);
  @$pb.TagNumber(5)
  $core.bool hasRevision() => $_has(4);
  @$pb.TagNumber(5)
  void clearRevision() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get harnessId => $_getSZ(5);
  @$pb.TagNumber(6)
  set harnessId($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasHarnessId() => $_has(5);
  @$pb.TagNumber(6)
  void clearHarnessId() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.String get agentId => $_getSZ(6);
  @$pb.TagNumber(7)
  set agentId($core.String value) => $_setString(6, value);
  @$pb.TagNumber(7)
  $core.bool hasAgentId() => $_has(6);
  @$pb.TagNumber(7)
  void clearAgentId() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.String get name => $_getSZ(7);
  @$pb.TagNumber(8)
  set name($core.String value) => $_setString(7, value);
  @$pb.TagNumber(8)
  $core.bool hasName() => $_has(7);
  @$pb.TagNumber(8)
  void clearName() => $_clearField(8);

  @$pb.TagNumber(9)
  $core.String get requestId => $_getSZ(8);
  @$pb.TagNumber(9)
  set requestId($core.String value) => $_setString(8, value);
  @$pb.TagNumber(9)
  $core.bool hasRequestId() => $_has(8);
  @$pb.TagNumber(9)
  void clearRequestId() => $_clearField(9);

  @$pb.TagNumber(10)
  $core.String get grant => $_getSZ(9);
  @$pb.TagNumber(10)
  set grant($core.String value) => $_setString(9, value);
  @$pb.TagNumber(10)
  $core.bool hasGrant() => $_has(9);
  @$pb.TagNumber(10)
  void clearGrant() => $_clearField(10);
}

class HarnessEntry extends $pb.GeneratedMessage {
  factory HarnessEntry({
    $core.String? id,
    $core.bool? enabled,
    $core.bool? available,
    AcpService? service,
    $core.int? checkedAt,
    $core.bool? busy,
    $core.bool? connected,
  }) {
    final result = create();
    if (id != null) result.id = id;
    if (enabled != null) result.enabled = enabled;
    if (available != null) result.available = available;
    if (service != null) result.service = service;
    if (checkedAt != null) result.checkedAt = checkedAt;
    if (busy != null) result.busy = busy;
    if (connected != null) result.connected = connected;
    return result;
  }

  HarnessEntry._();

  factory HarnessEntry.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory HarnessEntry.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'HarnessEntry',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'id')
    ..aOB(2, _omitFieldNames ? '' : 'enabled')
    ..aOB(3, _omitFieldNames ? '' : 'available')
    ..aOM<AcpService>(4, _omitFieldNames ? '' : 'service',
        subBuilder: AcpService.create)
    ..aI(5, _omitFieldNames ? '' : 'checkedAt', fieldType: $pb.PbFieldType.OU3)
    ..aOB(6, _omitFieldNames ? '' : 'busy')
    ..aOB(7, _omitFieldNames ? '' : 'connected')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  HarnessEntry clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  HarnessEntry copyWith(void Function(HarnessEntry) updates) =>
      super.copyWith((message) => updates(message as HarnessEntry))
          as HarnessEntry;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static HarnessEntry create() => HarnessEntry._();
  @$core.override
  HarnessEntry createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static HarnessEntry getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<HarnessEntry>(create);
  static HarnessEntry? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get id => $_getSZ(0);
  @$pb.TagNumber(1)
  set id($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasId() => $_has(0);
  @$pb.TagNumber(1)
  void clearId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.bool get enabled => $_getBF(1);
  @$pb.TagNumber(2)
  set enabled($core.bool value) => $_setBool(1, value);
  @$pb.TagNumber(2)
  $core.bool hasEnabled() => $_has(1);
  @$pb.TagNumber(2)
  void clearEnabled() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.bool get available => $_getBF(2);
  @$pb.TagNumber(3)
  set available($core.bool value) => $_setBool(2, value);
  @$pb.TagNumber(3)
  $core.bool hasAvailable() => $_has(2);
  @$pb.TagNumber(3)
  void clearAvailable() => $_clearField(3);

  @$pb.TagNumber(4)
  AcpService get service => $_getN(3);
  @$pb.TagNumber(4)
  set service(AcpService value) => $_setField(4, value);
  @$pb.TagNumber(4)
  $core.bool hasService() => $_has(3);
  @$pb.TagNumber(4)
  void clearService() => $_clearField(4);
  @$pb.TagNumber(4)
  AcpService ensureService() => $_ensure(3);

  @$pb.TagNumber(5)
  $core.int get checkedAt => $_getIZ(4);
  @$pb.TagNumber(5)
  set checkedAt($core.int value) => $_setUnsignedInt32(4, value);
  @$pb.TagNumber(5)
  $core.bool hasCheckedAt() => $_has(4);
  @$pb.TagNumber(5)
  void clearCheckedAt() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.bool get busy => $_getBF(5);
  @$pb.TagNumber(6)
  set busy($core.bool value) => $_setBool(5, value);
  @$pb.TagNumber(6)
  $core.bool hasBusy() => $_has(5);
  @$pb.TagNumber(6)
  void clearBusy() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.bool get connected => $_getBF(6);
  @$pb.TagNumber(7)
  set connected($core.bool value) => $_setBool(6, value);
  @$pb.TagNumber(7)
  $core.bool hasConnected() => $_has(6);
  @$pb.TagNumber(7)
  void clearConnected() => $_clearField(7);
}

class ManagedAgent extends $pb.GeneratedMessage {
  factory ManagedAgent({
    $core.String? id,
    $core.String? name,
    $core.int? avatar,
    $core.String? harnessId,
    $core.bool? editable,
    $core.bool? listed,
  }) {
    final result = create();
    if (id != null) result.id = id;
    if (name != null) result.name = name;
    if (avatar != null) result.avatar = avatar;
    if (harnessId != null) result.harnessId = harnessId;
    if (editable != null) result.editable = editable;
    if (listed != null) result.listed = listed;
    return result;
  }

  ManagedAgent._();

  factory ManagedAgent.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ManagedAgent.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ManagedAgent',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'id')
    ..aOS(2, _omitFieldNames ? '' : 'name')
    ..aI(3, _omitFieldNames ? '' : 'avatar', fieldType: $pb.PbFieldType.OU3)
    ..aOS(4, _omitFieldNames ? '' : 'harnessId')
    ..aOB(5, _omitFieldNames ? '' : 'editable')
    ..aOB(6, _omitFieldNames ? '' : 'listed')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ManagedAgent clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ManagedAgent copyWith(void Function(ManagedAgent) updates) =>
      super.copyWith((message) => updates(message as ManagedAgent))
          as ManagedAgent;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ManagedAgent create() => ManagedAgent._();
  @$core.override
  ManagedAgent createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ManagedAgent getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ManagedAgent>(create);
  static ManagedAgent? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get id => $_getSZ(0);
  @$pb.TagNumber(1)
  set id($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasId() => $_has(0);
  @$pb.TagNumber(1)
  void clearId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get name => $_getSZ(1);
  @$pb.TagNumber(2)
  set name($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasName() => $_has(1);
  @$pb.TagNumber(2)
  void clearName() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.int get avatar => $_getIZ(2);
  @$pb.TagNumber(3)
  set avatar($core.int value) => $_setUnsignedInt32(2, value);
  @$pb.TagNumber(3)
  $core.bool hasAvatar() => $_has(2);
  @$pb.TagNumber(3)
  void clearAvatar() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get harnessId => $_getSZ(3);
  @$pb.TagNumber(4)
  set harnessId($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasHarnessId() => $_has(3);
  @$pb.TagNumber(4)
  void clearHarnessId() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.bool get editable => $_getBF(4);
  @$pb.TagNumber(5)
  set editable($core.bool value) => $_setBool(4, value);
  @$pb.TagNumber(5)
  $core.bool hasEditable() => $_has(4);
  @$pb.TagNumber(5)
  void clearEditable() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.bool get listed => $_getBF(5);
  @$pb.TagNumber(6)
  set listed($core.bool value) => $_setBool(5, value);
  @$pb.TagNumber(6)
  $core.bool hasListed() => $_has(5);
  @$pb.TagNumber(6)
  void clearListed() => $_clearField(6);
}

class HarnessDirectory extends $pb.GeneratedMessage {
  factory HarnessDirectory({
    HarnessState? state,
    $core.int? revision,
    $core.Iterable<HarnessEntry>? entries,
    $core.Iterable<ManagedAgent>? agents,
    $core.Iterable<$core.String>? installable,
    $core.int? seconds,
    $core.String? requestId,
    $core.String? grant,
  }) {
    final result = create();
    if (state != null) result.state = state;
    if (revision != null) result.revision = revision;
    if (entries != null) result.entries.addAll(entries);
    if (agents != null) result.agents.addAll(agents);
    if (installable != null) result.installable.addAll(installable);
    if (seconds != null) result.seconds = seconds;
    if (requestId != null) result.requestId = requestId;
    if (grant != null) result.grant = grant;
    return result;
  }

  HarnessDirectory._();

  factory HarnessDirectory.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory HarnessDirectory.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'HarnessDirectory',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aE<HarnessState>(1, _omitFieldNames ? '' : 'state',
        enumValues: HarnessState.values)
    ..aI(2, _omitFieldNames ? '' : 'revision', fieldType: $pb.PbFieldType.OU3)
    ..pPM<HarnessEntry>(3, _omitFieldNames ? '' : 'entries',
        subBuilder: HarnessEntry.create)
    ..pPM<ManagedAgent>(4, _omitFieldNames ? '' : 'agents',
        subBuilder: ManagedAgent.create)
    ..pPS(5, _omitFieldNames ? '' : 'installable')
    ..aI(6, _omitFieldNames ? '' : 'seconds', fieldType: $pb.PbFieldType.OU3)
    ..aOS(7, _omitFieldNames ? '' : 'requestId')
    ..aOS(8, _omitFieldNames ? '' : 'grant')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  HarnessDirectory clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  HarnessDirectory copyWith(void Function(HarnessDirectory) updates) =>
      super.copyWith((message) => updates(message as HarnessDirectory))
          as HarnessDirectory;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static HarnessDirectory create() => HarnessDirectory._();
  @$core.override
  HarnessDirectory createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static HarnessDirectory getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<HarnessDirectory>(create);
  static HarnessDirectory? _defaultInstance;

  @$pb.TagNumber(1)
  HarnessState get state => $_getN(0);
  @$pb.TagNumber(1)
  set state(HarnessState value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasState() => $_has(0);
  @$pb.TagNumber(1)
  void clearState() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.int get revision => $_getIZ(1);
  @$pb.TagNumber(2)
  set revision($core.int value) => $_setUnsignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasRevision() => $_has(1);
  @$pb.TagNumber(2)
  void clearRevision() => $_clearField(2);

  @$pb.TagNumber(3)
  $pb.PbList<HarnessEntry> get entries => $_getList(2);

  @$pb.TagNumber(4)
  $pb.PbList<ManagedAgent> get agents => $_getList(3);

  @$pb.TagNumber(5)
  $pb.PbList<$core.String> get installable => $_getList(4);

  @$pb.TagNumber(6)
  $core.int get seconds => $_getIZ(5);
  @$pb.TagNumber(6)
  set seconds($core.int value) => $_setUnsignedInt32(5, value);
  @$pb.TagNumber(6)
  $core.bool hasSeconds() => $_has(5);
  @$pb.TagNumber(6)
  void clearSeconds() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.String get requestId => $_getSZ(6);
  @$pb.TagNumber(7)
  set requestId($core.String value) => $_setString(6, value);
  @$pb.TagNumber(7)
  $core.bool hasRequestId() => $_has(6);
  @$pb.TagNumber(7)
  void clearRequestId() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.String get grant => $_getSZ(7);
  @$pb.TagNumber(8)
  set grant($core.String value) => $_setString(7, value);
  @$pb.TagNumber(8)
  $core.bool hasGrant() => $_has(7);
  @$pb.TagNumber(8)
  void clearGrant() => $_clearField(8);
}

class InspectionCommand extends $pb.GeneratedMessage {
  factory InspectionCommand({
    $core.String? owner,
    $core.String? deviceId,
    $core.String? hostId,
    InspectionAction? action,
  }) {
    final result = create();
    if (owner != null) result.owner = owner;
    if (deviceId != null) result.deviceId = deviceId;
    if (hostId != null) result.hostId = hostId;
    if (action != null) result.action = action;
    return result;
  }

  InspectionCommand._();

  factory InspectionCommand.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory InspectionCommand.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'InspectionCommand',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'owner')
    ..aOS(2, _omitFieldNames ? '' : 'deviceId')
    ..aOS(3, _omitFieldNames ? '' : 'hostId')
    ..aE<InspectionAction>(4, _omitFieldNames ? '' : 'action',
        enumValues: InspectionAction.values)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  InspectionCommand clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  InspectionCommand copyWith(void Function(InspectionCommand) updates) =>
      super.copyWith((message) => updates(message as InspectionCommand))
          as InspectionCommand;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static InspectionCommand create() => InspectionCommand._();
  @$core.override
  InspectionCommand createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static InspectionCommand getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<InspectionCommand>(create);
  static InspectionCommand? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get owner => $_getSZ(0);
  @$pb.TagNumber(1)
  set owner($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasOwner() => $_has(0);
  @$pb.TagNumber(1)
  void clearOwner() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get deviceId => $_getSZ(1);
  @$pb.TagNumber(2)
  set deviceId($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasDeviceId() => $_has(1);
  @$pb.TagNumber(2)
  void clearDeviceId() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get hostId => $_getSZ(2);
  @$pb.TagNumber(3)
  set hostId($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasHostId() => $_has(2);
  @$pb.TagNumber(3)
  void clearHostId() => $_clearField(3);

  @$pb.TagNumber(4)
  InspectionAction get action => $_getN(3);
  @$pb.TagNumber(4)
  set action(InspectionAction value) => $_setField(4, value);
  @$pb.TagNumber(4)
  $core.bool hasAction() => $_has(3);
  @$pb.TagNumber(4)
  void clearAction() => $_clearField(4);
}

/// A strict projection. Never include the Snapshot, provider configuration,
/// task identifiers, prompts, profile names, URLs, file paths or credentials.
/// Public description of an on-demand local ACP agent. No socket, endpoint,
/// configured provider identifier, credentials or filesystem paths.
class AcpService extends $pb.GeneratedMessage {
  factory AcpService({
    $core.String? name,
    $core.String? title,
    $core.String? version,
    $core.int? protocolVersion,
    $core.String? transport,
    $core.bool? textPrompt,
    $core.bool? cancellation,
    $core.bool? modelReady,
    $core.Iterable<$core.int>? supportedProtocolVersions,
  }) {
    final result = create();
    if (name != null) result.name = name;
    if (title != null) result.title = title;
    if (version != null) result.version = version;
    if (protocolVersion != null) result.protocolVersion = protocolVersion;
    if (transport != null) result.transport = transport;
    if (textPrompt != null) result.textPrompt = textPrompt;
    if (cancellation != null) result.cancellation = cancellation;
    if (modelReady != null) result.modelReady = modelReady;
    if (supportedProtocolVersions != null)
      result.supportedProtocolVersions.addAll(supportedProtocolVersions);
    return result;
  }

  AcpService._();

  factory AcpService.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory AcpService.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'AcpService',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'name')
    ..aOS(2, _omitFieldNames ? '' : 'title')
    ..aOS(3, _omitFieldNames ? '' : 'version')
    ..aI(4, _omitFieldNames ? '' : 'protocolVersion',
        fieldType: $pb.PbFieldType.OU3)
    ..aOS(5, _omitFieldNames ? '' : 'transport')
    ..aOB(6, _omitFieldNames ? '' : 'textPrompt')
    ..aOB(7, _omitFieldNames ? '' : 'cancellation')
    ..aOB(8, _omitFieldNames ? '' : 'modelReady')
    ..p<$core.int>(9, _omitFieldNames ? '' : 'supportedProtocolVersions',
        $pb.PbFieldType.KU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  AcpService clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  AcpService copyWith(void Function(AcpService) updates) =>
      super.copyWith((message) => updates(message as AcpService)) as AcpService;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static AcpService create() => AcpService._();
  @$core.override
  AcpService createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static AcpService getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<AcpService>(create);
  static AcpService? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get name => $_getSZ(0);
  @$pb.TagNumber(1)
  set name($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasName() => $_has(0);
  @$pb.TagNumber(1)
  void clearName() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get title => $_getSZ(1);
  @$pb.TagNumber(2)
  set title($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasTitle() => $_has(1);
  @$pb.TagNumber(2)
  void clearTitle() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get version => $_getSZ(2);
  @$pb.TagNumber(3)
  set version($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasVersion() => $_has(2);
  @$pb.TagNumber(3)
  void clearVersion() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.int get protocolVersion => $_getIZ(3);
  @$pb.TagNumber(4)
  set protocolVersion($core.int value) => $_setUnsignedInt32(3, value);
  @$pb.TagNumber(4)
  $core.bool hasProtocolVersion() => $_has(3);
  @$pb.TagNumber(4)
  void clearProtocolVersion() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get transport => $_getSZ(4);
  @$pb.TagNumber(5)
  set transport($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasTransport() => $_has(4);
  @$pb.TagNumber(5)
  void clearTransport() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.bool get textPrompt => $_getBF(5);
  @$pb.TagNumber(6)
  set textPrompt($core.bool value) => $_setBool(5, value);
  @$pb.TagNumber(6)
  $core.bool hasTextPrompt() => $_has(5);
  @$pb.TagNumber(6)
  void clearTextPrompt() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.bool get cancellation => $_getBF(6);
  @$pb.TagNumber(7)
  set cancellation($core.bool value) => $_setBool(6, value);
  @$pb.TagNumber(7)
  $core.bool hasCancellation() => $_has(6);
  @$pb.TagNumber(7)
  void clearCancellation() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.bool get modelReady => $_getBF(7);
  @$pb.TagNumber(8)
  set modelReady($core.bool value) => $_setBool(7, value);
  @$pb.TagNumber(8)
  $core.bool hasModelReady() => $_has(7);
  @$pb.TagNumber(8)
  void clearModelReady() => $_clearField(8);

  @$pb.TagNumber(9)
  $pb.PbList<$core.int> get supportedProtocolVersions => $_getList(8);
}

class HostReport extends $pb.GeneratedMessage {
  factory HostReport({
    $core.String? defaultModel,
    $core.bool? apiDefault,
    $core.bool? apiConfigured,
    $core.bool? localSupported,
    $core.bool? localReady,
    HostWork? work,
    AcpService? acp,
  }) {
    final result = create();
    if (defaultModel != null) result.defaultModel = defaultModel;
    if (apiDefault != null) result.apiDefault = apiDefault;
    if (apiConfigured != null) result.apiConfigured = apiConfigured;
    if (localSupported != null) result.localSupported = localSupported;
    if (localReady != null) result.localReady = localReady;
    if (work != null) result.work = work;
    if (acp != null) result.acp = acp;
    return result;
  }

  HostReport._();

  factory HostReport.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory HostReport.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'HostReport',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'defaultModel')
    ..aOB(2, _omitFieldNames ? '' : 'apiDefault')
    ..aOB(3, _omitFieldNames ? '' : 'apiConfigured')
    ..aOB(4, _omitFieldNames ? '' : 'localSupported')
    ..aOB(5, _omitFieldNames ? '' : 'localReady')
    ..aE<HostWork>(6, _omitFieldNames ? '' : 'work',
        enumValues: HostWork.values)
    ..aOM<AcpService>(7, _omitFieldNames ? '' : 'acp',
        subBuilder: AcpService.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  HostReport clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  HostReport copyWith(void Function(HostReport) updates) =>
      super.copyWith((message) => updates(message as HostReport)) as HostReport;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static HostReport create() => HostReport._();
  @$core.override
  HostReport createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static HostReport getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<HostReport>(create);
  static HostReport? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get defaultModel => $_getSZ(0);
  @$pb.TagNumber(1)
  set defaultModel($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasDefaultModel() => $_has(0);
  @$pb.TagNumber(1)
  void clearDefaultModel() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.bool get apiDefault => $_getBF(1);
  @$pb.TagNumber(2)
  set apiDefault($core.bool value) => $_setBool(1, value);
  @$pb.TagNumber(2)
  $core.bool hasApiDefault() => $_has(1);
  @$pb.TagNumber(2)
  void clearApiDefault() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.bool get apiConfigured => $_getBF(2);
  @$pb.TagNumber(3)
  set apiConfigured($core.bool value) => $_setBool(2, value);
  @$pb.TagNumber(3)
  $core.bool hasApiConfigured() => $_has(2);
  @$pb.TagNumber(3)
  void clearApiConfigured() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.bool get localSupported => $_getBF(3);
  @$pb.TagNumber(4)
  set localSupported($core.bool value) => $_setBool(3, value);
  @$pb.TagNumber(4)
  $core.bool hasLocalSupported() => $_has(3);
  @$pb.TagNumber(4)
  void clearLocalSupported() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.bool get localReady => $_getBF(4);
  @$pb.TagNumber(5)
  set localReady($core.bool value) => $_setBool(4, value);
  @$pb.TagNumber(5)
  $core.bool hasLocalReady() => $_has(4);
  @$pb.TagNumber(5)
  void clearLocalReady() => $_clearField(5);

  @$pb.TagNumber(6)
  HostWork get work => $_getN(5);
  @$pb.TagNumber(6)
  set work(HostWork value) => $_setField(6, value);
  @$pb.TagNumber(6)
  $core.bool hasWork() => $_has(5);
  @$pb.TagNumber(6)
  void clearWork() => $_clearField(6);

  @$pb.TagNumber(7)
  AcpService get acp => $_getN(6);
  @$pb.TagNumber(7)
  set acp(AcpService value) => $_setField(7, value);
  @$pb.TagNumber(7)
  $core.bool hasAcp() => $_has(6);
  @$pb.TagNumber(7)
  void clearAcp() => $_clearField(7);
  @$pb.TagNumber(7)
  AcpService ensureAcp() => $_ensure(6);
}

class InspectionResult extends $pb.GeneratedMessage {
  factory InspectionResult({
    $core.String? deviceId,
    $core.int? shareSeconds,
    $core.String? requestId,
    InspectionState? state,
    HostReport? report,
    $core.int? freshSeconds,
  }) {
    final result = create();
    if (deviceId != null) result.deviceId = deviceId;
    if (shareSeconds != null) result.shareSeconds = shareSeconds;
    if (requestId != null) result.requestId = requestId;
    if (state != null) result.state = state;
    if (report != null) result.report = report;
    if (freshSeconds != null) result.freshSeconds = freshSeconds;
    return result;
  }

  InspectionResult._();

  factory InspectionResult.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory InspectionResult.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'InspectionResult',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'deviceId')
    ..aI(2, _omitFieldNames ? '' : 'shareSeconds',
        fieldType: $pb.PbFieldType.OU3)
    ..aOS(3, _omitFieldNames ? '' : 'requestId')
    ..aE<InspectionState>(4, _omitFieldNames ? '' : 'state',
        enumValues: InspectionState.values)
    ..aOM<HostReport>(5, _omitFieldNames ? '' : 'report',
        subBuilder: HostReport.create)
    ..aI(6, _omitFieldNames ? '' : 'freshSeconds',
        fieldType: $pb.PbFieldType.OU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  InspectionResult clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  InspectionResult copyWith(void Function(InspectionResult) updates) =>
      super.copyWith((message) => updates(message as InspectionResult))
          as InspectionResult;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static InspectionResult create() => InspectionResult._();
  @$core.override
  InspectionResult createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static InspectionResult getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<InspectionResult>(create);
  static InspectionResult? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get deviceId => $_getSZ(0);
  @$pb.TagNumber(1)
  set deviceId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasDeviceId() => $_has(0);
  @$pb.TagNumber(1)
  void clearDeviceId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.int get shareSeconds => $_getIZ(1);
  @$pb.TagNumber(2)
  set shareSeconds($core.int value) => $_setUnsignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasShareSeconds() => $_has(1);
  @$pb.TagNumber(2)
  void clearShareSeconds() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get requestId => $_getSZ(2);
  @$pb.TagNumber(3)
  set requestId($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasRequestId() => $_has(2);
  @$pb.TagNumber(3)
  void clearRequestId() => $_clearField(3);

  @$pb.TagNumber(4)
  InspectionState get state => $_getN(3);
  @$pb.TagNumber(4)
  set state(InspectionState value) => $_setField(4, value);
  @$pb.TagNumber(4)
  $core.bool hasState() => $_has(3);
  @$pb.TagNumber(4)
  void clearState() => $_clearField(4);

  @$pb.TagNumber(5)
  HostReport get report => $_getN(4);
  @$pb.TagNumber(5)
  set report(HostReport value) => $_setField(5, value);
  @$pb.TagNumber(5)
  $core.bool hasReport() => $_has(4);
  @$pb.TagNumber(5)
  void clearReport() => $_clearField(5);
  @$pb.TagNumber(5)
  HostReport ensureReport() => $_ensure(4);

  @$pb.TagNumber(6)
  $core.int get freshSeconds => $_getIZ(5);
  @$pb.TagNumber(6)
  set freshSeconds($core.int value) => $_setUnsignedInt32(5, value);
  @$pb.TagNumber(6)
  $core.bool hasFreshSeconds() => $_has(5);
  @$pb.TagNumber(6)
  void clearFreshSeconds() => $_clearField(6);
}

class ChatAgent extends $pb.GeneratedMessage {
  factory ChatAgent({
    $core.String? id,
    $core.int? revision,
    Member? member,
    $core.String? role,
    ChatBackend? backend,
    $core.String? style,
    $core.bool? hiddenFromAccount,
    $core.bool? allowRemoteSettings,
    AgentTuning? tuning,
    $core.String? harnessId,
  }) {
    final result = create();
    if (id != null) result.id = id;
    if (revision != null) result.revision = revision;
    if (member != null) result.member = member;
    if (role != null) result.role = role;
    if (backend != null) result.backend = backend;
    if (style != null) result.style = style;
    if (hiddenFromAccount != null) result.hiddenFromAccount = hiddenFromAccount;
    if (allowRemoteSettings != null)
      result.allowRemoteSettings = allowRemoteSettings;
    if (tuning != null) result.tuning = tuning;
    if (harnessId != null) result.harnessId = harnessId;
    return result;
  }

  ChatAgent._();

  factory ChatAgent.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ChatAgent.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ChatAgent',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'id')
    ..aI(2, _omitFieldNames ? '' : 'revision', fieldType: $pb.PbFieldType.OU3)
    ..aOM<Member>(3, _omitFieldNames ? '' : 'member', subBuilder: Member.create)
    ..aOS(4, _omitFieldNames ? '' : 'role')
    ..aE<ChatBackend>(5, _omitFieldNames ? '' : 'backend',
        enumValues: ChatBackend.values)
    ..aOS(6, _omitFieldNames ? '' : 'style')
    ..aOB(7, _omitFieldNames ? '' : 'hiddenFromAccount')
    ..aOB(8, _omitFieldNames ? '' : 'allowRemoteSettings')
    ..aOM<AgentTuning>(9, _omitFieldNames ? '' : 'tuning',
        subBuilder: AgentTuning.create)
    ..aOS(150, _omitFieldNames ? '' : 'harnessId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ChatAgent clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ChatAgent copyWith(void Function(ChatAgent) updates) =>
      super.copyWith((message) => updates(message as ChatAgent)) as ChatAgent;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ChatAgent create() => ChatAgent._();
  @$core.override
  ChatAgent createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ChatAgent getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ChatAgent>(create);
  static ChatAgent? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get id => $_getSZ(0);
  @$pb.TagNumber(1)
  set id($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasId() => $_has(0);
  @$pb.TagNumber(1)
  void clearId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.int get revision => $_getIZ(1);
  @$pb.TagNumber(2)
  set revision($core.int value) => $_setUnsignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasRevision() => $_has(1);
  @$pb.TagNumber(2)
  void clearRevision() => $_clearField(2);

  @$pb.TagNumber(3)
  Member get member => $_getN(2);
  @$pb.TagNumber(3)
  set member(Member value) => $_setField(3, value);
  @$pb.TagNumber(3)
  $core.bool hasMember() => $_has(2);
  @$pb.TagNumber(3)
  void clearMember() => $_clearField(3);
  @$pb.TagNumber(3)
  Member ensureMember() => $_ensure(2);

  @$pb.TagNumber(4)
  $core.String get role => $_getSZ(3);
  @$pb.TagNumber(4)
  set role($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasRole() => $_has(3);
  @$pb.TagNumber(4)
  void clearRole() => $_clearField(4);

  @$pb.TagNumber(5)
  ChatBackend get backend => $_getN(4);
  @$pb.TagNumber(5)
  set backend(ChatBackend value) => $_setField(5, value);
  @$pb.TagNumber(5)
  $core.bool hasBackend() => $_has(4);
  @$pb.TagNumber(5)
  void clearBackend() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get style => $_getSZ(5);
  @$pb.TagNumber(6)
  set style($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasStyle() => $_has(5);
  @$pb.TagNumber(6)
  void clearStyle() => $_clearField(6);

  /// Absent on a legacy create means listed. Absent on edit keeps the current policy.
  @$pb.TagNumber(7)
  $core.bool get hiddenFromAccount => $_getBF(6);
  @$pb.TagNumber(7)
  set hiddenFromAccount($core.bool value) => $_setBool(6, value);
  @$pb.TagNumber(7)
  $core.bool hasHiddenFromAccount() => $_has(6);
  @$pb.TagNumber(7)
  void clearHiddenFromAccount() => $_clearField(7);

  /// Off unless enabled here. Hiding this profile also revokes editing.
  @$pb.TagNumber(8)
  $core.bool get allowRemoteSettings => $_getBF(7);
  @$pb.TagNumber(8)
  set allowRemoteSettings($core.bool value) => $_setBool(7, value);
  @$pb.TagNumber(8)
  $core.bool hasAllowRemoteSettings() => $_has(7);
  @$pb.TagNumber(8)
  void clearAllowRemoteSettings() => $_clearField(8);

  @$pb.TagNumber(9)
  AgentTuning get tuning => $_getN(8);
  @$pb.TagNumber(9)
  set tuning(AgentTuning value) => $_setField(9, value);
  @$pb.TagNumber(9)
  $core.bool hasTuning() => $_has(8);
  @$pb.TagNumber(9)
  void clearTuning() => $_clearField(9);
  @$pb.TagNumber(9)
  AgentTuning ensureTuning() => $_ensure(8);

  @$pb.TagNumber(150)
  $core.String get harnessId => $_getSZ(9);
  @$pb.TagNumber(150)
  set harnessId($core.String value) => $_setString(9, value);
  @$pb.TagNumber(150)
  $core.bool hasHarnessId() => $_has(9);
  @$pb.TagNumber(150)
  void clearHarnessId() => $_clearField(150);
}

/// All limits originate on the executing Host. An API input limit is in
/// Unicode scalar values. A GGUF input limit is in model tokens.
class AgentTuning extends $pb.GeneratedMessage {
  factory AgentTuning({
    $core.String? modelId,
    $core.int? temperatureTenths,
    $core.int? maxOutput,
    $core.int? maxInput,
    $core.bool? api,
  }) {
    final result = create();
    if (modelId != null) result.modelId = modelId;
    if (temperatureTenths != null) result.temperatureTenths = temperatureTenths;
    if (maxOutput != null) result.maxOutput = maxOutput;
    if (maxInput != null) result.maxInput = maxInput;
    if (api != null) result.api = api;
    return result;
  }

  AgentTuning._();

  factory AgentTuning.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory AgentTuning.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'AgentTuning',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'modelId')
    ..aI(2, _omitFieldNames ? '' : 'temperatureTenths',
        fieldType: $pb.PbFieldType.OU3)
    ..aI(3, _omitFieldNames ? '' : 'maxOutput', fieldType: $pb.PbFieldType.OU3)
    ..aI(4, _omitFieldNames ? '' : 'maxInput', fieldType: $pb.PbFieldType.OU3)
    ..aOB(5, _omitFieldNames ? '' : 'api')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  AgentTuning clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  AgentTuning copyWith(void Function(AgentTuning) updates) =>
      super.copyWith((message) => updates(message as AgentTuning))
          as AgentTuning;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static AgentTuning create() => AgentTuning._();
  @$core.override
  AgentTuning createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static AgentTuning getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<AgentTuning>(create);
  static AgentTuning? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get modelId => $_getSZ(0);
  @$pb.TagNumber(1)
  set modelId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasModelId() => $_has(0);
  @$pb.TagNumber(1)
  void clearModelId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.int get temperatureTenths => $_getIZ(1);
  @$pb.TagNumber(2)
  set temperatureTenths($core.int value) => $_setUnsignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasTemperatureTenths() => $_has(1);
  @$pb.TagNumber(2)
  void clearTemperatureTenths() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.int get maxOutput => $_getIZ(2);
  @$pb.TagNumber(3)
  set maxOutput($core.int value) => $_setUnsignedInt32(2, value);
  @$pb.TagNumber(3)
  $core.bool hasMaxOutput() => $_has(2);
  @$pb.TagNumber(3)
  void clearMaxOutput() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.int get maxInput => $_getIZ(3);
  @$pb.TagNumber(4)
  set maxInput($core.int value) => $_setUnsignedInt32(3, value);
  @$pb.TagNumber(4)
  $core.bool hasMaxInput() => $_has(3);
  @$pb.TagNumber(4)
  void clearMaxInput() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.bool get api => $_getBF(4);
  @$pb.TagNumber(5)
  set api($core.bool value) => $_setBool(4, value);
  @$pb.TagNumber(5)
  $core.bool hasApi() => $_has(4);
  @$pb.TagNumber(5)
  void clearApi() => $_clearField(5);
}

class ChatModelLimits extends $pb.GeneratedMessage {
  factory ChatModelLimits({
    AgentTuning? initial,
    $core.int? inputCeiling,
    $core.int? outputCeiling,
    $core.String? name,
  }) {
    final result = create();
    if (initial != null) result.initial = initial;
    if (inputCeiling != null) result.inputCeiling = inputCeiling;
    if (outputCeiling != null) result.outputCeiling = outputCeiling;
    if (name != null) result.name = name;
    return result;
  }

  ChatModelLimits._();

  factory ChatModelLimits.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ChatModelLimits.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ChatModelLimits',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOM<AgentTuning>(1, _omitFieldNames ? '' : 'initial',
        subBuilder: AgentTuning.create)
    ..aI(2, _omitFieldNames ? '' : 'inputCeiling',
        fieldType: $pb.PbFieldType.OU3)
    ..aI(3, _omitFieldNames ? '' : 'outputCeiling',
        fieldType: $pb.PbFieldType.OU3)
    ..aOS(4, _omitFieldNames ? '' : 'name')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ChatModelLimits clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ChatModelLimits copyWith(void Function(ChatModelLimits) updates) =>
      super.copyWith((message) => updates(message as ChatModelLimits))
          as ChatModelLimits;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ChatModelLimits create() => ChatModelLimits._();
  @$core.override
  ChatModelLimits createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ChatModelLimits getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ChatModelLimits>(create);
  static ChatModelLimits? _defaultInstance;

  @$pb.TagNumber(1)
  AgentTuning get initial => $_getN(0);
  @$pb.TagNumber(1)
  set initial(AgentTuning value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasInitial() => $_has(0);
  @$pb.TagNumber(1)
  void clearInitial() => $_clearField(1);
  @$pb.TagNumber(1)
  AgentTuning ensureInitial() => $_ensure(0);

  @$pb.TagNumber(2)
  $core.int get inputCeiling => $_getIZ(1);
  @$pb.TagNumber(2)
  set inputCeiling($core.int value) => $_setUnsignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasInputCeiling() => $_has(1);
  @$pb.TagNumber(2)
  void clearInputCeiling() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.int get outputCeiling => $_getIZ(2);
  @$pb.TagNumber(3)
  set outputCeiling($core.int value) => $_setUnsignedInt32(2, value);
  @$pb.TagNumber(3)
  $core.bool hasOutputCeiling() => $_has(2);
  @$pb.TagNumber(3)
  void clearOutputCeiling() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get name => $_getSZ(3);
  @$pb.TagNumber(4)
  set name($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasName() => $_has(3);
  @$pb.TagNumber(4)
  void clearName() => $_clearField(4);
}

class ChatModelOptions extends $pb.GeneratedMessage {
  factory ChatModelOptions({
    ChatModelLimits? local,
    ChatModelLimits? api,
    $core.bool? apiDefault,
  }) {
    final result = create();
    if (local != null) result.local = local;
    if (api != null) result.api = api;
    if (apiDefault != null) result.apiDefault = apiDefault;
    return result;
  }

  ChatModelOptions._();

  factory ChatModelOptions.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ChatModelOptions.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ChatModelOptions',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOM<ChatModelLimits>(1, _omitFieldNames ? '' : 'local',
        subBuilder: ChatModelLimits.create)
    ..aOM<ChatModelLimits>(2, _omitFieldNames ? '' : 'api',
        subBuilder: ChatModelLimits.create)
    ..aOB(3, _omitFieldNames ? '' : 'apiDefault')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ChatModelOptions clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ChatModelOptions copyWith(void Function(ChatModelOptions) updates) =>
      super.copyWith((message) => updates(message as ChatModelOptions))
          as ChatModelOptions;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ChatModelOptions create() => ChatModelOptions._();
  @$core.override
  ChatModelOptions createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ChatModelOptions getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ChatModelOptions>(create);
  static ChatModelOptions? _defaultInstance;

  @$pb.TagNumber(1)
  ChatModelLimits get local => $_getN(0);
  @$pb.TagNumber(1)
  set local(ChatModelLimits value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasLocal() => $_has(0);
  @$pb.TagNumber(1)
  void clearLocal() => $_clearField(1);
  @$pb.TagNumber(1)
  ChatModelLimits ensureLocal() => $_ensure(0);

  @$pb.TagNumber(2)
  ChatModelLimits get api => $_getN(1);
  @$pb.TagNumber(2)
  set api(ChatModelLimits value) => $_setField(2, value);
  @$pb.TagNumber(2)
  $core.bool hasApi() => $_has(1);
  @$pb.TagNumber(2)
  void clearApi() => $_clearField(2);
  @$pb.TagNumber(2)
  ChatModelLimits ensureApi() => $_ensure(1);

  @$pb.TagNumber(3)
  $core.bool get apiDefault => $_getBF(2);
  @$pb.TagNumber(3)
  set apiDefault($core.bool value) => $_setBool(2, value);
  @$pb.TagNumber(3)
  $core.bool hasApiDefault() => $_has(2);
  @$pb.TagNumber(3)
  void clearApiDefault() => $_clearField(3);
}

/// No local agent key, role, system instructions, backend or grants.
class AgentSettings extends $pb.GeneratedMessage {
  factory AgentSettings({
    $core.int? revision,
    $core.String? name,
    $core.String? style,
  }) {
    final result = create();
    if (revision != null) result.revision = revision;
    if (name != null) result.name = name;
    if (style != null) result.style = style;
    return result;
  }

  AgentSettings._();

  factory AgentSettings.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory AgentSettings.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'AgentSettings',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aI(1, _omitFieldNames ? '' : 'revision', fieldType: $pb.PbFieldType.OU3)
    ..aOS(2, _omitFieldNames ? '' : 'name')
    ..aOS(3, _omitFieldNames ? '' : 'style')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  AgentSettings clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  AgentSettings copyWith(void Function(AgentSettings) updates) =>
      super.copyWith((message) => updates(message as AgentSettings))
          as AgentSettings;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static AgentSettings create() => AgentSettings._();
  @$core.override
  AgentSettings createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static AgentSettings getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<AgentSettings>(create);
  static AgentSettings? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get revision => $_getIZ(0);
  @$pb.TagNumber(1)
  set revision($core.int value) => $_setUnsignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasRevision() => $_has(0);
  @$pb.TagNumber(1)
  void clearRevision() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get name => $_getSZ(1);
  @$pb.TagNumber(2)
  set name($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasName() => $_has(1);
  @$pb.TagNumber(2)
  void clearName() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get style => $_getSZ(2);
  @$pb.TagNumber(3)
  set style($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasStyle() => $_has(2);
  @$pb.TagNumber(3)
  void clearStyle() => $_clearField(3);
}

class AgentSettingsResult extends $pb.GeneratedMessage {
  factory AgentSettingsResult({
    $core.String? requestId,
    AgentSettingsState? state,
    AgentSettings? value,
  }) {
    final result = create();
    if (requestId != null) result.requestId = requestId;
    if (state != null) result.state = state;
    if (value != null) result.value = value;
    return result;
  }

  AgentSettingsResult._();

  factory AgentSettingsResult.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory AgentSettingsResult.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'AgentSettingsResult',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'requestId')
    ..aE<AgentSettingsState>(2, _omitFieldNames ? '' : 'state',
        enumValues: AgentSettingsState.values)
    ..aOM<AgentSettings>(3, _omitFieldNames ? '' : 'value',
        subBuilder: AgentSettings.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  AgentSettingsResult clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  AgentSettingsResult copyWith(void Function(AgentSettingsResult) updates) =>
      super.copyWith((message) => updates(message as AgentSettingsResult))
          as AgentSettingsResult;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static AgentSettingsResult create() => AgentSettingsResult._();
  @$core.override
  AgentSettingsResult createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static AgentSettingsResult getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<AgentSettingsResult>(create);
  static AgentSettingsResult? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get requestId => $_getSZ(0);
  @$pb.TagNumber(1)
  set requestId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasRequestId() => $_has(0);
  @$pb.TagNumber(1)
  void clearRequestId() => $_clearField(1);

  @$pb.TagNumber(2)
  AgentSettingsState get state => $_getN(1);
  @$pb.TagNumber(2)
  set state(AgentSettingsState value) => $_setField(2, value);
  @$pb.TagNumber(2)
  $core.bool hasState() => $_has(1);
  @$pb.TagNumber(2)
  void clearState() => $_clearField(2);

  @$pb.TagNumber(3)
  AgentSettings get value => $_getN(2);
  @$pb.TagNumber(3)
  set value(AgentSettings value) => $_setField(3, value);
  @$pb.TagNumber(3)
  $core.bool hasValue() => $_has(2);
  @$pb.TagNumber(3)
  void clearValue() => $_clearField(3);
  @$pb.TagNumber(3)
  AgentSettings ensureValue() => $_ensure(2);
}

class ChatGroup extends $pb.GeneratedMessage {
  factory ChatGroup({
    $core.String? id,
    $core.int? revision,
    $core.String? name,
    $core.Iterable<$core.String>? agentIds,
    $core.String? lead,
    $core.String? homeDeviceId,
    $core.bool? archived,
    $core.Iterable<AccountAgent>? participants,
    $core.Iterable<$core.String>? controllers,
  }) {
    final result = create();
    if (id != null) result.id = id;
    if (revision != null) result.revision = revision;
    if (name != null) result.name = name;
    if (agentIds != null) result.agentIds.addAll(agentIds);
    if (lead != null) result.lead = lead;
    if (homeDeviceId != null) result.homeDeviceId = homeDeviceId;
    if (archived != null) result.archived = archived;
    if (participants != null) result.participants.addAll(participants);
    if (controllers != null) result.controllers.addAll(controllers);
    return result;
  }

  ChatGroup._();

  factory ChatGroup.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ChatGroup.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ChatGroup',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'id')
    ..aI(2, _omitFieldNames ? '' : 'revision', fieldType: $pb.PbFieldType.OU3)
    ..aOS(3, _omitFieldNames ? '' : 'name')
    ..pPS(4, _omitFieldNames ? '' : 'agentIds')
    ..aOS(5, _omitFieldNames ? '' : 'lead')
    ..aOS(6, _omitFieldNames ? '' : 'homeDeviceId')
    ..aOB(7, _omitFieldNames ? '' : 'archived')
    ..pPM<AccountAgent>(8, _omitFieldNames ? '' : 'participants',
        subBuilder: AccountAgent.create)
    ..pPS(9, _omitFieldNames ? '' : 'controllers')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ChatGroup clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ChatGroup copyWith(void Function(ChatGroup) updates) =>
      super.copyWith((message) => updates(message as ChatGroup)) as ChatGroup;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ChatGroup create() => ChatGroup._();
  @$core.override
  ChatGroup createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ChatGroup getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ChatGroup>(create);
  static ChatGroup? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get id => $_getSZ(0);
  @$pb.TagNumber(1)
  set id($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasId() => $_has(0);
  @$pb.TagNumber(1)
  void clearId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.int get revision => $_getIZ(1);
  @$pb.TagNumber(2)
  set revision($core.int value) => $_setUnsignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasRevision() => $_has(1);
  @$pb.TagNumber(2)
  void clearRevision() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get name => $_getSZ(2);
  @$pb.TagNumber(3)
  set name($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasName() => $_has(2);
  @$pb.TagNumber(3)
  void clearName() => $_clearField(3);

  @$pb.TagNumber(4)
  $pb.PbList<$core.String> get agentIds => $_getList(3);

  @$pb.TagNumber(5)
  $core.String get lead => $_getSZ(4);
  @$pb.TagNumber(5)
  set lead($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasLead() => $_has(4);
  @$pb.TagNumber(5)
  void clearLead() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get homeDeviceId => $_getSZ(5);
  @$pb.TagNumber(6)
  set homeDeviceId($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasHomeDeviceId() => $_has(5);
  @$pb.TagNumber(6)
  void clearHomeDeviceId() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.bool get archived => $_getBF(6);
  @$pb.TagNumber(7)
  set archived($core.bool value) => $_setBool(6, value);
  @$pb.TagNumber(7)
  $core.bool hasArchived() => $_has(6);
  @$pb.TagNumber(7)
  void clearArchived() => $_clearField(7);

  @$pb.TagNumber(8)
  $pb.PbList<AccountAgent> get participants => $_getList(7);

  /// Explicit same-account guests. No agent or inference capability is implied.
  @$pb.TagNumber(9)
  $pb.PbList<$core.String> get controllers => $_getList(8);
}

class ChatPreferences extends $pb.GeneratedMessage {
  factory ChatPreferences({
    $core.String? displayName,
    $core.bool? enterNewline,
    $core.bool? compact,
    $core.bool? hideBadges,
    $core.bool? largeText,
  }) {
    final result = create();
    if (displayName != null) result.displayName = displayName;
    if (enterNewline != null) result.enterNewline = enterNewline;
    if (compact != null) result.compact = compact;
    if (hideBadges != null) result.hideBadges = hideBadges;
    if (largeText != null) result.largeText = largeText;
    return result;
  }

  ChatPreferences._();

  factory ChatPreferences.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ChatPreferences.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ChatPreferences',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'displayName')
    ..aOB(2, _omitFieldNames ? '' : 'enterNewline')
    ..aOB(3, _omitFieldNames ? '' : 'compact')
    ..aOB(4, _omitFieldNames ? '' : 'hideBadges')
    ..aOB(5, _omitFieldNames ? '' : 'largeText')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ChatPreferences clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ChatPreferences copyWith(void Function(ChatPreferences) updates) =>
      super.copyWith((message) => updates(message as ChatPreferences))
          as ChatPreferences;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ChatPreferences create() => ChatPreferences._();
  @$core.override
  ChatPreferences createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ChatPreferences getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ChatPreferences>(create);
  static ChatPreferences? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get displayName => $_getSZ(0);
  @$pb.TagNumber(1)
  set displayName($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasDisplayName() => $_has(0);
  @$pb.TagNumber(1)
  void clearDisplayName() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.bool get enterNewline => $_getBF(1);
  @$pb.TagNumber(2)
  set enterNewline($core.bool value) => $_setBool(1, value);
  @$pb.TagNumber(2)
  $core.bool hasEnterNewline() => $_has(1);
  @$pb.TagNumber(2)
  void clearEnterNewline() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.bool get compact => $_getBF(2);
  @$pb.TagNumber(3)
  set compact($core.bool value) => $_setBool(2, value);
  @$pb.TagNumber(3)
  $core.bool hasCompact() => $_has(2);
  @$pb.TagNumber(3)
  void clearCompact() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.bool get hideBadges => $_getBF(3);
  @$pb.TagNumber(4)
  set hideBadges($core.bool value) => $_setBool(3, value);
  @$pb.TagNumber(4)
  $core.bool hasHideBadges() => $_has(3);
  @$pb.TagNumber(4)
  void clearHideBadges() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.bool get largeText => $_getBF(4);
  @$pb.TagNumber(5)
  set largeText($core.bool value) => $_setBool(4, value);
  @$pb.TagNumber(5)
  $core.bool hasLargeText() => $_has(4);
  @$pb.TagNumber(5)
  void clearLargeText() => $_clearField(5);
}

class ResumeEdit extends $pb.GeneratedMessage {
  factory ResumeEdit({
    $core.String? operation,
    $core.bool? allowDrafts,
    $core.String? kind,
    $core.String? revision,
    $core.String? keep,
    $core.int? message,
  }) {
    final result = create();
    if (operation != null) result.operation = operation;
    if (allowDrafts != null) result.allowDrafts = allowDrafts;
    if (kind != null) result.kind = kind;
    if (revision != null) result.revision = revision;
    if (keep != null) result.keep = keep;
    if (message != null) result.message = message;
    return result;
  }

  ResumeEdit._();

  factory ResumeEdit.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ResumeEdit.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ResumeEdit',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'operation')
    ..aOB(2, _omitFieldNames ? '' : 'allowDrafts')
    ..aOS(3, _omitFieldNames ? '' : 'kind')
    ..aOS(4, _omitFieldNames ? '' : 'revision')
    ..aOS(5, _omitFieldNames ? '' : 'keep')
    ..aI(6, _omitFieldNames ? '' : 'message', fieldType: $pb.PbFieldType.OU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ResumeEdit clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ResumeEdit copyWith(void Function(ResumeEdit) updates) =>
      super.copyWith((message) => updates(message as ResumeEdit)) as ResumeEdit;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ResumeEdit create() => ResumeEdit._();
  @$core.override
  ResumeEdit createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ResumeEdit getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ResumeEdit>(create);
  static ResumeEdit? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get operation => $_getSZ(0);
  @$pb.TagNumber(1)
  set operation($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasOperation() => $_has(0);
  @$pb.TagNumber(1)
  void clearOperation() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.bool get allowDrafts => $_getBF(1);
  @$pb.TagNumber(2)
  set allowDrafts($core.bool value) => $_setBool(1, value);
  @$pb.TagNumber(2)
  $core.bool hasAllowDrafts() => $_has(1);
  @$pb.TagNumber(2)
  void clearAllowDrafts() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get kind => $_getSZ(2);
  @$pb.TagNumber(3)
  set kind($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasKind() => $_has(2);
  @$pb.TagNumber(3)
  void clearKind() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get revision => $_getSZ(3);
  @$pb.TagNumber(4)
  set revision($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasRevision() => $_has(3);
  @$pb.TagNumber(4)
  void clearRevision() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get keep => $_getSZ(4);
  @$pb.TagNumber(5)
  set keep($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasKeep() => $_has(4);
  @$pb.TagNumber(5)
  void clearKeep() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.int get message => $_getIZ(5);
  @$pb.TagNumber(6)
  set message($core.int value) => $_setUnsignedInt32(5, value);
  @$pb.TagNumber(6)
  $core.bool hasMessage() => $_has(5);
  @$pb.TagNumber(6)
  void clearMessage() => $_clearField(6);
}

class ResumeChoice extends $pb.GeneratedMessage {
  factory ResumeChoice({
    $core.String? version,
    $core.String? device,
    $core.String? value,
  }) {
    final result = create();
    if (version != null) result.version = version;
    if (device != null) result.device = device;
    if (value != null) result.value = value;
    return result;
  }

  ResumeChoice._();

  factory ResumeChoice.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ResumeChoice.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ResumeChoice',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'version')
    ..aOS(2, _omitFieldNames ? '' : 'device')
    ..aOS(3, _omitFieldNames ? '' : 'value')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ResumeChoice clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ResumeChoice copyWith(void Function(ResumeChoice) updates) =>
      super.copyWith((message) => updates(message as ResumeChoice))
          as ResumeChoice;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ResumeChoice create() => ResumeChoice._();
  @$core.override
  ResumeChoice createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ResumeChoice getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ResumeChoice>(create);
  static ResumeChoice? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get version => $_getSZ(0);
  @$pb.TagNumber(1)
  set version($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasVersion() => $_has(0);
  @$pb.TagNumber(1)
  void clearVersion() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get device => $_getSZ(1);
  @$pb.TagNumber(2)
  set device($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasDevice() => $_has(1);
  @$pb.TagNumber(2)
  void clearDevice() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get value => $_getSZ(2);
  @$pb.TagNumber(3)
  set value($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasValue() => $_has(2);
  @$pb.TagNumber(3)
  void clearValue() => $_clearField(3);
}

class ResumeConflict extends $pb.GeneratedMessage {
  factory ResumeConflict({
    $core.String? kind,
    $core.String? revision,
    $core.Iterable<ResumeChoice>? choices,
  }) {
    final result = create();
    if (kind != null) result.kind = kind;
    if (revision != null) result.revision = revision;
    if (choices != null) result.choices.addAll(choices);
    return result;
  }

  ResumeConflict._();

  factory ResumeConflict.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ResumeConflict.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ResumeConflict',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'kind')
    ..aOS(2, _omitFieldNames ? '' : 'revision')
    ..pPM<ResumeChoice>(3, _omitFieldNames ? '' : 'choices',
        subBuilder: ResumeChoice.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ResumeConflict clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ResumeConflict copyWith(void Function(ResumeConflict) updates) =>
      super.copyWith((message) => updates(message as ResumeConflict))
          as ResumeConflict;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ResumeConflict create() => ResumeConflict._();
  @$core.override
  ResumeConflict createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ResumeConflict getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ResumeConflict>(create);
  static ResumeConflict? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get kind => $_getSZ(0);
  @$pb.TagNumber(1)
  set kind($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasKind() => $_has(0);
  @$pb.TagNumber(1)
  void clearKind() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get revision => $_getSZ(1);
  @$pb.TagNumber(2)
  set revision($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasRevision() => $_has(1);
  @$pb.TagNumber(2)
  void clearRevision() => $_clearField(2);

  @$pb.TagNumber(3)
  $pb.PbList<ResumeChoice> get choices => $_getList(2);
}

class ChatResumeView extends $pb.GeneratedMessage {
  factory ChatResumeView({
    $core.bool? draftsEnabled,
    $core.String? draftBase,
    $core.int? anchor,
    $core.Iterable<ResumeConflict>? conflicts,
    $core.String? selectionVersion,
    $core.String? stateVersion,
  }) {
    final result = create();
    if (draftsEnabled != null) result.draftsEnabled = draftsEnabled;
    if (draftBase != null) result.draftBase = draftBase;
    if (anchor != null) result.anchor = anchor;
    if (conflicts != null) result.conflicts.addAll(conflicts);
    if (selectionVersion != null) result.selectionVersion = selectionVersion;
    if (stateVersion != null) result.stateVersion = stateVersion;
    return result;
  }

  ChatResumeView._();

  factory ChatResumeView.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ChatResumeView.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ChatResumeView',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOB(1, _omitFieldNames ? '' : 'draftsEnabled')
    ..aOS(2, _omitFieldNames ? '' : 'draftBase')
    ..aI(3, _omitFieldNames ? '' : 'anchor', fieldType: $pb.PbFieldType.OU3)
    ..pPM<ResumeConflict>(4, _omitFieldNames ? '' : 'conflicts',
        subBuilder: ResumeConflict.create)
    ..aOS(5, _omitFieldNames ? '' : 'selectionVersion')
    ..aOS(6, _omitFieldNames ? '' : 'stateVersion')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ChatResumeView clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ChatResumeView copyWith(void Function(ChatResumeView) updates) =>
      super.copyWith((message) => updates(message as ChatResumeView))
          as ChatResumeView;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ChatResumeView create() => ChatResumeView._();
  @$core.override
  ChatResumeView createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ChatResumeView getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ChatResumeView>(create);
  static ChatResumeView? _defaultInstance;

  @$pb.TagNumber(1)
  $core.bool get draftsEnabled => $_getBF(0);
  @$pb.TagNumber(1)
  set draftsEnabled($core.bool value) => $_setBool(0, value);
  @$pb.TagNumber(1)
  $core.bool hasDraftsEnabled() => $_has(0);
  @$pb.TagNumber(1)
  void clearDraftsEnabled() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get draftBase => $_getSZ(1);
  @$pb.TagNumber(2)
  set draftBase($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasDraftBase() => $_has(1);
  @$pb.TagNumber(2)
  void clearDraftBase() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.int get anchor => $_getIZ(2);
  @$pb.TagNumber(3)
  set anchor($core.int value) => $_setUnsignedInt32(2, value);
  @$pb.TagNumber(3)
  $core.bool hasAnchor() => $_has(2);
  @$pb.TagNumber(3)
  void clearAnchor() => $_clearField(3);

  @$pb.TagNumber(4)
  $pb.PbList<ResumeConflict> get conflicts => $_getList(3);

  @$pb.TagNumber(5)
  $core.String get selectionVersion => $_getSZ(4);
  @$pb.TagNumber(5)
  set selectionVersion($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasSelectionVersion() => $_has(4);
  @$pb.TagNumber(5)
  void clearSelectionVersion() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get stateVersion => $_getSZ(5);
  @$pb.TagNumber(6)
  set stateVersion($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasStateVersion() => $_has(5);
  @$pb.TagNumber(6)
  void clearStateVersion() => $_clearField(6);
}

class ConversationCommand extends $pb.GeneratedMessage {
  factory ConversationCommand({
    ConversationAction? action,
    $core.String? owner,
    $core.String? thread,
    ChatAgent? agent,
    ChatGroup? group,
    $core.String? text,
    $core.String? target,
    $core.int? before,
    ChatPreferences? preferences,
    $core.int? pending,
    $core.String? goalId,
    GoalOptions? goalOptions,
    $0.UiEvent? answer,
    $core.bool? allowFiles,
    $core.bool? skipQuestions,
    AgentSettings? settings,
    $core.int? visibleThrough,
    $core.int? goalVersion,
    $core.bool? allowConsult,
    GoalAdjustment? adjustment,
    $core.int? groupRevision,
    TaskSyncPolicy? taskSync,
    $core.bool? confirmTaskUpload,
    $core.String? copyReviewId,
    FactEdit? fact,
    FactSelection? factSelection,
    ChatSearch? search,
    $core.bool? editTuning,
    InferenceRunLimits? executionLimits,
    GroupMemory? groupMemory,
    CitationSelection? citation,
    ResumeEdit? resumeEdit,
    $core.String? resumeDraftBase,
    GroupMemoMainEdit? memoMain,
    GroupMemoWorkEdit? memoWork,
    $core.String? memoDocId,
    $core.bool? memoEnabled,
    AgentToolPolicy? toolPolicy,
    DeviceToolPermission? toolPermission,
    $core.String? toolApprovalId,
    $core.bool? approveTool,
    $core.List<$core.int>? agentDirectoryBookmark,
  }) {
    final result = create();
    if (action != null) result.action = action;
    if (owner != null) result.owner = owner;
    if (thread != null) result.thread = thread;
    if (agent != null) result.agent = agent;
    if (group != null) result.group = group;
    if (text != null) result.text = text;
    if (target != null) result.target = target;
    if (before != null) result.before = before;
    if (preferences != null) result.preferences = preferences;
    if (pending != null) result.pending = pending;
    if (goalId != null) result.goalId = goalId;
    if (goalOptions != null) result.goalOptions = goalOptions;
    if (answer != null) result.answer = answer;
    if (allowFiles != null) result.allowFiles = allowFiles;
    if (skipQuestions != null) result.skipQuestions = skipQuestions;
    if (settings != null) result.settings = settings;
    if (visibleThrough != null) result.visibleThrough = visibleThrough;
    if (goalVersion != null) result.goalVersion = goalVersion;
    if (allowConsult != null) result.allowConsult = allowConsult;
    if (adjustment != null) result.adjustment = adjustment;
    if (groupRevision != null) result.groupRevision = groupRevision;
    if (taskSync != null) result.taskSync = taskSync;
    if (confirmTaskUpload != null) result.confirmTaskUpload = confirmTaskUpload;
    if (copyReviewId != null) result.copyReviewId = copyReviewId;
    if (fact != null) result.fact = fact;
    if (factSelection != null) result.factSelection = factSelection;
    if (search != null) result.search = search;
    if (editTuning != null) result.editTuning = editTuning;
    if (executionLimits != null) result.executionLimits = executionLimits;
    if (groupMemory != null) result.groupMemory = groupMemory;
    if (citation != null) result.citation = citation;
    if (resumeEdit != null) result.resumeEdit = resumeEdit;
    if (resumeDraftBase != null) result.resumeDraftBase = resumeDraftBase;
    if (memoMain != null) result.memoMain = memoMain;
    if (memoWork != null) result.memoWork = memoWork;
    if (memoDocId != null) result.memoDocId = memoDocId;
    if (memoEnabled != null) result.memoEnabled = memoEnabled;
    if (toolPolicy != null) result.toolPolicy = toolPolicy;
    if (toolPermission != null) result.toolPermission = toolPermission;
    if (toolApprovalId != null) result.toolApprovalId = toolApprovalId;
    if (approveTool != null) result.approveTool = approveTool;
    if (agentDirectoryBookmark != null)
      result.agentDirectoryBookmark = agentDirectoryBookmark;
    return result;
  }

  ConversationCommand._();

  factory ConversationCommand.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ConversationCommand.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ConversationCommand',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aE<ConversationAction>(1, _omitFieldNames ? '' : 'action',
        enumValues: ConversationAction.values)
    ..aOS(2, _omitFieldNames ? '' : 'owner')
    ..aOS(3, _omitFieldNames ? '' : 'thread')
    ..aOM<ChatAgent>(4, _omitFieldNames ? '' : 'agent',
        subBuilder: ChatAgent.create)
    ..aOM<ChatGroup>(5, _omitFieldNames ? '' : 'group',
        subBuilder: ChatGroup.create)
    ..aOS(6, _omitFieldNames ? '' : 'text')
    ..aOS(7, _omitFieldNames ? '' : 'target')
    ..aI(8, _omitFieldNames ? '' : 'before', fieldType: $pb.PbFieldType.OU3)
    ..aOM<ChatPreferences>(9, _omitFieldNames ? '' : 'preferences',
        subBuilder: ChatPreferences.create)
    ..aI(10, _omitFieldNames ? '' : 'pending', fieldType: $pb.PbFieldType.OU3)
    ..aOS(11, _omitFieldNames ? '' : 'goalId')
    ..aOM<GoalOptions>(12, _omitFieldNames ? '' : 'goalOptions',
        subBuilder: GoalOptions.create)
    ..aOM<$0.UiEvent>(13, _omitFieldNames ? '' : 'answer',
        subBuilder: $0.UiEvent.create)
    ..aOB(14, _omitFieldNames ? '' : 'allowFiles')
    ..aOB(15, _omitFieldNames ? '' : 'skipQuestions')
    ..aOM<AgentSettings>(16, _omitFieldNames ? '' : 'settings',
        subBuilder: AgentSettings.create)
    ..aI(17, _omitFieldNames ? '' : 'visibleThrough',
        fieldType: $pb.PbFieldType.OU3)
    ..aI(18, _omitFieldNames ? '' : 'goalVersion',
        fieldType: $pb.PbFieldType.OU3)
    ..aOB(19, _omitFieldNames ? '' : 'allowConsult')
    ..aOM<GoalAdjustment>(20, _omitFieldNames ? '' : 'adjustment',
        subBuilder: GoalAdjustment.create)
    ..aI(21, _omitFieldNames ? '' : 'groupRevision',
        fieldType: $pb.PbFieldType.OU3)
    ..aOM<TaskSyncPolicy>(22, _omitFieldNames ? '' : 'taskSync',
        subBuilder: TaskSyncPolicy.create)
    ..aOB(23, _omitFieldNames ? '' : 'confirmTaskUpload')
    ..aOS(24, _omitFieldNames ? '' : 'copyReviewId')
    ..aOM<FactEdit>(25, _omitFieldNames ? '' : 'fact',
        subBuilder: FactEdit.create)
    ..aOM<FactSelection>(26, _omitFieldNames ? '' : 'factSelection',
        subBuilder: FactSelection.create)
    ..aOM<ChatSearch>(27, _omitFieldNames ? '' : 'search',
        subBuilder: ChatSearch.create)
    ..aOB(28, _omitFieldNames ? '' : 'editTuning')
    ..aOM<InferenceRunLimits>(100, _omitFieldNames ? '' : 'executionLimits',
        subBuilder: InferenceRunLimits.create)
    ..aOM<GroupMemory>(140, _omitFieldNames ? '' : 'groupMemory',
        subBuilder: GroupMemory.create)
    ..aOM<CitationSelection>(141, _omitFieldNames ? '' : 'citation',
        subBuilder: CitationSelection.create)
    ..aOM<ResumeEdit>(180, _omitFieldNames ? '' : 'resumeEdit',
        subBuilder: ResumeEdit.create)
    ..aOS(181, _omitFieldNames ? '' : 'resumeDraftBase')
    ..aOM<GroupMemoMainEdit>(190, _omitFieldNames ? '' : 'memoMain',
        subBuilder: GroupMemoMainEdit.create)
    ..aOM<GroupMemoWorkEdit>(191, _omitFieldNames ? '' : 'memoWork',
        subBuilder: GroupMemoWorkEdit.create)
    ..aOS(192, _omitFieldNames ? '' : 'memoDocId')
    ..aOB(193, _omitFieldNames ? '' : 'memoEnabled')
    ..aOM<AgentToolPolicy>(194, _omitFieldNames ? '' : 'toolPolicy',
        subBuilder: AgentToolPolicy.create)
    ..aOM<DeviceToolPermission>(195, _omitFieldNames ? '' : 'toolPermission',
        subBuilder: DeviceToolPermission.create)
    ..aOS(196, _omitFieldNames ? '' : 'toolApprovalId')
    ..aOB(197, _omitFieldNames ? '' : 'approveTool')
    ..a<$core.List<$core.int>>(198,
        _omitFieldNames ? '' : 'agentDirectoryBookmark', $pb.PbFieldType.OY)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ConversationCommand clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ConversationCommand copyWith(void Function(ConversationCommand) updates) =>
      super.copyWith((message) => updates(message as ConversationCommand))
          as ConversationCommand;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ConversationCommand create() => ConversationCommand._();
  @$core.override
  ConversationCommand createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ConversationCommand getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ConversationCommand>(create);
  static ConversationCommand? _defaultInstance;

  @$pb.TagNumber(1)
  ConversationAction get action => $_getN(0);
  @$pb.TagNumber(1)
  set action(ConversationAction value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasAction() => $_has(0);
  @$pb.TagNumber(1)
  void clearAction() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get owner => $_getSZ(1);
  @$pb.TagNumber(2)
  set owner($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasOwner() => $_has(1);
  @$pb.TagNumber(2)
  void clearOwner() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get thread => $_getSZ(2);
  @$pb.TagNumber(3)
  set thread($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasThread() => $_has(2);
  @$pb.TagNumber(3)
  void clearThread() => $_clearField(3);

  @$pb.TagNumber(4)
  ChatAgent get agent => $_getN(3);
  @$pb.TagNumber(4)
  set agent(ChatAgent value) => $_setField(4, value);
  @$pb.TagNumber(4)
  $core.bool hasAgent() => $_has(3);
  @$pb.TagNumber(4)
  void clearAgent() => $_clearField(4);
  @$pb.TagNumber(4)
  ChatAgent ensureAgent() => $_ensure(3);

  @$pb.TagNumber(5)
  ChatGroup get group => $_getN(4);
  @$pb.TagNumber(5)
  set group(ChatGroup value) => $_setField(5, value);
  @$pb.TagNumber(5)
  $core.bool hasGroup() => $_has(4);
  @$pb.TagNumber(5)
  void clearGroup() => $_clearField(5);
  @$pb.TagNumber(5)
  ChatGroup ensureGroup() => $_ensure(4);

  @$pb.TagNumber(6)
  $core.String get text => $_getSZ(5);
  @$pb.TagNumber(6)
  set text($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasText() => $_has(5);
  @$pb.TagNumber(6)
  void clearText() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.String get target => $_getSZ(6);
  @$pb.TagNumber(7)
  set target($core.String value) => $_setString(6, value);
  @$pb.TagNumber(7)
  $core.bool hasTarget() => $_has(6);
  @$pb.TagNumber(7)
  void clearTarget() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.int get before => $_getIZ(7);
  @$pb.TagNumber(8)
  set before($core.int value) => $_setUnsignedInt32(7, value);
  @$pb.TagNumber(8)
  $core.bool hasBefore() => $_has(7);
  @$pb.TagNumber(8)
  void clearBefore() => $_clearField(8);

  @$pb.TagNumber(9)
  ChatPreferences get preferences => $_getN(8);
  @$pb.TagNumber(9)
  set preferences(ChatPreferences value) => $_setField(9, value);
  @$pb.TagNumber(9)
  $core.bool hasPreferences() => $_has(8);
  @$pb.TagNumber(9)
  void clearPreferences() => $_clearField(9);
  @$pb.TagNumber(9)
  ChatPreferences ensurePreferences() => $_ensure(8);

  @$pb.TagNumber(10)
  $core.int get pending => $_getIZ(9);
  @$pb.TagNumber(10)
  set pending($core.int value) => $_setUnsignedInt32(9, value);
  @$pb.TagNumber(10)
  $core.bool hasPending() => $_has(9);
  @$pb.TagNumber(10)
  void clearPending() => $_clearField(10);

  @$pb.TagNumber(11)
  $core.String get goalId => $_getSZ(10);
  @$pb.TagNumber(11)
  set goalId($core.String value) => $_setString(10, value);
  @$pb.TagNumber(11)
  $core.bool hasGoalId() => $_has(10);
  @$pb.TagNumber(11)
  void clearGoalId() => $_clearField(11);

  @$pb.TagNumber(12)
  GoalOptions get goalOptions => $_getN(11);
  @$pb.TagNumber(12)
  set goalOptions(GoalOptions value) => $_setField(12, value);
  @$pb.TagNumber(12)
  $core.bool hasGoalOptions() => $_has(11);
  @$pb.TagNumber(12)
  void clearGoalOptions() => $_clearField(12);
  @$pb.TagNumber(12)
  GoalOptions ensureGoalOptions() => $_ensure(11);

  @$pb.TagNumber(13)
  $0.UiEvent get answer => $_getN(12);
  @$pb.TagNumber(13)
  set answer($0.UiEvent value) => $_setField(13, value);
  @$pb.TagNumber(13)
  $core.bool hasAnswer() => $_has(12);
  @$pb.TagNumber(13)
  void clearAnswer() => $_clearField(13);
  @$pb.TagNumber(13)
  $0.UiEvent ensureAnswer() => $_ensure(12);

  @$pb.TagNumber(14)
  $core.bool get allowFiles => $_getBF(13);
  @$pb.TagNumber(14)
  set allowFiles($core.bool value) => $_setBool(13, value);
  @$pb.TagNumber(14)
  $core.bool hasAllowFiles() => $_has(13);
  @$pb.TagNumber(14)
  void clearAllowFiles() => $_clearField(14);

  @$pb.TagNumber(15)
  $core.bool get skipQuestions => $_getBF(14);
  @$pb.TagNumber(15)
  set skipQuestions($core.bool value) => $_setBool(14, value);
  @$pb.TagNumber(15)
  $core.bool hasSkipQuestions() => $_has(14);
  @$pb.TagNumber(15)
  void clearSkipQuestions() => $_clearField(15);

  @$pb.TagNumber(16)
  AgentSettings get settings => $_getN(15);
  @$pb.TagNumber(16)
  set settings(AgentSettings value) => $_setField(16, value);
  @$pb.TagNumber(16)
  $core.bool hasSettings() => $_has(15);
  @$pb.TagNumber(16)
  void clearSettings() => $_clearField(16);
  @$pb.TagNumber(16)
  AgentSettings ensureSettings() => $_ensure(15);

  /// READ_CHAT on a group. Absent preserves legacy local-only read behavior.
  /// Zero previews without clearing badges. A positive value must match the
  /// last committed row displayed at the bottom of the foreground thread.
  @$pb.TagNumber(17)
  $core.int get visibleThrough => $_getIZ(16);
  @$pb.TagNumber(17)
  set visibleThrough($core.int value) => $_setUnsignedInt32(16, value);
  @$pb.TagNumber(17)
  $core.bool hasVisibleThrough() => $_has(16);
  @$pb.TagNumber(17)
  void clearVisibleThrough() => $_clearField(17);

  @$pb.TagNumber(18)
  $core.int get goalVersion => $_getIZ(17);
  @$pb.TagNumber(18)
  set goalVersion($core.int value) => $_setUnsignedInt32(17, value);
  @$pb.TagNumber(18)
  $core.bool hasGoalVersion() => $_has(17);
  @$pb.TagNumber(18)
  void clearGoalVersion() => $_clearField(18);

  @$pb.TagNumber(19)
  $core.bool get allowConsult => $_getBF(18);
  @$pb.TagNumber(19)
  set allowConsult($core.bool value) => $_setBool(18, value);
  @$pb.TagNumber(19)
  $core.bool hasAllowConsult() => $_has(18);
  @$pb.TagNumber(19)
  void clearAllowConsult() => $_clearField(19);

  @$pb.TagNumber(20)
  GoalAdjustment get adjustment => $_getN(19);
  @$pb.TagNumber(20)
  set adjustment(GoalAdjustment value) => $_setField(20, value);
  @$pb.TagNumber(20)
  $core.bool hasAdjustment() => $_has(19);
  @$pb.TagNumber(20)
  void clearAdjustment() => $_clearField(20);
  @$pb.TagNumber(20)
  GoalAdjustment ensureAdjustment() => $_ensure(19);

  @$pb.TagNumber(21)
  $core.int get groupRevision => $_getIZ(20);
  @$pb.TagNumber(21)
  set groupRevision($core.int value) => $_setUnsignedInt32(20, value);
  @$pb.TagNumber(21)
  $core.bool hasGroupRevision() => $_has(20);
  @$pb.TagNumber(21)
  void clearGroupRevision() => $_clearField(21);

  @$pb.TagNumber(22)
  TaskSyncPolicy get taskSync => $_getN(21);
  @$pb.TagNumber(22)
  set taskSync(TaskSyncPolicy value) => $_setField(22, value);
  @$pb.TagNumber(22)
  $core.bool hasTaskSync() => $_has(21);
  @$pb.TagNumber(22)
  void clearTaskSync() => $_clearField(22);
  @$pb.TagNumber(22)
  TaskSyncPolicy ensureTaskSync() => $_ensure(21);

  @$pb.TagNumber(23)
  $core.bool get confirmTaskUpload => $_getBF(22);
  @$pb.TagNumber(23)
  set confirmTaskUpload($core.bool value) => $_setBool(22, value);
  @$pb.TagNumber(23)
  $core.bool hasConfirmTaskUpload() => $_has(22);
  @$pb.TagNumber(23)
  void clearConfirmTaskUpload() => $_clearField(23);

  @$pb.TagNumber(24)
  $core.String get copyReviewId => $_getSZ(23);
  @$pb.TagNumber(24)
  set copyReviewId($core.String value) => $_setString(23, value);
  @$pb.TagNumber(24)
  $core.bool hasCopyReviewId() => $_has(23);
  @$pb.TagNumber(24)
  void clearCopyReviewId() => $_clearField(24);

  @$pb.TagNumber(25)
  FactEdit get fact => $_getN(24);
  @$pb.TagNumber(25)
  set fact(FactEdit value) => $_setField(25, value);
  @$pb.TagNumber(25)
  $core.bool hasFact() => $_has(24);
  @$pb.TagNumber(25)
  void clearFact() => $_clearField(25);
  @$pb.TagNumber(25)
  FactEdit ensureFact() => $_ensure(24);

  @$pb.TagNumber(26)
  FactSelection get factSelection => $_getN(25);
  @$pb.TagNumber(26)
  set factSelection(FactSelection value) => $_setField(26, value);
  @$pb.TagNumber(26)
  $core.bool hasFactSelection() => $_has(25);
  @$pb.TagNumber(26)
  void clearFactSelection() => $_clearField(26);
  @$pb.TagNumber(26)
  FactSelection ensureFactSelection() => $_ensure(25);

  @$pb.TagNumber(27)
  ChatSearch get search => $_getN(26);
  @$pb.TagNumber(27)
  set search(ChatSearch value) => $_setField(27, value);
  @$pb.TagNumber(27)
  $core.bool hasSearch() => $_has(26);
  @$pb.TagNumber(27)
  void clearSearch() => $_clearField(27);
  @$pb.TagNumber(27)
  ChatSearch ensureSearch() => $_ensure(26);

  @$pb.TagNumber(28)
  $core.bool get editTuning => $_getBF(27);
  @$pb.TagNumber(28)
  set editTuning($core.bool value) => $_setBool(27, value);
  @$pb.TagNumber(28)
  $core.bool hasEditTuning() => $_has(27);
  @$pb.TagNumber(28)
  void clearEditTuning() => $_clearField(28);

  @$pb.TagNumber(100)
  InferenceRunLimits get executionLimits => $_getN(28);
  @$pb.TagNumber(100)
  set executionLimits(InferenceRunLimits value) => $_setField(100, value);
  @$pb.TagNumber(100)
  $core.bool hasExecutionLimits() => $_has(28);
  @$pb.TagNumber(100)
  void clearExecutionLimits() => $_clearField(100);
  @$pb.TagNumber(100)
  InferenceRunLimits ensureExecutionLimits() => $_ensure(28);

  @$pb.TagNumber(140)
  GroupMemory get groupMemory => $_getN(29);
  @$pb.TagNumber(140)
  set groupMemory(GroupMemory value) => $_setField(140, value);
  @$pb.TagNumber(140)
  $core.bool hasGroupMemory() => $_has(29);
  @$pb.TagNumber(140)
  void clearGroupMemory() => $_clearField(140);
  @$pb.TagNumber(140)
  GroupMemory ensureGroupMemory() => $_ensure(29);

  @$pb.TagNumber(141)
  CitationSelection get citation => $_getN(30);
  @$pb.TagNumber(141)
  set citation(CitationSelection value) => $_setField(141, value);
  @$pb.TagNumber(141)
  $core.bool hasCitation() => $_has(30);
  @$pb.TagNumber(141)
  void clearCitation() => $_clearField(141);
  @$pb.TagNumber(141)
  CitationSelection ensureCitation() => $_ensure(30);

  @$pb.TagNumber(180)
  ResumeEdit get resumeEdit => $_getN(31);
  @$pb.TagNumber(180)
  set resumeEdit(ResumeEdit value) => $_setField(180, value);
  @$pb.TagNumber(180)
  $core.bool hasResumeEdit() => $_has(31);
  @$pb.TagNumber(180)
  void clearResumeEdit() => $_clearField(180);
  @$pb.TagNumber(180)
  ResumeEdit ensureResumeEdit() => $_ensure(31);

  @$pb.TagNumber(181)
  $core.String get resumeDraftBase => $_getSZ(32);
  @$pb.TagNumber(181)
  set resumeDraftBase($core.String value) => $_setString(32, value);
  @$pb.TagNumber(181)
  $core.bool hasResumeDraftBase() => $_has(32);
  @$pb.TagNumber(181)
  void clearResumeDraftBase() => $_clearField(181);

  @$pb.TagNumber(190)
  GroupMemoMainEdit get memoMain => $_getN(33);
  @$pb.TagNumber(190)
  set memoMain(GroupMemoMainEdit value) => $_setField(190, value);
  @$pb.TagNumber(190)
  $core.bool hasMemoMain() => $_has(33);
  @$pb.TagNumber(190)
  void clearMemoMain() => $_clearField(190);
  @$pb.TagNumber(190)
  GroupMemoMainEdit ensureMemoMain() => $_ensure(33);

  @$pb.TagNumber(191)
  GroupMemoWorkEdit get memoWork => $_getN(34);
  @$pb.TagNumber(191)
  set memoWork(GroupMemoWorkEdit value) => $_setField(191, value);
  @$pb.TagNumber(191)
  $core.bool hasMemoWork() => $_has(34);
  @$pb.TagNumber(191)
  void clearMemoWork() => $_clearField(191);
  @$pb.TagNumber(191)
  GroupMemoWorkEdit ensureMemoWork() => $_ensure(34);

  @$pb.TagNumber(192)
  $core.String get memoDocId => $_getSZ(35);
  @$pb.TagNumber(192)
  set memoDocId($core.String value) => $_setString(35, value);
  @$pb.TagNumber(192)
  $core.bool hasMemoDocId() => $_has(35);
  @$pb.TagNumber(192)
  void clearMemoDocId() => $_clearField(192);

  @$pb.TagNumber(193)
  $core.bool get memoEnabled => $_getBF(36);
  @$pb.TagNumber(193)
  set memoEnabled($core.bool value) => $_setBool(36, value);
  @$pb.TagNumber(193)
  $core.bool hasMemoEnabled() => $_has(36);
  @$pb.TagNumber(193)
  void clearMemoEnabled() => $_clearField(193);

  @$pb.TagNumber(194)
  AgentToolPolicy get toolPolicy => $_getN(37);
  @$pb.TagNumber(194)
  set toolPolicy(AgentToolPolicy value) => $_setField(194, value);
  @$pb.TagNumber(194)
  $core.bool hasToolPolicy() => $_has(37);
  @$pb.TagNumber(194)
  void clearToolPolicy() => $_clearField(194);
  @$pb.TagNumber(194)
  AgentToolPolicy ensureToolPolicy() => $_ensure(37);

  @$pb.TagNumber(195)
  DeviceToolPermission get toolPermission => $_getN(38);
  @$pb.TagNumber(195)
  set toolPermission(DeviceToolPermission value) => $_setField(195, value);
  @$pb.TagNumber(195)
  $core.bool hasToolPermission() => $_has(38);
  @$pb.TagNumber(195)
  void clearToolPermission() => $_clearField(195);
  @$pb.TagNumber(195)
  DeviceToolPermission ensureToolPermission() => $_ensure(38);

  @$pb.TagNumber(196)
  $core.String get toolApprovalId => $_getSZ(39);
  @$pb.TagNumber(196)
  set toolApprovalId($core.String value) => $_setString(39, value);
  @$pb.TagNumber(196)
  $core.bool hasToolApprovalId() => $_has(39);
  @$pb.TagNumber(196)
  void clearToolApprovalId() => $_clearField(196);

  @$pb.TagNumber(197)
  $core.bool get approveTool => $_getBF(40);
  @$pb.TagNumber(197)
  set approveTool($core.bool value) => $_setBool(40, value);
  @$pb.TagNumber(197)
  $core.bool hasApproveTool() => $_has(40);
  @$pb.TagNumber(197)
  void clearApproveTool() => $_clearField(197);

  @$pb.TagNumber(198)
  $core.List<$core.int> get agentDirectoryBookmark => $_getN(41);
  @$pb.TagNumber(198)
  set agentDirectoryBookmark($core.List<$core.int> value) =>
      $_setBytes(41, value);
  @$pb.TagNumber(198)
  $core.bool hasAgentDirectoryBookmark() => $_has(41);
  @$pb.TagNumber(198)
  void clearAgentDirectoryBookmark() => $_clearField(198);
}

class TaskCopyReview extends $pb.GeneratedMessage {
  factory TaskCopyReview({
    $core.String? requestId,
    $core.bool? pending,
    $core.int? sessions,
    $core.int? events,
    $core.bool? deleted,
    $core.String? error,
    $core.String? reviewId,
    $core.bool? recheckRequired,
  }) {
    final result = create();
    if (requestId != null) result.requestId = requestId;
    if (pending != null) result.pending = pending;
    if (sessions != null) result.sessions = sessions;
    if (events != null) result.events = events;
    if (deleted != null) result.deleted = deleted;
    if (error != null) result.error = error;
    if (reviewId != null) result.reviewId = reviewId;
    if (recheckRequired != null) result.recheckRequired = recheckRequired;
    return result;
  }

  TaskCopyReview._();

  factory TaskCopyReview.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory TaskCopyReview.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'TaskCopyReview',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'requestId')
    ..aOB(2, _omitFieldNames ? '' : 'pending')
    ..aI(3, _omitFieldNames ? '' : 'sessions', fieldType: $pb.PbFieldType.OU3)
    ..aI(4, _omitFieldNames ? '' : 'events', fieldType: $pb.PbFieldType.OU3)
    ..aOB(5, _omitFieldNames ? '' : 'deleted')
    ..aOS(6, _omitFieldNames ? '' : 'error')
    ..aOS(7, _omitFieldNames ? '' : 'reviewId')
    ..aOB(8, _omitFieldNames ? '' : 'recheckRequired')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  TaskCopyReview clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  TaskCopyReview copyWith(void Function(TaskCopyReview) updates) =>
      super.copyWith((message) => updates(message as TaskCopyReview))
          as TaskCopyReview;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static TaskCopyReview create() => TaskCopyReview._();
  @$core.override
  TaskCopyReview createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static TaskCopyReview getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<TaskCopyReview>(create);
  static TaskCopyReview? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get requestId => $_getSZ(0);
  @$pb.TagNumber(1)
  set requestId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasRequestId() => $_has(0);
  @$pb.TagNumber(1)
  void clearRequestId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.bool get pending => $_getBF(1);
  @$pb.TagNumber(2)
  set pending($core.bool value) => $_setBool(1, value);
  @$pb.TagNumber(2)
  $core.bool hasPending() => $_has(1);
  @$pb.TagNumber(2)
  void clearPending() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.int get sessions => $_getIZ(2);
  @$pb.TagNumber(3)
  set sessions($core.int value) => $_setUnsignedInt32(2, value);
  @$pb.TagNumber(3)
  $core.bool hasSessions() => $_has(2);
  @$pb.TagNumber(3)
  void clearSessions() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.int get events => $_getIZ(3);
  @$pb.TagNumber(4)
  set events($core.int value) => $_setUnsignedInt32(3, value);
  @$pb.TagNumber(4)
  $core.bool hasEvents() => $_has(3);
  @$pb.TagNumber(4)
  void clearEvents() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.bool get deleted => $_getBF(4);
  @$pb.TagNumber(5)
  set deleted($core.bool value) => $_setBool(4, value);
  @$pb.TagNumber(5)
  $core.bool hasDeleted() => $_has(4);
  @$pb.TagNumber(5)
  void clearDeleted() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get error => $_getSZ(5);
  @$pb.TagNumber(6)
  set error($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasError() => $_has(5);
  @$pb.TagNumber(6)
  void clearError() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.String get reviewId => $_getSZ(6);
  @$pb.TagNumber(7)
  set reviewId($core.String value) => $_setString(6, value);
  @$pb.TagNumber(7)
  $core.bool hasReviewId() => $_has(6);
  @$pb.TagNumber(7)
  void clearReviewId() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.bool get recheckRequired => $_getBF(7);
  @$pb.TagNumber(8)
  set recheckRequired($core.bool value) => $_setBool(7, value);
  @$pb.TagNumber(8)
  $core.bool hasRecheckRequired() => $_has(7);
  @$pb.TagNumber(8)
  void clearRecheckRequired() => $_clearField(8);
}

class TaskSyncPolicy extends $pb.GeneratedMessage {
  factory TaskSyncPolicy({
    $core.String? binding,
    $core.int? revision,
    $core.bool? enabled,
    $core.bool? deviceOnly,
  }) {
    final result = create();
    if (binding != null) result.binding = binding;
    if (revision != null) result.revision = revision;
    if (enabled != null) result.enabled = enabled;
    if (deviceOnly != null) result.deviceOnly = deviceOnly;
    return result;
  }

  TaskSyncPolicy._();

  factory TaskSyncPolicy.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory TaskSyncPolicy.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'TaskSyncPolicy',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'binding')
    ..aI(2, _omitFieldNames ? '' : 'revision', fieldType: $pb.PbFieldType.OU3)
    ..aOB(3, _omitFieldNames ? '' : 'enabled')
    ..aOB(4, _omitFieldNames ? '' : 'deviceOnly')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  TaskSyncPolicy clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  TaskSyncPolicy copyWith(void Function(TaskSyncPolicy) updates) =>
      super.copyWith((message) => updates(message as TaskSyncPolicy))
          as TaskSyncPolicy;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static TaskSyncPolicy create() => TaskSyncPolicy._();
  @$core.override
  TaskSyncPolicy createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static TaskSyncPolicy getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<TaskSyncPolicy>(create);
  static TaskSyncPolicy? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get binding => $_getSZ(0);
  @$pb.TagNumber(1)
  set binding($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasBinding() => $_has(0);
  @$pb.TagNumber(1)
  void clearBinding() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.int get revision => $_getIZ(1);
  @$pb.TagNumber(2)
  set revision($core.int value) => $_setUnsignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasRevision() => $_has(1);
  @$pb.TagNumber(2)
  void clearRevision() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.bool get enabled => $_getBF(2);
  @$pb.TagNumber(3)
  set enabled($core.bool value) => $_setBool(2, value);
  @$pb.TagNumber(3)
  $core.bool hasEnabled() => $_has(2);
  @$pb.TagNumber(3)
  void clearEnabled() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.bool get deviceOnly => $_getBF(3);
  @$pb.TagNumber(4)
  set deviceOnly($core.bool value) => $_setBool(3, value);
  @$pb.TagNumber(4)
  $core.bool hasDeviceOnly() => $_has(3);
  @$pb.TagNumber(4)
  void clearDeviceOnly() => $_clearField(4);
}

class FactEdit extends $pb.GeneratedMessage {
  factory FactEdit({
    $core.int? revision,
    $core.int? id,
    $core.int? source,
    FactKind? kind,
    $core.String? title,
    $core.String? text,
  }) {
    final result = create();
    if (revision != null) result.revision = revision;
    if (id != null) result.id = id;
    if (source != null) result.source = source;
    if (kind != null) result.kind = kind;
    if (title != null) result.title = title;
    if (text != null) result.text = text;
    return result;
  }

  FactEdit._();

  factory FactEdit.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory FactEdit.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'FactEdit',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aI(1, _omitFieldNames ? '' : 'revision', fieldType: $pb.PbFieldType.OU3)
    ..aI(2, _omitFieldNames ? '' : 'id', fieldType: $pb.PbFieldType.OU3)
    ..aI(3, _omitFieldNames ? '' : 'source', fieldType: $pb.PbFieldType.OU3)
    ..aE<FactKind>(4, _omitFieldNames ? '' : 'kind',
        enumValues: FactKind.values)
    ..aOS(5, _omitFieldNames ? '' : 'title')
    ..aOS(6, _omitFieldNames ? '' : 'text')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FactEdit clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FactEdit copyWith(void Function(FactEdit) updates) =>
      super.copyWith((message) => updates(message as FactEdit)) as FactEdit;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static FactEdit create() => FactEdit._();
  @$core.override
  FactEdit createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static FactEdit getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<FactEdit>(create);
  static FactEdit? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get revision => $_getIZ(0);
  @$pb.TagNumber(1)
  set revision($core.int value) => $_setUnsignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasRevision() => $_has(0);
  @$pb.TagNumber(1)
  void clearRevision() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.int get id => $_getIZ(1);
  @$pb.TagNumber(2)
  set id($core.int value) => $_setUnsignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasId() => $_has(1);
  @$pb.TagNumber(2)
  void clearId() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.int get source => $_getIZ(2);
  @$pb.TagNumber(3)
  set source($core.int value) => $_setUnsignedInt32(2, value);
  @$pb.TagNumber(3)
  $core.bool hasSource() => $_has(2);
  @$pb.TagNumber(3)
  void clearSource() => $_clearField(3);

  @$pb.TagNumber(4)
  FactKind get kind => $_getN(3);
  @$pb.TagNumber(4)
  set kind(FactKind value) => $_setField(4, value);
  @$pb.TagNumber(4)
  $core.bool hasKind() => $_has(3);
  @$pb.TagNumber(4)
  void clearKind() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get title => $_getSZ(4);
  @$pb.TagNumber(5)
  set title($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasTitle() => $_has(4);
  @$pb.TagNumber(5)
  void clearTitle() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get text => $_getSZ(5);
  @$pb.TagNumber(6)
  set text($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasText() => $_has(5);
  @$pb.TagNumber(6)
  void clearText() => $_clearField(6);
}

class SavedFact extends $pb.GeneratedMessage {
  factory SavedFact({
    $core.int? id,
    $core.int? source,
    $core.int? sourceCreated,
    $core.int? updated,
    FactKind? kind,
    $core.String? title,
    $core.String? text,
  }) {
    final result = create();
    if (id != null) result.id = id;
    if (source != null) result.source = source;
    if (sourceCreated != null) result.sourceCreated = sourceCreated;
    if (updated != null) result.updated = updated;
    if (kind != null) result.kind = kind;
    if (title != null) result.title = title;
    if (text != null) result.text = text;
    return result;
  }

  SavedFact._();

  factory SavedFact.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory SavedFact.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'SavedFact',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aI(1, _omitFieldNames ? '' : 'id', fieldType: $pb.PbFieldType.OU3)
    ..aI(2, _omitFieldNames ? '' : 'source', fieldType: $pb.PbFieldType.OU3)
    ..aI(3, _omitFieldNames ? '' : 'sourceCreated',
        fieldType: $pb.PbFieldType.OU3)
    ..aI(4, _omitFieldNames ? '' : 'updated', fieldType: $pb.PbFieldType.OU3)
    ..aE<FactKind>(5, _omitFieldNames ? '' : 'kind',
        enumValues: FactKind.values)
    ..aOS(6, _omitFieldNames ? '' : 'title')
    ..aOS(7, _omitFieldNames ? '' : 'text')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SavedFact clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SavedFact copyWith(void Function(SavedFact) updates) =>
      super.copyWith((message) => updates(message as SavedFact)) as SavedFact;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SavedFact create() => SavedFact._();
  @$core.override
  SavedFact createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static SavedFact getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<SavedFact>(create);
  static SavedFact? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get id => $_getIZ(0);
  @$pb.TagNumber(1)
  set id($core.int value) => $_setUnsignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasId() => $_has(0);
  @$pb.TagNumber(1)
  void clearId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.int get source => $_getIZ(1);
  @$pb.TagNumber(2)
  set source($core.int value) => $_setUnsignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasSource() => $_has(1);
  @$pb.TagNumber(2)
  void clearSource() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.int get sourceCreated => $_getIZ(2);
  @$pb.TagNumber(3)
  set sourceCreated($core.int value) => $_setUnsignedInt32(2, value);
  @$pb.TagNumber(3)
  $core.bool hasSourceCreated() => $_has(2);
  @$pb.TagNumber(3)
  void clearSourceCreated() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.int get updated => $_getIZ(3);
  @$pb.TagNumber(4)
  set updated($core.int value) => $_setUnsignedInt32(3, value);
  @$pb.TagNumber(4)
  $core.bool hasUpdated() => $_has(3);
  @$pb.TagNumber(4)
  void clearUpdated() => $_clearField(4);

  @$pb.TagNumber(5)
  FactKind get kind => $_getN(4);
  @$pb.TagNumber(5)
  set kind(FactKind value) => $_setField(5, value);
  @$pb.TagNumber(5)
  $core.bool hasKind() => $_has(4);
  @$pb.TagNumber(5)
  void clearKind() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get title => $_getSZ(5);
  @$pb.TagNumber(6)
  set title($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasTitle() => $_has(5);
  @$pb.TagNumber(6)
  void clearTitle() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.String get text => $_getSZ(6);
  @$pb.TagNumber(7)
  set text($core.String value) => $_setString(6, value);
  @$pb.TagNumber(7)
  $core.bool hasText() => $_has(6);
  @$pb.TagNumber(7)
  void clearText() => $_clearField(7);
}

class FactSelection extends $pb.GeneratedMessage {
  factory FactSelection({
    $core.int? revision,
    $core.Iterable<$core.int>? ids,
    $core.String? recipient,
    $core.int? agentRevision,
  }) {
    final result = create();
    if (revision != null) result.revision = revision;
    if (ids != null) result.ids.addAll(ids);
    if (recipient != null) result.recipient = recipient;
    if (agentRevision != null) result.agentRevision = agentRevision;
    return result;
  }

  FactSelection._();

  factory FactSelection.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory FactSelection.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'FactSelection',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aI(1, _omitFieldNames ? '' : 'revision', fieldType: $pb.PbFieldType.OU3)
    ..p<$core.int>(2, _omitFieldNames ? '' : 'ids', $pb.PbFieldType.KU3)
    ..aOS(3, _omitFieldNames ? '' : 'recipient')
    ..aI(4, _omitFieldNames ? '' : 'agentRevision',
        fieldType: $pb.PbFieldType.OU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FactSelection clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FactSelection copyWith(void Function(FactSelection) updates) =>
      super.copyWith((message) => updates(message as FactSelection))
          as FactSelection;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static FactSelection create() => FactSelection._();
  @$core.override
  FactSelection createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static FactSelection getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<FactSelection>(create);
  static FactSelection? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get revision => $_getIZ(0);
  @$pb.TagNumber(1)
  set revision($core.int value) => $_setUnsignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasRevision() => $_has(0);
  @$pb.TagNumber(1)
  void clearRevision() => $_clearField(1);

  @$pb.TagNumber(2)
  $pb.PbList<$core.int> get ids => $_getList(1);

  @$pb.TagNumber(3)
  $core.String get recipient => $_getSZ(2);
  @$pb.TagNumber(3)
  set recipient($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasRecipient() => $_has(2);
  @$pb.TagNumber(3)
  void clearRecipient() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.int get agentRevision => $_getIZ(3);
  @$pb.TagNumber(4)
  set agentRevision($core.int value) => $_setUnsignedInt32(3, value);
  @$pb.TagNumber(4)
  $core.bool hasAgentRevision() => $_has(3);
  @$pb.TagNumber(4)
  void clearAgentRevision() => $_clearField(4);
}

class FactBook extends $pb.GeneratedMessage {
  factory FactBook({
    $core.int? revision,
    $core.Iterable<SavedFact>? entries,
    $core.Iterable<SavedFact>? suggestions,
    ChatMessage? original,
    TaskRecipient? recipient,
    $core.int? excludedThrough,
  }) {
    final result = create();
    if (revision != null) result.revision = revision;
    if (entries != null) result.entries.addAll(entries);
    if (suggestions != null) result.suggestions.addAll(suggestions);
    if (original != null) result.original = original;
    if (recipient != null) result.recipient = recipient;
    if (excludedThrough != null) result.excludedThrough = excludedThrough;
    return result;
  }

  FactBook._();

  factory FactBook.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory FactBook.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'FactBook',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aI(1, _omitFieldNames ? '' : 'revision', fieldType: $pb.PbFieldType.OU3)
    ..pPM<SavedFact>(2, _omitFieldNames ? '' : 'entries',
        subBuilder: SavedFact.create)
    ..pPM<SavedFact>(3, _omitFieldNames ? '' : 'suggestions',
        subBuilder: SavedFact.create)
    ..aOM<ChatMessage>(4, _omitFieldNames ? '' : 'original',
        subBuilder: ChatMessage.create)
    ..aOM<TaskRecipient>(5, _omitFieldNames ? '' : 'recipient',
        subBuilder: TaskRecipient.create)
    ..aI(6, _omitFieldNames ? '' : 'excludedThrough',
        fieldType: $pb.PbFieldType.OU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FactBook clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FactBook copyWith(void Function(FactBook) updates) =>
      super.copyWith((message) => updates(message as FactBook)) as FactBook;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static FactBook create() => FactBook._();
  @$core.override
  FactBook createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static FactBook getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<FactBook>(create);
  static FactBook? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get revision => $_getIZ(0);
  @$pb.TagNumber(1)
  set revision($core.int value) => $_setUnsignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasRevision() => $_has(0);
  @$pb.TagNumber(1)
  void clearRevision() => $_clearField(1);

  @$pb.TagNumber(2)
  $pb.PbList<SavedFact> get entries => $_getList(1);

  @$pb.TagNumber(3)
  $pb.PbList<SavedFact> get suggestions => $_getList(2);

  @$pb.TagNumber(4)
  ChatMessage get original => $_getN(3);
  @$pb.TagNumber(4)
  set original(ChatMessage value) => $_setField(4, value);
  @$pb.TagNumber(4)
  $core.bool hasOriginal() => $_has(3);
  @$pb.TagNumber(4)
  void clearOriginal() => $_clearField(4);
  @$pb.TagNumber(4)
  ChatMessage ensureOriginal() => $_ensure(3);

  @$pb.TagNumber(5)
  TaskRecipient get recipient => $_getN(4);
  @$pb.TagNumber(5)
  set recipient(TaskRecipient value) => $_setField(5, value);
  @$pb.TagNumber(5)
  $core.bool hasRecipient() => $_has(4);
  @$pb.TagNumber(5)
  void clearRecipient() => $_clearField(5);
  @$pb.TagNumber(5)
  TaskRecipient ensureRecipient() => $_ensure(4);

  @$pb.TagNumber(6)
  $core.int get excludedThrough => $_getIZ(5);
  @$pb.TagNumber(6)
  set excludedThrough($core.int value) => $_setUnsignedInt32(5, value);
  @$pb.TagNumber(6)
  $core.bool hasExcludedThrough() => $_has(5);
  @$pb.TagNumber(6)
  void clearExcludedThrough() => $_clearField(6);
}

class ChatMessage extends $pb.GeneratedMessage {
  factory ChatMessage({
    $core.int? sequence,
    $core.int? created,
    $core.String? author,
    $core.String? name,
    $core.int? avatar,
    $core.String? text,
    ChatState? state,
    $core.String? target,
    $core.String? resultGoalId,
    $core.int? resultVersion,
    CitationState? citationState,
    $core.String? memoSummary,
    $core.String? rateLimitDetail,
  }) {
    final result = create();
    if (sequence != null) result.sequence = sequence;
    if (created != null) result.created = created;
    if (author != null) result.author = author;
    if (name != null) result.name = name;
    if (avatar != null) result.avatar = avatar;
    if (text != null) result.text = text;
    if (state != null) result.state = state;
    if (target != null) result.target = target;
    if (resultGoalId != null) result.resultGoalId = resultGoalId;
    if (resultVersion != null) result.resultVersion = resultVersion;
    if (citationState != null) result.citationState = citationState;
    if (memoSummary != null) result.memoSummary = memoSummary;
    if (rateLimitDetail != null) result.rateLimitDetail = rateLimitDetail;
    return result;
  }

  ChatMessage._();

  factory ChatMessage.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ChatMessage.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ChatMessage',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aI(1, _omitFieldNames ? '' : 'sequence', fieldType: $pb.PbFieldType.OU3)
    ..aI(2, _omitFieldNames ? '' : 'created', fieldType: $pb.PbFieldType.OU3)
    ..aOS(3, _omitFieldNames ? '' : 'author')
    ..aOS(4, _omitFieldNames ? '' : 'name')
    ..aI(5, _omitFieldNames ? '' : 'avatar', fieldType: $pb.PbFieldType.OU3)
    ..aOS(6, _omitFieldNames ? '' : 'text')
    ..aE<ChatState>(7, _omitFieldNames ? '' : 'state',
        enumValues: ChatState.values)
    ..aOS(8, _omitFieldNames ? '' : 'target')
    ..aOS(9, _omitFieldNames ? '' : 'resultGoalId')
    ..aI(10, _omitFieldNames ? '' : 'resultVersion',
        fieldType: $pb.PbFieldType.OU3)
    ..aE<CitationState>(141, _omitFieldNames ? '' : 'citationState',
        enumValues: CitationState.values)
    ..aOS(142, _omitFieldNames ? '' : 'memoSummary')
    ..aOS(143, _omitFieldNames ? '' : 'rateLimitDetail')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ChatMessage clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ChatMessage copyWith(void Function(ChatMessage) updates) =>
      super.copyWith((message) => updates(message as ChatMessage))
          as ChatMessage;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ChatMessage create() => ChatMessage._();
  @$core.override
  ChatMessage createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ChatMessage getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ChatMessage>(create);
  static ChatMessage? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get sequence => $_getIZ(0);
  @$pb.TagNumber(1)
  set sequence($core.int value) => $_setUnsignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasSequence() => $_has(0);
  @$pb.TagNumber(1)
  void clearSequence() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.int get created => $_getIZ(1);
  @$pb.TagNumber(2)
  set created($core.int value) => $_setUnsignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasCreated() => $_has(1);
  @$pb.TagNumber(2)
  void clearCreated() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get author => $_getSZ(2);
  @$pb.TagNumber(3)
  set author($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasAuthor() => $_has(2);
  @$pb.TagNumber(3)
  void clearAuthor() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get name => $_getSZ(3);
  @$pb.TagNumber(4)
  set name($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasName() => $_has(3);
  @$pb.TagNumber(4)
  void clearName() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.int get avatar => $_getIZ(4);
  @$pb.TagNumber(5)
  set avatar($core.int value) => $_setUnsignedInt32(4, value);
  @$pb.TagNumber(5)
  $core.bool hasAvatar() => $_has(4);
  @$pb.TagNumber(5)
  void clearAvatar() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get text => $_getSZ(5);
  @$pb.TagNumber(6)
  set text($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasText() => $_has(5);
  @$pb.TagNumber(6)
  void clearText() => $_clearField(6);

  @$pb.TagNumber(7)
  ChatState get state => $_getN(6);
  @$pb.TagNumber(7)
  set state(ChatState value) => $_setField(7, value);
  @$pb.TagNumber(7)
  $core.bool hasState() => $_has(6);
  @$pb.TagNumber(7)
  void clearState() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.String get target => $_getSZ(7);
  @$pb.TagNumber(8)
  set target($core.String value) => $_setString(7, value);
  @$pb.TagNumber(8)
  $core.bool hasTarget() => $_has(7);
  @$pb.TagNumber(8)
  void clearTarget() => $_clearField(8);

  @$pb.TagNumber(9)
  $core.String get resultGoalId => $_getSZ(8);
  @$pb.TagNumber(9)
  set resultGoalId($core.String value) => $_setString(8, value);
  @$pb.TagNumber(9)
  $core.bool hasResultGoalId() => $_has(8);
  @$pb.TagNumber(9)
  void clearResultGoalId() => $_clearField(9);

  @$pb.TagNumber(10)
  $core.int get resultVersion => $_getIZ(9);
  @$pb.TagNumber(10)
  set resultVersion($core.int value) => $_setUnsignedInt32(9, value);
  @$pb.TagNumber(10)
  $core.bool hasResultVersion() => $_has(9);
  @$pb.TagNumber(10)
  void clearResultVersion() => $_clearField(10);

  @$pb.TagNumber(141)
  CitationState get citationState => $_getN(10);
  @$pb.TagNumber(141)
  set citationState(CitationState value) => $_setField(141, value);
  @$pb.TagNumber(141)
  $core.bool hasCitationState() => $_has(10);
  @$pb.TagNumber(141)
  void clearCitationState() => $_clearField(141);

  @$pb.TagNumber(142)
  $core.String get memoSummary => $_getSZ(11);
  @$pb.TagNumber(142)
  set memoSummary($core.String value) => $_setString(11, value);
  @$pb.TagNumber(142)
  $core.bool hasMemoSummary() => $_has(11);
  @$pb.TagNumber(142)
  void clearMemoSummary() => $_clearField(142);

  @$pb.TagNumber(143)
  $core.String get rateLimitDetail => $_getSZ(12);
  @$pb.TagNumber(143)
  set rateLimitDetail($core.String value) => $_setString(12, value);
  @$pb.TagNumber(143)
  $core.bool hasRateLimitDetail() => $_has(12);
  @$pb.TagNumber(143)
  void clearRateLimitDetail() => $_clearField(143);
}

class CitationSelection extends $pb.GeneratedMessage {
  factory CitationSelection({
    ChatSearch? source,
    $core.List<$core.int>? stamp,
    $core.int? revision,
    $core.String? recipient,
    AccountAgent? remote,
  }) {
    final result = create();
    if (source != null) result.source = source;
    if (stamp != null) result.stamp = stamp;
    if (revision != null) result.revision = revision;
    if (recipient != null) result.recipient = recipient;
    if (remote != null) result.remote = remote;
    return result;
  }

  CitationSelection._();

  factory CitationSelection.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory CitationSelection.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'CitationSelection',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOM<ChatSearch>(1, _omitFieldNames ? '' : 'source',
        subBuilder: ChatSearch.create)
    ..a<$core.List<$core.int>>(
        2, _omitFieldNames ? '' : 'stamp', $pb.PbFieldType.OY)
    ..aI(3, _omitFieldNames ? '' : 'revision', fieldType: $pb.PbFieldType.OU3)
    ..aOS(4, _omitFieldNames ? '' : 'recipient')
    ..aOM<AccountAgent>(5, _omitFieldNames ? '' : 'remote',
        subBuilder: AccountAgent.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CitationSelection clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CitationSelection copyWith(void Function(CitationSelection) updates) =>
      super.copyWith((message) => updates(message as CitationSelection))
          as CitationSelection;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static CitationSelection create() => CitationSelection._();
  @$core.override
  CitationSelection createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static CitationSelection getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<CitationSelection>(create);
  static CitationSelection? _defaultInstance;

  @$pb.TagNumber(1)
  ChatSearch get source => $_getN(0);
  @$pb.TagNumber(1)
  set source(ChatSearch value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasSource() => $_has(0);
  @$pb.TagNumber(1)
  void clearSource() => $_clearField(1);
  @$pb.TagNumber(1)
  ChatSearch ensureSource() => $_ensure(0);

  @$pb.TagNumber(2)
  $core.List<$core.int> get stamp => $_getN(1);
  @$pb.TagNumber(2)
  set stamp($core.List<$core.int> value) => $_setBytes(1, value);
  @$pb.TagNumber(2)
  $core.bool hasStamp() => $_has(1);
  @$pb.TagNumber(2)
  void clearStamp() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.int get revision => $_getIZ(2);
  @$pb.TagNumber(3)
  set revision($core.int value) => $_setUnsignedInt32(2, value);
  @$pb.TagNumber(3)
  $core.bool hasRevision() => $_has(2);
  @$pb.TagNumber(3)
  void clearRevision() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get recipient => $_getSZ(3);
  @$pb.TagNumber(4)
  set recipient($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasRecipient() => $_has(3);
  @$pb.TagNumber(4)
  void clearRecipient() => $_clearField(4);

  @$pb.TagNumber(5)
  AccountAgent get remote => $_getN(4);
  @$pb.TagNumber(5)
  set remote(AccountAgent value) => $_setField(5, value);
  @$pb.TagNumber(5)
  $core.bool hasRemote() => $_has(4);
  @$pb.TagNumber(5)
  void clearRemote() => $_clearField(5);
  @$pb.TagNumber(5)
  AccountAgent ensureRemote() => $_ensure(4);
}

/// All filters are evaluated against the active account on this device.
/// A source read re-applies the same filters and current membership.
class ChatSearch extends $pb.GeneratedMessage {
  factory ChatSearch({
    $core.String? text,
    $core.String? thread,
    $core.String? deviceId,
    $core.String? author,
    $core.int? since,
    $core.int? until,
    $core.int? before,
    $core.bool? related,
    $core.int? source,
  }) {
    final result = create();
    if (text != null) result.text = text;
    if (thread != null) result.thread = thread;
    if (deviceId != null) result.deviceId = deviceId;
    if (author != null) result.author = author;
    if (since != null) result.since = since;
    if (until != null) result.until = until;
    if (before != null) result.before = before;
    if (related != null) result.related = related;
    if (source != null) result.source = source;
    return result;
  }

  ChatSearch._();

  factory ChatSearch.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ChatSearch.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ChatSearch',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'text')
    ..aOS(2, _omitFieldNames ? '' : 'thread')
    ..aOS(3, _omitFieldNames ? '' : 'deviceId')
    ..aOS(4, _omitFieldNames ? '' : 'author')
    ..aI(5, _omitFieldNames ? '' : 'since', fieldType: $pb.PbFieldType.OU3)
    ..aI(6, _omitFieldNames ? '' : 'until', fieldType: $pb.PbFieldType.OU3)
    ..aI(7, _omitFieldNames ? '' : 'before', fieldType: $pb.PbFieldType.OU3)
    ..aOB(8, _omitFieldNames ? '' : 'related')
    ..aI(9, _omitFieldNames ? '' : 'source', fieldType: $pb.PbFieldType.OU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ChatSearch clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ChatSearch copyWith(void Function(ChatSearch) updates) =>
      super.copyWith((message) => updates(message as ChatSearch)) as ChatSearch;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ChatSearch create() => ChatSearch._();
  @$core.override
  ChatSearch createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ChatSearch getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ChatSearch>(create);
  static ChatSearch? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get text => $_getSZ(0);
  @$pb.TagNumber(1)
  set text($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasText() => $_has(0);
  @$pb.TagNumber(1)
  void clearText() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get thread => $_getSZ(1);
  @$pb.TagNumber(2)
  set thread($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasThread() => $_has(1);
  @$pb.TagNumber(2)
  void clearThread() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get deviceId => $_getSZ(2);
  @$pb.TagNumber(3)
  set deviceId($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasDeviceId() => $_has(2);
  @$pb.TagNumber(3)
  void clearDeviceId() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get author => $_getSZ(3);
  @$pb.TagNumber(4)
  set author($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasAuthor() => $_has(3);
  @$pb.TagNumber(4)
  void clearAuthor() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.int get since => $_getIZ(4);
  @$pb.TagNumber(5)
  set since($core.int value) => $_setUnsignedInt32(4, value);
  @$pb.TagNumber(5)
  $core.bool hasSince() => $_has(4);
  @$pb.TagNumber(5)
  void clearSince() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.int get until => $_getIZ(5);
  @$pb.TagNumber(6)
  set until($core.int value) => $_setUnsignedInt32(5, value);
  @$pb.TagNumber(6)
  $core.bool hasUntil() => $_has(5);
  @$pb.TagNumber(6)
  void clearUntil() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.int get before => $_getIZ(6);
  @$pb.TagNumber(7)
  set before($core.int value) => $_setUnsignedInt32(6, value);
  @$pb.TagNumber(7)
  $core.bool hasBefore() => $_has(6);
  @$pb.TagNumber(7)
  void clearBefore() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.bool get related => $_getBF(7);
  @$pb.TagNumber(8)
  set related($core.bool value) => $_setBool(7, value);
  @$pb.TagNumber(8)
  $core.bool hasRelated() => $_has(7);
  @$pb.TagNumber(8)
  void clearRelated() => $_clearField(8);

  @$pb.TagNumber(9)
  $core.int get source => $_getIZ(8);
  @$pb.TagNumber(9)
  set source($core.int value) => $_setUnsignedInt32(8, value);
  @$pb.TagNumber(9)
  $core.bool hasSource() => $_has(8);
  @$pb.TagNumber(9)
  void clearSource() => $_clearField(9);
}

class ChatSearchHit extends $pb.GeneratedMessage {
  factory ChatSearchHit({
    $core.String? thread,
    $core.String? title,
    $core.String? deviceId,
    ChatMessage? message,
    $core.bool? related,
    $core.bool? truncated,
    $core.List<$core.int>? citationStamp,
    $core.String? citationText,
  }) {
    final result = create();
    if (thread != null) result.thread = thread;
    if (title != null) result.title = title;
    if (deviceId != null) result.deviceId = deviceId;
    if (message != null) result.message = message;
    if (related != null) result.related = related;
    if (truncated != null) result.truncated = truncated;
    if (citationStamp != null) result.citationStamp = citationStamp;
    if (citationText != null) result.citationText = citationText;
    return result;
  }

  ChatSearchHit._();

  factory ChatSearchHit.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ChatSearchHit.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ChatSearchHit',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'thread')
    ..aOS(2, _omitFieldNames ? '' : 'title')
    ..aOS(3, _omitFieldNames ? '' : 'deviceId')
    ..aOM<ChatMessage>(4, _omitFieldNames ? '' : 'message',
        subBuilder: ChatMessage.create)
    ..aOB(5, _omitFieldNames ? '' : 'related')
    ..aOB(6, _omitFieldNames ? '' : 'truncated')
    ..a<$core.List<$core.int>>(
        141, _omitFieldNames ? '' : 'citationStamp', $pb.PbFieldType.OY)
    ..aOS(142, _omitFieldNames ? '' : 'citationText')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ChatSearchHit clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ChatSearchHit copyWith(void Function(ChatSearchHit) updates) =>
      super.copyWith((message) => updates(message as ChatSearchHit))
          as ChatSearchHit;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ChatSearchHit create() => ChatSearchHit._();
  @$core.override
  ChatSearchHit createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ChatSearchHit getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ChatSearchHit>(create);
  static ChatSearchHit? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get thread => $_getSZ(0);
  @$pb.TagNumber(1)
  set thread($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasThread() => $_has(0);
  @$pb.TagNumber(1)
  void clearThread() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get title => $_getSZ(1);
  @$pb.TagNumber(2)
  set title($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasTitle() => $_has(1);
  @$pb.TagNumber(2)
  void clearTitle() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get deviceId => $_getSZ(2);
  @$pb.TagNumber(3)
  set deviceId($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasDeviceId() => $_has(2);
  @$pb.TagNumber(3)
  void clearDeviceId() => $_clearField(3);

  @$pb.TagNumber(4)
  ChatMessage get message => $_getN(3);
  @$pb.TagNumber(4)
  set message(ChatMessage value) => $_setField(4, value);
  @$pb.TagNumber(4)
  $core.bool hasMessage() => $_has(3);
  @$pb.TagNumber(4)
  void clearMessage() => $_clearField(4);
  @$pb.TagNumber(4)
  ChatMessage ensureMessage() => $_ensure(3);

  @$pb.TagNumber(5)
  $core.bool get related => $_getBF(4);
  @$pb.TagNumber(5)
  set related($core.bool value) => $_setBool(4, value);
  @$pb.TagNumber(5)
  $core.bool hasRelated() => $_has(4);
  @$pb.TagNumber(5)
  void clearRelated() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.bool get truncated => $_getBF(5);
  @$pb.TagNumber(6)
  set truncated($core.bool value) => $_setBool(5, value);
  @$pb.TagNumber(6)
  $core.bool hasTruncated() => $_has(5);
  @$pb.TagNumber(6)
  void clearTruncated() => $_clearField(6);

  @$pb.TagNumber(141)
  $core.List<$core.int> get citationStamp => $_getN(6);
  @$pb.TagNumber(141)
  set citationStamp($core.List<$core.int> value) => $_setBytes(6, value);
  @$pb.TagNumber(141)
  $core.bool hasCitationStamp() => $_has(6);
  @$pb.TagNumber(141)
  void clearCitationStamp() => $_clearField(141);

  @$pb.TagNumber(142)
  $core.String get citationText => $_getSZ(7);
  @$pb.TagNumber(142)
  set citationText($core.String value) => $_setString(7, value);
  @$pb.TagNumber(142)
  $core.bool hasCitationText() => $_has(7);
  @$pb.TagNumber(142)
  void clearCitationText() => $_clearField(142);
}

class ChatSearchResults extends $pb.GeneratedMessage {
  factory ChatSearchResults({
    $core.Iterable<ChatSearchHit>? hits,
    $core.int? before,
  }) {
    final result = create();
    if (hits != null) result.hits.addAll(hits);
    if (before != null) result.before = before;
    return result;
  }

  ChatSearchResults._();

  factory ChatSearchResults.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ChatSearchResults.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ChatSearchResults',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..pPM<ChatSearchHit>(1, _omitFieldNames ? '' : 'hits',
        subBuilder: ChatSearchHit.create)
    ..aI(2, _omitFieldNames ? '' : 'before', fieldType: $pb.PbFieldType.OU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ChatSearchResults clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ChatSearchResults copyWith(void Function(ChatSearchResults) updates) =>
      super.copyWith((message) => updates(message as ChatSearchResults))
          as ChatSearchResults;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ChatSearchResults create() => ChatSearchResults._();
  @$core.override
  ChatSearchResults createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ChatSearchResults getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ChatSearchResults>(create);
  static ChatSearchResults? _defaultInstance;

  @$pb.TagNumber(1)
  $pb.PbList<ChatSearchHit> get hits => $_getList(0);

  @$pb.TagNumber(2)
  $core.int get before => $_getIZ(1);
  @$pb.TagNumber(2)
  set before($core.int value) => $_setUnsignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasBefore() => $_has(1);
  @$pb.TagNumber(2)
  void clearBefore() => $_clearField(2);
}

class ConversationView extends $pb.GeneratedMessage {
  factory ConversationView({
    $core.Iterable<ChatAgent>? agents,
    $core.Iterable<ChatGroup>? groups,
    $core.String? thread,
    $core.Iterable<ChatMessage>? messages,
    $core.String? draft,
    $core.bool? hasMore,
    ChatPreferences? preferences,
    $core.String? busyThread,
    $core.int? pending,
    $core.String? partial,
    $core.Iterable<$core.MapEntry<$core.String, $core.int>>? unread,
    $core.String? lastThread,
    AccountDirectory? accountDirectory,
    AccountAgent? remoteAgent,
    ChatGoal? goal,
    GoalReview? review,
    $core.bool? supportsGoalReview,
    $core.bool? supportsAccountVisibility,
    $core.bool? supportsRemoteSettings,
    AgentSettingsResult? remoteSettings,
    $core.Iterable<$core.MapEntry<$core.String, $core.int>>? groupTails,
    $core.bool? supportsGroupControllers,
    $core.bool? supportsGoalControls,
    $core.bool? supportsGroupTransfer,
    GroupTransfer? transfer,
    TaskSyncPolicy? taskSync,
    TaskCopyReview? taskCopies,
    FactBook? facts,
    ChatSearchResults? searchResults,
    $core.bool? supportsSearch,
    ChatModelOptions? modelOptions,
    $core.bool? deviceOnly,
    $core.Iterable<$core.int>? queuedMessages,
    $core.Iterable<InferenceUsageEntry>? inferenceUsage,
    $core.bool? supportsInferenceQueue,
    $core.Iterable<GroupInferenceSlot>? groupQueue,
    GroupMemory? groupMemory,
    $core.Iterable<$core.String>? availableHarnesses,
    $core.int? harnessCount,
    ChatResumeView? chatResume,
    GroupMemoView? groupMemo,
    GroupMemoWorkDetail? memoDocDetail,
    $core.bool? supportsMemo,
    AgentToolPolicy? toolPolicy,
    DeviceToolPermission? toolPermission,
    $core.bool? supportsAgentTools,
    AgentToolApproval? toolApproval,
    $core.bool? supportsToolApproval,
  }) {
    final result = create();
    if (agents != null) result.agents.addAll(agents);
    if (groups != null) result.groups.addAll(groups);
    if (thread != null) result.thread = thread;
    if (messages != null) result.messages.addAll(messages);
    if (draft != null) result.draft = draft;
    if (hasMore != null) result.hasMore = hasMore;
    if (preferences != null) result.preferences = preferences;
    if (busyThread != null) result.busyThread = busyThread;
    if (pending != null) result.pending = pending;
    if (partial != null) result.partial = partial;
    if (unread != null) result.unread.addEntries(unread);
    if (lastThread != null) result.lastThread = lastThread;
    if (accountDirectory != null) result.accountDirectory = accountDirectory;
    if (remoteAgent != null) result.remoteAgent = remoteAgent;
    if (goal != null) result.goal = goal;
    if (review != null) result.review = review;
    if (supportsGoalReview != null)
      result.supportsGoalReview = supportsGoalReview;
    if (supportsAccountVisibility != null)
      result.supportsAccountVisibility = supportsAccountVisibility;
    if (supportsRemoteSettings != null)
      result.supportsRemoteSettings = supportsRemoteSettings;
    if (remoteSettings != null) result.remoteSettings = remoteSettings;
    if (groupTails != null) result.groupTails.addEntries(groupTails);
    if (supportsGroupControllers != null)
      result.supportsGroupControllers = supportsGroupControllers;
    if (supportsGoalControls != null)
      result.supportsGoalControls = supportsGoalControls;
    if (supportsGroupTransfer != null)
      result.supportsGroupTransfer = supportsGroupTransfer;
    if (transfer != null) result.transfer = transfer;
    if (taskSync != null) result.taskSync = taskSync;
    if (taskCopies != null) result.taskCopies = taskCopies;
    if (facts != null) result.facts = facts;
    if (searchResults != null) result.searchResults = searchResults;
    if (supportsSearch != null) result.supportsSearch = supportsSearch;
    if (modelOptions != null) result.modelOptions = modelOptions;
    if (deviceOnly != null) result.deviceOnly = deviceOnly;
    if (queuedMessages != null) result.queuedMessages.addAll(queuedMessages);
    if (inferenceUsage != null) result.inferenceUsage.addAll(inferenceUsage);
    if (supportsInferenceQueue != null)
      result.supportsInferenceQueue = supportsInferenceQueue;
    if (groupQueue != null) result.groupQueue.addAll(groupQueue);
    if (groupMemory != null) result.groupMemory = groupMemory;
    if (availableHarnesses != null)
      result.availableHarnesses.addAll(availableHarnesses);
    if (harnessCount != null) result.harnessCount = harnessCount;
    if (chatResume != null) result.chatResume = chatResume;
    if (groupMemo != null) result.groupMemo = groupMemo;
    if (memoDocDetail != null) result.memoDocDetail = memoDocDetail;
    if (supportsMemo != null) result.supportsMemo = supportsMemo;
    if (toolPolicy != null) result.toolPolicy = toolPolicy;
    if (toolPermission != null) result.toolPermission = toolPermission;
    if (supportsAgentTools != null)
      result.supportsAgentTools = supportsAgentTools;
    if (toolApproval != null) result.toolApproval = toolApproval;
    if (supportsToolApproval != null)
      result.supportsToolApproval = supportsToolApproval;
    return result;
  }

  ConversationView._();

  factory ConversationView.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ConversationView.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ConversationView',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..pPM<ChatAgent>(1, _omitFieldNames ? '' : 'agents',
        subBuilder: ChatAgent.create)
    ..pPM<ChatGroup>(2, _omitFieldNames ? '' : 'groups',
        subBuilder: ChatGroup.create)
    ..aOS(3, _omitFieldNames ? '' : 'thread')
    ..pPM<ChatMessage>(4, _omitFieldNames ? '' : 'messages',
        subBuilder: ChatMessage.create)
    ..aOS(5, _omitFieldNames ? '' : 'draft')
    ..aOB(6, _omitFieldNames ? '' : 'hasMore')
    ..aOM<ChatPreferences>(7, _omitFieldNames ? '' : 'preferences',
        subBuilder: ChatPreferences.create)
    ..aOS(8, _omitFieldNames ? '' : 'busyThread')
    ..aI(9, _omitFieldNames ? '' : 'pending', fieldType: $pb.PbFieldType.OU3)
    ..aOS(10, _omitFieldNames ? '' : 'partial')
    ..m<$core.String, $core.int>(11, _omitFieldNames ? '' : 'unread',
        entryClassName: 'ConversationView.UnreadEntry',
        keyFieldType: $pb.PbFieldType.OS,
        valueFieldType: $pb.PbFieldType.OU3,
        packageName: const $pb.PackageName('onagents.local.v3'))
    ..aOS(12, _omitFieldNames ? '' : 'lastThread')
    ..aOM<AccountDirectory>(13, _omitFieldNames ? '' : 'accountDirectory',
        subBuilder: AccountDirectory.create)
    ..aOM<AccountAgent>(14, _omitFieldNames ? '' : 'remoteAgent',
        subBuilder: AccountAgent.create)
    ..aOM<ChatGoal>(15, _omitFieldNames ? '' : 'goal',
        subBuilder: ChatGoal.create)
    ..aOM<GoalReview>(16, _omitFieldNames ? '' : 'review',
        subBuilder: GoalReview.create)
    ..aOB(17, _omitFieldNames ? '' : 'supportsGoalReview')
    ..aOB(18, _omitFieldNames ? '' : 'supportsAccountVisibility')
    ..aOB(19, _omitFieldNames ? '' : 'supportsRemoteSettings')
    ..aOM<AgentSettingsResult>(20, _omitFieldNames ? '' : 'remoteSettings',
        subBuilder: AgentSettingsResult.create)
    ..m<$core.String, $core.int>(21, _omitFieldNames ? '' : 'groupTails',
        entryClassName: 'ConversationView.GroupTailsEntry',
        keyFieldType: $pb.PbFieldType.OS,
        valueFieldType: $pb.PbFieldType.OU3,
        packageName: const $pb.PackageName('onagents.local.v3'))
    ..aOB(22, _omitFieldNames ? '' : 'supportsGroupControllers')
    ..aOB(23, _omitFieldNames ? '' : 'supportsGoalControls')
    ..aOB(24, _omitFieldNames ? '' : 'supportsGroupTransfer')
    ..aOM<GroupTransfer>(25, _omitFieldNames ? '' : 'transfer',
        subBuilder: GroupTransfer.create)
    ..aOM<TaskSyncPolicy>(26, _omitFieldNames ? '' : 'taskSync',
        subBuilder: TaskSyncPolicy.create)
    ..aOM<TaskCopyReview>(27, _omitFieldNames ? '' : 'taskCopies',
        subBuilder: TaskCopyReview.create)
    ..aOM<FactBook>(28, _omitFieldNames ? '' : 'facts',
        subBuilder: FactBook.create)
    ..aOM<ChatSearchResults>(29, _omitFieldNames ? '' : 'searchResults',
        subBuilder: ChatSearchResults.create)
    ..aOB(30, _omitFieldNames ? '' : 'supportsSearch')
    ..aOM<ChatModelOptions>(31, _omitFieldNames ? '' : 'modelOptions',
        subBuilder: ChatModelOptions.create)
    ..aOB(32, _omitFieldNames ? '' : 'deviceOnly')
    ..p<$core.int>(
        33, _omitFieldNames ? '' : 'queuedMessages', $pb.PbFieldType.KU3)
    ..pPM<InferenceUsageEntry>(100, _omitFieldNames ? '' : 'inferenceUsage',
        subBuilder: InferenceUsageEntry.create)
    ..aOB(101, _omitFieldNames ? '' : 'supportsInferenceQueue')
    ..pPM<GroupInferenceSlot>(102, _omitFieldNames ? '' : 'groupQueue',
        subBuilder: GroupInferenceSlot.create)
    ..aOM<GroupMemory>(140, _omitFieldNames ? '' : 'groupMemory',
        subBuilder: GroupMemory.create)
    ..pPS(150, _omitFieldNames ? '' : 'availableHarnesses')
    ..aI(151, _omitFieldNames ? '' : 'harnessCount',
        fieldType: $pb.PbFieldType.OU3)
    ..aOM<ChatResumeView>(180, _omitFieldNames ? '' : 'chatResume',
        subBuilder: ChatResumeView.create)
    ..aOM<GroupMemoView>(190, _omitFieldNames ? '' : 'groupMemo',
        subBuilder: GroupMemoView.create)
    ..aOM<GroupMemoWorkDetail>(191, _omitFieldNames ? '' : 'memoDocDetail',
        subBuilder: GroupMemoWorkDetail.create)
    ..aOB(192, _omitFieldNames ? '' : 'supportsMemo')
    ..aOM<AgentToolPolicy>(193, _omitFieldNames ? '' : 'toolPolicy',
        subBuilder: AgentToolPolicy.create)
    ..aOM<DeviceToolPermission>(194, _omitFieldNames ? '' : 'toolPermission',
        subBuilder: DeviceToolPermission.create)
    ..aOB(195, _omitFieldNames ? '' : 'supportsAgentTools')
    ..aOM<AgentToolApproval>(196, _omitFieldNames ? '' : 'toolApproval',
        subBuilder: AgentToolApproval.create)
    ..aOB(197, _omitFieldNames ? '' : 'supportsToolApproval')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ConversationView clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ConversationView copyWith(void Function(ConversationView) updates) =>
      super.copyWith((message) => updates(message as ConversationView))
          as ConversationView;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ConversationView create() => ConversationView._();
  @$core.override
  ConversationView createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ConversationView getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ConversationView>(create);
  static ConversationView? _defaultInstance;

  @$pb.TagNumber(1)
  $pb.PbList<ChatAgent> get agents => $_getList(0);

  @$pb.TagNumber(2)
  $pb.PbList<ChatGroup> get groups => $_getList(1);

  @$pb.TagNumber(3)
  $core.String get thread => $_getSZ(2);
  @$pb.TagNumber(3)
  set thread($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasThread() => $_has(2);
  @$pb.TagNumber(3)
  void clearThread() => $_clearField(3);

  @$pb.TagNumber(4)
  $pb.PbList<ChatMessage> get messages => $_getList(3);

  @$pb.TagNumber(5)
  $core.String get draft => $_getSZ(4);
  @$pb.TagNumber(5)
  set draft($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasDraft() => $_has(4);
  @$pb.TagNumber(5)
  void clearDraft() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.bool get hasMore => $_getBF(5);
  @$pb.TagNumber(6)
  set hasMore($core.bool value) => $_setBool(5, value);
  @$pb.TagNumber(6)
  $core.bool hasHasMore() => $_has(5);
  @$pb.TagNumber(6)
  void clearHasMore() => $_clearField(6);

  @$pb.TagNumber(7)
  ChatPreferences get preferences => $_getN(6);
  @$pb.TagNumber(7)
  set preferences(ChatPreferences value) => $_setField(7, value);
  @$pb.TagNumber(7)
  $core.bool hasPreferences() => $_has(6);
  @$pb.TagNumber(7)
  void clearPreferences() => $_clearField(7);
  @$pb.TagNumber(7)
  ChatPreferences ensurePreferences() => $_ensure(6);

  @$pb.TagNumber(8)
  $core.String get busyThread => $_getSZ(7);
  @$pb.TagNumber(8)
  set busyThread($core.String value) => $_setString(7, value);
  @$pb.TagNumber(8)
  $core.bool hasBusyThread() => $_has(7);
  @$pb.TagNumber(8)
  void clearBusyThread() => $_clearField(8);

  @$pb.TagNumber(9)
  $core.int get pending => $_getIZ(8);
  @$pb.TagNumber(9)
  set pending($core.int value) => $_setUnsignedInt32(8, value);
  @$pb.TagNumber(9)
  $core.bool hasPending() => $_has(8);
  @$pb.TagNumber(9)
  void clearPending() => $_clearField(9);

  @$pb.TagNumber(10)
  $core.String get partial => $_getSZ(9);
  @$pb.TagNumber(10)
  set partial($core.String value) => $_setString(9, value);
  @$pb.TagNumber(10)
  $core.bool hasPartial() => $_has(9);
  @$pb.TagNumber(10)
  void clearPartial() => $_clearField(10);

  @$pb.TagNumber(11)
  $pb.PbMap<$core.String, $core.int> get unread => $_getMap(10);

  @$pb.TagNumber(12)
  $core.String get lastThread => $_getSZ(11);
  @$pb.TagNumber(12)
  set lastThread($core.String value) => $_setString(11, value);
  @$pb.TagNumber(12)
  $core.bool hasLastThread() => $_has(11);
  @$pb.TagNumber(12)
  void clearLastThread() => $_clearField(12);

  @$pb.TagNumber(13)
  AccountDirectory get accountDirectory => $_getN(12);
  @$pb.TagNumber(13)
  set accountDirectory(AccountDirectory value) => $_setField(13, value);
  @$pb.TagNumber(13)
  $core.bool hasAccountDirectory() => $_has(12);
  @$pb.TagNumber(13)
  void clearAccountDirectory() => $_clearField(13);
  @$pb.TagNumber(13)
  AccountDirectory ensureAccountDirectory() => $_ensure(12);

  @$pb.TagNumber(14)
  AccountAgent get remoteAgent => $_getN(13);
  @$pb.TagNumber(14)
  set remoteAgent(AccountAgent value) => $_setField(14, value);
  @$pb.TagNumber(14)
  $core.bool hasRemoteAgent() => $_has(13);
  @$pb.TagNumber(14)
  void clearRemoteAgent() => $_clearField(14);
  @$pb.TagNumber(14)
  AccountAgent ensureRemoteAgent() => $_ensure(13);

  @$pb.TagNumber(15)
  ChatGoal get goal => $_getN(14);
  @$pb.TagNumber(15)
  set goal(ChatGoal value) => $_setField(15, value);
  @$pb.TagNumber(15)
  $core.bool hasGoal() => $_has(14);
  @$pb.TagNumber(15)
  void clearGoal() => $_clearField(15);
  @$pb.TagNumber(15)
  ChatGoal ensureGoal() => $_ensure(14);

  @$pb.TagNumber(16)
  GoalReview get review => $_getN(15);
  @$pb.TagNumber(16)
  set review(GoalReview value) => $_setField(16, value);
  @$pb.TagNumber(16)
  $core.bool hasReview() => $_has(15);
  @$pb.TagNumber(16)
  void clearReview() => $_clearField(16);
  @$pb.TagNumber(16)
  GoalReview ensureReview() => $_ensure(15);

  @$pb.TagNumber(17)
  $core.bool get supportsGoalReview => $_getBF(16);
  @$pb.TagNumber(17)
  set supportsGoalReview($core.bool value) => $_setBool(16, value);
  @$pb.TagNumber(17)
  $core.bool hasSupportsGoalReview() => $_has(16);
  @$pb.TagNumber(17)
  void clearSupportsGoalReview() => $_clearField(17);

  @$pb.TagNumber(18)
  $core.bool get supportsAccountVisibility => $_getBF(17);
  @$pb.TagNumber(18)
  set supportsAccountVisibility($core.bool value) => $_setBool(17, value);
  @$pb.TagNumber(18)
  $core.bool hasSupportsAccountVisibility() => $_has(17);
  @$pb.TagNumber(18)
  void clearSupportsAccountVisibility() => $_clearField(18);

  @$pb.TagNumber(19)
  $core.bool get supportsRemoteSettings => $_getBF(18);
  @$pb.TagNumber(19)
  set supportsRemoteSettings($core.bool value) => $_setBool(18, value);
  @$pb.TagNumber(19)
  $core.bool hasSupportsRemoteSettings() => $_has(18);
  @$pb.TagNumber(19)
  void clearSupportsRemoteSettings() => $_clearField(19);

  @$pb.TagNumber(20)
  AgentSettingsResult get remoteSettings => $_getN(19);
  @$pb.TagNumber(20)
  set remoteSettings(AgentSettingsResult value) => $_setField(20, value);
  @$pb.TagNumber(20)
  $core.bool hasRemoteSettings() => $_has(19);
  @$pb.TagNumber(20)
  void clearRemoteSettings() => $_clearField(20);
  @$pb.TagNumber(20)
  AgentSettingsResult ensureRemoteSettings() => $_ensure(19);

  /// Local sequence of the newest row in each group, including zero on empty.
  /// The UI can detect new data even if another device already read it.
  @$pb.TagNumber(21)
  $pb.PbMap<$core.String, $core.int> get groupTails => $_getMap(20);

  @$pb.TagNumber(22)
  $core.bool get supportsGroupControllers => $_getBF(21);
  @$pb.TagNumber(22)
  set supportsGroupControllers($core.bool value) => $_setBool(21, value);
  @$pb.TagNumber(22)
  $core.bool hasSupportsGroupControllers() => $_has(21);
  @$pb.TagNumber(22)
  void clearSupportsGroupControllers() => $_clearField(22);

  @$pb.TagNumber(23)
  $core.bool get supportsGoalControls => $_getBF(22);
  @$pb.TagNumber(23)
  set supportsGoalControls($core.bool value) => $_setBool(22, value);
  @$pb.TagNumber(23)
  $core.bool hasSupportsGoalControls() => $_has(22);
  @$pb.TagNumber(23)
  void clearSupportsGoalControls() => $_clearField(23);

  @$pb.TagNumber(24)
  $core.bool get supportsGroupTransfer => $_getBF(23);
  @$pb.TagNumber(24)
  set supportsGroupTransfer($core.bool value) => $_setBool(23, value);
  @$pb.TagNumber(24)
  $core.bool hasSupportsGroupTransfer() => $_has(23);
  @$pb.TagNumber(24)
  void clearSupportsGroupTransfer() => $_clearField(24);

  @$pb.TagNumber(25)
  GroupTransfer get transfer => $_getN(24);
  @$pb.TagNumber(25)
  set transfer(GroupTransfer value) => $_setField(25, value);
  @$pb.TagNumber(25)
  $core.bool hasTransfer() => $_has(24);
  @$pb.TagNumber(25)
  void clearTransfer() => $_clearField(25);
  @$pb.TagNumber(25)
  GroupTransfer ensureTransfer() => $_ensure(24);

  @$pb.TagNumber(26)
  TaskSyncPolicy get taskSync => $_getN(25);
  @$pb.TagNumber(26)
  set taskSync(TaskSyncPolicy value) => $_setField(26, value);
  @$pb.TagNumber(26)
  $core.bool hasTaskSync() => $_has(25);
  @$pb.TagNumber(26)
  void clearTaskSync() => $_clearField(26);
  @$pb.TagNumber(26)
  TaskSyncPolicy ensureTaskSync() => $_ensure(25);

  @$pb.TagNumber(27)
  TaskCopyReview get taskCopies => $_getN(26);
  @$pb.TagNumber(27)
  set taskCopies(TaskCopyReview value) => $_setField(27, value);
  @$pb.TagNumber(27)
  $core.bool hasTaskCopies() => $_has(26);
  @$pb.TagNumber(27)
  void clearTaskCopies() => $_clearField(27);
  @$pb.TagNumber(27)
  TaskCopyReview ensureTaskCopies() => $_ensure(26);

  @$pb.TagNumber(28)
  FactBook get facts => $_getN(27);
  @$pb.TagNumber(28)
  set facts(FactBook value) => $_setField(28, value);
  @$pb.TagNumber(28)
  $core.bool hasFacts() => $_has(27);
  @$pb.TagNumber(28)
  void clearFacts() => $_clearField(28);
  @$pb.TagNumber(28)
  FactBook ensureFacts() => $_ensure(27);

  @$pb.TagNumber(29)
  ChatSearchResults get searchResults => $_getN(28);
  @$pb.TagNumber(29)
  set searchResults(ChatSearchResults value) => $_setField(29, value);
  @$pb.TagNumber(29)
  $core.bool hasSearchResults() => $_has(28);
  @$pb.TagNumber(29)
  void clearSearchResults() => $_clearField(29);
  @$pb.TagNumber(29)
  ChatSearchResults ensureSearchResults() => $_ensure(28);

  @$pb.TagNumber(30)
  $core.bool get supportsSearch => $_getBF(29);
  @$pb.TagNumber(30)
  set supportsSearch($core.bool value) => $_setBool(29, value);
  @$pb.TagNumber(30)
  $core.bool hasSupportsSearch() => $_has(29);
  @$pb.TagNumber(30)
  void clearSupportsSearch() => $_clearField(30);

  @$pb.TagNumber(31)
  ChatModelOptions get modelOptions => $_getN(30);
  @$pb.TagNumber(31)
  set modelOptions(ChatModelOptions value) => $_setField(31, value);
  @$pb.TagNumber(31)
  $core.bool hasModelOptions() => $_has(30);
  @$pb.TagNumber(31)
  void clearModelOptions() => $_clearField(31);
  @$pb.TagNumber(31)
  ChatModelOptions ensureModelOptions() => $_ensure(30);

  @$pb.TagNumber(32)
  $core.bool get deviceOnly => $_getBF(31);
  @$pb.TagNumber(32)
  set deviceOnly($core.bool value) => $_setBool(31, value);
  @$pb.TagNumber(32)
  $core.bool hasDeviceOnly() => $_has(31);
  @$pb.TagNumber(32)
  void clearDeviceOnly() => $_clearField(32);

  @$pb.TagNumber(33)
  $pb.PbList<$core.int> get queuedMessages => $_getList(32);

  @$pb.TagNumber(100)
  $pb.PbList<InferenceUsageEntry> get inferenceUsage => $_getList(33);

  @$pb.TagNumber(101)
  $core.bool get supportsInferenceQueue => $_getBF(34);
  @$pb.TagNumber(101)
  set supportsInferenceQueue($core.bool value) => $_setBool(34, value);
  @$pb.TagNumber(101)
  $core.bool hasSupportsInferenceQueue() => $_has(34);
  @$pb.TagNumber(101)
  void clearSupportsInferenceQueue() => $_clearField(101);

  @$pb.TagNumber(102)
  $pb.PbList<GroupInferenceSlot> get groupQueue => $_getList(35);

  @$pb.TagNumber(140)
  GroupMemory get groupMemory => $_getN(36);
  @$pb.TagNumber(140)
  set groupMemory(GroupMemory value) => $_setField(140, value);
  @$pb.TagNumber(140)
  $core.bool hasGroupMemory() => $_has(36);
  @$pb.TagNumber(140)
  void clearGroupMemory() => $_clearField(140);
  @$pb.TagNumber(140)
  GroupMemory ensureGroupMemory() => $_ensure(36);

  @$pb.TagNumber(150)
  $pb.PbList<$core.String> get availableHarnesses => $_getList(37);

  @$pb.TagNumber(151)
  $core.int get harnessCount => $_getIZ(38);
  @$pb.TagNumber(151)
  set harnessCount($core.int value) => $_setUnsignedInt32(38, value);
  @$pb.TagNumber(151)
  $core.bool hasHarnessCount() => $_has(38);
  @$pb.TagNumber(151)
  void clearHarnessCount() => $_clearField(151);

  @$pb.TagNumber(180)
  ChatResumeView get chatResume => $_getN(39);
  @$pb.TagNumber(180)
  set chatResume(ChatResumeView value) => $_setField(180, value);
  @$pb.TagNumber(180)
  $core.bool hasChatResume() => $_has(39);
  @$pb.TagNumber(180)
  void clearChatResume() => $_clearField(180);
  @$pb.TagNumber(180)
  ChatResumeView ensureChatResume() => $_ensure(39);

  @$pb.TagNumber(190)
  GroupMemoView get groupMemo => $_getN(40);
  @$pb.TagNumber(190)
  set groupMemo(GroupMemoView value) => $_setField(190, value);
  @$pb.TagNumber(190)
  $core.bool hasGroupMemo() => $_has(40);
  @$pb.TagNumber(190)
  void clearGroupMemo() => $_clearField(190);
  @$pb.TagNumber(190)
  GroupMemoView ensureGroupMemo() => $_ensure(40);

  @$pb.TagNumber(191)
  GroupMemoWorkDetail get memoDocDetail => $_getN(41);
  @$pb.TagNumber(191)
  set memoDocDetail(GroupMemoWorkDetail value) => $_setField(191, value);
  @$pb.TagNumber(191)
  $core.bool hasMemoDocDetail() => $_has(41);
  @$pb.TagNumber(191)
  void clearMemoDocDetail() => $_clearField(191);
  @$pb.TagNumber(191)
  GroupMemoWorkDetail ensureMemoDocDetail() => $_ensure(41);

  @$pb.TagNumber(192)
  $core.bool get supportsMemo => $_getBF(42);
  @$pb.TagNumber(192)
  set supportsMemo($core.bool value) => $_setBool(42, value);
  @$pb.TagNumber(192)
  $core.bool hasSupportsMemo() => $_has(42);
  @$pb.TagNumber(192)
  void clearSupportsMemo() => $_clearField(192);

  @$pb.TagNumber(193)
  AgentToolPolicy get toolPolicy => $_getN(43);
  @$pb.TagNumber(193)
  set toolPolicy(AgentToolPolicy value) => $_setField(193, value);
  @$pb.TagNumber(193)
  $core.bool hasToolPolicy() => $_has(43);
  @$pb.TagNumber(193)
  void clearToolPolicy() => $_clearField(193);
  @$pb.TagNumber(193)
  AgentToolPolicy ensureToolPolicy() => $_ensure(43);

  @$pb.TagNumber(194)
  DeviceToolPermission get toolPermission => $_getN(44);
  @$pb.TagNumber(194)
  set toolPermission(DeviceToolPermission value) => $_setField(194, value);
  @$pb.TagNumber(194)
  $core.bool hasToolPermission() => $_has(44);
  @$pb.TagNumber(194)
  void clearToolPermission() => $_clearField(194);
  @$pb.TagNumber(194)
  DeviceToolPermission ensureToolPermission() => $_ensure(44);

  @$pb.TagNumber(195)
  $core.bool get supportsAgentTools => $_getBF(45);
  @$pb.TagNumber(195)
  set supportsAgentTools($core.bool value) => $_setBool(45, value);
  @$pb.TagNumber(195)
  $core.bool hasSupportsAgentTools() => $_has(45);
  @$pb.TagNumber(195)
  void clearSupportsAgentTools() => $_clearField(195);

  @$pb.TagNumber(196)
  AgentToolApproval get toolApproval => $_getN(46);
  @$pb.TagNumber(196)
  set toolApproval(AgentToolApproval value) => $_setField(196, value);
  @$pb.TagNumber(196)
  $core.bool hasToolApproval() => $_has(46);
  @$pb.TagNumber(196)
  void clearToolApproval() => $_clearField(196);
  @$pb.TagNumber(196)
  AgentToolApproval ensureToolApproval() => $_ensure(46);

  @$pb.TagNumber(197)
  $core.bool get supportsToolApproval => $_getBF(47);
  @$pb.TagNumber(197)
  set supportsToolApproval($core.bool value) => $_setBool(47, value);
  @$pb.TagNumber(197)
  $core.bool hasSupportsToolApproval() => $_has(47);
  @$pb.TagNumber(197)
  void clearSupportsToolApproval() => $_clearField(197);
}

class GroupTransfer extends $pb.GeneratedMessage {
  factory GroupTransfer({
    $core.String? deviceId,
    $core.int? revision,
    $core.int? expires,
    $core.bool? committed,
    $core.bool? expired,
    $core.int? confirmed,
    $core.int? devices,
  }) {
    final result = create();
    if (deviceId != null) result.deviceId = deviceId;
    if (revision != null) result.revision = revision;
    if (expires != null) result.expires = expires;
    if (committed != null) result.committed = committed;
    if (expired != null) result.expired = expired;
    if (confirmed != null) result.confirmed = confirmed;
    if (devices != null) result.devices = devices;
    return result;
  }

  GroupTransfer._();

  factory GroupTransfer.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory GroupTransfer.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GroupTransfer',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'deviceId')
    ..aI(2, _omitFieldNames ? '' : 'revision', fieldType: $pb.PbFieldType.OU3)
    ..aI(3, _omitFieldNames ? '' : 'expires', fieldType: $pb.PbFieldType.OU3)
    ..aOB(4, _omitFieldNames ? '' : 'committed')
    ..aOB(5, _omitFieldNames ? '' : 'expired')
    ..aI(6, _omitFieldNames ? '' : 'confirmed', fieldType: $pb.PbFieldType.OU3)
    ..aI(7, _omitFieldNames ? '' : 'devices', fieldType: $pb.PbFieldType.OU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupTransfer clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupTransfer copyWith(void Function(GroupTransfer) updates) =>
      super.copyWith((message) => updates(message as GroupTransfer))
          as GroupTransfer;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GroupTransfer create() => GroupTransfer._();
  @$core.override
  GroupTransfer createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static GroupTransfer getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GroupTransfer>(create);
  static GroupTransfer? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get deviceId => $_getSZ(0);
  @$pb.TagNumber(1)
  set deviceId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasDeviceId() => $_has(0);
  @$pb.TagNumber(1)
  void clearDeviceId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.int get revision => $_getIZ(1);
  @$pb.TagNumber(2)
  set revision($core.int value) => $_setUnsignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasRevision() => $_has(1);
  @$pb.TagNumber(2)
  void clearRevision() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.int get expires => $_getIZ(2);
  @$pb.TagNumber(3)
  set expires($core.int value) => $_setUnsignedInt32(2, value);
  @$pb.TagNumber(3)
  $core.bool hasExpires() => $_has(2);
  @$pb.TagNumber(3)
  void clearExpires() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.bool get committed => $_getBF(3);
  @$pb.TagNumber(4)
  set committed($core.bool value) => $_setBool(3, value);
  @$pb.TagNumber(4)
  $core.bool hasCommitted() => $_has(3);
  @$pb.TagNumber(4)
  void clearCommitted() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.bool get expired => $_getBF(4);
  @$pb.TagNumber(5)
  set expired($core.bool value) => $_setBool(4, value);
  @$pb.TagNumber(5)
  $core.bool hasExpired() => $_has(4);
  @$pb.TagNumber(5)
  void clearExpired() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.int get confirmed => $_getIZ(5);
  @$pb.TagNumber(6)
  set confirmed($core.int value) => $_setUnsignedInt32(5, value);
  @$pb.TagNumber(6)
  $core.bool hasConfirmed() => $_has(5);
  @$pb.TagNumber(6)
  void clearConfirmed() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.int get devices => $_getIZ(6);
  @$pb.TagNumber(7)
  set devices($core.int value) => $_setUnsignedInt32(6, value);
  @$pb.TagNumber(7)
  $core.bool hasDevices() => $_has(6);
  @$pb.TagNumber(7)
  void clearDevices() => $_clearField(7);
}

/// Review is local to the ordering device. No paths, opaque file bindings,
/// grant identifiers or form payloads travel in a shared progress event.
class GroupMemory extends $pb.GeneratedMessage {
  factory GroupMemory({
    $core.int? groupRevision,
    $core.int? revision,
    $core.String? text,
  }) {
    final result = create();
    if (groupRevision != null) result.groupRevision = groupRevision;
    if (revision != null) result.revision = revision;
    if (text != null) result.text = text;
    return result;
  }

  GroupMemory._();

  factory GroupMemory.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory GroupMemory.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GroupMemory',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aI(1, _omitFieldNames ? '' : 'groupRevision',
        fieldType: $pb.PbFieldType.OU3)
    ..aI(2, _omitFieldNames ? '' : 'revision', fieldType: $pb.PbFieldType.OU3)
    ..aOS(3, _omitFieldNames ? '' : 'text')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupMemory clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupMemory copyWith(void Function(GroupMemory) updates) =>
      super.copyWith((message) => updates(message as GroupMemory))
          as GroupMemory;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GroupMemory create() => GroupMemory._();
  @$core.override
  GroupMemory createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static GroupMemory getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GroupMemory>(create);
  static GroupMemory? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get groupRevision => $_getIZ(0);
  @$pb.TagNumber(1)
  set groupRevision($core.int value) => $_setUnsignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasGroupRevision() => $_has(0);
  @$pb.TagNumber(1)
  void clearGroupRevision() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.int get revision => $_getIZ(1);
  @$pb.TagNumber(2)
  set revision($core.int value) => $_setUnsignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasRevision() => $_has(1);
  @$pb.TagNumber(2)
  void clearRevision() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get text => $_getSZ(2);
  @$pb.TagNumber(3)
  set text($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasText() => $_has(2);
  @$pb.TagNumber(3)
  void clearText() => $_clearField(3);
}

class AgentToolApproval extends $pb.GeneratedMessage {
  factory AgentToolApproval({
    $core.String? id,
    $core.String? agentName,
    $core.String? request,
    $core.String? rootDir,
    $core.String? targetDeviceId,
    $core.bool? remoteOrigin,
  }) {
    final result = create();
    if (id != null) result.id = id;
    if (agentName != null) result.agentName = agentName;
    if (request != null) result.request = request;
    if (rootDir != null) result.rootDir = rootDir;
    if (targetDeviceId != null) result.targetDeviceId = targetDeviceId;
    if (remoteOrigin != null) result.remoteOrigin = remoteOrigin;
    return result;
  }

  AgentToolApproval._();

  factory AgentToolApproval.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory AgentToolApproval.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'AgentToolApproval',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'id')
    ..aOS(2, _omitFieldNames ? '' : 'agentName')
    ..aOS(3, _omitFieldNames ? '' : 'request')
    ..aOS(4, _omitFieldNames ? '' : 'rootDir')
    ..aOS(5, _omitFieldNames ? '' : 'targetDeviceId')
    ..aOB(6, _omitFieldNames ? '' : 'remoteOrigin')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  AgentToolApproval clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  AgentToolApproval copyWith(void Function(AgentToolApproval) updates) =>
      super.copyWith((message) => updates(message as AgentToolApproval))
          as AgentToolApproval;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static AgentToolApproval create() => AgentToolApproval._();
  @$core.override
  AgentToolApproval createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static AgentToolApproval getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<AgentToolApproval>(create);
  static AgentToolApproval? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get id => $_getSZ(0);
  @$pb.TagNumber(1)
  set id($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasId() => $_has(0);
  @$pb.TagNumber(1)
  void clearId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get agentName => $_getSZ(1);
  @$pb.TagNumber(2)
  set agentName($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasAgentName() => $_has(1);
  @$pb.TagNumber(2)
  void clearAgentName() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get request => $_getSZ(2);
  @$pb.TagNumber(3)
  set request($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasRequest() => $_has(2);
  @$pb.TagNumber(3)
  void clearRequest() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get rootDir => $_getSZ(3);
  @$pb.TagNumber(4)
  set rootDir($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasRootDir() => $_has(3);
  @$pb.TagNumber(4)
  void clearRootDir() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get targetDeviceId => $_getSZ(4);
  @$pb.TagNumber(5)
  set targetDeviceId($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasTargetDeviceId() => $_has(4);
  @$pb.TagNumber(5)
  void clearTargetDeviceId() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.bool get remoteOrigin => $_getBF(5);
  @$pb.TagNumber(6)
  set remoteOrigin($core.bool value) => $_setBool(5, value);
  @$pb.TagNumber(6)
  $core.bool hasRemoteOrigin() => $_has(5);
  @$pb.TagNumber(6)
  void clearRemoteOrigin() => $_clearField(6);
}

class AgentToolPolicy extends $pb.GeneratedMessage {
  factory AgentToolPolicy({
    $core.bool? enabled,
    $core.bool? allowShell,
    $core.bool? allowWrite,
    $core.String? rootDir,
    $core.String? targetDeviceId,
    AgentToolMode? mode,
  }) {
    final result = create();
    if (enabled != null) result.enabled = enabled;
    if (allowShell != null) result.allowShell = allowShell;
    if (allowWrite != null) result.allowWrite = allowWrite;
    if (rootDir != null) result.rootDir = rootDir;
    if (targetDeviceId != null) result.targetDeviceId = targetDeviceId;
    if (mode != null) result.mode = mode;
    return result;
  }

  AgentToolPolicy._();

  factory AgentToolPolicy.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory AgentToolPolicy.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'AgentToolPolicy',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOB(1, _omitFieldNames ? '' : 'enabled')
    ..aOB(2, _omitFieldNames ? '' : 'allowShell')
    ..aOB(3, _omitFieldNames ? '' : 'allowWrite')
    ..aOS(4, _omitFieldNames ? '' : 'rootDir')
    ..aOS(5, _omitFieldNames ? '' : 'targetDeviceId')
    ..aE<AgentToolMode>(6, _omitFieldNames ? '' : 'mode',
        enumValues: AgentToolMode.values)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  AgentToolPolicy clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  AgentToolPolicy copyWith(void Function(AgentToolPolicy) updates) =>
      super.copyWith((message) => updates(message as AgentToolPolicy))
          as AgentToolPolicy;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static AgentToolPolicy create() => AgentToolPolicy._();
  @$core.override
  AgentToolPolicy createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static AgentToolPolicy getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<AgentToolPolicy>(create);
  static AgentToolPolicy? _defaultInstance;

  @$pb.TagNumber(1)
  $core.bool get enabled => $_getBF(0);
  @$pb.TagNumber(1)
  set enabled($core.bool value) => $_setBool(0, value);
  @$pb.TagNumber(1)
  $core.bool hasEnabled() => $_has(0);
  @$pb.TagNumber(1)
  void clearEnabled() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.bool get allowShell => $_getBF(1);
  @$pb.TagNumber(2)
  set allowShell($core.bool value) => $_setBool(1, value);
  @$pb.TagNumber(2)
  $core.bool hasAllowShell() => $_has(1);
  @$pb.TagNumber(2)
  void clearAllowShell() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.bool get allowWrite => $_getBF(2);
  @$pb.TagNumber(3)
  set allowWrite($core.bool value) => $_setBool(2, value);
  @$pb.TagNumber(3)
  $core.bool hasAllowWrite() => $_has(2);
  @$pb.TagNumber(3)
  void clearAllowWrite() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get rootDir => $_getSZ(3);
  @$pb.TagNumber(4)
  set rootDir($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasRootDir() => $_has(3);
  @$pb.TagNumber(4)
  void clearRootDir() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get targetDeviceId => $_getSZ(4);
  @$pb.TagNumber(5)
  set targetDeviceId($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasTargetDeviceId() => $_has(4);
  @$pb.TagNumber(5)
  void clearTargetDeviceId() => $_clearField(5);

  @$pb.TagNumber(6)
  AgentToolMode get mode => $_getN(5);
  @$pb.TagNumber(6)
  set mode(AgentToolMode value) => $_setField(6, value);
  @$pb.TagNumber(6)
  $core.bool hasMode() => $_has(5);
  @$pb.TagNumber(6)
  void clearMode() => $_clearField(6);
}

class DeviceToolPermission extends $pb.GeneratedMessage {
  factory DeviceToolPermission({
    $core.bool? allowRemote,
    $core.bool? allowShell,
    $core.bool? allowWrite,
    $core.String? rootDir,
  }) {
    final result = create();
    if (allowRemote != null) result.allowRemote = allowRemote;
    if (allowShell != null) result.allowShell = allowShell;
    if (allowWrite != null) result.allowWrite = allowWrite;
    if (rootDir != null) result.rootDir = rootDir;
    return result;
  }

  DeviceToolPermission._();

  factory DeviceToolPermission.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory DeviceToolPermission.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'DeviceToolPermission',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOB(1, _omitFieldNames ? '' : 'allowRemote')
    ..aOB(2, _omitFieldNames ? '' : 'allowShell')
    ..aOB(3, _omitFieldNames ? '' : 'allowWrite')
    ..aOS(4, _omitFieldNames ? '' : 'rootDir')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  DeviceToolPermission clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  DeviceToolPermission copyWith(void Function(DeviceToolPermission) updates) =>
      super.copyWith((message) => updates(message as DeviceToolPermission))
          as DeviceToolPermission;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static DeviceToolPermission create() => DeviceToolPermission._();
  @$core.override
  DeviceToolPermission createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static DeviceToolPermission getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<DeviceToolPermission>(create);
  static DeviceToolPermission? _defaultInstance;

  @$pb.TagNumber(1)
  $core.bool get allowRemote => $_getBF(0);
  @$pb.TagNumber(1)
  set allowRemote($core.bool value) => $_setBool(0, value);
  @$pb.TagNumber(1)
  $core.bool hasAllowRemote() => $_has(0);
  @$pb.TagNumber(1)
  void clearAllowRemote() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.bool get allowShell => $_getBF(1);
  @$pb.TagNumber(2)
  set allowShell($core.bool value) => $_setBool(1, value);
  @$pb.TagNumber(2)
  $core.bool hasAllowShell() => $_has(1);
  @$pb.TagNumber(2)
  void clearAllowShell() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.bool get allowWrite => $_getBF(2);
  @$pb.TagNumber(3)
  set allowWrite($core.bool value) => $_setBool(2, value);
  @$pb.TagNumber(3)
  $core.bool hasAllowWrite() => $_has(2);
  @$pb.TagNumber(3)
  void clearAllowWrite() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get rootDir => $_getSZ(3);
  @$pb.TagNumber(4)
  set rootDir($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasRootDir() => $_has(3);
  @$pb.TagNumber(4)
  void clearRootDir() => $_clearField(4);
}

class GroupMemoMainEdit extends $pb.GeneratedMessage {
  factory GroupMemoMainEdit({
    $core.String? text,
    $core.int? baseRev,
  }) {
    final result = create();
    if (text != null) result.text = text;
    if (baseRev != null) result.baseRev = baseRev;
    return result;
  }

  GroupMemoMainEdit._();

  factory GroupMemoMainEdit.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory GroupMemoMainEdit.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GroupMemoMainEdit',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'text')
    ..aI(2, _omitFieldNames ? '' : 'baseRev', fieldType: $pb.PbFieldType.OU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupMemoMainEdit clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupMemoMainEdit copyWith(void Function(GroupMemoMainEdit) updates) =>
      super.copyWith((message) => updates(message as GroupMemoMainEdit))
          as GroupMemoMainEdit;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GroupMemoMainEdit create() => GroupMemoMainEdit._();
  @$core.override
  GroupMemoMainEdit createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static GroupMemoMainEdit getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GroupMemoMainEdit>(create);
  static GroupMemoMainEdit? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get text => $_getSZ(0);
  @$pb.TagNumber(1)
  set text($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasText() => $_has(0);
  @$pb.TagNumber(1)
  void clearText() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.int get baseRev => $_getIZ(1);
  @$pb.TagNumber(2)
  set baseRev($core.int value) => $_setUnsignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasBaseRev() => $_has(1);
  @$pb.TagNumber(2)
  void clearBaseRev() => $_clearField(2);
}

class GroupMemoWorkEdit extends $pb.GeneratedMessage {
  factory GroupMemoWorkEdit({
    $core.String? docId,
    $core.String? title,
    $core.String? status,
    $core.String? plan,
    $core.String? progress,
    $core.String? ownerAgent,
    $core.int? baseRev,
    $core.bool? archived,
    $core.String? addComment,
    $core.int? linkSeq,
  }) {
    final result = create();
    if (docId != null) result.docId = docId;
    if (title != null) result.title = title;
    if (status != null) result.status = status;
    if (plan != null) result.plan = plan;
    if (progress != null) result.progress = progress;
    if (ownerAgent != null) result.ownerAgent = ownerAgent;
    if (baseRev != null) result.baseRev = baseRev;
    if (archived != null) result.archived = archived;
    if (addComment != null) result.addComment = addComment;
    if (linkSeq != null) result.linkSeq = linkSeq;
    return result;
  }

  GroupMemoWorkEdit._();

  factory GroupMemoWorkEdit.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory GroupMemoWorkEdit.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GroupMemoWorkEdit',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'docId')
    ..aOS(2, _omitFieldNames ? '' : 'title')
    ..aOS(3, _omitFieldNames ? '' : 'status')
    ..aOS(4, _omitFieldNames ? '' : 'plan')
    ..aOS(5, _omitFieldNames ? '' : 'progress')
    ..aOS(6, _omitFieldNames ? '' : 'ownerAgent')
    ..aI(7, _omitFieldNames ? '' : 'baseRev', fieldType: $pb.PbFieldType.OU3)
    ..aOB(8, _omitFieldNames ? '' : 'archived')
    ..aOS(9, _omitFieldNames ? '' : 'addComment')
    ..aI(10, _omitFieldNames ? '' : 'linkSeq', fieldType: $pb.PbFieldType.OU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupMemoWorkEdit clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupMemoWorkEdit copyWith(void Function(GroupMemoWorkEdit) updates) =>
      super.copyWith((message) => updates(message as GroupMemoWorkEdit))
          as GroupMemoWorkEdit;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GroupMemoWorkEdit create() => GroupMemoWorkEdit._();
  @$core.override
  GroupMemoWorkEdit createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static GroupMemoWorkEdit getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GroupMemoWorkEdit>(create);
  static GroupMemoWorkEdit? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get docId => $_getSZ(0);
  @$pb.TagNumber(1)
  set docId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasDocId() => $_has(0);
  @$pb.TagNumber(1)
  void clearDocId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get title => $_getSZ(1);
  @$pb.TagNumber(2)
  set title($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasTitle() => $_has(1);
  @$pb.TagNumber(2)
  void clearTitle() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get status => $_getSZ(2);
  @$pb.TagNumber(3)
  set status($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasStatus() => $_has(2);
  @$pb.TagNumber(3)
  void clearStatus() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get plan => $_getSZ(3);
  @$pb.TagNumber(4)
  set plan($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasPlan() => $_has(3);
  @$pb.TagNumber(4)
  void clearPlan() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get progress => $_getSZ(4);
  @$pb.TagNumber(5)
  set progress($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasProgress() => $_has(4);
  @$pb.TagNumber(5)
  void clearProgress() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get ownerAgent => $_getSZ(5);
  @$pb.TagNumber(6)
  set ownerAgent($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasOwnerAgent() => $_has(5);
  @$pb.TagNumber(6)
  void clearOwnerAgent() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.int get baseRev => $_getIZ(6);
  @$pb.TagNumber(7)
  set baseRev($core.int value) => $_setUnsignedInt32(6, value);
  @$pb.TagNumber(7)
  $core.bool hasBaseRev() => $_has(6);
  @$pb.TagNumber(7)
  void clearBaseRev() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.bool get archived => $_getBF(7);
  @$pb.TagNumber(8)
  set archived($core.bool value) => $_setBool(7, value);
  @$pb.TagNumber(8)
  $core.bool hasArchived() => $_has(7);
  @$pb.TagNumber(8)
  void clearArchived() => $_clearField(8);

  @$pb.TagNumber(9)
  $core.String get addComment => $_getSZ(8);
  @$pb.TagNumber(9)
  set addComment($core.String value) => $_setString(8, value);
  @$pb.TagNumber(9)
  $core.bool hasAddComment() => $_has(8);
  @$pb.TagNumber(9)
  void clearAddComment() => $_clearField(9);

  @$pb.TagNumber(10)
  $core.int get linkSeq => $_getIZ(9);
  @$pb.TagNumber(10)
  set linkSeq($core.int value) => $_setUnsignedInt32(9, value);
  @$pb.TagNumber(10)
  $core.bool hasLinkSeq() => $_has(9);
  @$pb.TagNumber(10)
  void clearLinkSeq() => $_clearField(10);
}

class GroupMemoWorkSummary extends $pb.GeneratedMessage {
  factory GroupMemoWorkSummary({
    $core.String? docId,
    $core.String? ownerAgent,
    $core.String? ownerName,
    $core.String? title,
    $core.String? status,
    $core.String? planExcerpt,
    $core.String? progress,
    $core.int? revision,
    $core.int? updatedAt,
    $core.bool? archived,
    $core.int? commentCount,
    $core.int? linkCount,
  }) {
    final result = create();
    if (docId != null) result.docId = docId;
    if (ownerAgent != null) result.ownerAgent = ownerAgent;
    if (ownerName != null) result.ownerName = ownerName;
    if (title != null) result.title = title;
    if (status != null) result.status = status;
    if (planExcerpt != null) result.planExcerpt = planExcerpt;
    if (progress != null) result.progress = progress;
    if (revision != null) result.revision = revision;
    if (updatedAt != null) result.updatedAt = updatedAt;
    if (archived != null) result.archived = archived;
    if (commentCount != null) result.commentCount = commentCount;
    if (linkCount != null) result.linkCount = linkCount;
    return result;
  }

  GroupMemoWorkSummary._();

  factory GroupMemoWorkSummary.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory GroupMemoWorkSummary.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GroupMemoWorkSummary',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'docId')
    ..aOS(2, _omitFieldNames ? '' : 'ownerAgent')
    ..aOS(3, _omitFieldNames ? '' : 'ownerName')
    ..aOS(4, _omitFieldNames ? '' : 'title')
    ..aOS(5, _omitFieldNames ? '' : 'status')
    ..aOS(6, _omitFieldNames ? '' : 'planExcerpt')
    ..aOS(7, _omitFieldNames ? '' : 'progress')
    ..aI(8, _omitFieldNames ? '' : 'revision', fieldType: $pb.PbFieldType.OU3)
    ..aI(9, _omitFieldNames ? '' : 'updatedAt', fieldType: $pb.PbFieldType.OU3)
    ..aOB(10, _omitFieldNames ? '' : 'archived')
    ..aI(11, _omitFieldNames ? '' : 'commentCount',
        fieldType: $pb.PbFieldType.OU3)
    ..aI(12, _omitFieldNames ? '' : 'linkCount', fieldType: $pb.PbFieldType.OU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupMemoWorkSummary clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupMemoWorkSummary copyWith(void Function(GroupMemoWorkSummary) updates) =>
      super.copyWith((message) => updates(message as GroupMemoWorkSummary))
          as GroupMemoWorkSummary;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GroupMemoWorkSummary create() => GroupMemoWorkSummary._();
  @$core.override
  GroupMemoWorkSummary createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static GroupMemoWorkSummary getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GroupMemoWorkSummary>(create);
  static GroupMemoWorkSummary? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get docId => $_getSZ(0);
  @$pb.TagNumber(1)
  set docId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasDocId() => $_has(0);
  @$pb.TagNumber(1)
  void clearDocId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get ownerAgent => $_getSZ(1);
  @$pb.TagNumber(2)
  set ownerAgent($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasOwnerAgent() => $_has(1);
  @$pb.TagNumber(2)
  void clearOwnerAgent() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get ownerName => $_getSZ(2);
  @$pb.TagNumber(3)
  set ownerName($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasOwnerName() => $_has(2);
  @$pb.TagNumber(3)
  void clearOwnerName() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get title => $_getSZ(3);
  @$pb.TagNumber(4)
  set title($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasTitle() => $_has(3);
  @$pb.TagNumber(4)
  void clearTitle() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get status => $_getSZ(4);
  @$pb.TagNumber(5)
  set status($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasStatus() => $_has(4);
  @$pb.TagNumber(5)
  void clearStatus() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get planExcerpt => $_getSZ(5);
  @$pb.TagNumber(6)
  set planExcerpt($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasPlanExcerpt() => $_has(5);
  @$pb.TagNumber(6)
  void clearPlanExcerpt() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.String get progress => $_getSZ(6);
  @$pb.TagNumber(7)
  set progress($core.String value) => $_setString(6, value);
  @$pb.TagNumber(7)
  $core.bool hasProgress() => $_has(6);
  @$pb.TagNumber(7)
  void clearProgress() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.int get revision => $_getIZ(7);
  @$pb.TagNumber(8)
  set revision($core.int value) => $_setUnsignedInt32(7, value);
  @$pb.TagNumber(8)
  $core.bool hasRevision() => $_has(7);
  @$pb.TagNumber(8)
  void clearRevision() => $_clearField(8);

  @$pb.TagNumber(9)
  $core.int get updatedAt => $_getIZ(8);
  @$pb.TagNumber(9)
  set updatedAt($core.int value) => $_setUnsignedInt32(8, value);
  @$pb.TagNumber(9)
  $core.bool hasUpdatedAt() => $_has(8);
  @$pb.TagNumber(9)
  void clearUpdatedAt() => $_clearField(9);

  @$pb.TagNumber(10)
  $core.bool get archived => $_getBF(9);
  @$pb.TagNumber(10)
  set archived($core.bool value) => $_setBool(9, value);
  @$pb.TagNumber(10)
  $core.bool hasArchived() => $_has(9);
  @$pb.TagNumber(10)
  void clearArchived() => $_clearField(10);

  @$pb.TagNumber(11)
  $core.int get commentCount => $_getIZ(10);
  @$pb.TagNumber(11)
  set commentCount($core.int value) => $_setUnsignedInt32(10, value);
  @$pb.TagNumber(11)
  $core.bool hasCommentCount() => $_has(10);
  @$pb.TagNumber(11)
  void clearCommentCount() => $_clearField(11);

  @$pb.TagNumber(12)
  $core.int get linkCount => $_getIZ(11);
  @$pb.TagNumber(12)
  set linkCount($core.int value) => $_setUnsignedInt32(11, value);
  @$pb.TagNumber(12)
  $core.bool hasLinkCount() => $_has(11);
  @$pb.TagNumber(12)
  void clearLinkCount() => $_clearField(12);
}

class GroupMemoLink extends $pb.GeneratedMessage {
  factory GroupMemoLink({
    $core.String? kind,
    $core.int? seq,
    $core.String? goalId,
    $core.int? version,
    $core.String? label,
    $core.String? excerpt,
  }) {
    final result = create();
    if (kind != null) result.kind = kind;
    if (seq != null) result.seq = seq;
    if (goalId != null) result.goalId = goalId;
    if (version != null) result.version = version;
    if (label != null) result.label = label;
    if (excerpt != null) result.excerpt = excerpt;
    return result;
  }

  GroupMemoLink._();

  factory GroupMemoLink.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory GroupMemoLink.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GroupMemoLink',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'kind')
    ..aI(2, _omitFieldNames ? '' : 'seq', fieldType: $pb.PbFieldType.OU3)
    ..aOS(3, _omitFieldNames ? '' : 'goalId')
    ..aI(4, _omitFieldNames ? '' : 'version', fieldType: $pb.PbFieldType.OU3)
    ..aOS(5, _omitFieldNames ? '' : 'label')
    ..aOS(6, _omitFieldNames ? '' : 'excerpt')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupMemoLink clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupMemoLink copyWith(void Function(GroupMemoLink) updates) =>
      super.copyWith((message) => updates(message as GroupMemoLink))
          as GroupMemoLink;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GroupMemoLink create() => GroupMemoLink._();
  @$core.override
  GroupMemoLink createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static GroupMemoLink getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GroupMemoLink>(create);
  static GroupMemoLink? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get kind => $_getSZ(0);
  @$pb.TagNumber(1)
  set kind($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasKind() => $_has(0);
  @$pb.TagNumber(1)
  void clearKind() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.int get seq => $_getIZ(1);
  @$pb.TagNumber(2)
  set seq($core.int value) => $_setUnsignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasSeq() => $_has(1);
  @$pb.TagNumber(2)
  void clearSeq() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get goalId => $_getSZ(2);
  @$pb.TagNumber(3)
  set goalId($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasGoalId() => $_has(2);
  @$pb.TagNumber(3)
  void clearGoalId() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.int get version => $_getIZ(3);
  @$pb.TagNumber(4)
  set version($core.int value) => $_setUnsignedInt32(3, value);
  @$pb.TagNumber(4)
  $core.bool hasVersion() => $_has(3);
  @$pb.TagNumber(4)
  void clearVersion() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get label => $_getSZ(4);
  @$pb.TagNumber(5)
  set label($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasLabel() => $_has(4);
  @$pb.TagNumber(5)
  void clearLabel() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get excerpt => $_getSZ(5);
  @$pb.TagNumber(6)
  set excerpt($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasExcerpt() => $_has(5);
  @$pb.TagNumber(6)
  void clearExcerpt() => $_clearField(6);
}

class GroupMemoLogEntry extends $pb.GeneratedMessage {
  factory GroupMemoLogEntry({
    $core.int? memoRev,
    $core.String? actorName,
    $core.String? action,
    $core.String? detail,
    $core.int? created,
    $core.bool? ok,
  }) {
    final result = create();
    if (memoRev != null) result.memoRev = memoRev;
    if (actorName != null) result.actorName = actorName;
    if (action != null) result.action = action;
    if (detail != null) result.detail = detail;
    if (created != null) result.created = created;
    if (ok != null) result.ok = ok;
    return result;
  }

  GroupMemoLogEntry._();

  factory GroupMemoLogEntry.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory GroupMemoLogEntry.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GroupMemoLogEntry',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aI(1, _omitFieldNames ? '' : 'memoRev', fieldType: $pb.PbFieldType.OU3)
    ..aOS(2, _omitFieldNames ? '' : 'actorName')
    ..aOS(3, _omitFieldNames ? '' : 'action')
    ..aOS(4, _omitFieldNames ? '' : 'detail')
    ..aI(5, _omitFieldNames ? '' : 'created', fieldType: $pb.PbFieldType.OU3)
    ..aOB(6, _omitFieldNames ? '' : 'ok')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupMemoLogEntry clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupMemoLogEntry copyWith(void Function(GroupMemoLogEntry) updates) =>
      super.copyWith((message) => updates(message as GroupMemoLogEntry))
          as GroupMemoLogEntry;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GroupMemoLogEntry create() => GroupMemoLogEntry._();
  @$core.override
  GroupMemoLogEntry createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static GroupMemoLogEntry getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GroupMemoLogEntry>(create);
  static GroupMemoLogEntry? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get memoRev => $_getIZ(0);
  @$pb.TagNumber(1)
  set memoRev($core.int value) => $_setUnsignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasMemoRev() => $_has(0);
  @$pb.TagNumber(1)
  void clearMemoRev() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get actorName => $_getSZ(1);
  @$pb.TagNumber(2)
  set actorName($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasActorName() => $_has(1);
  @$pb.TagNumber(2)
  void clearActorName() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get action => $_getSZ(2);
  @$pb.TagNumber(3)
  set action($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasAction() => $_has(2);
  @$pb.TagNumber(3)
  void clearAction() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get detail => $_getSZ(3);
  @$pb.TagNumber(4)
  set detail($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasDetail() => $_has(3);
  @$pb.TagNumber(4)
  void clearDetail() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.int get created => $_getIZ(4);
  @$pb.TagNumber(5)
  set created($core.int value) => $_setUnsignedInt32(4, value);
  @$pb.TagNumber(5)
  $core.bool hasCreated() => $_has(4);
  @$pb.TagNumber(5)
  void clearCreated() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.bool get ok => $_getBF(5);
  @$pb.TagNumber(6)
  set ok($core.bool value) => $_setBool(5, value);
  @$pb.TagNumber(6)
  $core.bool hasOk() => $_has(5);
  @$pb.TagNumber(6)
  void clearOk() => $_clearField(6);
}

class GroupMemoView extends $pb.GeneratedMessage {
  factory GroupMemoView({
    $core.bool? enabled,
    $core.int? boardRev,
    $core.int? mainRev,
    $core.String? mainText,
    $core.Iterable<GroupMemoWorkSummary>? docs,
    $core.Iterable<GroupMemoLogEntry>? recentLog,
    $core.bool? writable,
    $core.String? pendingRequest,
  }) {
    final result = create();
    if (enabled != null) result.enabled = enabled;
    if (boardRev != null) result.boardRev = boardRev;
    if (mainRev != null) result.mainRev = mainRev;
    if (mainText != null) result.mainText = mainText;
    if (docs != null) result.docs.addAll(docs);
    if (recentLog != null) result.recentLog.addAll(recentLog);
    if (writable != null) result.writable = writable;
    if (pendingRequest != null) result.pendingRequest = pendingRequest;
    return result;
  }

  GroupMemoView._();

  factory GroupMemoView.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory GroupMemoView.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GroupMemoView',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOB(1, _omitFieldNames ? '' : 'enabled')
    ..aI(2, _omitFieldNames ? '' : 'boardRev', fieldType: $pb.PbFieldType.OU3)
    ..aI(3, _omitFieldNames ? '' : 'mainRev', fieldType: $pb.PbFieldType.OU3)
    ..aOS(4, _omitFieldNames ? '' : 'mainText')
    ..pPM<GroupMemoWorkSummary>(5, _omitFieldNames ? '' : 'docs',
        subBuilder: GroupMemoWorkSummary.create)
    ..pPM<GroupMemoLogEntry>(6, _omitFieldNames ? '' : 'recentLog',
        subBuilder: GroupMemoLogEntry.create)
    ..aOB(7, _omitFieldNames ? '' : 'writable')
    ..aOS(8, _omitFieldNames ? '' : 'pendingRequest')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupMemoView clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupMemoView copyWith(void Function(GroupMemoView) updates) =>
      super.copyWith((message) => updates(message as GroupMemoView))
          as GroupMemoView;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GroupMemoView create() => GroupMemoView._();
  @$core.override
  GroupMemoView createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static GroupMemoView getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GroupMemoView>(create);
  static GroupMemoView? _defaultInstance;

  @$pb.TagNumber(1)
  $core.bool get enabled => $_getBF(0);
  @$pb.TagNumber(1)
  set enabled($core.bool value) => $_setBool(0, value);
  @$pb.TagNumber(1)
  $core.bool hasEnabled() => $_has(0);
  @$pb.TagNumber(1)
  void clearEnabled() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.int get boardRev => $_getIZ(1);
  @$pb.TagNumber(2)
  set boardRev($core.int value) => $_setUnsignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasBoardRev() => $_has(1);
  @$pb.TagNumber(2)
  void clearBoardRev() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.int get mainRev => $_getIZ(2);
  @$pb.TagNumber(3)
  set mainRev($core.int value) => $_setUnsignedInt32(2, value);
  @$pb.TagNumber(3)
  $core.bool hasMainRev() => $_has(2);
  @$pb.TagNumber(3)
  void clearMainRev() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get mainText => $_getSZ(3);
  @$pb.TagNumber(4)
  set mainText($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasMainText() => $_has(3);
  @$pb.TagNumber(4)
  void clearMainText() => $_clearField(4);

  @$pb.TagNumber(5)
  $pb.PbList<GroupMemoWorkSummary> get docs => $_getList(4);

  @$pb.TagNumber(6)
  $pb.PbList<GroupMemoLogEntry> get recentLog => $_getList(5);

  @$pb.TagNumber(7)
  $core.bool get writable => $_getBF(6);
  @$pb.TagNumber(7)
  set writable($core.bool value) => $_setBool(6, value);
  @$pb.TagNumber(7)
  $core.bool hasWritable() => $_has(6);
  @$pb.TagNumber(7)
  void clearWritable() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.String get pendingRequest => $_getSZ(7);
  @$pb.TagNumber(8)
  set pendingRequest($core.String value) => $_setString(7, value);
  @$pb.TagNumber(8)
  $core.bool hasPendingRequest() => $_has(7);
  @$pb.TagNumber(8)
  void clearPendingRequest() => $_clearField(8);
}

class GroupMemoWorkDetail extends $pb.GeneratedMessage {
  factory GroupMemoWorkDetail({
    $core.String? docId,
    $core.String? ownerAgent,
    $core.String? title,
    $core.String? status,
    $core.String? plan,
    $core.String? progress,
    $core.String? notes,
    $core.int? revision,
    $core.int? updatedAt,
    $core.bool? archived,
    $core.Iterable<GroupMemoLink>? links,
  }) {
    final result = create();
    if (docId != null) result.docId = docId;
    if (ownerAgent != null) result.ownerAgent = ownerAgent;
    if (title != null) result.title = title;
    if (status != null) result.status = status;
    if (plan != null) result.plan = plan;
    if (progress != null) result.progress = progress;
    if (notes != null) result.notes = notes;
    if (revision != null) result.revision = revision;
    if (updatedAt != null) result.updatedAt = updatedAt;
    if (archived != null) result.archived = archived;
    if (links != null) result.links.addAll(links);
    return result;
  }

  GroupMemoWorkDetail._();

  factory GroupMemoWorkDetail.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory GroupMemoWorkDetail.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GroupMemoWorkDetail',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'docId')
    ..aOS(2, _omitFieldNames ? '' : 'ownerAgent')
    ..aOS(3, _omitFieldNames ? '' : 'title')
    ..aOS(4, _omitFieldNames ? '' : 'status')
    ..aOS(5, _omitFieldNames ? '' : 'plan')
    ..aOS(6, _omitFieldNames ? '' : 'progress')
    ..aOS(7, _omitFieldNames ? '' : 'notes')
    ..aI(8, _omitFieldNames ? '' : 'revision', fieldType: $pb.PbFieldType.OU3)
    ..aI(9, _omitFieldNames ? '' : 'updatedAt', fieldType: $pb.PbFieldType.OU3)
    ..aOB(10, _omitFieldNames ? '' : 'archived')
    ..pPM<GroupMemoLink>(11, _omitFieldNames ? '' : 'links',
        subBuilder: GroupMemoLink.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupMemoWorkDetail clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupMemoWorkDetail copyWith(void Function(GroupMemoWorkDetail) updates) =>
      super.copyWith((message) => updates(message as GroupMemoWorkDetail))
          as GroupMemoWorkDetail;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GroupMemoWorkDetail create() => GroupMemoWorkDetail._();
  @$core.override
  GroupMemoWorkDetail createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static GroupMemoWorkDetail getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GroupMemoWorkDetail>(create);
  static GroupMemoWorkDetail? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get docId => $_getSZ(0);
  @$pb.TagNumber(1)
  set docId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasDocId() => $_has(0);
  @$pb.TagNumber(1)
  void clearDocId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get ownerAgent => $_getSZ(1);
  @$pb.TagNumber(2)
  set ownerAgent($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasOwnerAgent() => $_has(1);
  @$pb.TagNumber(2)
  void clearOwnerAgent() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get title => $_getSZ(2);
  @$pb.TagNumber(3)
  set title($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasTitle() => $_has(2);
  @$pb.TagNumber(3)
  void clearTitle() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get status => $_getSZ(3);
  @$pb.TagNumber(4)
  set status($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasStatus() => $_has(3);
  @$pb.TagNumber(4)
  void clearStatus() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get plan => $_getSZ(4);
  @$pb.TagNumber(5)
  set plan($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasPlan() => $_has(4);
  @$pb.TagNumber(5)
  void clearPlan() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get progress => $_getSZ(5);
  @$pb.TagNumber(6)
  set progress($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasProgress() => $_has(5);
  @$pb.TagNumber(6)
  void clearProgress() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.String get notes => $_getSZ(6);
  @$pb.TagNumber(7)
  set notes($core.String value) => $_setString(6, value);
  @$pb.TagNumber(7)
  $core.bool hasNotes() => $_has(6);
  @$pb.TagNumber(7)
  void clearNotes() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.int get revision => $_getIZ(7);
  @$pb.TagNumber(8)
  set revision($core.int value) => $_setUnsignedInt32(7, value);
  @$pb.TagNumber(8)
  $core.bool hasRevision() => $_has(7);
  @$pb.TagNumber(8)
  void clearRevision() => $_clearField(8);

  @$pb.TagNumber(9)
  $core.int get updatedAt => $_getIZ(8);
  @$pb.TagNumber(9)
  set updatedAt($core.int value) => $_setUnsignedInt32(8, value);
  @$pb.TagNumber(9)
  $core.bool hasUpdatedAt() => $_has(8);
  @$pb.TagNumber(9)
  void clearUpdatedAt() => $_clearField(9);

  @$pb.TagNumber(10)
  $core.bool get archived => $_getBF(9);
  @$pb.TagNumber(10)
  set archived($core.bool value) => $_setBool(9, value);
  @$pb.TagNumber(10)
  $core.bool hasArchived() => $_has(9);
  @$pb.TagNumber(10)
  void clearArchived() => $_clearField(10);

  @$pb.TagNumber(11)
  $pb.PbList<GroupMemoLink> get links => $_getList(10);
}

/// Execution budget. An absent monetary cap explicitly permits an unpriced endpoint.
class InferenceRunLimits extends $pb.GeneratedMessage {
  factory InferenceRunLimits({
    $core.int? calls,
    $core.int? seconds,
    $core.int? externalUsdCents,
    $core.bool? urgent,
  }) {
    final result = create();
    if (calls != null) result.calls = calls;
    if (seconds != null) result.seconds = seconds;
    if (externalUsdCents != null) result.externalUsdCents = externalUsdCents;
    if (urgent != null) result.urgent = urgent;
    return result;
  }

  InferenceRunLimits._();

  factory InferenceRunLimits.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory InferenceRunLimits.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'InferenceRunLimits',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aI(1, _omitFieldNames ? '' : 'calls', fieldType: $pb.PbFieldType.OU3)
    ..aI(2, _omitFieldNames ? '' : 'seconds', fieldType: $pb.PbFieldType.OU3)
    ..aI(3, _omitFieldNames ? '' : 'externalUsdCents',
        fieldType: $pb.PbFieldType.OU3)
    ..aOB(4, _omitFieldNames ? '' : 'urgent')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  InferenceRunLimits clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  InferenceRunLimits copyWith(void Function(InferenceRunLimits) updates) =>
      super.copyWith((message) => updates(message as InferenceRunLimits))
          as InferenceRunLimits;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static InferenceRunLimits create() => InferenceRunLimits._();
  @$core.override
  InferenceRunLimits createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static InferenceRunLimits getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<InferenceRunLimits>(create);
  static InferenceRunLimits? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get calls => $_getIZ(0);
  @$pb.TagNumber(1)
  set calls($core.int value) => $_setUnsignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasCalls() => $_has(0);
  @$pb.TagNumber(1)
  void clearCalls() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.int get seconds => $_getIZ(1);
  @$pb.TagNumber(2)
  set seconds($core.int value) => $_setUnsignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasSeconds() => $_has(1);
  @$pb.TagNumber(2)
  void clearSeconds() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.int get externalUsdCents => $_getIZ(2);
  @$pb.TagNumber(3)
  set externalUsdCents($core.int value) => $_setUnsignedInt32(2, value);
  @$pb.TagNumber(3)
  $core.bool hasExternalUsdCents() => $_has(2);
  @$pb.TagNumber(3)
  void clearExternalUsdCents() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.bool get urgent => $_getBF(3);
  @$pb.TagNumber(4)
  set urgent($core.bool value) => $_setBool(3, value);
  @$pb.TagNumber(4)
  $core.bool hasUrgent() => $_has(3);
  @$pb.TagNumber(4)
  void clearUrgent() => $_clearField(4);
}

class GroupInferenceSlot extends $pb.GeneratedMessage {
  factory GroupInferenceSlot({
    $core.String? thread,
    $core.String? objective,
    $core.bool? urgent,
    $core.bool? running,
    $core.bool? paused,
    $core.String? goalId,
    $core.int? generation,
  }) {
    final result = create();
    if (thread != null) result.thread = thread;
    if (objective != null) result.objective = objective;
    if (urgent != null) result.urgent = urgent;
    if (running != null) result.running = running;
    if (paused != null) result.paused = paused;
    if (goalId != null) result.goalId = goalId;
    if (generation != null) result.generation = generation;
    return result;
  }

  GroupInferenceSlot._();

  factory GroupInferenceSlot.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory GroupInferenceSlot.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GroupInferenceSlot',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'thread')
    ..aOS(2, _omitFieldNames ? '' : 'objective')
    ..aOB(3, _omitFieldNames ? '' : 'urgent')
    ..aOB(4, _omitFieldNames ? '' : 'running')
    ..aOB(5, _omitFieldNames ? '' : 'paused')
    ..aOS(6, _omitFieldNames ? '' : 'goalId')
    ..aI(7, _omitFieldNames ? '' : 'generation', fieldType: $pb.PbFieldType.OU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupInferenceSlot clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupInferenceSlot copyWith(void Function(GroupInferenceSlot) updates) =>
      super.copyWith((message) => updates(message as GroupInferenceSlot))
          as GroupInferenceSlot;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GroupInferenceSlot create() => GroupInferenceSlot._();
  @$core.override
  GroupInferenceSlot createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static GroupInferenceSlot getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GroupInferenceSlot>(create);
  static GroupInferenceSlot? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get thread => $_getSZ(0);
  @$pb.TagNumber(1)
  set thread($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasThread() => $_has(0);
  @$pb.TagNumber(1)
  void clearThread() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get objective => $_getSZ(1);
  @$pb.TagNumber(2)
  set objective($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasObjective() => $_has(1);
  @$pb.TagNumber(2)
  void clearObjective() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.bool get urgent => $_getBF(2);
  @$pb.TagNumber(3)
  set urgent($core.bool value) => $_setBool(2, value);
  @$pb.TagNumber(3)
  $core.bool hasUrgent() => $_has(2);
  @$pb.TagNumber(3)
  void clearUrgent() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.bool get running => $_getBF(3);
  @$pb.TagNumber(4)
  set running($core.bool value) => $_setBool(3, value);
  @$pb.TagNumber(4)
  $core.bool hasRunning() => $_has(3);
  @$pb.TagNumber(4)
  void clearRunning() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.bool get paused => $_getBF(4);
  @$pb.TagNumber(5)
  set paused($core.bool value) => $_setBool(4, value);
  @$pb.TagNumber(5)
  $core.bool hasPaused() => $_has(4);
  @$pb.TagNumber(5)
  void clearPaused() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get goalId => $_getSZ(5);
  @$pb.TagNumber(6)
  set goalId($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasGoalId() => $_has(5);
  @$pb.TagNumber(6)
  void clearGoalId() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.int get generation => $_getIZ(6);
  @$pb.TagNumber(7)
  set generation($core.int value) => $_setUnsignedInt32(6, value);
  @$pb.TagNumber(7)
  $core.bool hasGeneration() => $_has(6);
  @$pb.TagNumber(7)
  void clearGeneration() => $_clearField(7);
}

class GoalOptions extends $pb.GeneratedMessage {
  factory GoalOptions({
    $core.bool? ask,
    $core.bool? recall,
    $core.Iterable<$core.String>? paths,
    $core.int? groupMemoryRevision,
  }) {
    final result = create();
    if (ask != null) result.ask = ask;
    if (recall != null) result.recall = recall;
    if (paths != null) result.paths.addAll(paths);
    if (groupMemoryRevision != null)
      result.groupMemoryRevision = groupMemoryRevision;
    return result;
  }

  GoalOptions._();

  factory GoalOptions.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory GoalOptions.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GoalOptions',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOB(1, _omitFieldNames ? '' : 'ask')
    ..aOB(2, _omitFieldNames ? '' : 'recall')
    ..pPS(3, _omitFieldNames ? '' : 'paths')
    ..aI(140, _omitFieldNames ? '' : 'groupMemoryRevision',
        fieldType: $pb.PbFieldType.OU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GoalOptions clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GoalOptions copyWith(void Function(GoalOptions) updates) =>
      super.copyWith((message) => updates(message as GoalOptions))
          as GoalOptions;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GoalOptions create() => GoalOptions._();
  @$core.override
  GoalOptions createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static GoalOptions getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GoalOptions>(create);
  static GoalOptions? _defaultInstance;

  @$pb.TagNumber(1)
  $core.bool get ask => $_getBF(0);
  @$pb.TagNumber(1)
  set ask($core.bool value) => $_setBool(0, value);
  @$pb.TagNumber(1)
  $core.bool hasAsk() => $_has(0);
  @$pb.TagNumber(1)
  void clearAsk() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.bool get recall => $_getBF(1);
  @$pb.TagNumber(2)
  set recall($core.bool value) => $_setBool(1, value);
  @$pb.TagNumber(2)
  $core.bool hasRecall() => $_has(1);
  @$pb.TagNumber(2)
  void clearRecall() => $_clearField(2);

  @$pb.TagNumber(3)
  $pb.PbList<$core.String> get paths => $_getList(2);

  @$pb.TagNumber(140)
  $core.int get groupMemoryRevision => $_getIZ(3);
  @$pb.TagNumber(140)
  set groupMemoryRevision($core.int value) => $_setUnsignedInt32(3, value);
  @$pb.TagNumber(140)
  $core.bool hasGroupMemoryRevision() => $_has(3);
  @$pb.TagNumber(140)
  void clearGroupMemoryRevision() => $_clearField(140);
}

class GoalReview extends $pb.GeneratedMessage {
  factory GoalReview({
    $core.String? id,
    $core.String? objective,
    $core.int? groupRevision,
    $core.int? expires,
    $core.Iterable<Source>? sources,
    $core.bool? recall,
    $core.String? memory,
    $core.String? designer,
    $core.bool? designing,
    $0.UiSurface? surface,
    $core.String? error,
    $core.bool? allowConsult,
    InferenceRunLimits? executionLimits,
    GroupMemory? groupMemory,
  }) {
    final result = create();
    if (id != null) result.id = id;
    if (objective != null) result.objective = objective;
    if (groupRevision != null) result.groupRevision = groupRevision;
    if (expires != null) result.expires = expires;
    if (sources != null) result.sources.addAll(sources);
    if (recall != null) result.recall = recall;
    if (memory != null) result.memory = memory;
    if (designer != null) result.designer = designer;
    if (designing != null) result.designing = designing;
    if (surface != null) result.surface = surface;
    if (error != null) result.error = error;
    if (allowConsult != null) result.allowConsult = allowConsult;
    if (executionLimits != null) result.executionLimits = executionLimits;
    if (groupMemory != null) result.groupMemory = groupMemory;
    return result;
  }

  GoalReview._();

  factory GoalReview.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory GoalReview.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GoalReview',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'id')
    ..aOS(2, _omitFieldNames ? '' : 'objective')
    ..aI(3, _omitFieldNames ? '' : 'groupRevision',
        fieldType: $pb.PbFieldType.OU3)
    ..aI(4, _omitFieldNames ? '' : 'expires', fieldType: $pb.PbFieldType.OU3)
    ..pPM<Source>(5, _omitFieldNames ? '' : 'sources',
        subBuilder: Source.create)
    ..aOB(6, _omitFieldNames ? '' : 'recall')
    ..aOS(7, _omitFieldNames ? '' : 'memory')
    ..aOS(8, _omitFieldNames ? '' : 'designer')
    ..aOB(9, _omitFieldNames ? '' : 'designing')
    ..aOM<$0.UiSurface>(10, _omitFieldNames ? '' : 'surface',
        subBuilder: $0.UiSurface.create)
    ..aOS(11, _omitFieldNames ? '' : 'error')
    ..aOB(12, _omitFieldNames ? '' : 'allowConsult')
    ..aOM<InferenceRunLimits>(100, _omitFieldNames ? '' : 'executionLimits',
        subBuilder: InferenceRunLimits.create)
    ..aOM<GroupMemory>(140, _omitFieldNames ? '' : 'groupMemory',
        subBuilder: GroupMemory.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GoalReview clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GoalReview copyWith(void Function(GoalReview) updates) =>
      super.copyWith((message) => updates(message as GoalReview)) as GoalReview;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GoalReview create() => GoalReview._();
  @$core.override
  GoalReview createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static GoalReview getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GoalReview>(create);
  static GoalReview? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get id => $_getSZ(0);
  @$pb.TagNumber(1)
  set id($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasId() => $_has(0);
  @$pb.TagNumber(1)
  void clearId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get objective => $_getSZ(1);
  @$pb.TagNumber(2)
  set objective($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasObjective() => $_has(1);
  @$pb.TagNumber(2)
  void clearObjective() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.int get groupRevision => $_getIZ(2);
  @$pb.TagNumber(3)
  set groupRevision($core.int value) => $_setUnsignedInt32(2, value);
  @$pb.TagNumber(3)
  $core.bool hasGroupRevision() => $_has(2);
  @$pb.TagNumber(3)
  void clearGroupRevision() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.int get expires => $_getIZ(3);
  @$pb.TagNumber(4)
  set expires($core.int value) => $_setUnsignedInt32(3, value);
  @$pb.TagNumber(4)
  $core.bool hasExpires() => $_has(3);
  @$pb.TagNumber(4)
  void clearExpires() => $_clearField(4);

  @$pb.TagNumber(5)
  $pb.PbList<Source> get sources => $_getList(4);

  @$pb.TagNumber(6)
  $core.bool get recall => $_getBF(5);
  @$pb.TagNumber(6)
  set recall($core.bool value) => $_setBool(5, value);
  @$pb.TagNumber(6)
  $core.bool hasRecall() => $_has(5);
  @$pb.TagNumber(6)
  void clearRecall() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.String get memory => $_getSZ(6);
  @$pb.TagNumber(7)
  set memory($core.String value) => $_setString(6, value);
  @$pb.TagNumber(7)
  $core.bool hasMemory() => $_has(6);
  @$pb.TagNumber(7)
  void clearMemory() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.String get designer => $_getSZ(7);
  @$pb.TagNumber(8)
  set designer($core.String value) => $_setString(7, value);
  @$pb.TagNumber(8)
  $core.bool hasDesigner() => $_has(7);
  @$pb.TagNumber(8)
  void clearDesigner() => $_clearField(8);

  @$pb.TagNumber(9)
  $core.bool get designing => $_getBF(8);
  @$pb.TagNumber(9)
  set designing($core.bool value) => $_setBool(8, value);
  @$pb.TagNumber(9)
  $core.bool hasDesigning() => $_has(8);
  @$pb.TagNumber(9)
  void clearDesigning() => $_clearField(9);

  @$pb.TagNumber(10)
  $0.UiSurface get surface => $_getN(9);
  @$pb.TagNumber(10)
  set surface($0.UiSurface value) => $_setField(10, value);
  @$pb.TagNumber(10)
  $core.bool hasSurface() => $_has(9);
  @$pb.TagNumber(10)
  void clearSurface() => $_clearField(10);
  @$pb.TagNumber(10)
  $0.UiSurface ensureSurface() => $_ensure(9);

  @$pb.TagNumber(11)
  $core.String get error => $_getSZ(10);
  @$pb.TagNumber(11)
  set error($core.String value) => $_setString(10, value);
  @$pb.TagNumber(11)
  $core.bool hasError() => $_has(10);
  @$pb.TagNumber(11)
  void clearError() => $_clearField(11);

  @$pb.TagNumber(12)
  $core.bool get allowConsult => $_getBF(11);
  @$pb.TagNumber(12)
  set allowConsult($core.bool value) => $_setBool(11, value);
  @$pb.TagNumber(12)
  $core.bool hasAllowConsult() => $_has(11);
  @$pb.TagNumber(12)
  void clearAllowConsult() => $_clearField(12);

  @$pb.TagNumber(100)
  InferenceRunLimits get executionLimits => $_getN(12);
  @$pb.TagNumber(100)
  set executionLimits(InferenceRunLimits value) => $_setField(100, value);
  @$pb.TagNumber(100)
  $core.bool hasExecutionLimits() => $_has(12);
  @$pb.TagNumber(100)
  void clearExecutionLimits() => $_clearField(100);
  @$pb.TagNumber(100)
  InferenceRunLimits ensureExecutionLimits() => $_ensure(12);

  @$pb.TagNumber(140)
  GroupMemory get groupMemory => $_getN(13);
  @$pb.TagNumber(140)
  set groupMemory(GroupMemory value) => $_setField(140, value);
  @$pb.TagNumber(140)
  $core.bool hasGroupMemory() => $_has(13);
  @$pb.TagNumber(140)
  void clearGroupMemory() => $_clearField(140);
  @$pb.TagNumber(140)
  GroupMemory ensureGroupMemory() => $_ensure(13);
}

class GoalStep extends $pb.GeneratedMessage {
  factory GoalStep({
    $core.String? memberId,
    $core.String? name,
    GoalRole? role,
    $core.String? assignment,
    $core.int? resultSeq,
    $core.Iterable<$core.int>? requires,
    $core.int? pendingSeq,
    $core.int? attempts,
    $core.Iterable<GoalDispatch>? dispatches,
    GoalStepContract? contract,
  }) {
    final result = create();
    if (memberId != null) result.memberId = memberId;
    if (name != null) result.name = name;
    if (role != null) result.role = role;
    if (assignment != null) result.assignment = assignment;
    if (resultSeq != null) result.resultSeq = resultSeq;
    if (requires != null) result.requires.addAll(requires);
    if (pendingSeq != null) result.pendingSeq = pendingSeq;
    if (attempts != null) result.attempts = attempts;
    if (dispatches != null) result.dispatches.addAll(dispatches);
    if (contract != null) result.contract = contract;
    return result;
  }

  GoalStep._();

  factory GoalStep.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory GoalStep.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GoalStep',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'memberId')
    ..aOS(2, _omitFieldNames ? '' : 'name')
    ..aE<GoalRole>(3, _omitFieldNames ? '' : 'role',
        enumValues: GoalRole.values)
    ..aOS(4, _omitFieldNames ? '' : 'assignment')
    ..aI(5, _omitFieldNames ? '' : 'resultSeq', fieldType: $pb.PbFieldType.OU3)
    ..p<$core.int>(6, _omitFieldNames ? '' : 'requires', $pb.PbFieldType.KU3)
    ..aI(7, _omitFieldNames ? '' : 'pendingSeq', fieldType: $pb.PbFieldType.OU3)
    ..aI(8, _omitFieldNames ? '' : 'attempts', fieldType: $pb.PbFieldType.OU3)
    ..pPM<GoalDispatch>(9, _omitFieldNames ? '' : 'dispatches',
        subBuilder: GoalDispatch.create)
    ..aOM<GoalStepContract>(10, _omitFieldNames ? '' : 'contract',
        subBuilder: GoalStepContract.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GoalStep clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GoalStep copyWith(void Function(GoalStep) updates) =>
      super.copyWith((message) => updates(message as GoalStep)) as GoalStep;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GoalStep create() => GoalStep._();
  @$core.override
  GoalStep createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static GoalStep getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<GoalStep>(create);
  static GoalStep? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get memberId => $_getSZ(0);
  @$pb.TagNumber(1)
  set memberId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasMemberId() => $_has(0);
  @$pb.TagNumber(1)
  void clearMemberId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get name => $_getSZ(1);
  @$pb.TagNumber(2)
  set name($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasName() => $_has(1);
  @$pb.TagNumber(2)
  void clearName() => $_clearField(2);

  @$pb.TagNumber(3)
  GoalRole get role => $_getN(2);
  @$pb.TagNumber(3)
  set role(GoalRole value) => $_setField(3, value);
  @$pb.TagNumber(3)
  $core.bool hasRole() => $_has(2);
  @$pb.TagNumber(3)
  void clearRole() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get assignment => $_getSZ(3);
  @$pb.TagNumber(4)
  set assignment($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasAssignment() => $_has(3);
  @$pb.TagNumber(4)
  void clearAssignment() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.int get resultSeq => $_getIZ(4);
  @$pb.TagNumber(5)
  set resultSeq($core.int value) => $_setUnsignedInt32(4, value);
  @$pb.TagNumber(5)
  $core.bool hasResultSeq() => $_has(4);
  @$pb.TagNumber(5)
  void clearResultSeq() => $_clearField(5);

  @$pb.TagNumber(6)
  $pb.PbList<$core.int> get requires => $_getList(5);

  @$pb.TagNumber(7)
  $core.int get pendingSeq => $_getIZ(6);
  @$pb.TagNumber(7)
  set pendingSeq($core.int value) => $_setUnsignedInt32(6, value);
  @$pb.TagNumber(7)
  $core.bool hasPendingSeq() => $_has(6);
  @$pb.TagNumber(7)
  void clearPendingSeq() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.int get attempts => $_getIZ(7);
  @$pb.TagNumber(8)
  set attempts($core.int value) => $_setUnsignedInt32(7, value);
  @$pb.TagNumber(8)
  $core.bool hasAttempts() => $_has(7);
  @$pb.TagNumber(8)
  void clearAttempts() => $_clearField(8);

  @$pb.TagNumber(9)
  $pb.PbList<GoalDispatch> get dispatches => $_getList(8);

  @$pb.TagNumber(10)
  GoalStepContract get contract => $_getN(9);
  @$pb.TagNumber(10)
  set contract(GoalStepContract value) => $_setField(10, value);
  @$pb.TagNumber(10)
  $core.bool hasContract() => $_has(9);
  @$pb.TagNumber(10)
  void clearContract() => $_clearField(10);
  @$pb.TagNumber(10)
  GoalStepContract ensureContract() => $_ensure(9);
}

/// A step may narrow the existing group authorization, never grant another source.
class GoalStepContract extends $pb.GeneratedMessage {
  factory GoalStepContract({
    $core.bool? dependenciesOnly,
    $core.String? completion,
  }) {
    final result = create();
    if (dependenciesOnly != null) result.dependenciesOnly = dependenciesOnly;
    if (completion != null) result.completion = completion;
    return result;
  }

  GoalStepContract._();

  factory GoalStepContract.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory GoalStepContract.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GoalStepContract',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOB(1, _omitFieldNames ? '' : 'dependenciesOnly')
    ..aOS(2, _omitFieldNames ? '' : 'completion')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GoalStepContract clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GoalStepContract copyWith(void Function(GoalStepContract) updates) =>
      super.copyWith((message) => updates(message as GoalStepContract))
          as GoalStepContract;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GoalStepContract create() => GoalStepContract._();
  @$core.override
  GoalStepContract createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static GoalStepContract getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GoalStepContract>(create);
  static GoalStepContract? _defaultInstance;

  @$pb.TagNumber(1)
  $core.bool get dependenciesOnly => $_getBF(0);
  @$pb.TagNumber(1)
  set dependenciesOnly($core.bool value) => $_setBool(0, value);
  @$pb.TagNumber(1)
  $core.bool hasDependenciesOnly() => $_has(0);
  @$pb.TagNumber(1)
  void clearDependenciesOnly() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get completion => $_getSZ(1);
  @$pb.TagNumber(2)
  set completion($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasCompletion() => $_has(1);
  @$pb.TagNumber(2)
  void clearCompletion() => $_clearField(2);
}

class GoalDispatch extends $pb.GeneratedMessage {
  factory GoalDispatch({
    $core.int? sequence,
    $core.String? memberId,
    $core.String? name,
    $core.int? started,
    $core.int? deadline,
    $core.int? finished,
    DispatchState? state,
  }) {
    final result = create();
    if (sequence != null) result.sequence = sequence;
    if (memberId != null) result.memberId = memberId;
    if (name != null) result.name = name;
    if (started != null) result.started = started;
    if (deadline != null) result.deadline = deadline;
    if (finished != null) result.finished = finished;
    if (state != null) result.state = state;
    return result;
  }

  GoalDispatch._();

  factory GoalDispatch.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory GoalDispatch.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GoalDispatch',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aI(1, _omitFieldNames ? '' : 'sequence', fieldType: $pb.PbFieldType.OU3)
    ..aOS(2, _omitFieldNames ? '' : 'memberId')
    ..aOS(3, _omitFieldNames ? '' : 'name')
    ..aI(4, _omitFieldNames ? '' : 'started', fieldType: $pb.PbFieldType.OU3)
    ..aI(5, _omitFieldNames ? '' : 'deadline', fieldType: $pb.PbFieldType.OU3)
    ..aI(6, _omitFieldNames ? '' : 'finished', fieldType: $pb.PbFieldType.OU3)
    ..aE<DispatchState>(7, _omitFieldNames ? '' : 'state',
        enumValues: DispatchState.values)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GoalDispatch clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GoalDispatch copyWith(void Function(GoalDispatch) updates) =>
      super.copyWith((message) => updates(message as GoalDispatch))
          as GoalDispatch;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GoalDispatch create() => GoalDispatch._();
  @$core.override
  GoalDispatch createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static GoalDispatch getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GoalDispatch>(create);
  static GoalDispatch? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get sequence => $_getIZ(0);
  @$pb.TagNumber(1)
  set sequence($core.int value) => $_setUnsignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasSequence() => $_has(0);
  @$pb.TagNumber(1)
  void clearSequence() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get memberId => $_getSZ(1);
  @$pb.TagNumber(2)
  set memberId($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasMemberId() => $_has(1);
  @$pb.TagNumber(2)
  void clearMemberId() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get name => $_getSZ(2);
  @$pb.TagNumber(3)
  set name($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasName() => $_has(2);
  @$pb.TagNumber(3)
  void clearName() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.int get started => $_getIZ(3);
  @$pb.TagNumber(4)
  set started($core.int value) => $_setUnsignedInt32(3, value);
  @$pb.TagNumber(4)
  $core.bool hasStarted() => $_has(3);
  @$pb.TagNumber(4)
  void clearStarted() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.int get deadline => $_getIZ(4);
  @$pb.TagNumber(5)
  set deadline($core.int value) => $_setUnsignedInt32(4, value);
  @$pb.TagNumber(5)
  $core.bool hasDeadline() => $_has(4);
  @$pb.TagNumber(5)
  void clearDeadline() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.int get finished => $_getIZ(5);
  @$pb.TagNumber(6)
  set finished($core.int value) => $_setUnsignedInt32(5, value);
  @$pb.TagNumber(6)
  $core.bool hasFinished() => $_has(5);
  @$pb.TagNumber(6)
  void clearFinished() => $_clearField(6);

  @$pb.TagNumber(7)
  DispatchState get state => $_getN(6);
  @$pb.TagNumber(7)
  set state(DispatchState value) => $_setField(7, value);
  @$pb.TagNumber(7)
  $core.bool hasState() => $_has(6);
  @$pb.TagNumber(7)
  void clearState() => $_clearField(7);
}

class GoalConsultation extends $pb.GeneratedMessage {
  factory GoalConsultation({
    $core.int? asker,
    $core.String? helperId,
    $core.String? question,
    $core.int? questionSeq,
    $core.int? answerSeq,
  }) {
    final result = create();
    if (asker != null) result.asker = asker;
    if (helperId != null) result.helperId = helperId;
    if (question != null) result.question = question;
    if (questionSeq != null) result.questionSeq = questionSeq;
    if (answerSeq != null) result.answerSeq = answerSeq;
    return result;
  }

  GoalConsultation._();

  factory GoalConsultation.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory GoalConsultation.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GoalConsultation',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aI(1, _omitFieldNames ? '' : 'asker', fieldType: $pb.PbFieldType.OU3)
    ..aOS(2, _omitFieldNames ? '' : 'helperId')
    ..aOS(3, _omitFieldNames ? '' : 'question')
    ..aI(4, _omitFieldNames ? '' : 'questionSeq',
        fieldType: $pb.PbFieldType.OU3)
    ..aI(5, _omitFieldNames ? '' : 'answerSeq', fieldType: $pb.PbFieldType.OU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GoalConsultation clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GoalConsultation copyWith(void Function(GoalConsultation) updates) =>
      super.copyWith((message) => updates(message as GoalConsultation))
          as GoalConsultation;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GoalConsultation create() => GoalConsultation._();
  @$core.override
  GoalConsultation createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static GoalConsultation getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GoalConsultation>(create);
  static GoalConsultation? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get asker => $_getIZ(0);
  @$pb.TagNumber(1)
  set asker($core.int value) => $_setUnsignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasAsker() => $_has(0);
  @$pb.TagNumber(1)
  void clearAsker() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get helperId => $_getSZ(1);
  @$pb.TagNumber(2)
  set helperId($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasHelperId() => $_has(1);
  @$pb.TagNumber(2)
  void clearHelperId() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get question => $_getSZ(2);
  @$pb.TagNumber(3)
  set question($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasQuestion() => $_has(2);
  @$pb.TagNumber(3)
  void clearQuestion() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.int get questionSeq => $_getIZ(3);
  @$pb.TagNumber(4)
  set questionSeq($core.int value) => $_setUnsignedInt32(3, value);
  @$pb.TagNumber(4)
  $core.bool hasQuestionSeq() => $_has(3);
  @$pb.TagNumber(4)
  void clearQuestionSeq() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.int get answerSeq => $_getIZ(4);
  @$pb.TagNumber(5)
  set answerSeq($core.int value) => $_setUnsignedInt32(4, value);
  @$pb.TagNumber(5)
  $core.bool hasAnswerSeq() => $_has(4);
  @$pb.TagNumber(5)
  void clearAnswerSeq() => $_clearField(5);
}

class GoalAdjustment extends $pb.GeneratedMessage {
  factory GoalAdjustment({
    $core.int? generation,
    $core.bool? resume,
    $core.bool? confirmCost,
    $core.int? step,
    $core.String? target,
    $core.String? assignment,
    GoalStepContract? contract,
    InferenceRunLimits? executionLimits,
    $core.bool? confirmLimits,
  }) {
    final result = create();
    if (generation != null) result.generation = generation;
    if (resume != null) result.resume = resume;
    if (confirmCost != null) result.confirmCost = confirmCost;
    if (step != null) result.step = step;
    if (target != null) result.target = target;
    if (assignment != null) result.assignment = assignment;
    if (contract != null) result.contract = contract;
    if (executionLimits != null) result.executionLimits = executionLimits;
    if (confirmLimits != null) result.confirmLimits = confirmLimits;
    return result;
  }

  GoalAdjustment._();

  factory GoalAdjustment.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory GoalAdjustment.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GoalAdjustment',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aI(1, _omitFieldNames ? '' : 'generation', fieldType: $pb.PbFieldType.OU3)
    ..aOB(2, _omitFieldNames ? '' : 'resume')
    ..aOB(3, _omitFieldNames ? '' : 'confirmCost')
    ..aI(4, _omitFieldNames ? '' : 'step', fieldType: $pb.PbFieldType.OU3)
    ..aOS(5, _omitFieldNames ? '' : 'target')
    ..aOS(6, _omitFieldNames ? '' : 'assignment')
    ..aOM<GoalStepContract>(7, _omitFieldNames ? '' : 'contract',
        subBuilder: GoalStepContract.create)
    ..aOM<InferenceRunLimits>(100, _omitFieldNames ? '' : 'executionLimits',
        subBuilder: InferenceRunLimits.create)
    ..aOB(101, _omitFieldNames ? '' : 'confirmLimits')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GoalAdjustment clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GoalAdjustment copyWith(void Function(GoalAdjustment) updates) =>
      super.copyWith((message) => updates(message as GoalAdjustment))
          as GoalAdjustment;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GoalAdjustment create() => GoalAdjustment._();
  @$core.override
  GoalAdjustment createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static GoalAdjustment getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GoalAdjustment>(create);
  static GoalAdjustment? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get generation => $_getIZ(0);
  @$pb.TagNumber(1)
  set generation($core.int value) => $_setUnsignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasGeneration() => $_has(0);
  @$pb.TagNumber(1)
  void clearGeneration() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.bool get resume => $_getBF(1);
  @$pb.TagNumber(2)
  set resume($core.bool value) => $_setBool(1, value);
  @$pb.TagNumber(2)
  $core.bool hasResume() => $_has(1);
  @$pb.TagNumber(2)
  void clearResume() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.bool get confirmCost => $_getBF(2);
  @$pb.TagNumber(3)
  set confirmCost($core.bool value) => $_setBool(2, value);
  @$pb.TagNumber(3)
  $core.bool hasConfirmCost() => $_has(2);
  @$pb.TagNumber(3)
  void clearConfirmCost() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.int get step => $_getIZ(3);
  @$pb.TagNumber(4)
  set step($core.int value) => $_setUnsignedInt32(3, value);
  @$pb.TagNumber(4)
  $core.bool hasStep() => $_has(3);
  @$pb.TagNumber(4)
  void clearStep() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get target => $_getSZ(4);
  @$pb.TagNumber(5)
  set target($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasTarget() => $_has(4);
  @$pb.TagNumber(5)
  void clearTarget() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get assignment => $_getSZ(5);
  @$pb.TagNumber(6)
  set assignment($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasAssignment() => $_has(5);
  @$pb.TagNumber(6)
  void clearAssignment() => $_clearField(6);

  @$pb.TagNumber(7)
  GoalStepContract get contract => $_getN(6);
  @$pb.TagNumber(7)
  set contract(GoalStepContract value) => $_setField(7, value);
  @$pb.TagNumber(7)
  $core.bool hasContract() => $_has(6);
  @$pb.TagNumber(7)
  void clearContract() => $_clearField(7);
  @$pb.TagNumber(7)
  GoalStepContract ensureContract() => $_ensure(6);

  @$pb.TagNumber(100)
  InferenceRunLimits get executionLimits => $_getN(7);
  @$pb.TagNumber(100)
  set executionLimits(InferenceRunLimits value) => $_setField(100, value);
  @$pb.TagNumber(100)
  $core.bool hasExecutionLimits() => $_has(7);
  @$pb.TagNumber(100)
  void clearExecutionLimits() => $_clearField(100);
  @$pb.TagNumber(100)
  InferenceRunLimits ensureExecutionLimits() => $_ensure(7);

  @$pb.TagNumber(101)
  $core.bool get confirmLimits => $_getBF(8);
  @$pb.TagNumber(101)
  set confirmLimits($core.bool value) => $_setBool(8, value);
  @$pb.TagNumber(101)
  $core.bool hasConfirmLimits() => $_has(8);
  @$pb.TagNumber(101)
  void clearConfirmLimits() => $_clearField(101);
}

class GoalEdition extends $pb.GeneratedMessage {
  factory GoalEdition({
    $core.int? resultSeq,
    $core.String? request,
    $core.String? body,
  }) {
    final result = create();
    if (resultSeq != null) result.resultSeq = resultSeq;
    if (request != null) result.request = request;
    if (body != null) result.body = body;
    return result;
  }

  GoalEdition._();

  factory GoalEdition.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory GoalEdition.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GoalEdition',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aI(1, _omitFieldNames ? '' : 'resultSeq', fieldType: $pb.PbFieldType.OU3)
    ..aOS(2, _omitFieldNames ? '' : 'request')
    ..aOS(3, _omitFieldNames ? '' : 'body')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GoalEdition clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GoalEdition copyWith(void Function(GoalEdition) updates) =>
      super.copyWith((message) => updates(message as GoalEdition))
          as GoalEdition;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GoalEdition create() => GoalEdition._();
  @$core.override
  GoalEdition createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static GoalEdition getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GoalEdition>(create);
  static GoalEdition? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get resultSeq => $_getIZ(0);
  @$pb.TagNumber(1)
  set resultSeq($core.int value) => $_setUnsignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasResultSeq() => $_has(0);
  @$pb.TagNumber(1)
  void clearResultSeq() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get request => $_getSZ(1);
  @$pb.TagNumber(2)
  set request($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasRequest() => $_has(1);
  @$pb.TagNumber(2)
  void clearRequest() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get body => $_getSZ(2);
  @$pb.TagNumber(3)
  set body($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasBody() => $_has(2);
  @$pb.TagNumber(3)
  void clearBody() => $_clearField(3);
}

class ChatGoal extends $pb.GeneratedMessage {
  factory ChatGoal({
    $core.String? id,
    $core.String? objective,
    GoalState? state,
    $core.Iterable<GoalStep>? steps,
    $core.int? current,
    $core.String? error,
    $core.int? started,
    $core.int? deadline,
    $core.int? groupRevision,
    $core.Iterable<GoalEdition>? editions,
    $core.bool? accepted,
    $core.String? revisionRequest,
    $core.bool? allowConsult,
    GoalConsultation? consultation,
    $core.bool? paused,
    $core.int? generation,
    $core.int? resumes,
    $core.int? objectiveSeq,
    InferenceRunLimits? executionLimits,
    $core.int? preparationCalls,
  }) {
    final result = create();
    if (id != null) result.id = id;
    if (objective != null) result.objective = objective;
    if (state != null) result.state = state;
    if (steps != null) result.steps.addAll(steps);
    if (current != null) result.current = current;
    if (error != null) result.error = error;
    if (started != null) result.started = started;
    if (deadline != null) result.deadline = deadline;
    if (groupRevision != null) result.groupRevision = groupRevision;
    if (editions != null) result.editions.addAll(editions);
    if (accepted != null) result.accepted = accepted;
    if (revisionRequest != null) result.revisionRequest = revisionRequest;
    if (allowConsult != null) result.allowConsult = allowConsult;
    if (consultation != null) result.consultation = consultation;
    if (paused != null) result.paused = paused;
    if (generation != null) result.generation = generation;
    if (resumes != null) result.resumes = resumes;
    if (objectiveSeq != null) result.objectiveSeq = objectiveSeq;
    if (executionLimits != null) result.executionLimits = executionLimits;
    if (preparationCalls != null) result.preparationCalls = preparationCalls;
    return result;
  }

  ChatGoal._();

  factory ChatGoal.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ChatGoal.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ChatGoal',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'id')
    ..aOS(2, _omitFieldNames ? '' : 'objective')
    ..aE<GoalState>(3, _omitFieldNames ? '' : 'state',
        enumValues: GoalState.values)
    ..pPM<GoalStep>(4, _omitFieldNames ? '' : 'steps',
        subBuilder: GoalStep.create)
    ..aI(5, _omitFieldNames ? '' : 'current', fieldType: $pb.PbFieldType.OU3)
    ..aOS(6, _omitFieldNames ? '' : 'error')
    ..aI(7, _omitFieldNames ? '' : 'started', fieldType: $pb.PbFieldType.OU3)
    ..aI(8, _omitFieldNames ? '' : 'deadline', fieldType: $pb.PbFieldType.OU3)
    ..aI(9, _omitFieldNames ? '' : 'groupRevision',
        fieldType: $pb.PbFieldType.OU3)
    ..pPM<GoalEdition>(10, _omitFieldNames ? '' : 'editions',
        subBuilder: GoalEdition.create)
    ..aOB(11, _omitFieldNames ? '' : 'accepted')
    ..aOS(12, _omitFieldNames ? '' : 'revisionRequest')
    ..aOB(13, _omitFieldNames ? '' : 'allowConsult')
    ..aOM<GoalConsultation>(14, _omitFieldNames ? '' : 'consultation',
        subBuilder: GoalConsultation.create)
    ..aOB(15, _omitFieldNames ? '' : 'paused')
    ..aI(16, _omitFieldNames ? '' : 'generation',
        fieldType: $pb.PbFieldType.OU3)
    ..aI(17, _omitFieldNames ? '' : 'resumes', fieldType: $pb.PbFieldType.OU3)
    ..aI(18, _omitFieldNames ? '' : 'objectiveSeq',
        fieldType: $pb.PbFieldType.OU3)
    ..aOM<InferenceRunLimits>(100, _omitFieldNames ? '' : 'executionLimits',
        subBuilder: InferenceRunLimits.create)
    ..aI(101, _omitFieldNames ? '' : 'preparationCalls',
        fieldType: $pb.PbFieldType.OU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ChatGoal clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ChatGoal copyWith(void Function(ChatGoal) updates) =>
      super.copyWith((message) => updates(message as ChatGoal)) as ChatGoal;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ChatGoal create() => ChatGoal._();
  @$core.override
  ChatGoal createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ChatGoal getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ChatGoal>(create);
  static ChatGoal? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get id => $_getSZ(0);
  @$pb.TagNumber(1)
  set id($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasId() => $_has(0);
  @$pb.TagNumber(1)
  void clearId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get objective => $_getSZ(1);
  @$pb.TagNumber(2)
  set objective($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasObjective() => $_has(1);
  @$pb.TagNumber(2)
  void clearObjective() => $_clearField(2);

  @$pb.TagNumber(3)
  GoalState get state => $_getN(2);
  @$pb.TagNumber(3)
  set state(GoalState value) => $_setField(3, value);
  @$pb.TagNumber(3)
  $core.bool hasState() => $_has(2);
  @$pb.TagNumber(3)
  void clearState() => $_clearField(3);

  @$pb.TagNumber(4)
  $pb.PbList<GoalStep> get steps => $_getList(3);

  @$pb.TagNumber(5)
  $core.int get current => $_getIZ(4);
  @$pb.TagNumber(5)
  set current($core.int value) => $_setUnsignedInt32(4, value);
  @$pb.TagNumber(5)
  $core.bool hasCurrent() => $_has(4);
  @$pb.TagNumber(5)
  void clearCurrent() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get error => $_getSZ(5);
  @$pb.TagNumber(6)
  set error($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasError() => $_has(5);
  @$pb.TagNumber(6)
  void clearError() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.int get started => $_getIZ(6);
  @$pb.TagNumber(7)
  set started($core.int value) => $_setUnsignedInt32(6, value);
  @$pb.TagNumber(7)
  $core.bool hasStarted() => $_has(6);
  @$pb.TagNumber(7)
  void clearStarted() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.int get deadline => $_getIZ(7);
  @$pb.TagNumber(8)
  set deadline($core.int value) => $_setUnsignedInt32(7, value);
  @$pb.TagNumber(8)
  $core.bool hasDeadline() => $_has(7);
  @$pb.TagNumber(8)
  void clearDeadline() => $_clearField(8);

  @$pb.TagNumber(9)
  $core.int get groupRevision => $_getIZ(8);
  @$pb.TagNumber(9)
  set groupRevision($core.int value) => $_setUnsignedInt32(8, value);
  @$pb.TagNumber(9)
  $core.bool hasGroupRevision() => $_has(8);
  @$pb.TagNumber(9)
  void clearGroupRevision() => $_clearField(9);

  @$pb.TagNumber(10)
  $pb.PbList<GoalEdition> get editions => $_getList(9);

  @$pb.TagNumber(11)
  $core.bool get accepted => $_getBF(10);
  @$pb.TagNumber(11)
  set accepted($core.bool value) => $_setBool(10, value);
  @$pb.TagNumber(11)
  $core.bool hasAccepted() => $_has(10);
  @$pb.TagNumber(11)
  void clearAccepted() => $_clearField(11);

  @$pb.TagNumber(12)
  $core.String get revisionRequest => $_getSZ(11);
  @$pb.TagNumber(12)
  set revisionRequest($core.String value) => $_setString(11, value);
  @$pb.TagNumber(12)
  $core.bool hasRevisionRequest() => $_has(11);
  @$pb.TagNumber(12)
  void clearRevisionRequest() => $_clearField(12);

  @$pb.TagNumber(13)
  $core.bool get allowConsult => $_getBF(12);
  @$pb.TagNumber(13)
  set allowConsult($core.bool value) => $_setBool(12, value);
  @$pb.TagNumber(13)
  $core.bool hasAllowConsult() => $_has(12);
  @$pb.TagNumber(13)
  void clearAllowConsult() => $_clearField(13);

  @$pb.TagNumber(14)
  GoalConsultation get consultation => $_getN(13);
  @$pb.TagNumber(14)
  set consultation(GoalConsultation value) => $_setField(14, value);
  @$pb.TagNumber(14)
  $core.bool hasConsultation() => $_has(13);
  @$pb.TagNumber(14)
  void clearConsultation() => $_clearField(14);
  @$pb.TagNumber(14)
  GoalConsultation ensureConsultation() => $_ensure(13);

  @$pb.TagNumber(15)
  $core.bool get paused => $_getBF(14);
  @$pb.TagNumber(15)
  set paused($core.bool value) => $_setBool(14, value);
  @$pb.TagNumber(15)
  $core.bool hasPaused() => $_has(14);
  @$pb.TagNumber(15)
  void clearPaused() => $_clearField(15);

  @$pb.TagNumber(16)
  $core.int get generation => $_getIZ(15);
  @$pb.TagNumber(16)
  set generation($core.int value) => $_setUnsignedInt32(15, value);
  @$pb.TagNumber(16)
  $core.bool hasGeneration() => $_has(15);
  @$pb.TagNumber(16)
  void clearGeneration() => $_clearField(16);

  @$pb.TagNumber(17)
  $core.int get resumes => $_getIZ(16);
  @$pb.TagNumber(17)
  set resumes($core.int value) => $_setUnsignedInt32(16, value);
  @$pb.TagNumber(17)
  $core.bool hasResumes() => $_has(16);
  @$pb.TagNumber(17)
  void clearResumes() => $_clearField(17);

  @$pb.TagNumber(18)
  $core.int get objectiveSeq => $_getIZ(17);
  @$pb.TagNumber(18)
  set objectiveSeq($core.int value) => $_setUnsignedInt32(17, value);
  @$pb.TagNumber(18)
  $core.bool hasObjectiveSeq() => $_has(17);
  @$pb.TagNumber(18)
  void clearObjectiveSeq() => $_clearField(18);

  @$pb.TagNumber(100)
  InferenceRunLimits get executionLimits => $_getN(18);
  @$pb.TagNumber(100)
  set executionLimits(InferenceRunLimits value) => $_setField(100, value);
  @$pb.TagNumber(100)
  $core.bool hasExecutionLimits() => $_has(18);
  @$pb.TagNumber(100)
  void clearExecutionLimits() => $_clearField(100);
  @$pb.TagNumber(100)
  InferenceRunLimits ensureExecutionLimits() => $_ensure(18);

  @$pb.TagNumber(101)
  $core.int get preparationCalls => $_getIZ(19);
  @$pb.TagNumber(101)
  set preparationCalls($core.int value) => $_setUnsignedInt32(19, value);
  @$pb.TagNumber(101)
  $core.bool hasPreparationCalls() => $_has(19);
  @$pb.TagNumber(101)
  void clearPreparationCalls() => $_clearField(101);
}

/// Discovery only. A directory row grants no paired-host or file privileges.
/// IDs are stable across display name edits. The authenticated Host joins
/// device rows to public chat profiles; prompts and keys stay on their owner.
class AccountDirectory extends $pb.GeneratedMessage {
  factory AccountDirectory({
    $core.String? localDeviceId,
    $core.Iterable<AccountDevice>? devices,
    $core.bool? ready,
    $core.bool? syncPaused,
  }) {
    final result = create();
    if (localDeviceId != null) result.localDeviceId = localDeviceId;
    if (devices != null) result.devices.addAll(devices);
    if (ready != null) result.ready = ready;
    if (syncPaused != null) result.syncPaused = syncPaused;
    return result;
  }

  AccountDirectory._();

  factory AccountDirectory.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory AccountDirectory.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'AccountDirectory',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'localDeviceId')
    ..pPM<AccountDevice>(2, _omitFieldNames ? '' : 'devices',
        subBuilder: AccountDevice.create)
    ..aOB(3, _omitFieldNames ? '' : 'ready')
    ..aOB(4, _omitFieldNames ? '' : 'syncPaused')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  AccountDirectory clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  AccountDirectory copyWith(void Function(AccountDirectory) updates) =>
      super.copyWith((message) => updates(message as AccountDirectory))
          as AccountDirectory;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static AccountDirectory create() => AccountDirectory._();
  @$core.override
  AccountDirectory createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static AccountDirectory getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<AccountDirectory>(create);
  static AccountDirectory? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get localDeviceId => $_getSZ(0);
  @$pb.TagNumber(1)
  set localDeviceId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasLocalDeviceId() => $_has(0);
  @$pb.TagNumber(1)
  void clearLocalDeviceId() => $_clearField(1);

  @$pb.TagNumber(2)
  $pb.PbList<AccountDevice> get devices => $_getList(1);

  @$pb.TagNumber(3)
  $core.bool get ready => $_getBF(2);
  @$pb.TagNumber(3)
  set ready($core.bool value) => $_setBool(2, value);
  @$pb.TagNumber(3)
  $core.bool hasReady() => $_has(2);
  @$pb.TagNumber(3)
  void clearReady() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.bool get syncPaused => $_getBF(3);
  @$pb.TagNumber(4)
  set syncPaused($core.bool value) => $_setBool(3, value);
  @$pb.TagNumber(4)
  $core.bool hasSyncPaused() => $_has(3);
  @$pb.TagNumber(4)
  void clearSyncPaused() => $_clearField(4);
}

class AccountDevice extends $pb.GeneratedMessage {
  factory AccountDevice({
    $core.String? id,
    $core.String? hostId,
    $core.String? name,
    $core.String? platform,
    $core.bool? online,
    $core.Iterable<AccountAgent>? agents,
    $core.int? lastSeenAt,
    DeviceActivity? activity,
  }) {
    final result = create();
    if (id != null) result.id = id;
    if (hostId != null) result.hostId = hostId;
    if (name != null) result.name = name;
    if (platform != null) result.platform = platform;
    if (online != null) result.online = online;
    if (agents != null) result.agents.addAll(agents);
    if (lastSeenAt != null) result.lastSeenAt = lastSeenAt;
    if (activity != null) result.activity = activity;
    return result;
  }

  AccountDevice._();

  factory AccountDevice.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory AccountDevice.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'AccountDevice',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'id')
    ..aOS(2, _omitFieldNames ? '' : 'hostId')
    ..aOS(3, _omitFieldNames ? '' : 'name')
    ..aOS(4, _omitFieldNames ? '' : 'platform')
    ..aOB(5, _omitFieldNames ? '' : 'online')
    ..pPM<AccountAgent>(6, _omitFieldNames ? '' : 'agents',
        subBuilder: AccountAgent.create)
    ..aI(7, _omitFieldNames ? '' : 'lastSeenAt', fieldType: $pb.PbFieldType.OU3)
    ..aE<DeviceActivity>(8, _omitFieldNames ? '' : 'activity',
        enumValues: DeviceActivity.values)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  AccountDevice clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  AccountDevice copyWith(void Function(AccountDevice) updates) =>
      super.copyWith((message) => updates(message as AccountDevice))
          as AccountDevice;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static AccountDevice create() => AccountDevice._();
  @$core.override
  AccountDevice createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static AccountDevice getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<AccountDevice>(create);
  static AccountDevice? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get id => $_getSZ(0);
  @$pb.TagNumber(1)
  set id($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasId() => $_has(0);
  @$pb.TagNumber(1)
  void clearId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get hostId => $_getSZ(1);
  @$pb.TagNumber(2)
  set hostId($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasHostId() => $_has(1);
  @$pb.TagNumber(2)
  void clearHostId() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get name => $_getSZ(2);
  @$pb.TagNumber(3)
  set name($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasName() => $_has(2);
  @$pb.TagNumber(3)
  void clearName() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get platform => $_getSZ(3);
  @$pb.TagNumber(4)
  set platform($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasPlatform() => $_has(3);
  @$pb.TagNumber(4)
  void clearPlatform() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.bool get online => $_getBF(4);
  @$pb.TagNumber(5)
  set online($core.bool value) => $_setBool(4, value);
  @$pb.TagNumber(5)
  $core.bool hasOnline() => $_has(4);
  @$pb.TagNumber(5)
  void clearOnline() => $_clearField(5);

  @$pb.TagNumber(6)
  $pb.PbList<AccountAgent> get agents => $_getList(5);

  @$pb.TagNumber(7)
  $core.int get lastSeenAt => $_getIZ(6);
  @$pb.TagNumber(7)
  set lastSeenAt($core.int value) => $_setUnsignedInt32(6, value);
  @$pb.TagNumber(7)
  $core.bool hasLastSeenAt() => $_has(6);
  @$pb.TagNumber(7)
  void clearLastSeenAt() => $_clearField(7);

  @$pb.TagNumber(8)
  DeviceActivity get activity => $_getN(7);
  @$pb.TagNumber(8)
  set activity(DeviceActivity value) => $_setField(8, value);
  @$pb.TagNumber(8)
  $core.bool hasActivity() => $_has(7);
  @$pb.TagNumber(8)
  void clearActivity() => $_clearField(8);
}

class AccountAgent extends $pb.GeneratedMessage {
  factory AccountAgent({
    $core.String? id,
    $core.String? deviceId,
    $core.String? name,
    $core.int? avatar,
  }) {
    final result = create();
    if (id != null) result.id = id;
    if (deviceId != null) result.deviceId = deviceId;
    if (name != null) result.name = name;
    if (avatar != null) result.avatar = avatar;
    return result;
  }

  AccountAgent._();

  factory AccountAgent.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory AccountAgent.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'AccountAgent',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'id')
    ..aOS(2, _omitFieldNames ? '' : 'deviceId')
    ..aOS(3, _omitFieldNames ? '' : 'name')
    ..aI(4, _omitFieldNames ? '' : 'avatar', fieldType: $pb.PbFieldType.OU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  AccountAgent clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  AccountAgent copyWith(void Function(AccountAgent) updates) =>
      super.copyWith((message) => updates(message as AccountAgent))
          as AccountAgent;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static AccountAgent create() => AccountAgent._();
  @$core.override
  AccountAgent createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static AccountAgent getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<AccountAgent>(create);
  static AccountAgent? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get id => $_getSZ(0);
  @$pb.TagNumber(1)
  set id($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasId() => $_has(0);
  @$pb.TagNumber(1)
  void clearId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get deviceId => $_getSZ(1);
  @$pb.TagNumber(2)
  set deviceId($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasDeviceId() => $_has(1);
  @$pb.TagNumber(2)
  void clearDeviceId() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get name => $_getSZ(2);
  @$pb.TagNumber(3)
  set name($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasName() => $_has(2);
  @$pb.TagNumber(3)
  void clearName() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.int get avatar => $_getIZ(3);
  @$pb.TagNumber(4)
  set avatar($core.int value) => $_setUnsignedInt32(3, value);
  @$pb.TagNumber(4)
  $core.bool hasAvatar() => $_has(3);
  @$pb.TagNumber(4)
  void clearAvatar() => $_clearField(4);
}

class LinkFrame extends $pb.GeneratedMessage {
  factory LinkFrame({
    LinkAction? action,
    $core.String? owner,
    $core.String? lease,
    $core.List<$core.int>? block,
    $core.int? offset,
    $core.bool? more,
    $core.String? deliveryId,
  }) {
    final result = create();
    if (action != null) result.action = action;
    if (owner != null) result.owner = owner;
    if (lease != null) result.lease = lease;
    if (block != null) result.block = block;
    if (offset != null) result.offset = offset;
    if (more != null) result.more = more;
    if (deliveryId != null) result.deliveryId = deliveryId;
    return result;
  }

  LinkFrame._();

  factory LinkFrame.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory LinkFrame.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'LinkFrame',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aE<LinkAction>(1, _omitFieldNames ? '' : 'action',
        enumValues: LinkAction.values)
    ..aOS(2, _omitFieldNames ? '' : 'owner')
    ..aOS(3, _omitFieldNames ? '' : 'lease')
    ..a<$core.List<$core.int>>(
        4, _omitFieldNames ? '' : 'block', $pb.PbFieldType.OY)
    ..aI(5, _omitFieldNames ? '' : 'offset', fieldType: $pb.PbFieldType.OU3)
    ..aOB(6, _omitFieldNames ? '' : 'more')
    ..aOS(7, _omitFieldNames ? '' : 'deliveryId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  LinkFrame clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  LinkFrame copyWith(void Function(LinkFrame) updates) =>
      super.copyWith((message) => updates(message as LinkFrame)) as LinkFrame;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static LinkFrame create() => LinkFrame._();
  @$core.override
  LinkFrame createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static LinkFrame getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<LinkFrame>(create);
  static LinkFrame? _defaultInstance;

  @$pb.TagNumber(1)
  LinkAction get action => $_getN(0);
  @$pb.TagNumber(1)
  set action(LinkAction value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasAction() => $_has(0);
  @$pb.TagNumber(1)
  void clearAction() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get owner => $_getSZ(1);
  @$pb.TagNumber(2)
  set owner($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasOwner() => $_has(1);
  @$pb.TagNumber(2)
  void clearOwner() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get lease => $_getSZ(2);
  @$pb.TagNumber(3)
  set lease($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasLease() => $_has(2);
  @$pb.TagNumber(3)
  void clearLease() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.List<$core.int> get block => $_getN(3);
  @$pb.TagNumber(4)
  set block($core.List<$core.int> value) => $_setBytes(3, value);
  @$pb.TagNumber(4)
  $core.bool hasBlock() => $_has(3);
  @$pb.TagNumber(4)
  void clearBlock() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.int get offset => $_getIZ(4);
  @$pb.TagNumber(5)
  set offset($core.int value) => $_setUnsignedInt32(4, value);
  @$pb.TagNumber(5)
  $core.bool hasOffset() => $_has(4);
  @$pb.TagNumber(5)
  void clearOffset() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.bool get more => $_getBF(5);
  @$pb.TagNumber(6)
  set more($core.bool value) => $_setBool(5, value);
  @$pb.TagNumber(6)
  $core.bool hasMore() => $_has(5);
  @$pb.TagNumber(6)
  void clearMore() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.String get deliveryId => $_getSZ(6);
  @$pb.TagNumber(7)
  set deliveryId($core.String value) => $_setString(6, value);
  @$pb.TagNumber(7)
  $core.bool hasDeliveryId() => $_has(6);
  @$pb.TagNumber(7)
  void clearDeliveryId() => $_clearField(7);
}

class LinkState extends $pb.GeneratedMessage {
  factory LinkState({
    $core.String? lease,
    $core.String? fingerprint,
    $core.String? publicKey,
    $core.String? localDeviceId,
    $core.String? cursor,
    $core.Iterable<LinkDelivery>? outgoing,
    $core.bool? refreshDirectory,
    $core.String? liveTopic,
    DeviceProfile? renamedDevice,
    $core.String? irohEndpointId,
    $core.String? irohBindingSig,
    $core.int? irohKeyVersion,
    $core.bool? irohActivity,
    AccountDevice? nearbyPeer,
    $core.bool? nearbyVerified,
  }) {
    final result = create();
    if (lease != null) result.lease = lease;
    if (fingerprint != null) result.fingerprint = fingerprint;
    if (publicKey != null) result.publicKey = publicKey;
    if (localDeviceId != null) result.localDeviceId = localDeviceId;
    if (cursor != null) result.cursor = cursor;
    if (outgoing != null) result.outgoing.addAll(outgoing);
    if (refreshDirectory != null) result.refreshDirectory = refreshDirectory;
    if (liveTopic != null) result.liveTopic = liveTopic;
    if (renamedDevice != null) result.renamedDevice = renamedDevice;
    if (irohEndpointId != null) result.irohEndpointId = irohEndpointId;
    if (irohBindingSig != null) result.irohBindingSig = irohBindingSig;
    if (irohKeyVersion != null) result.irohKeyVersion = irohKeyVersion;
    if (irohActivity != null) result.irohActivity = irohActivity;
    if (nearbyPeer != null) result.nearbyPeer = nearbyPeer;
    if (nearbyVerified != null) result.nearbyVerified = nearbyVerified;
    return result;
  }

  LinkState._();

  factory LinkState.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory LinkState.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'LinkState',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'lease')
    ..aOS(2, _omitFieldNames ? '' : 'fingerprint')
    ..aOS(3, _omitFieldNames ? '' : 'publicKey')
    ..aOS(4, _omitFieldNames ? '' : 'localDeviceId')
    ..aOS(5, _omitFieldNames ? '' : 'cursor')
    ..pPM<LinkDelivery>(6, _omitFieldNames ? '' : 'outgoing',
        subBuilder: LinkDelivery.create)
    ..aOB(7, _omitFieldNames ? '' : 'refreshDirectory')
    ..aOS(8, _omitFieldNames ? '' : 'liveTopic')
    ..aOM<DeviceProfile>(9, _omitFieldNames ? '' : 'renamedDevice',
        subBuilder: DeviceProfile.create)
    ..aOS(10, _omitFieldNames ? '' : 'irohEndpointId')
    ..aOS(11, _omitFieldNames ? '' : 'irohBindingSig')
    ..aI(12, _omitFieldNames ? '' : 'irohKeyVersion',
        fieldType: $pb.PbFieldType.OU3)
    ..aOB(13, _omitFieldNames ? '' : 'irohActivity')
    ..aOM<AccountDevice>(160, _omitFieldNames ? '' : 'nearbyPeer',
        subBuilder: AccountDevice.create)
    ..aOB(161, _omitFieldNames ? '' : 'nearbyVerified')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  LinkState clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  LinkState copyWith(void Function(LinkState) updates) =>
      super.copyWith((message) => updates(message as LinkState)) as LinkState;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static LinkState create() => LinkState._();
  @$core.override
  LinkState createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static LinkState getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<LinkState>(create);
  static LinkState? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get lease => $_getSZ(0);
  @$pb.TagNumber(1)
  set lease($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasLease() => $_has(0);
  @$pb.TagNumber(1)
  void clearLease() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get fingerprint => $_getSZ(1);
  @$pb.TagNumber(2)
  set fingerprint($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasFingerprint() => $_has(1);
  @$pb.TagNumber(2)
  void clearFingerprint() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get publicKey => $_getSZ(2);
  @$pb.TagNumber(3)
  set publicKey($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasPublicKey() => $_has(2);
  @$pb.TagNumber(3)
  void clearPublicKey() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get localDeviceId => $_getSZ(3);
  @$pb.TagNumber(4)
  set localDeviceId($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasLocalDeviceId() => $_has(3);
  @$pb.TagNumber(4)
  void clearLocalDeviceId() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get cursor => $_getSZ(4);
  @$pb.TagNumber(5)
  set cursor($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasCursor() => $_has(4);
  @$pb.TagNumber(5)
  void clearCursor() => $_clearField(5);

  @$pb.TagNumber(6)
  $pb.PbList<LinkDelivery> get outgoing => $_getList(5);

  @$pb.TagNumber(7)
  $core.bool get refreshDirectory => $_getBF(6);
  @$pb.TagNumber(7)
  set refreshDirectory($core.bool value) => $_setBool(6, value);
  @$pb.TagNumber(7)
  $core.bool hasRefreshDirectory() => $_has(6);
  @$pb.TagNumber(7)
  void clearRefreshDirectory() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.String get liveTopic => $_getSZ(7);
  @$pb.TagNumber(8)
  set liveTopic($core.String value) => $_setString(7, value);
  @$pb.TagNumber(8)
  $core.bool hasLiveTopic() => $_has(7);
  @$pb.TagNumber(8)
  void clearLiveTopic() => $_clearField(8);

  @$pb.TagNumber(9)
  DeviceProfile get renamedDevice => $_getN(8);
  @$pb.TagNumber(9)
  set renamedDevice(DeviceProfile value) => $_setField(9, value);
  @$pb.TagNumber(9)
  $core.bool hasRenamedDevice() => $_has(8);
  @$pb.TagNumber(9)
  void clearRenamedDevice() => $_clearField(9);
  @$pb.TagNumber(9)
  DeviceProfile ensureRenamedDevice() => $_ensure(8);

  /// OPEN advertises the public endpoint. DIRECTORY may return a binding to
  /// publish for the server-assigned device ID. Never send private key bytes.
  @$pb.TagNumber(10)
  $core.String get irohEndpointId => $_getSZ(9);
  @$pb.TagNumber(10)
  set irohEndpointId($core.String value) => $_setString(9, value);
  @$pb.TagNumber(10)
  $core.bool hasIrohEndpointId() => $_has(9);
  @$pb.TagNumber(10)
  void clearIrohEndpointId() => $_clearField(10);

  @$pb.TagNumber(11)
  $core.String get irohBindingSig => $_getSZ(10);
  @$pb.TagNumber(11)
  set irohBindingSig($core.String value) => $_setString(10, value);
  @$pb.TagNumber(11)
  $core.bool hasIrohBindingSig() => $_has(10);
  @$pb.TagNumber(11)
  void clearIrohBindingSig() => $_clearField(11);

  @$pb.TagNumber(12)
  $core.int get irohKeyVersion => $_getIZ(11);
  @$pb.TagNumber(12)
  set irohKeyVersion($core.int value) => $_setUnsignedInt32(11, value);
  @$pb.TagNumber(12)
  $core.bool hasIrohKeyVersion() => $_has(11);
  @$pb.TagNumber(12)
  void clearIrohKeyVersion() => $_clearField(12);

  @$pb.TagNumber(13)
  $core.bool get irohActivity => $_getBF(12);
  @$pb.TagNumber(13)
  set irohActivity($core.bool value) => $_setBool(12, value);
  @$pb.TagNumber(13)
  $core.bool hasIrohActivity() => $_has(12);
  @$pb.TagNumber(13)
  void clearIrohActivity() => $_clearField(13);

  @$pb.TagNumber(160)
  AccountDevice get nearbyPeer => $_getN(13);
  @$pb.TagNumber(160)
  set nearbyPeer(AccountDevice value) => $_setField(160, value);
  @$pb.TagNumber(160)
  $core.bool hasNearbyPeer() => $_has(13);
  @$pb.TagNumber(160)
  void clearNearbyPeer() => $_clearField(160);
  @$pb.TagNumber(160)
  AccountDevice ensureNearbyPeer() => $_ensure(13);

  @$pb.TagNumber(161)
  $core.bool get nearbyVerified => $_getBF(14);
  @$pb.TagNumber(161)
  set nearbyVerified($core.bool value) => $_setBool(14, value);
  @$pb.TagNumber(161)
  $core.bool hasNearbyVerified() => $_has(14);
  @$pb.TagNumber(161)
  void clearNearbyVerified() => $_clearField(161);
}

class LinkDelivery extends $pb.GeneratedMessage {
  factory LinkDelivery({
    $core.String? deliveryId,
    $core.String? toDeviceId,
    $core.String? kind,
    $core.List<$core.int>? sealed,
    $core.int? ttl,
    $core.bool? nearby,
  }) {
    final result = create();
    if (deliveryId != null) result.deliveryId = deliveryId;
    if (toDeviceId != null) result.toDeviceId = toDeviceId;
    if (kind != null) result.kind = kind;
    if (sealed != null) result.sealed = sealed;
    if (ttl != null) result.ttl = ttl;
    if (nearby != null) result.nearby = nearby;
    return result;
  }

  LinkDelivery._();

  factory LinkDelivery.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory LinkDelivery.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'LinkDelivery',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'deliveryId')
    ..aOS(2, _omitFieldNames ? '' : 'toDeviceId')
    ..aOS(3, _omitFieldNames ? '' : 'kind')
    ..a<$core.List<$core.int>>(
        4, _omitFieldNames ? '' : 'sealed', $pb.PbFieldType.OY)
    ..aI(5, _omitFieldNames ? '' : 'ttl', fieldType: $pb.PbFieldType.OU3)
    ..aOB(160, _omitFieldNames ? '' : 'nearby')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  LinkDelivery clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  LinkDelivery copyWith(void Function(LinkDelivery) updates) =>
      super.copyWith((message) => updates(message as LinkDelivery))
          as LinkDelivery;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static LinkDelivery create() => LinkDelivery._();
  @$core.override
  LinkDelivery createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static LinkDelivery getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<LinkDelivery>(create);
  static LinkDelivery? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get deliveryId => $_getSZ(0);
  @$pb.TagNumber(1)
  set deliveryId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasDeliveryId() => $_has(0);
  @$pb.TagNumber(1)
  void clearDeliveryId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get toDeviceId => $_getSZ(1);
  @$pb.TagNumber(2)
  set toDeviceId($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasToDeviceId() => $_has(1);
  @$pb.TagNumber(2)
  void clearToDeviceId() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get kind => $_getSZ(2);
  @$pb.TagNumber(3)
  set kind($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasKind() => $_has(2);
  @$pb.TagNumber(3)
  void clearKind() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.List<$core.int> get sealed => $_getN(3);
  @$pb.TagNumber(4)
  set sealed($core.List<$core.int> value) => $_setBytes(3, value);
  @$pb.TagNumber(4)
  $core.bool hasSealed() => $_has(3);
  @$pb.TagNumber(4)
  void clearSealed() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.int get ttl => $_getIZ(4);
  @$pb.TagNumber(5)
  set ttl($core.int value) => $_setUnsignedInt32(4, value);
  @$pb.TagNumber(5)
  $core.bool hasTtl() => $_has(4);
  @$pb.TagNumber(5)
  void clearTtl() => $_clearField(5);

  @$pb.TagNumber(160)
  $core.bool get nearby => $_getBF(5);
  @$pb.TagNumber(160)
  set nearby($core.bool value) => $_setBool(5, value);
  @$pb.TagNumber(160)
  $core.bool hasNearby() => $_has(5);
  @$pb.TagNumber(160)
  void clearNearby() => $_clearField(160);
}

class ModelCommand extends $pb.GeneratedMessage {
  factory ModelCommand({
    $core.String? owner,
    $core.String? deviceId,
    $core.String? hostId,
    ModelAction? action,
    ModelAction? scope,
    $core.String? requestId,
    $core.String? token,
    $core.bool? confirmed,
  }) {
    final result = create();
    if (owner != null) result.owner = owner;
    if (deviceId != null) result.deviceId = deviceId;
    if (hostId != null) result.hostId = hostId;
    if (action != null) result.action = action;
    if (scope != null) result.scope = scope;
    if (requestId != null) result.requestId = requestId;
    if (token != null) result.token = token;
    if (confirmed != null) result.confirmed = confirmed;
    return result;
  }

  ModelCommand._();

  factory ModelCommand.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ModelCommand.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ModelCommand',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'owner')
    ..aOS(2, _omitFieldNames ? '' : 'deviceId')
    ..aOS(3, _omitFieldNames ? '' : 'hostId')
    ..aE<ModelAction>(4, _omitFieldNames ? '' : 'action',
        enumValues: ModelAction.values)
    ..aE<ModelAction>(5, _omitFieldNames ? '' : 'scope',
        enumValues: ModelAction.values)
    ..aOS(6, _omitFieldNames ? '' : 'requestId')
    ..aOS(7, _omitFieldNames ? '' : 'token')
    ..aOB(8, _omitFieldNames ? '' : 'confirmed')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ModelCommand clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ModelCommand copyWith(void Function(ModelCommand) updates) =>
      super.copyWith((message) => updates(message as ModelCommand))
          as ModelCommand;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ModelCommand create() => ModelCommand._();
  @$core.override
  ModelCommand createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ModelCommand getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ModelCommand>(create);
  static ModelCommand? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get owner => $_getSZ(0);
  @$pb.TagNumber(1)
  set owner($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasOwner() => $_has(0);
  @$pb.TagNumber(1)
  void clearOwner() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get deviceId => $_getSZ(1);
  @$pb.TagNumber(2)
  set deviceId($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasDeviceId() => $_has(1);
  @$pb.TagNumber(2)
  void clearDeviceId() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get hostId => $_getSZ(2);
  @$pb.TagNumber(3)
  set hostId($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasHostId() => $_has(2);
  @$pb.TagNumber(3)
  void clearHostId() => $_clearField(3);

  @$pb.TagNumber(4)
  ModelAction get action => $_getN(3);
  @$pb.TagNumber(4)
  set action(ModelAction value) => $_setField(4, value);
  @$pb.TagNumber(4)
  $core.bool hasAction() => $_has(3);
  @$pb.TagNumber(4)
  void clearAction() => $_clearField(4);

  @$pb.TagNumber(5)
  ModelAction get scope => $_getN(4);
  @$pb.TagNumber(5)
  set scope(ModelAction value) => $_setField(5, value);
  @$pb.TagNumber(5)
  $core.bool hasScope() => $_has(4);
  @$pb.TagNumber(5)
  void clearScope() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get requestId => $_getSZ(5);
  @$pb.TagNumber(6)
  set requestId($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasRequestId() => $_has(5);
  @$pb.TagNumber(6)
  void clearRequestId() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.String get token => $_getSZ(6);
  @$pb.TagNumber(7)
  set token($core.String value) => $_setString(6, value);
  @$pb.TagNumber(7)
  $core.bool hasToken() => $_has(6);
  @$pb.TagNumber(7)
  void clearToken() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.bool get confirmed => $_getBF(7);
  @$pb.TagNumber(8)
  set confirmed($core.bool value) => $_setBool(7, value);
  @$pb.TagNumber(8)
  $core.bool hasConfirmed() => $_has(7);
  @$pb.TagNumber(8)
  void clearConfirmed() => $_clearField(8);
}

/// Deliberately no provider identifiers, arbitrary labels, paths or errors.
class ModelReport extends $pb.GeneratedMessage {
  factory ModelReport({
    ModelState? state,
    $core.String? requestId,
    ModelAction? scope,
    $core.int? seconds,
    $core.String? token,
    $core.bool? apiReady,
    $core.bool? apiDefault,
    $core.bool? running,
    $core.bool? installing,
    InstallStage? stage,
    $core.int? received,
    $core.int? size,
    $core.int? diskMib,
    $core.int? memoryMib,
    $core.int? requiredMemoryMib,
    $core.bool? canInstall,
    $core.bool? canStop,
    $core.bool? engine,
    $core.bool? usageReady,
    $core.int? recentCalls,
    $fixnum.Int64? inputTokens,
    $fixnum.Int64? outputTokens,
    $core.int? missingUsage,
  }) {
    final result = create();
    if (state != null) result.state = state;
    if (requestId != null) result.requestId = requestId;
    if (scope != null) result.scope = scope;
    if (seconds != null) result.seconds = seconds;
    if (token != null) result.token = token;
    if (apiReady != null) result.apiReady = apiReady;
    if (apiDefault != null) result.apiDefault = apiDefault;
    if (running != null) result.running = running;
    if (installing != null) result.installing = installing;
    if (stage != null) result.stage = stage;
    if (received != null) result.received = received;
    if (size != null) result.size = size;
    if (diskMib != null) result.diskMib = diskMib;
    if (memoryMib != null) result.memoryMib = memoryMib;
    if (requiredMemoryMib != null) result.requiredMemoryMib = requiredMemoryMib;
    if (canInstall != null) result.canInstall = canInstall;
    if (canStop != null) result.canStop = canStop;
    if (engine != null) result.engine = engine;
    if (usageReady != null) result.usageReady = usageReady;
    if (recentCalls != null) result.recentCalls = recentCalls;
    if (inputTokens != null) result.inputTokens = inputTokens;
    if (outputTokens != null) result.outputTokens = outputTokens;
    if (missingUsage != null) result.missingUsage = missingUsage;
    return result;
  }

  ModelReport._();

  factory ModelReport.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ModelReport.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ModelReport',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.local.v3'),
      createEmptyInstance: create)
    ..aE<ModelState>(1, _omitFieldNames ? '' : 'state',
        enumValues: ModelState.values)
    ..aOS(2, _omitFieldNames ? '' : 'requestId')
    ..aE<ModelAction>(3, _omitFieldNames ? '' : 'scope',
        enumValues: ModelAction.values)
    ..aI(4, _omitFieldNames ? '' : 'seconds', fieldType: $pb.PbFieldType.OU3)
    ..aOS(5, _omitFieldNames ? '' : 'token')
    ..aOB(6, _omitFieldNames ? '' : 'apiReady')
    ..aOB(7, _omitFieldNames ? '' : 'apiDefault')
    ..aOB(8, _omitFieldNames ? '' : 'running')
    ..aOB(9, _omitFieldNames ? '' : 'installing')
    ..aE<InstallStage>(10, _omitFieldNames ? '' : 'stage',
        enumValues: InstallStage.values)
    ..aI(11, _omitFieldNames ? '' : 'received', fieldType: $pb.PbFieldType.OU3)
    ..aI(12, _omitFieldNames ? '' : 'size', fieldType: $pb.PbFieldType.OU3)
    ..aI(13, _omitFieldNames ? '' : 'diskMib', fieldType: $pb.PbFieldType.OU3)
    ..aI(14, _omitFieldNames ? '' : 'memoryMib', fieldType: $pb.PbFieldType.OU3)
    ..aI(15, _omitFieldNames ? '' : 'requiredMemoryMib',
        fieldType: $pb.PbFieldType.OU3)
    ..aOB(16, _omitFieldNames ? '' : 'canInstall')
    ..aOB(17, _omitFieldNames ? '' : 'canStop')
    ..aOB(18, _omitFieldNames ? '' : 'engine')
    ..aOB(19, _omitFieldNames ? '' : 'usageReady')
    ..aI(20, _omitFieldNames ? '' : 'recentCalls',
        fieldType: $pb.PbFieldType.OU3)
    ..a<$fixnum.Int64>(
        21, _omitFieldNames ? '' : 'inputTokens', $pb.PbFieldType.OU6,
        defaultOrMaker: $fixnum.Int64.ZERO)
    ..a<$fixnum.Int64>(
        22, _omitFieldNames ? '' : 'outputTokens', $pb.PbFieldType.OU6,
        defaultOrMaker: $fixnum.Int64.ZERO)
    ..aI(23, _omitFieldNames ? '' : 'missingUsage',
        fieldType: $pb.PbFieldType.OU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ModelReport clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ModelReport copyWith(void Function(ModelReport) updates) =>
      super.copyWith((message) => updates(message as ModelReport))
          as ModelReport;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ModelReport create() => ModelReport._();
  @$core.override
  ModelReport createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ModelReport getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ModelReport>(create);
  static ModelReport? _defaultInstance;

  @$pb.TagNumber(1)
  ModelState get state => $_getN(0);
  @$pb.TagNumber(1)
  set state(ModelState value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasState() => $_has(0);
  @$pb.TagNumber(1)
  void clearState() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get requestId => $_getSZ(1);
  @$pb.TagNumber(2)
  set requestId($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasRequestId() => $_has(1);
  @$pb.TagNumber(2)
  void clearRequestId() => $_clearField(2);

  @$pb.TagNumber(3)
  ModelAction get scope => $_getN(2);
  @$pb.TagNumber(3)
  set scope(ModelAction value) => $_setField(3, value);
  @$pb.TagNumber(3)
  $core.bool hasScope() => $_has(2);
  @$pb.TagNumber(3)
  void clearScope() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.int get seconds => $_getIZ(3);
  @$pb.TagNumber(4)
  set seconds($core.int value) => $_setUnsignedInt32(3, value);
  @$pb.TagNumber(4)
  $core.bool hasSeconds() => $_has(3);
  @$pb.TagNumber(4)
  void clearSeconds() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get token => $_getSZ(4);
  @$pb.TagNumber(5)
  set token($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasToken() => $_has(4);
  @$pb.TagNumber(5)
  void clearToken() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.bool get apiReady => $_getBF(5);
  @$pb.TagNumber(6)
  set apiReady($core.bool value) => $_setBool(5, value);
  @$pb.TagNumber(6)
  $core.bool hasApiReady() => $_has(5);
  @$pb.TagNumber(6)
  void clearApiReady() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.bool get apiDefault => $_getBF(6);
  @$pb.TagNumber(7)
  set apiDefault($core.bool value) => $_setBool(6, value);
  @$pb.TagNumber(7)
  $core.bool hasApiDefault() => $_has(6);
  @$pb.TagNumber(7)
  void clearApiDefault() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.bool get running => $_getBF(7);
  @$pb.TagNumber(8)
  set running($core.bool value) => $_setBool(7, value);
  @$pb.TagNumber(8)
  $core.bool hasRunning() => $_has(7);
  @$pb.TagNumber(8)
  void clearRunning() => $_clearField(8);

  @$pb.TagNumber(9)
  $core.bool get installing => $_getBF(8);
  @$pb.TagNumber(9)
  set installing($core.bool value) => $_setBool(8, value);
  @$pb.TagNumber(9)
  $core.bool hasInstalling() => $_has(8);
  @$pb.TagNumber(9)
  void clearInstalling() => $_clearField(9);

  @$pb.TagNumber(10)
  InstallStage get stage => $_getN(9);
  @$pb.TagNumber(10)
  set stage(InstallStage value) => $_setField(10, value);
  @$pb.TagNumber(10)
  $core.bool hasStage() => $_has(9);
  @$pb.TagNumber(10)
  void clearStage() => $_clearField(10);

  @$pb.TagNumber(11)
  $core.int get received => $_getIZ(10);
  @$pb.TagNumber(11)
  set received($core.int value) => $_setUnsignedInt32(10, value);
  @$pb.TagNumber(11)
  $core.bool hasReceived() => $_has(10);
  @$pb.TagNumber(11)
  void clearReceived() => $_clearField(11);

  @$pb.TagNumber(12)
  $core.int get size => $_getIZ(11);
  @$pb.TagNumber(12)
  set size($core.int value) => $_setUnsignedInt32(11, value);
  @$pb.TagNumber(12)
  $core.bool hasSize() => $_has(11);
  @$pb.TagNumber(12)
  void clearSize() => $_clearField(12);

  @$pb.TagNumber(13)
  $core.int get diskMib => $_getIZ(12);
  @$pb.TagNumber(13)
  set diskMib($core.int value) => $_setUnsignedInt32(12, value);
  @$pb.TagNumber(13)
  $core.bool hasDiskMib() => $_has(12);
  @$pb.TagNumber(13)
  void clearDiskMib() => $_clearField(13);

  @$pb.TagNumber(14)
  $core.int get memoryMib => $_getIZ(13);
  @$pb.TagNumber(14)
  set memoryMib($core.int value) => $_setUnsignedInt32(13, value);
  @$pb.TagNumber(14)
  $core.bool hasMemoryMib() => $_has(13);
  @$pb.TagNumber(14)
  void clearMemoryMib() => $_clearField(14);

  @$pb.TagNumber(15)
  $core.int get requiredMemoryMib => $_getIZ(14);
  @$pb.TagNumber(15)
  set requiredMemoryMib($core.int value) => $_setUnsignedInt32(14, value);
  @$pb.TagNumber(15)
  $core.bool hasRequiredMemoryMib() => $_has(14);
  @$pb.TagNumber(15)
  void clearRequiredMemoryMib() => $_clearField(15);

  @$pb.TagNumber(16)
  $core.bool get canInstall => $_getBF(15);
  @$pb.TagNumber(16)
  set canInstall($core.bool value) => $_setBool(15, value);
  @$pb.TagNumber(16)
  $core.bool hasCanInstall() => $_has(15);
  @$pb.TagNumber(16)
  void clearCanInstall() => $_clearField(16);

  @$pb.TagNumber(17)
  $core.bool get canStop => $_getBF(16);
  @$pb.TagNumber(17)
  set canStop($core.bool value) => $_setBool(16, value);
  @$pb.TagNumber(17)
  $core.bool hasCanStop() => $_has(16);
  @$pb.TagNumber(17)
  void clearCanStop() => $_clearField(17);

  @$pb.TagNumber(18)
  $core.bool get engine => $_getBF(17);
  @$pb.TagNumber(18)
  set engine($core.bool value) => $_setBool(17, value);
  @$pb.TagNumber(18)
  $core.bool hasEngine() => $_has(17);
  @$pb.TagNumber(18)
  void clearEngine() => $_clearField(18);

  /// One execution device, signed-in owner only, newest 512 inference records.
  @$pb.TagNumber(19)
  $core.bool get usageReady => $_getBF(18);
  @$pb.TagNumber(19)
  set usageReady($core.bool value) => $_setBool(18, value);
  @$pb.TagNumber(19)
  $core.bool hasUsageReady() => $_has(18);
  @$pb.TagNumber(19)
  void clearUsageReady() => $_clearField(19);

  @$pb.TagNumber(20)
  $core.int get recentCalls => $_getIZ(19);
  @$pb.TagNumber(20)
  set recentCalls($core.int value) => $_setUnsignedInt32(19, value);
  @$pb.TagNumber(20)
  $core.bool hasRecentCalls() => $_has(19);
  @$pb.TagNumber(20)
  void clearRecentCalls() => $_clearField(20);

  @$pb.TagNumber(21)
  $fixnum.Int64 get inputTokens => $_getI64(20);
  @$pb.TagNumber(21)
  set inputTokens($fixnum.Int64 value) => $_setInt64(20, value);
  @$pb.TagNumber(21)
  $core.bool hasInputTokens() => $_has(20);
  @$pb.TagNumber(21)
  void clearInputTokens() => $_clearField(21);

  @$pb.TagNumber(22)
  $fixnum.Int64 get outputTokens => $_getI64(21);
  @$pb.TagNumber(22)
  set outputTokens($fixnum.Int64 value) => $_setInt64(21, value);
  @$pb.TagNumber(22)
  $core.bool hasOutputTokens() => $_has(21);
  @$pb.TagNumber(22)
  void clearOutputTokens() => $_clearField(22);

  @$pb.TagNumber(23)
  $core.int get missingUsage => $_getIZ(22);
  @$pb.TagNumber(23)
  set missingUsage($core.int value) => $_setUnsignedInt32(22, value);
  @$pb.TagNumber(23)
  $core.bool hasMissingUsage() => $_has(22);
  @$pb.TagNumber(23)
  void clearMissingUsage() => $_clearField(23);
}

const $core.bool _omitFieldNames =
    $core.bool.fromEnvironment('protobuf.omit_field_names');
const $core.bool _omitMessageNames =
    $core.bool.fromEnvironment('protobuf.omit_message_names');
