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

import 'agent_ui.pbenum.dart';

export 'package:protobuf/protobuf.dart' show GeneratedMessageGenericExtensions;

export 'agent_ui.pbenum.dart';

class UiField extends $pb.GeneratedMessage {
  factory UiField({
    $core.int? id,
    UiKind? kind,
    $core.String? label,
    $core.Iterable<$core.String>? options,
    $core.bool? required,
  }) {
    final result = create();
    if (id != null) result.id = id;
    if (kind != null) result.kind = kind;
    if (label != null) result.label = label;
    if (options != null) result.options.addAll(options);
    if (required != null) result.required = required;
    return result;
  }

  UiField._();

  factory UiField.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory UiField.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'UiField',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'onagents.ui.v1'),
      createEmptyInstance: create)
    ..aI(1, _omitFieldNames ? '' : 'id', fieldType: $pb.PbFieldType.OU3)
    ..aE<UiKind>(2, _omitFieldNames ? '' : 'kind', enumValues: UiKind.values)
    ..aOS(3, _omitFieldNames ? '' : 'label')
    ..pPS(4, _omitFieldNames ? '' : 'options')
    ..aOB(5, _omitFieldNames ? '' : 'required')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  UiField clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  UiField copyWith(void Function(UiField) updates) =>
      super.copyWith((message) => updates(message as UiField)) as UiField;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static UiField create() => UiField._();
  @$core.override
  UiField createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static UiField getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<UiField>(create);
  static UiField? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get id => $_getIZ(0);
  @$pb.TagNumber(1)
  set id($core.int value) => $_setUnsignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasId() => $_has(0);
  @$pb.TagNumber(1)
  void clearId() => $_clearField(1);

  @$pb.TagNumber(2)
  UiKind get kind => $_getN(1);
  @$pb.TagNumber(2)
  set kind(UiKind value) => $_setField(2, value);
  @$pb.TagNumber(2)
  $core.bool hasKind() => $_has(1);
  @$pb.TagNumber(2)
  void clearKind() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get label => $_getSZ(2);
  @$pb.TagNumber(3)
  set label($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasLabel() => $_has(2);
  @$pb.TagNumber(3)
  void clearLabel() => $_clearField(3);

  @$pb.TagNumber(4)
  $pb.PbList<$core.String> get options => $_getList(3);

  @$pb.TagNumber(5)
  $core.bool get required => $_getBF(4);
  @$pb.TagNumber(5)
  set required($core.bool value) => $_setBool(4, value);
  @$pb.TagNumber(5)
  $core.bool hasRequired() => $_has(4);
  @$pb.TagNumber(5)
  void clearRequired() => $_clearField(5);
}

class UiSurface extends $pb.GeneratedMessage {
  factory UiSurface({
    $core.int? version,
    $core.String? id,
    $core.String? title,
    $core.String? description,
    $core.Iterable<UiField>? fields,
    $core.Iterable<$core.String>? actions,
  }) {
    final result = create();
    if (version != null) result.version = version;
    if (id != null) result.id = id;
    if (title != null) result.title = title;
    if (description != null) result.description = description;
    if (fields != null) result.fields.addAll(fields);
    if (actions != null) result.actions.addAll(actions);
    return result;
  }

  UiSurface._();

