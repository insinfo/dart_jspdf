/// Stacking contexts and paint effects — port of html2canvas
/// `render/stacking-context.ts` and `render/effects.ts`.
library;

import '../core.dart';
import '../css/declaration.dart';
import '../css/counter.dart';
import '../dom/containers.dart';
import 'paths.dart';

/// Effect targets (bit flags).
abstract final class EffectTarget {
  /// Background and borders.
  static const int backgroundBorders = 1 << 1;

  /// Content (text, replaced elements).
  static const int content = 1 << 2;
}

/// Base class of element effects.
sealed class ElementEffect {
  /// [EffectTarget] bits.
  final int target;

  const ElementEffect(this.target);
}

/// `transform` effect.
class TransformEffect extends ElementEffect {
  /// Origin x.
  final double offsetX;

  /// Origin y.
  final double offsetY;

  /// Matrix `[a, b, c, d, e, f]`.
  final CssMatrix matrix;

  /// Creates a transform effect.
  const TransformEffect(this.offsetX, this.offsetY, this.matrix)
      : super(EffectTarget.backgroundBorders | EffectTarget.content);
}

/// Clip (overflow) effect.
class ClipEffect extends ElementEffect {
  /// Clip path.
  final List<PathSegment> path;

  /// Creates a clip effect.
  const ClipEffect(this.path, int target) : super(target);
}

/// `opacity` effect.
class OpacityEffect extends ElementEffect {
  /// Opacity (0..1).
  final double opacity;

  /// Creates an opacity effect.
  const OpacityEffect(this.opacity)
      : super(EffectTarget.backgroundBorders | EffectTarget.content);
}

/// An element prepared for painting.
class ElementPaint {
  /// Container.
  final ElementContainer container;

  /// Parent paint (null for the root).
  final ElementPaint? parent;

  /// Own effects.
  final List<ElementEffect> effects = <ElementEffect>[];

  /// Box curves.
  final BoundCurves curves;

  /// List marker text, for list items.
  String? listValue;

  /// Creates the paint object and its effects.
  ElementPaint(this.container, this.parent) : curves = BoundCurves(container) {
    final CssParsedDeclaration styles = container.styles;
    if (styles.opacity < 1) effects.add(OpacityEffect(styles.opacity));

    final CssMatrix? matrix = styles.transform;
    if (matrix != null) {
      final double offsetX =
          container.bounds.left + styles.transformOrigin[0].number;
      final double offsetY =
          container.bounds.top + styles.transformOrigin[1].number;
      effects.add(TransformEffect(offsetX, offsetY, matrix));
    }

    if (styles.overflowX != Overflow.visible) {
      final List<PathSegment> borderBox = calculateBorderBoxPath(curves);
      final List<PathSegment> padding = calculatePaddingBoxPath(curves);
      if (equalPath(borderBox, padding)) {
        effects.add(ClipEffect(
            borderBox, EffectTarget.backgroundBorders | EffectTarget.content));
      } else {
        effects.add(ClipEffect(borderBox, EffectTarget.backgroundBorders));
        effects.add(ClipEffect(padding, EffectTarget.content));
      }
    }
  }

  /// Effects (own and inherited) that apply to [target].
  List<ElementEffect> getEffects(int target) {
    bool inFlow = container.styles.position != CssPosition.absolute &&
        container.styles.position != CssPosition.fixed;
    ElementPaint? parent = this.parent;
    final List<ElementEffect> result = List<ElementEffect>.of(effects);
    while (parent != null) {
      final List<ElementEffect> croplessEffects =
          parent.effects.where((ElementEffect e) => e is! ClipEffect).toList();
      if (inFlow ||
          parent.container.styles.position != CssPosition.static ||
          parent.parent == null) {
        result.insertAll(0, croplessEffects);
        inFlow = parent.container.styles.position != CssPosition.absolute &&
            parent.container.styles.position != CssPosition.fixed;
        if (parent.container.styles.overflowX != Overflow.visible) {
          final List<PathSegment> borderBox =
              calculateBorderBoxPath(parent.curves);
          final List<PathSegment> padding =
              calculatePaddingBoxPath(parent.curves);
          if (!equalPath(borderBox, padding)) {
            result.insert(
                0,
                ClipEffect(padding,
                    EffectTarget.backgroundBorders | EffectTarget.content));
          }
        }
      } else {
        result.insertAll(0, croplessEffects);
      }
      parent = parent.parent;
    }
    return result
        .where((ElementEffect e) => containsFlag(e.target, target))
        .toList();
  }
}

/// A stacking context (CSS 2.1 Appendix E painting layers).
class StackingContext {
  /// Element forming the context.
  final ElementPaint element;

