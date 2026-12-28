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

import 'demo.pbenum.dart';

export 'package:protobuf/protobuf.dart' show GeneratedMessageGenericExtensions;

export 'demo.pbenum.dart';

class Agent extends $pb.GeneratedMessage {
  factory Agent({
    $core.String? id,
    $core.String? name,
    $core.String? role,
    $core.int? style,
    $core.String? instructions,
  }) {
    final result = create();
    if (id != null) result.id = id;
    if (name != null) result.name = name;
    if (role != null) result.role = role;
    if (style != null) result.style = style;
    if (instructions != null) result.instructions = instructions;
    return result;
  }

  Agent._();

  factory Agent.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory Agent.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Agent',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.demo.v1'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'id')
    ..aOS(2, _omitFieldNames ? '' : 'name')
    ..aOS(3, _omitFieldNames ? '' : 'role')
    ..aI(4, _omitFieldNames ? '' : 'style', fieldType: $pb.PbFieldType.OU3)
    ..aOS(5, _omitFieldNames ? '' : 'instructions')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Agent clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Agent copyWith(void Function(Agent) updates) =>
      super.copyWith((message) => updates(message as Agent)) as Agent;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Agent create() => Agent._();
  @$core.override
  Agent createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static Agent getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Agent>(create);
  static Agent? _defaultInstance;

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
  $core.String get role => $_getSZ(2);
  @$pb.TagNumber(3)
  set role($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasRole() => $_has(2);
  @$pb.TagNumber(3)
  void clearRole() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.int get style => $_getIZ(3);
  @$pb.TagNumber(4)
  set style($core.int value) => $_setUnsignedInt32(3, value);
  @$pb.TagNumber(4)
  $core.bool hasStyle() => $_has(3);
  @$pb.TagNumber(4)
  void clearStyle() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get instructions => $_getSZ(4);
  @$pb.TagNumber(5)
  set instructions($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasInstructions() => $_has(4);
  @$pb.TagNumber(5)
  void clearInstructions() => $_clearField(5);
}

class RoomSpec extends $pb.GeneratedMessage {
  factory RoomSpec({
    $core.String? id,
    $core.String? name,
    $core.Iterable<$core.String>? members,
    $core.String? lead,
    $core.bool? direct,
  }) {
    final result = create();
    if (id != null) result.id = id;
    if (name != null) result.name = name;
    if (members != null) result.members.addAll(members);
    if (lead != null) result.lead = lead;
    if (direct != null) result.direct = direct;
    return result;
  }

  RoomSpec._();

  factory RoomSpec.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory RoomSpec.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'RoomSpec',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.demo.v1'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'id')
    ..aOS(2, _omitFieldNames ? '' : 'name')
    ..pPS(3, _omitFieldNames ? '' : 'members')
    ..aOS(4, _omitFieldNames ? '' : 'lead')
    ..aOB(5, _omitFieldNames ? '' : 'direct')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  RoomSpec clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  RoomSpec copyWith(void Function(RoomSpec) updates) =>
      super.copyWith((message) => updates(message as RoomSpec)) as RoomSpec;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static RoomSpec create() => RoomSpec._();
  @$core.override
  RoomSpec createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static RoomSpec getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<RoomSpec>(create);
  static RoomSpec? _defaultInstance;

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
  $pb.PbList<$core.String> get members => $_getList(2);

  @$pb.TagNumber(4)
  $core.String get lead => $_getSZ(3);
  @$pb.TagNumber(4)
  set lead($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasLead() => $_has(3);
  @$pb.TagNumber(4)
  void clearLead() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.bool get direct => $_getBF(4);
  @$pb.TagNumber(5)
  set direct($core.bool value) => $_setBool(4, value);
  @$pb.TagNumber(5)
  $core.bool hasDirect() => $_has(4);
  @$pb.TagNumber(5)
  void clearDirect() => $_clearField(5);
}

class ClientCommand extends $pb.GeneratedMessage {
  factory ClientCommand({
    $core.int? protocolVersion,
    $core.String? commandId,
    Action? action,
    $core.String? roomId,
    $core.String? text,
    $core.String? taskId,
    $core.int? revision,
    $core.Iterable<$core.int>? sources,
    $core.int? artifactVersion,
    Agent? agent,
    RoomSpec? room,
    $core.String? targetId,
  }) {
    final result = create();
    if (protocolVersion != null) result.protocolVersion = protocolVersion;
    if (commandId != null) result.commandId = commandId;
    if (action != null) result.action = action;
    if (roomId != null) result.roomId = roomId;
    if (text != null) result.text = text;
    if (taskId != null) result.taskId = taskId;
    if (revision != null) result.revision = revision;
    if (sources != null) result.sources.addAll(sources);
    if (artifactVersion != null) result.artifactVersion = artifactVersion;
    if (agent != null) result.agent = agent;
    if (room != null) result.room = room;
    if (targetId != null) result.targetId = targetId;
    return result;
  }

  ClientCommand._();

  factory ClientCommand.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ClientCommand.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ClientCommand',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.demo.v1'),
      createEmptyInstance: create)
    ..aI(1, _omitFieldNames ? '' : 'protocolVersion',
        fieldType: $pb.PbFieldType.OU3)
    ..aOS(2, _omitFieldNames ? '' : 'commandId')
    ..aE<Action>(3, _omitFieldNames ? '' : 'action', enumValues: Action.values)
    ..aOS(4, _omitFieldNames ? '' : 'roomId')
    ..aOS(5, _omitFieldNames ? '' : 'text')
    ..aOS(6, _omitFieldNames ? '' : 'taskId')
    ..aI(7, _omitFieldNames ? '' : 'revision', fieldType: $pb.PbFieldType.OU3)
    ..p<$core.int>(8, _omitFieldNames ? '' : 'sources', $pb.PbFieldType.KU3)
    ..aI(9, _omitFieldNames ? '' : 'artifactVersion',
        fieldType: $pb.PbFieldType.OU3)
    ..aOM<Agent>(10, _omitFieldNames ? '' : 'agent', subBuilder: Agent.create)
    ..aOM<RoomSpec>(11, _omitFieldNames ? '' : 'room',
        subBuilder: RoomSpec.create)
    ..aOS(12, _omitFieldNames ? '' : 'targetId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ClientCommand clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ClientCommand copyWith(void Function(ClientCommand) updates) =>
      super.copyWith((message) => updates(message as ClientCommand))
          as ClientCommand;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ClientCommand create() => ClientCommand._();
  @$core.override
  ClientCommand createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ClientCommand getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ClientCommand>(create);
  static ClientCommand? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get protocolVersion => $_getIZ(0);
  @$pb.TagNumber(1)
  set protocolVersion($core.int value) => $_setUnsignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasProtocolVersion() => $_has(0);
  @$pb.TagNumber(1)
  void clearProtocolVersion() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get commandId => $_getSZ(1);
  @$pb.TagNumber(2)
  set commandId($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasCommandId() => $_has(1);
  @$pb.TagNumber(2)
  void clearCommandId() => $_clearField(2);

  @$pb.TagNumber(3)
  Action get action => $_getN(2);
  @$pb.TagNumber(3)
  set action(Action value) => $_setField(3, value);
  @$pb.TagNumber(3)
  $core.bool hasAction() => $_has(2);
  @$pb.TagNumber(3)
  void clearAction() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get roomId => $_getSZ(3);
  @$pb.TagNumber(4)
  set roomId($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasRoomId() => $_has(3);
  @$pb.TagNumber(4)
  void clearRoomId() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get text => $_getSZ(4);
  @$pb.TagNumber(5)
  set text($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasText() => $_has(4);
  @$pb.TagNumber(5)
  void clearText() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get taskId => $_getSZ(5);
  @$pb.TagNumber(6)
  set taskId($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasTaskId() => $_has(5);
  @$pb.TagNumber(6)
  void clearTaskId() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.int get revision => $_getIZ(6);
  @$pb.TagNumber(7)
  set revision($core.int value) => $_setUnsignedInt32(6, value);
  @$pb.TagNumber(7)
  $core.bool hasRevision() => $_has(6);
  @$pb.TagNumber(7)
  void clearRevision() => $_clearField(7);

  @$pb.TagNumber(8)
  $pb.PbList<$core.int> get sources => $_getList(7);

  @$pb.TagNumber(9)
  $core.int get artifactVersion => $_getIZ(8);
  @$pb.TagNumber(9)
  set artifactVersion($core.int value) => $_setUnsignedInt32(8, value);
  @$pb.TagNumber(9)
  $core.bool hasArtifactVersion() => $_has(8);
  @$pb.TagNumber(9)
  void clearArtifactVersion() => $_clearField(9);

  @$pb.TagNumber(10)
  Agent get agent => $_getN(9);
  @$pb.TagNumber(10)
  set agent(Agent value) => $_setField(10, value);
  @$pb.TagNumber(10)
  $core.bool hasAgent() => $_has(9);
  @$pb.TagNumber(10)
  void clearAgent() => $_clearField(10);
  @$pb.TagNumber(10)
  Agent ensureAgent() => $_ensure(9);

  @$pb.TagNumber(11)
  RoomSpec get room => $_getN(10);
  @$pb.TagNumber(11)
  set room(RoomSpec value) => $_setField(11, value);
  @$pb.TagNumber(11)
  $core.bool hasRoom() => $_has(10);
  @$pb.TagNumber(11)
  void clearRoom() => $_clearField(11);
  @$pb.TagNumber(11)
  RoomSpec ensureRoom() => $_ensure(10);

  @$pb.TagNumber(12)
  $core.String get targetId => $_getSZ(11);
  @$pb.TagNumber(12)
  set targetId($core.String value) => $_setString(11, value);
  @$pb.TagNumber(12)
  $core.bool hasTargetId() => $_has(11);
  @$pb.TagNumber(12)
  void clearTargetId() => $_clearField(12);
}

class Report extends $pb.GeneratedMessage {
  factory Report({
    $core.int? version,
    $core.String? summary,
    $core.String? risks,
    $core.String? request,
    $core.bool? riskFirst,
  }) {
    final result = create();
    if (version != null) result.version = version;
    if (summary != null) result.summary = summary;
    if (risks != null) result.risks = risks;
    if (request != null) result.request = request;
    if (riskFirst != null) result.riskFirst = riskFirst;
    return result;
  }

  Report._();

  factory Report.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory Report.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Report',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.demo.v1'),
      createEmptyInstance: create)
    ..aI(1, _omitFieldNames ? '' : 'version', fieldType: $pb.PbFieldType.OU3)
    ..aOS(2, _omitFieldNames ? '' : 'summary')
    ..aOS(3, _omitFieldNames ? '' : 'risks')
    ..aOS(4, _omitFieldNames ? '' : 'request')
    ..aOB(5, _omitFieldNames ? '' : 'riskFirst')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Report clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Report copyWith(void Function(Report) updates) =>
      super.copyWith((message) => updates(message as Report)) as Report;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Report create() => Report._();
  @$core.override
  Report createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static Report getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Report>(create);
  static Report? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get version => $_getIZ(0);
  @$pb.TagNumber(1)
  set version($core.int value) => $_setUnsignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasVersion() => $_has(0);
  @$pb.TagNumber(1)
  void clearVersion() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get summary => $_getSZ(1);
  @$pb.TagNumber(2)
  set summary($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasSummary() => $_has(1);
  @$pb.TagNumber(2)
  void clearSummary() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get risks => $_getSZ(2);
  @$pb.TagNumber(3)
  set risks($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasRisks() => $_has(2);
  @$pb.TagNumber(3)
  void clearRisks() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get request => $_getSZ(3);
  @$pb.TagNumber(4)
  set request($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasRequest() => $_has(3);
  @$pb.TagNumber(4)
  void clearRequest() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.bool get riskFirst => $_getBF(4);
  @$pb.TagNumber(5)
  set riskFirst($core.bool value) => $_setBool(4, value);
  @$pb.TagNumber(5)
  $core.bool hasRiskFirst() => $_has(4);
  @$pb.TagNumber(5)
  void clearRiskFirst() => $_clearField(5);
}

class Task extends $pb.GeneratedMessage {
  factory Task({
    $core.String? id,
    $core.String? goal,
    $core.int? revision,
    Phase? phase,
    $core.Iterable<$core.int>? sources,
    $core.Iterable<Report>? reports,
    $core.int? step,
    $core.String? reader,
    $core.String? reviewer,
  }) {
    final result = create();
    if (id != null) result.id = id;
    if (goal != null) result.goal = goal;
    if (revision != null) result.revision = revision;
    if (phase != null) result.phase = phase;
    if (sources != null) result.sources.addAll(sources);
    if (reports != null) result.reports.addAll(reports);
    if (step != null) result.step = step;
    if (reader != null) result.reader = reader;
    if (reviewer != null) result.reviewer = reviewer;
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
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.demo.v1'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'id')
    ..aOS(2, _omitFieldNames ? '' : 'goal')
    ..aI(3, _omitFieldNames ? '' : 'revision', fieldType: $pb.PbFieldType.OU3)
    ..aE<Phase>(4, _omitFieldNames ? '' : 'phase', enumValues: Phase.values)
    ..p<$core.int>(5, _omitFieldNames ? '' : 'sources', $pb.PbFieldType.KU3)
    ..pPM<Report>(6, _omitFieldNames ? '' : 'reports',
        subBuilder: Report.create)
    ..aI(7, _omitFieldNames ? '' : 'step', fieldType: $pb.PbFieldType.OU3)
    ..aOS(8, _omitFieldNames ? '' : 'reader')
    ..aOS(9, _omitFieldNames ? '' : 'reviewer')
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
  $core.String get id => $_getSZ(0);
  @$pb.TagNumber(1)
  set id($core.String value) => $_setString(0, value);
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
  $core.int get revision => $_getIZ(2);
  @$pb.TagNumber(3)
  set revision($core.int value) => $_setUnsignedInt32(2, value);
  @$pb.TagNumber(3)
  $core.bool hasRevision() => $_has(2);
  @$pb.TagNumber(3)
  void clearRevision() => $_clearField(3);

  @$pb.TagNumber(4)
  Phase get phase => $_getN(3);
  @$pb.TagNumber(4)
  set phase(Phase value) => $_setField(4, value);
  @$pb.TagNumber(4)
  $core.bool hasPhase() => $_has(3);
  @$pb.TagNumber(4)
  void clearPhase() => $_clearField(4);

  @$pb.TagNumber(5)
  $pb.PbList<$core.int> get sources => $_getList(4);

  @$pb.TagNumber(6)
  $pb.PbList<Report> get reports => $_getList(5);

  @$pb.TagNumber(7)
  $core.int get step => $_getIZ(6);
  @$pb.TagNumber(7)
  set step($core.int value) => $_setUnsignedInt32(6, value);
  @$pb.TagNumber(7)
  $core.bool hasStep() => $_has(6);
  @$pb.TagNumber(7)
  void clearStep() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.String get reader => $_getSZ(7);
  @$pb.TagNumber(8)
  set reader($core.String value) => $_setString(7, value);
  @$pb.TagNumber(8)
  $core.bool hasReader() => $_has(7);
  @$pb.TagNumber(8)
  void clearReader() => $_clearField(8);

  @$pb.TagNumber(9)
  $core.String get reviewer => $_getSZ(8);
  @$pb.TagNumber(9)
  set reviewer($core.String value) => $_setString(8, value);
  @$pb.TagNumber(9)
  $core.bool hasReviewer() => $_has(8);
  @$pb.TagNumber(9)
  void clearReviewer() => $_clearField(9);
}

class Post extends $pb.GeneratedMessage {
  factory Post({
    $core.String? id,
    $core.String? author,
    $core.String? text,
    $core.String? time,
    $core.String? taskId,
    $core.String? replyTo,
    $core.int? version,
  }) {
    final result = create();
    if (id != null) result.id = id;
    if (author != null) result.author = author;
    if (text != null) result.text = text;
    if (time != null) result.time = time;
    if (taskId != null) result.taskId = taskId;
    if (replyTo != null) result.replyTo = replyTo;
    if (version != null) result.version = version;
    return result;
  }

  Post._();

  factory Post.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory Post.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Post',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.demo.v1'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'id')
    ..aOS(2, _omitFieldNames ? '' : 'author')
    ..aOS(3, _omitFieldNames ? '' : 'text')
    ..aOS(4, _omitFieldNames ? '' : 'time')
    ..aOS(5, _omitFieldNames ? '' : 'taskId')
    ..aOS(6, _omitFieldNames ? '' : 'replyTo')
    ..aI(7, _omitFieldNames ? '' : 'version', fieldType: $pb.PbFieldType.OU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Post clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Post copyWith(void Function(Post) updates) =>
      super.copyWith((message) => updates(message as Post)) as Post;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Post create() => Post._();
  @$core.override
  Post createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static Post getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Post>(create);
  static Post? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get id => $_getSZ(0);
  @$pb.TagNumber(1)
  set id($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasId() => $_has(0);
  @$pb.TagNumber(1)
  void clearId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get author => $_getSZ(1);
  @$pb.TagNumber(2)
  set author($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasAuthor() => $_has(1);
  @$pb.TagNumber(2)
  void clearAuthor() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get text => $_getSZ(2);
  @$pb.TagNumber(3)
  set text($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasText() => $_has(2);
  @$pb.TagNumber(3)
  void clearText() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get time => $_getSZ(3);
  @$pb.TagNumber(4)
  set time($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasTime() => $_has(3);
  @$pb.TagNumber(4)
  void clearTime() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get taskId => $_getSZ(4);
  @$pb.TagNumber(5)
  set taskId($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasTaskId() => $_has(4);
  @$pb.TagNumber(5)
  void clearTaskId() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get replyTo => $_getSZ(5);
  @$pb.TagNumber(6)
  set replyTo($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasReplyTo() => $_has(5);
  @$pb.TagNumber(6)
  void clearReplyTo() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.int get version => $_getIZ(6);
  @$pb.TagNumber(7)
  set version($core.int value) => $_setUnsignedInt32(6, value);
  @$pb.TagNumber(7)
  $core.bool hasVersion() => $_has(6);
  @$pb.TagNumber(7)
  void clearVersion() => $_clearField(7);
}

class Room extends $pb.GeneratedMessage {
  factory Room({
    RoomSpec? spec,
    $core.Iterable<Post>? posts,
    $core.Iterable<Task>? tasks,
  }) {
    final result = create();
    if (spec != null) result.spec = spec;
    if (posts != null) result.posts.addAll(posts);
    if (tasks != null) result.tasks.addAll(tasks);
    return result;
  }

  Room._();

  factory Room.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory Room.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Room',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.demo.v1'),
      createEmptyInstance: create)
    ..aOM<RoomSpec>(1, _omitFieldNames ? '' : 'spec',
        subBuilder: RoomSpec.create)
    ..pPM<Post>(2, _omitFieldNames ? '' : 'posts', subBuilder: Post.create)
    ..pPM<Task>(3, _omitFieldNames ? '' : 'tasks', subBuilder: Task.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Room clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Room copyWith(void Function(Room) updates) =>
      super.copyWith((message) => updates(message as Room)) as Room;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Room create() => Room._();
  @$core.override
  Room createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static Room getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Room>(create);
  static Room? _defaultInstance;

  @$pb.TagNumber(1)
  RoomSpec get spec => $_getN(0);
  @$pb.TagNumber(1)
  set spec(RoomSpec value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasSpec() => $_has(0);
  @$pb.TagNumber(1)
  void clearSpec() => $_clearField(1);
  @$pb.TagNumber(1)
  RoomSpec ensureSpec() => $_ensure(0);

  @$pb.TagNumber(2)
  $pb.PbList<Post> get posts => $_getList(1);

  @$pb.TagNumber(3)
  $pb.PbList<Task> get tasks => $_getList(2);
}

class Workspace extends $pb.GeneratedMessage {
  factory Workspace({
    $core.Iterable<Agent>? agents,
    $core.Iterable<Room>? rooms,
  }) {
    final result = create();
    if (agents != null) result.agents.addAll(agents);
    if (rooms != null) result.rooms.addAll(rooms);
    return result;
  }

  Workspace._();

  factory Workspace.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory Workspace.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Workspace',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.demo.v1'),
      createEmptyInstance: create)
    ..pPM<Agent>(1, _omitFieldNames ? '' : 'agents', subBuilder: Agent.create)
    ..pPM<Room>(2, _omitFieldNames ? '' : 'rooms', subBuilder: Room.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Workspace clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Workspace copyWith(void Function(Workspace) updates) =>
      super.copyWith((message) => updates(message as Workspace)) as Workspace;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Workspace create() => Workspace._();
  @$core.override
  Workspace createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static Workspace getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Workspace>(create);
  static Workspace? _defaultInstance;

  @$pb.TagNumber(1)
  $pb.PbList<Agent> get agents => $_getList(0);

  @$pb.TagNumber(2)
  $pb.PbList<Room> get rooms => $_getList(1);
}

class TextDelta extends $pb.GeneratedMessage {
  factory TextDelta({
    $core.String? roomId,
    $core.String? postId,
    $core.String? author,
    $core.int? index,
    $core.String? fragment,
  }) {
    final result = create();
    if (roomId != null) result.roomId = roomId;
    if (postId != null) result.postId = postId;
    if (author != null) result.author = author;
    if (index != null) result.index = index;
    if (fragment != null) result.fragment = fragment;
    return result;
  }

  TextDelta._();

  factory TextDelta.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory TextDelta.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'TextDelta',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.demo.v1'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'roomId')
    ..aOS(2, _omitFieldNames ? '' : 'postId')
    ..aOS(3, _omitFieldNames ? '' : 'author')
    ..aI(4, _omitFieldNames ? '' : 'index', fieldType: $pb.PbFieldType.OU3)
    ..aOS(5, _omitFieldNames ? '' : 'fragment')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  TextDelta clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  TextDelta copyWith(void Function(TextDelta) updates) =>
      super.copyWith((message) => updates(message as TextDelta)) as TextDelta;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static TextDelta create() => TextDelta._();
  @$core.override
  TextDelta createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static TextDelta getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<TextDelta>(create);
  static TextDelta? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get roomId => $_getSZ(0);
  @$pb.TagNumber(1)
  set roomId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasRoomId() => $_has(0);
  @$pb.TagNumber(1)
  void clearRoomId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get postId => $_getSZ(1);
  @$pb.TagNumber(2)
  set postId($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasPostId() => $_has(1);
  @$pb.TagNumber(2)
  void clearPostId() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get author => $_getSZ(2);
  @$pb.TagNumber(3)
  set author($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasAuthor() => $_has(2);
  @$pb.TagNumber(3)
  void clearAuthor() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.int get index => $_getIZ(3);
  @$pb.TagNumber(4)
  set index($core.int value) => $_setUnsignedInt32(3, value);
  @$pb.TagNumber(4)
  $core.bool hasIndex() => $_has(3);
  @$pb.TagNumber(4)
  void clearIndex() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get fragment => $_getSZ(4);
  @$pb.TagNumber(5)
  set fragment($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasFragment() => $_has(4);
  @$pb.TagNumber(5)
  void clearFragment() => $_clearField(5);
}

/// Full snapshots bound recovery cost in the small M0 fixture. Fragments are transient.
class ServerFrame extends $pb.GeneratedMessage {
  factory ServerFrame({
    $core.int? protocolVersion,
    $core.String? commandId,
    $core.int? seq,
    Workspace? snapshot,
    $core.String? error,
    $core.String? focusId,
    TextDelta? delta,
  }) {
    final result = create();
    if (protocolVersion != null) result.protocolVersion = protocolVersion;
    if (commandId != null) result.commandId = commandId;
    if (seq != null) result.seq = seq;
    if (snapshot != null) result.snapshot = snapshot;
    if (error != null) result.error = error;
    if (focusId != null) result.focusId = focusId;
    if (delta != null) result.delta = delta;
    return result;
  }

  ServerFrame._();

  factory ServerFrame.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ServerFrame.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ServerFrame',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'onagents.demo.v1'),
      createEmptyInstance: create)
    ..aI(1, _omitFieldNames ? '' : 'protocolVersion',
        fieldType: $pb.PbFieldType.OU3)
    ..aOS(2, _omitFieldNames ? '' : 'commandId')
    ..aI(3, _omitFieldNames ? '' : 'seq', fieldType: $pb.PbFieldType.OU3)
    ..aOM<Workspace>(4, _omitFieldNames ? '' : 'snapshot',
        subBuilder: Workspace.create)
    ..aOS(5, _omitFieldNames ? '' : 'error')
    ..aOS(6, _omitFieldNames ? '' : 'focusId')
    ..aOM<TextDelta>(7, _omitFieldNames ? '' : 'delta',
        subBuilder: TextDelta.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ServerFrame clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ServerFrame copyWith(void Function(ServerFrame) updates) =>
      super.copyWith((message) => updates(message as ServerFrame))
          as ServerFrame;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ServerFrame create() => ServerFrame._();
  @$core.override
  ServerFrame createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ServerFrame getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ServerFrame>(create);
  static ServerFrame? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get protocolVersion => $_getIZ(0);
  @$pb.TagNumber(1)
  set protocolVersion($core.int value) => $_setUnsignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasProtocolVersion() => $_has(0);
  @$pb.TagNumber(1)
  void clearProtocolVersion() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get commandId => $_getSZ(1);
  @$pb.TagNumber(2)
  set commandId($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasCommandId() => $_has(1);
  @$pb.TagNumber(2)
  void clearCommandId() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.int get seq => $_getIZ(2);
  @$pb.TagNumber(3)
  set seq($core.int value) => $_setUnsignedInt32(2, value);
  @$pb.TagNumber(3)
  $core.bool hasSeq() => $_has(2);
  @$pb.TagNumber(3)
  void clearSeq() => $_clearField(3);

  @$pb.TagNumber(4)
  Workspace get snapshot => $_getN(3);
  @$pb.TagNumber(4)
  set snapshot(Workspace value) => $_setField(4, value);
  @$pb.TagNumber(4)
  $core.bool hasSnapshot() => $_has(3);
  @$pb.TagNumber(4)
  void clearSnapshot() => $_clearField(4);
  @$pb.TagNumber(4)
  Workspace ensureSnapshot() => $_ensure(3);

  @$pb.TagNumber(5)
  $core.String get error => $_getSZ(4);
  @$pb.TagNumber(5)
  set error($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasError() => $_has(4);
  @$pb.TagNumber(5)
  void clearError() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get focusId => $_getSZ(5);
  @$pb.TagNumber(6)
  set focusId($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasFocusId() => $_has(5);
  @$pb.TagNumber(6)
  void clearFocusId() => $_clearField(6);

  @$pb.TagNumber(7)
  TextDelta get delta => $_getN(6);
  @$pb.TagNumber(7)
  set delta(TextDelta value) => $_setField(7, value);
  @$pb.TagNumber(7)
  $core.bool hasDelta() => $_has(6);
  @$pb.TagNumber(7)
  void clearDelta() => $_clearField(7);
  @$pb.TagNumber(7)
  TextDelta ensureDelta() => $_ensure(6);
}

const $core.bool _omitFieldNames =
    $core.bool.fromEnvironment('protobuf.omit_field_names');
const $core.bool _omitMessageNames =
    $core.bool.fromEnvironment('protobuf.omit_message_names');