  factory UiSurface.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory UiSurface.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'UiSurface',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'onagents.ui.v1'),
      createEmptyInstance: create)
    ..aI(1, _omitFieldNames ? '' : 'version', fieldType: $pb.PbFieldType.OU3)
    ..aOS(2, _omitFieldNames ? '' : 'id')
    ..aOS(3, _omitFieldNames ? '' : 'title')
    ..aOS(4, _omitFieldNames ? '' : 'description')
    ..pPM<UiField>(5, _omitFieldNames ? '' : 'fields',
        subBuilder: UiField.create)
    ..pPS(6, _omitFieldNames ? '' : 'actions')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  UiSurface clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  UiSurface copyWith(void Function(UiSurface) updates) =>
      super.copyWith((message) => updates(message as UiSurface)) as UiSurface;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static UiSurface create() => UiSurface._();
  @$core.override
  UiSurface createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static UiSurface getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<UiSurface>(create);
  static UiSurface? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get version => $_getIZ(0);
  @$pb.TagNumber(1)
  set version($core.int value) => $_setUnsignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasVersion() => $_has(0);
  @$pb.TagNumber(1)
  void clearVersion() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get id => $_getSZ(1);
  @$pb.TagNumber(2)
  set id($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasId() => $_has(1);
  @$pb.TagNumber(2)
  void clearId() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get title => $_getSZ(2);
  @$pb.TagNumber(3)
  set title($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasTitle() => $_has(2);
  @$pb.TagNumber(3)
  void clearTitle() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get description => $_getSZ(3);
  @$pb.TagNumber(4)
  set description($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasDescription() => $_has(3);
  @$pb.TagNumber(4)
  void clearDescription() => $_clearField(4);

  @$pb.TagNumber(5)
  $pb.PbList<UiField> get fields => $_getList(4);

  @$pb.TagNumber(6)
  $pb.PbList<$core.String> get actions => $_getList(5);
}

class UiSelection extends $pb.GeneratedMessage {
  factory UiSelection({
    $core.Iterable<$core.int>? indices,
  }) {
    final result = create();
    if (indices != null) result.indices.addAll(indices);
    return result;
  }

  UiSelection._();

  factory UiSelection.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory UiSelection.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'UiSelection',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'onagents.ui.v1'),
      createEmptyInstance: create)
    ..p<$core.int>(1, _omitFieldNames ? '' : 'indices', $pb.PbFieldType.KU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  UiSelection clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  UiSelection copyWith(void Function(UiSelection) updates) =>
      super.copyWith((message) => updates(message as UiSelection))
          as UiSelection;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static UiSelection create() => UiSelection._();
  @$core.override
  UiSelection createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static UiSelection getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<UiSelection>(create);
  static UiSelection? _defaultInstance;

  @$pb.TagNumber(1)
  $pb.PbList<$core.int> get indices => $_getList(0);
}

enum UiAnswer_Value { text, selection, checked, notSet }

class UiAnswer extends $pb.GeneratedMessage {
  factory UiAnswer({
    $core.int? fieldId,
    $core.String? text,
    UiSelection? selection,
    $core.bool? checked,
  }) {
    final result = create();
    if (fieldId != null) result.fieldId = fieldId;
    if (text != null) result.text = text;
    if (selection != null) result.selection = selection;
    if (checked != null) result.checked = checked;
    return result;
  }

  UiAnswer._();

  factory UiAnswer.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory UiAnswer.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static const $core.Map<$core.int, UiAnswer_Value> _UiAnswer_ValueByTag = {
    2: UiAnswer_Value.text,
    3: UiAnswer_Value.selection,
    4: UiAnswer_Value.checked,
    0: UiAnswer_Value.notSet
  };
  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'UiAnswer',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'onagents.ui.v1'),
      createEmptyInstance: create)
    ..oo(0, [2, 3, 4])
    ..aI(1, _omitFieldNames ? '' : 'fieldId', fieldType: $pb.PbFieldType.OU3)
    ..aOS(2, _omitFieldNames ? '' : 'text')
    ..aOM<UiSelection>(3, _omitFieldNames ? '' : 'selection',
        subBuilder: UiSelection.create)
    ..aOB(4, _omitFieldNames ? '' : 'checked')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  UiAnswer clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  UiAnswer copyWith(void Function(UiAnswer) updates) =>
      super.copyWith((message) => updates(message as UiAnswer)) as UiAnswer;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static UiAnswer create() => UiAnswer._();
  @$core.override
  UiAnswer createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static UiAnswer getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<UiAnswer>(create);
  static UiAnswer? _defaultInstance;

  @$pb.TagNumber(2)
  @$pb.TagNumber(3)
  @$pb.TagNumber(4)
  UiAnswer_Value whichValue() => _UiAnswer_ValueByTag[$_whichOneof(0)]!;
  @$pb.TagNumber(2)
  @$pb.TagNumber(3)
  @$pb.TagNumber(4)
  void clearValue() => $_clearField($_whichOneof(0));

  @$pb.TagNumber(1)
  $core.int get fieldId => $_getIZ(0);
  @$pb.TagNumber(1)
  set fieldId($core.int value) => $_setUnsignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasFieldId() => $_has(0);
  @$pb.TagNumber(1)
  void clearFieldId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get text => $_getSZ(1);
  @$pb.TagNumber(2)
  set text($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasText() => $_has(1);
  @$pb.TagNumber(2)
  void clearText() => $_clearField(2);

  @$pb.TagNumber(3)
  UiSelection get selection => $_getN(2);
  @$pb.TagNumber(3)
  set selection(UiSelection value) => $_setField(3, value);
  @$pb.TagNumber(3)
  $core.bool hasSelection() => $_has(2);
  @$pb.TagNumber(3)
  void clearSelection() => $_clearField(3);
  @$pb.TagNumber(3)
  UiSelection ensureSelection() => $_ensure(2);

  @$pb.TagNumber(4)
  $core.bool get checked => $_getBF(3);
  @$pb.TagNumber(4)
  set checked($core.bool value) => $_setBool(3, value);
  @$pb.TagNumber(4)
  $core.bool hasChecked() => $_has(3);
  @$pb.TagNumber(4)
  void clearChecked() => $_clearField(4);
}

