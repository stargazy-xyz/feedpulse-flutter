import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'feedpulse_target.dart';
import 'sanitize.dart';
import 'target_data.dart';

/// 画面座標 [position]（[viewId] の View 内）にあるウィジェットから `target` を作る。
///
/// - `WidgetsBinding.hitTestInView` の結果（RenderObject の経路）だけを使う。
///   Widget Inspector や `debugCreator` は使わないため release でも動く。
/// - `TextField` などの入力値（`EditableText` 配下）は読まない。
///   入力欄を指したときはラベルも返さない。
/// - 何も見つからなければ null。
FeedpulseTargetData? resolveTargetAt({
  required Offset position,
  required int viewId,
  FeedpulseTargetLimits limits = const FeedpulseTargetLimits(),
  String? screen,
}) {
  final binding = WidgetsBinding.instance;
  final result = HitTestResult();
  binding.hitTestInView(result, position, viewId);

  final hit = <RenderObject>[
    for (final entry in result.path)
      if (entry.target is RenderObject && entry.target is! RenderView)
        entry.target as RenderObject,
  ];
  if (hit.isEmpty) return null;

  final root = _rootElementForView(binding, viewId) ?? binding.rootElement;
  final elements = _elementsFor(root, hit.toSet());
  return resolveTargetFromHitPath(
    hit: hit,
    elements: elements,
    limits: limits,
    screen: screen,
  );
}

/// ヒットテスト経路と Element マップから `target` を組み立てる（本番とテストで同じ経路）。
///
/// Web release などで Element マップに載らない [RenderFeedpulseTarget] があっても、
/// 経路上の明示 ID を返す。
@visibleForTesting
FeedpulseTargetData? resolveTargetFromHitPath({
  required List<RenderObject> hit,
  required Map<RenderObject, Element> elements,
  FeedpulseTargetLimits limits = const FeedpulseTargetLimits(),
  String? screen,
}) {
  // 経路は葉 → 根の順。Element ツリーに載らない RenderObject があっても ID は取る。
  RenderFeedpulseTarget? explicit;
  for (final ro in hit) {
    if (ro is RenderFeedpulseTarget) {
      explicit = ro;
      break;
    }
  }

  RenderObject? chosen = explicit ?? _firstMapped(hit, elements);
  if (chosen == null) return null;
  final chosenElement = elements[chosen];
  final leafRo = hit.firstWhere(
    (ro) => elements.containsKey(ro),
    orElse: () => chosen,
  );
  final leafElement = elements[leafRo];

  // 入力欄の上ならラベルは一切返さない。
  final sensitive =
      chosenElement != null &&
      leafElement != null &&
      (_hasEditableAncestor(leafElement) ||
          _hasEditableAncestor(chosenElement) ||
          (explicit != null && _containsEditable(chosenElement)));

  String? label;
  final allowLabel =
      !sensitive &&
      !(explicit != null && !explicit.includeLabel) &&
      chosenElement != null;
  if (allowLabel) {
    label = _findLabel(chosenElement, deep: explicit != null);
    if (label == null && explicit == null) {
      label = _labelFromAncestors(chosenElement);
    }
  }

  final maxPath = math.min(limits.maxPath, FeedpulseTargetLimits.serverMaxPath);
  final explicitId = explicit?.id;
  final maxId = math.min(limits.maxId, FeedpulseTargetLimits.serverMaxId);
  final id = sanitizeTargetId(explicitId, maxId);
  final path = chosenElement == null
      ? (explicit != null
            ? sanitizeTargetString('FeedpulseTarget', maxPath)
            : null)
      : _buildPath(chosenElement, maxPath);
  // 上限超過で省いた id があるときは、path が無くても他の項目を返す。
  // （整えた後に空でない id があるかは、元の長さを上限にして確かめる。maxId が 0 以下なら id は使わない。）
  final idOverLimit =
      id == null &&
      maxId > 0 &&
      sanitizeTargetId(explicitId, explicitId?.length ?? 0) != null;
  // それ以外で id も path も無い target は送らない（SDK 独自の方針。サーバーは捨てない）。
  if (id == null && path == null && !idOverLimit) return null;

  return FeedpulseTargetData(
    screen: sanitizeTargetScreen(
      screen,
      math.min(limits.maxScreen, FeedpulseTargetLimits.serverMaxScreen),
    ),
    id: id,
    path: path,
    rect: _rectOf(chosen),
    label: sanitizeTargetString(
      label,
      math.min(limits.maxLabel, FeedpulseTargetLimits.serverMaxLabel),
    ),
  );
}

RenderObject? _firstMapped(
  List<RenderObject> hit,
  Map<RenderObject, Element> elements,
) {
  for (final ro in hit) {
    if (elements.containsKey(ro)) return ro;
  }
  return null;
}

