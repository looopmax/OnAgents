import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Flutter's default iOS scroll node has no label and isolates its children.
/// Keep the viewport and gestures native to Scrollable, but name its AX region.
class SettingsScroll extends StatelessWidget {
  const SettingsScroll({super.key, required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (Theme.of(context).platform != TargetPlatform.iOS) {
      return SingleChildScrollView(child: child);
    }
    return Scrollable(
      controller: PrimaryScrollController.maybeOf(context),
      excludeFromSemantics: true,
      viewportBuilder: (context, offset) => _NamedViewport(
        title: title,
        child: Viewport(
          offset: offset,
          slivers: [SliverToBoxAdapter(child: child)],
        ),
      ),
    );
  }
}

class _NamedViewport extends SingleChildRenderObjectWidget {
  const _NamedViewport({required this.title, required super.child});

  final String title;

  @override
  _ScrollRegion createRenderObject(BuildContext context) => _ScrollRegion(
    Scrollable.of(context).position,
    title,
    Directionality.of(context),
  );

  @override
  void updateRenderObject(BuildContext context, _ScrollRegion renderObject) {
    renderObject.update(
      Scrollable.of(context).position,
      title,
      Directionality.of(context),
    );
  }
}

class _ScrollRegion extends RenderProxyBox {
  _ScrollRegion(this.position, this.title, this.direction);

  ScrollPosition position;
  String title;
  TextDirection direction;

  void update(ScrollPosition next, String label, TextDirection textDirection) {
    if (attached) position.removeListener(markNeedsSemanticsUpdate);
    position = next;
    title = label;
    direction = textDirection;
    if (attached) position.addListener(markNeedsSemanticsUpdate);
    markNeedsSemanticsUpdate();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    position.addListener(markNeedsSemanticsUpdate);
  }

  @override
  void detach() {
    position.removeListener(markNeedsSemanticsUpdate);
    super.detach();
  }

  void page(AxisDirection direction) {
    ScrollAction().invoke(
      ScrollIntent(direction: direction, type: ScrollIncrementType.page),
      position.context.notificationContext,
    );
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    config
      ..isSemanticBoundary = true
      ..explicitChildNodes = true
      ..textDirection = direction
      ..label = '$title，设置详情';
    if (!position.haveDimensions) return;
    config
      ..hasImplicitScrolling = position.physics.allowImplicitScrolling
      ..scrollPosition = position.pixels
      ..scrollExtentMin = position.minScrollExtent
      ..scrollExtentMax = position.maxScrollExtent;
    if (position.extentAfter > 0) {
      config.onScrollUp = () => page(AxisDirection.down);
    }
    if (position.extentBefore > 0) {
      config.onScrollDown = () => page(AxisDirection.up);
    }
    if (position.maxScrollExtent > position.minScrollExtent &&
        position.physics.allowImplicitScrolling) {
      config.onScrollToOffset = (target) => position.jumpTo(target.dy);
    }
  }
}