class UiEvent extends $pb.GeneratedMessage {
  factory UiEvent({
    $core.int? version,
    $core.String? surfaceId,
    $core.int? action,
    $core.Iterable<UiAnswer>? answers,
  }) {
    final result = create();
    if (version != null) result.version = version;
    if (surfaceId != null) result.surfaceId = surfaceId;
    if (action != null) result.action = action;
    if (answers != null) result.answers.addAll(answers);
    return result;
  }

  UiEvent._();

  factory UiEvent.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory UiEvent.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'UiEvent',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'onagents.ui.v1'),
      createEmptyInstance: create)
    ..aI(1, _omitFieldNames ? '' : 'version', fieldType: $pb.PbFieldType.OU3)
    ..aOS(2, _omitFieldNames ? '' : 'surfaceId')
    ..aI(3, _omitFieldNames ? '' : 'action', fieldType: $pb.PbFieldType.OU3)
    ..pPM<UiAnswer>(4, _omitFieldNames ? '' : 'answers',
        subBuilder: UiAnswer.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  UiEvent clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  UiEvent copyWith(void Function(UiEvent) updates) =>
      super.copyWith((message) => updates(message as UiEvent)) as UiEvent;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static UiEvent create() => UiEvent._();
  @$core.override
  UiEvent createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static UiEvent getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<UiEvent>(create);
  static UiEvent? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get version => $_getIZ(0);
  @$pb.TagNumber(1)
  set version($core.int value) => $_setUnsignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasVersion() => $_has(0);
  @$pb.TagNumber(1)
  void clearVersion() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get surfaceId => $_getSZ(1);
  @$pb.TagNumber(2)
  set surfaceId($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasSurfaceId() => $_has(1);
  @$pb.TagNumber(2)
  void clearSurfaceId() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.int get action => $_getIZ(2);
  @$pb.TagNumber(3)
  set action($core.int value) => $_setUnsignedInt32(2, value);
  @$pb.TagNumber(3)
  $core.bool hasAction() => $_has(2);
  @$pb.TagNumber(3)
  void clearAction() => $_clearField(3);

  @$pb.TagNumber(4)
  $pb.PbList<UiAnswer> get answers => $_getList(3);
}

const $core.bool _omitFieldNames =
    $core.bool.fromEnvironment('protobuf.omit_field_names');
const $core.bool _omitMessageNames =
    $core.bool.fromEnvironment('protobuf.omit_message_names');
