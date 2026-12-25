import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'theme.dart';

/// Two cards side by side, both as tall as the taller one.
///
/// Neither `IntrinsicHeight` nor a `Table` row does this for cards whose
/// figures ease their own height as they land ([SettlingHeight]): both pin a
/// card to an exact height, the card then resizes inside it unnoticed, and its
/// last line is clipped until the ease ends. This lays both out again whenever
/// either one moves.
class LevelPair extends MultiChildRenderObjectWidget {
  const LevelPair({super.key, required super.children})
      : assert(children.length == 2);

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderLevelPair(Directionality.of(context));

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderLevelPair).dir = Directionality.of(context);
}

class _Slot extends ContainerBoxParentData<RenderBox> {}

class _RenderLevelPair extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _Slot>,
        RenderBoxContainerDefaultsMixin<RenderBox, _Slot> {
  _RenderLevelPair(this._dir);

  TextDirection _dir;
  set dir(TextDirection v) {
    if (v == _dir) return;
    _dir = v;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _Slot) child.parentData = _Slot();
  }

  @override
  void performLayout() {
    final w = (constraints.maxWidth - S.x3) / 2;
    final pair = [firstChild!, lastChild!];
    for (final b in pair) {
      b.layout(BoxConstraints.tightFor(width: w), parentUsesSize: true);
    }
    final h = math.max(pair[0].size.height, pair[1].size.height);
    for (final b in pair) {
      if (b.size.height == h) continue;
      // The hair of slack keeps these from being TIGHT constraints, which
      // would stop the card telling this row that its height has changed.
      b.layout(
          BoxConstraints(
              minWidth: w, maxWidth: w, minHeight: h, maxHeight: h + .001),
          parentUsesSize: true);
    }
    final ltr = _dir == TextDirection.ltr;
    for (final (i, b) in pair.indexed) {
      (b.parentData! as _Slot).offset =
          Offset((i == 0) == ltr ? 0 : w + S.x3, 0);
    }
    size = constraints.constrain(Size(constraints.maxWidth, h));
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}