/// [viewId] の [View] 配下を探す。単一 View では [rootElement] と同じになることが多い。
Element? _rootElementForView(WidgetsBinding binding, int viewId) {
  final root = binding.rootElement;
  if (root == null) return null;
  Element? matched;
  void visit(Element element) {
    if (matched != null) return;
    if (element.widget is View &&
        (element.widget as View).view.viewId == viewId) {
      matched = element;
      return;
    }
    element.visitChildren(visit);
  }

  visit(root);
  return matched;
}

Map<RenderObject, Element> _elementsFor(
  Element? root,
  Set<RenderObject> wanted,
) {
  final found = <RenderObject, Element>{};
  if (root == null) return found;
  final stack = <Element>[root];
  while (stack.isNotEmpty && found.length < wanted.length) {
    final element = stack.removeLast();
    if (element is RenderObjectElement &&
        wanted.contains(element.renderObject)) {
      found[element.renderObject] = element;
    }
    element.visitChildren(stack.add);
  }
  return found;
}

bool _hasEditableAncestor(Element element) {
  if (element.widget is EditableText) return true;
  var editable = false;
  element.visitAncestorElements((e) {
    if (e.widget is EditableText) {
      editable = true;
      return false;
    }
    return true;
  });
  return editable;
}

FeedpulseRect? _rectOf(RenderObject ro) {
  if (ro is! RenderBox || !ro.attached || !ro.hasSize) return null;
  final topLeft = ro.localToGlobal(Offset.zero);
  final rect = FeedpulseRect(
    x: _round(topLeft.dx),
    y: _round(topLeft.dy),
    w: _round(ro.size.width),
    h: _round(ro.size.height),
  );
  // |値| > 1,000,000、w/h < 0、非有限の rect は送らない（SDK 独自の方針。サーバーは非有限値だけを捨てる）。
  const m = FeedpulseTargetLimits.serverMaxRectAbs;
  final ok =
      rect.isFinite &&
      rect.x.abs() <= m &&
      rect.y.abs() <= m &&
      rect.w.abs() <= m &&
      rect.h.abs() <= m &&
      rect.w >= 0 &&
      rect.h >= 0;
  return ok ? rect : null;
}

double _round(double v) => v.isFinite ? (v * 100).roundToDouble() / 100 : v;

String? _labelOf(Widget widget) {
  if (widget is Semantics) {
    final l = widget.properties.label;
    if (l != null && l.trim().isNotEmpty) return l;
  } else if (widget is Text) {
    final t = widget.data ?? widget.textSpan?.toPlainText();
    if (t != null && t.trim().isNotEmpty) return t;
  } else if (widget is Icon) {
    final l = widget.semanticLabel;
    if (l != null && l.trim().isNotEmpty) return l;
  }
  return null;
}

/// [start] 配下（自身を含む）に入力欄があるか。打ち切りなしで調べる。
bool _containsEditable(Element start) {
  final stack = <Element>[start];
  while (stack.isNotEmpty) {
    final e = stack.removeLast();
    if (e.widget is EditableText) return true;
    e.visitChildren(stack.add);
  }
  return false;
}

/// [start] 自身と配下を深さ優先で探す。配下に入力欄があれば null を返す。
String? _findLabel(Element start, {required bool deep}) {
  String? found;
  var sensitive = false;
  var visited = 0;

  void visit(Element e, int depth) {
    if (sensitive || visited++ > 2000) return;
    if (e.widget is EditableText) {
      sensitive = true;
      return;
    }
    found ??= _labelOf(e.widget);
    if (depth >= (deep ? 60 : 6)) return;
    e.visitChildren((c) => visit(c, depth + 1));
  }

  visit(start, 0);
  return sensitive ? null : found;
}

String? _labelFromAncestors(Element start) {
  String? found;
  var level = 0;
  start.visitAncestorElements((e) {
    final l = _labelOf(e.widget);
    if (l != null) {
      found = l;
      return false;
    }
    return ++level < 4;
  });
  return found;
}

/// パスに載せるのは型名だけ。`ValueKey` の値はユーザーデータ（メールアドレス等）を
/// 含みうるため送らない（ios / android のパスもクラス名と位置だけ）。
String _typeName(Widget widget) => widget.runtimeType.toString();

String? _buildPath(Element chosen, int max) {
  if (max <= 0) return null;
  final names = <String>[];
  chosen.visitAncestorElements((e) {
    final w = e.widget;
    final isComponent = e is ComponentElement;
    final isPrivate = w.runtimeType.toString().startsWith('_');
    if (isComponent && !isPrivate) names.add(_typeName(w));
    return names.length < 6;
  });
  final parts = [...names.reversed, _typeName(chosen.widget)];
  var path = parts.join(' > ');
  // 長すぎるときは根側を捨てる（葉に近い方が情報量が多い）。
  if (path.length > max) {
    path = path.substring(path.length - max);
    final first = path.codeUnitAt(0);
    if (first >= 0xDC00 && first <= 0xDFFF) path = path.substring(1);
  }
  return sanitizeTargetString(path, max);
}