  /// Children with negative z-index.
  final List<StackingContext> negativeZIndex = <StackingContext>[];

  /// Positioned/opacity/transformed children with z-index 0/auto.
  final List<StackingContext> zeroOrAutoZIndexOrTransformedOrOpacity =
      <StackingContext>[];

  /// Children with positive z-index.
  final List<StackingContext> positiveZIndex = <StackingContext>[];

  /// Non-positioned floats.
  final List<StackingContext> nonPositionedFloats = <StackingContext>[];

  /// Non-positioned inline-level stacking contexts.
  final List<StackingContext> nonPositionedInlineLevel = <StackingContext>[];

  /// Inline-level descendants.
  final List<ElementPaint> inlineLevel = <ElementPaint>[];

  /// Block-level descendants.
  final List<ElementPaint> nonInlineLevel = <ElementPaint>[];

  /// Creates a stacking context.
  StackingContext(this.element);
}

void _parseStackTree(ElementPaint parent, StackingContext stackingContext,
    StackingContext realStackingContext, List<ElementPaint> listItems) {
  for (final ElementContainer child in parent.container.elements) {
    final bool treatAsRealStackingContext =
        containsFlag(child.flags, ContainerFlags.createsRealStackingContext);
    final bool createsStackingContext =
        containsFlag(child.flags, ContainerFlags.createsStackingContext);
    final ElementPaint paintContainer = ElementPaint(child, parent);
    if (containsFlag(child.styles.display, Display.listItem)) {
      listItems.add(paintContainer);
    }
    final List<ElementPaint> listOwnerItems =
        containsFlag(child.flags, ContainerFlags.isListOwner)
            ? <ElementPaint>[]
            : listItems;

    if (treatAsRealStackingContext || createsStackingContext) {
      final StackingContext parentStack =
          treatAsRealStackingContext || child.styles.isPositioned()
              ? realStackingContext
              : stackingContext;
      final StackingContext stack = StackingContext(paintContainer);

      if (child.styles.isPositioned() ||
          child.styles.opacity < 1 ||
          child.styles.isTransformed()) {
        final double order = child.styles.zIndex.order;
        if (order < 0) {
          int index = 0;
          for (int i = 0; i < parentStack.negativeZIndex.length; i++) {
            final StackingContext current = parentStack.negativeZIndex[i];
            if (order > current.element.container.styles.zIndex.order) {
              index = i;
            } else if (index > 0) {
              break;
            }
          }
          parentStack.negativeZIndex.insert(index, stack);
        } else if (order > 0) {
          int index = 0;
          for (int i = 0; i < parentStack.positiveZIndex.length; i++) {
            final StackingContext current = parentStack.positiveZIndex[i];
            if (order >= current.element.container.styles.zIndex.order) {
              index = i + 1;
            } else if (index > 0) {
              break;
            }
          }
          parentStack.positiveZIndex.insert(index, stack);
        } else {
          parentStack.zeroOrAutoZIndexOrTransformedOrOpacity.add(stack);
        }
      } else {
        if (child.styles.isFloating()) {
          parentStack.nonPositionedFloats.add(stack);
        } else {
          parentStack.nonPositionedInlineLevel.add(stack);
        }
      }

      _parseStackTree(
          paintContainer,
          stack,
          treatAsRealStackingContext ? stack : realStackingContext,
          listOwnerItems);
    } else {
      if (child.styles.isInlineLevel()) {
        stackingContext.inlineLevel.add(paintContainer);
      } else {
        stackingContext.nonInlineLevel.add(paintContainer);
      }
      _parseStackTree(
          paintContainer, stackingContext, realStackingContext, listOwnerItems);
    }

    if (containsFlag(child.flags, ContainerFlags.isListOwner)) {
      _processListItems(child, listOwnerItems);
    }
  }
}

void _processListItems(ElementContainer owner, List<ElementPaint> elements) {
  int numbering = owner is OlElementContainer ? owner.start : 1;
  final bool reversed = owner is OlElementContainer && owner.reversed;
  for (final ElementPaint item in elements) {
    final ElementContainer container = item.container;
    if (container is LiElementContainer && container.value != 0) {
      numbering = container.value;
    }
    item.listValue =
        createCounterText(numbering, container.styles.listStyleType, true);
    numbering += reversed ? -1 : 1;
  }
}

/// Builds the stacking context tree of [container].
StackingContext parseStackingContexts(ElementContainer container) {
  final ElementPaint paintContainer = ElementPaint(container, null);
  final StackingContext root = StackingContext(paintContainer);
  final List<ElementPaint> listItems = <ElementPaint>[];
  _parseStackTree(paintContainer, root, root, listItems);
  _processListItems(paintContainer.container, listItems);
  return root;
}
