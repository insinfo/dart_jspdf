part of 'context2d.dart';

// ============================================================================
// Porter-Duff compositing (globalCompositeOperation)
// ============================================================================
//
// PDF only knows "source-over" (optionally with a blend mode), so the
// Porter-Duff operators of the canvas are emulated in vector form with the
// PDF 1.4 transparency model:
//
// 1. Everything emitted on the page so far (by Context2D *and* by plain
//    JsPdf calls: the canvas is the page) is moved into a transparency group
//    form XObject D. The drawing operation itself is recorded into a second
//    form S (with its clip, alpha, gradient masks, ...).
// 2. The captured content is replaced by a composition of D and S painted
//    through soft masks built from the alpha of the forms (`/S /Alpha`),
//    inverted with a `/TR` transfer function for the (1 − α) factors.
// 3. The graphics state left by the captured content (colors, line width,
//    ExtGStates, `cm`, open `q` levels, text state) is replayed after the
//    composition and in front of S, so later content renders unchanged.
//
// With a = αS and b = αD (premultiplied colors), canvas compositing is
// `result = Fa·S + Fb·D`. Single-term operators are exact:
//
//   source-in        S | αD              destination-in    D | αS
//   source-out       S | 1−αD            destination-out   D | 1−αS
//   copy             S                   destination-over  S, then D over it
//
// Two-term operators are painted as two masked layers with "over":
//
//   source-atop      D | 1−αS^N, then S | αD
//   destination-atop S | 1−αD^N, then D | αS
//   xor              D | 1−αS,   then S | 1−αD
//
// "over" attenuates the lower layer by (1 − alpha of the upper layer), so a
// two-layer emulation is exact whenever one of αS/αD is 0 or 1 at a pixel
// (opaque shapes, globalAlpha on either side, antialiased edges crossing an
// opaque interior). The step function 1 − x^N (N = 1000) is the limit of the
// exact mask (1 − a)/(1 − ab) at b = 1 and a = 1 at the same time; only
// pixels where both alphas are fractional (antialiased edges crossing each
// other, two semi-transparent layers) deviate slightly.
//
// `lighter` (plus) has no PDF equivalent: it is approximated by painting S
// with `/BM /Screen` over D inside an isolated group (exact where the
// colors do not overlap per channel, e.g. red + blue, or where either side
// is transparent; overlapping channels saturate like screen instead of
// clamping the sum, and alpha is the union instead of the clamped sum).
//
// Canvas compositing only happens inside the clipping region: S is always
// clipped, so operators that keep D where S is transparent need nothing
// else; the others (copy, source-in, source-out, destination-in,
// destination-atop) additionally keep D outside the clip through a
// luminosity mask of the clip path.
//
// Repeated captures nest: D(n+1) contains the composition of D(n). Using
// the alpha of D(n) as a mask *and* D(n) as content would make the
// rendering cost double at each level, so the alpha of the destination is
// tracked separately as a chain of gray luminosity forms (each derived from
// the previous one with a single reference: union, product, `/BM
// /Difference` for xor/source-out). Every capture then references the
// previous destination at most once as content and the alpha chain at most
// twice, keeping the rendering cost polynomial.

/// Porter-Duff operators emulated with transparency groups and soft masks.
const Set<String> _porterDuffOperations = <String>{
  'source-in',
  'source-out',
  'source-atop',
  'destination-over',
  'destination-in',
  'destination-out',
  'destination-atop',
  'xor',
  'copy',
  'lighter',
};

/// Operators whose result over a transparent destination is the source.
const Set<String> _sourceOverTransparent = <String>{
  'source-out',
  'destination-over',
  'destination-atop',
  'xor',
  'copy',
  'lighter',
};

/// Gray alpha-chain forms up to this many lines are inlined into the next
/// one instead of nested (bounded content growth, fewer nesting levels).
const int _inlineGrayLimit = 48;

/// Exponent of the step transfer function `1 − x^N` used by the atop
/// operators (≈ 1 below full opacity, 0 at full opacity).
const int _compositeStepExponent = 1000;

/// Transfer function applied to a soft mask.
enum _MaskKind {
  /// Mask values as they are.
  normal,

  /// `1 − x`.
  inverse,

  /// `1 − x^N` (see [_compositeStepExponent]).
  step,
}

/// A transparency group form XObject created by a composite operation.
///
/// The object is written lazily (once per document build) by the first
/// resource writer that needs it: an `/XObject` entry or an `/ExtGState`
/// soft mask referencing it. The content of alpha-chain forms is built
/// lazily too (on first reference), since most of them are never used.
class _CompositeForm {
  /// Unique resource cache key.
  final String key;

  /// Bounding box `[x1 y1 x2 y2]` in PDF points.
  final List<double> bbox;

  /// Whether the group is isolated (`/I true`).
  final bool isolated;

  /// Whether the form is an opaque gray luminosity mask source.
  final bool gray;

  List<String>? _content;
  List<String> Function()? _build;
  int _generation = -1;
  int _objectId = 0;

  _CompositeForm(
    this.key,
    this.bbox, {
    List<String>? content,
    List<String> Function()? build,
    this.isolated = false,
    this.gray = false,
  })  : _content = content,
        _build = build;

  /// Content stream lines. The first access runs the lazy builder, which
  /// may register resources: it must happen before the document build.
  List<String> get content {
    final List<String> Function()? build = _build;
    if (build != null) {
      _build = null;
      _content = build();
    }
    return _content ?? const <String>[];
  }

  /// Object number of the form in the build [generation], writing it on
  /// first use.
  int objectId(PdfDocumentBuilder out, int generation) {
    if (_generation == generation) return _objectId;
    final List<String> lines = content;
    final int id = out.newObject();
    final String group = '<< /Type /Group /S /Transparency'
        '${isolated ? ' /I true' : ''}${gray ? ' /CS /DeviceGray' : ''} >>';
    out.putStream(
      data: lines.isEmpty ? '%' : lines.join('\n'),
      objectId: id,
      additionalKeyValues: <Map<String, String>>[
        <String, String>{'key': 'Type', 'value': '/XObject'},
        <String, String>{'key': 'Subtype', 'value': '/Form'},
        <String, String>{
          'key': 'BBox',
          'value': '[${bbox.map(_pdfNum).join(' ')}]',
        },
        <String, String>{'key': 'Group', 'value': group},
        <String, String>{
          'key': 'Resources',
          'value': '${out.resourceDictionaryObjId} 0 R',
        },
      ],
    );
    out.out('endobj');
    _generation = generation;
    _objectId = id;
    return id;
  }
}

/// Alpha channel of some content: the alpha of a content form (`/S
/// /Alpha`) or an opaque gray form whose luminosity is the alpha.
class _AlphaSource {
  /// The form.
  final _CompositeForm form;

  /// Whether [form] is a gray luminosity form.
  final bool luminosity;

  /// Cached gray rendering of a non-luminosity source.
  _CompositeForm? grayForm;

  _AlphaSource(this.form, {this.luminosity = false});
}

/// The composition emitted at the start of a page by the last composite
/// operation, with the alpha of its result.
class _PageComposite {
  /// The composition lines (expected unchanged at the start
  /// of the page at the next capture).
  final List<String> ops;

  /// Alpha of the composition result.
  final _AlphaSource alpha;

  /// The composite operation.
  final String operation;

  /// The source form (extended in place by merged operations).
  final _CompositeForm source;

  _PageComposite(this.ops, this.alpha, this.operation, this.source);
}

/// Operators whose consecutive applications merge into one source:
/// `(D ⊖ S1) ⊖ S2 = D ⊖ (S1 ∪ S2)` for destination-out and
/// `S2 atop (S1 atop D) = (S2 over S1) atop D`. Merging keeps the form
/// nesting depth constant for runs such as eraser strokes.
const Set<String> _mergeableOperations = <String>{
  'destination-out',
  'source-atop',
};

/// Last composition of each page content list.
final Expando<_PageComposite> _pageComposites =
    Expando<_PageComposite>('context2d.composite');

/// Builds the forms, soft masks and operators of one composite operation.
class _Compositor {
  final Context2D context;
  final JsPdf doc;

  /// Page bounding box in PDF points.
  final List<double> bbox;

  /// Page-level clip operators of the operation (without `q`).
  final List<String> clipOps;

  /// `x y w h re f` covering the page.
  final String rect;

  _Compositor(this.context, this.doc, this.bbox, this.clipOps)
      : rect = '${_pdfNum(bbox[0])} ${_pdfNum(bbox[1])} '
            '${_pdfNum(bbox[2] - bbox[0])} ${_pdfNum(bbox[3] - bbox[1])} '
            're f';

  String _nextKey() {
    final int serial =
        ((doc.pluginData['context2d.compositeSerial'] as int?) ?? 0) + 1;
    doc.pluginData['context2d.compositeSerial'] = serial;
    return 'composite|$serial';
  }

  /// A content form (isolated transparency group).
  ///
  /// Isolated and non-isolated groups are equivalent for normal blending,
  /// but viewers (poppler) composite semi-transparent content of
  /// non-isolated groups twice over the backdrop. Isolation also matches
  /// the canvas for captured blend-mode content (blended against the
  /// transparent canvas instead of the paper).
  _CompositeForm form(List<String> content) =>
      _CompositeForm(_nextKey(), bbox, content: content, isolated: true);

  /// A lazily built opaque gray form (black background + [build] ops) used
  /// as a luminosity alpha source.
  _AlphaSource gray(List<String> Function() build) => _AlphaSource(
        _CompositeForm(_nextKey(), bbox,
            build: () => <String>['0 g', rect, ...build()], gray: true),
        luminosity: true,
      );

  /// Registers [form] as an XObject and returns its name.
  String xObject(_CompositeForm form) {
    form.content;
    return context._registerResource(
        'XObject',
        'C2dX',
        form.key,
        (PdfDocumentBuilder out) =>
            form.objectId(out, context._buildGeneration))!;
  }

  /// Registers the soft mask ExtGState of [source] and returns its name.
  String mask(_AlphaSource source, [_MaskKind kind = _MaskKind.normal]) {
    source.form.content;
    return context._registerResource(
      'ExtGState',
      'C2dMk',
      '${source.form.key}|${kind.name}',
      (PdfDocumentBuilder out) => _writeCompositeMask(
          out,
          source.form.objectId(out, context._buildGeneration),
          source.luminosity,
          kind),
    )!;
  }

  /// Name of a blend mode ExtGState.
  String blend(String mode) => context._registerResource(
      'ExtGState',
      'C2dBM',
      'blend|$mode',
      (PdfDocumentBuilder out) => _writeBlendModeGState(out, mode))!;

  /// Paints [form], through the soft mask [mask] when given.
  String paint(_CompositeForm form,
      [_AlphaSource? maskSource, _MaskKind kind = _MaskKind.normal]) {
    final String name = xObject(form);
    if (maskSource == null) return 'q /$name Do Q';
    return 'q /${mask(maskSource, kind)} gs /$name Do Q';
  }

  /// Paints white over the page through the soft mask of [source].
  String white(_AlphaSource source, [_MaskKind kind = _MaskKind.normal]) =>
      'q /${mask(source, kind)} gs 1 g $rect Q';

  /// Operators painting the alpha of [source] as opaque gray: the content
  /// of a small gray form is inlined (no extra nesting level), larger ones
  /// are painted as a form.
  List<String> grayOps(_AlphaSource source) {
    if (!source.luminosity) return <String>['0 g', rect, white(source)];
    final List<String> content = source.form.content;
    if (content.length <= _inlineGrayLimit) return content;
    return <String>[paint(source.form)];
  }

  /// Opaque gray form whose luminosity is the alpha of [source].
  _CompositeForm grayOf(_AlphaSource source) {
    if (source.luminosity) return source.form;
    return source.grayForm ??= gray(() => <String>[white(source)]).form;
  }

  /// Luminosity mask: 1 outside the clip, 0 (or the alpha of [inside])
  /// inside it.
  _AlphaSource clipMask({_AlphaSource? inside}) => _AlphaSource(
        _CompositeForm(
          _nextKey(),
          bbox,
          build: () => <String>[
            '1 g',
            rect,
            'q',
            ...clipOps,
            '0 g',
            rect,
            if (inside != null) white(inside),
            'Q',
          ],
          gray: true,
        ),
        luminosity: true,
      );
}

/// Tracks the graphics state set by PDF content stream lines.
///
/// Used when page content is moved into a form XObject: the state that the
/// content left active (line width, colors, ExtGStates, text state, `cm`,
/// open `q` levels) would otherwise be reset by the form, so it is replayed
/// after the composition and in front of the source form.
class _ContentStateTracker {
  static const int _normal = 0;
  static const int _string = 1;
  static const int _hex = 2;
  static const int _comment = 3;
  static const int _inlineData = 4;

  static const Set<String> _simpleStateOperators = <String>{
    'w', 'J', 'j', 'M', 'd', 'ri', 'i', //
    'Tc', 'Tw', 'Tz', 'TL', 'Tf', 'Tr', 'Ts',
  };

  static const Set<String> _paintOperators = <String>{
    'f', 'F', 'f*', 'B', 'B*', 'b', 'b*', 'S', 's', 'sh', 'Do', //
    'Tj', 'TJ', "'", '"',
  };

  /// State of every open `q` level (level 0 is the page level). Keys are
  /// state categories; values are the operator lines, in setting order.
  final List<Map<String, String>> _levels = <Map<String, String>>[
    <String, String>{},
  ];
  final List<String> _operands = <String>[];
  final StringBuffer _token = StringBuffer();
  final StringBuffer _raw = StringBuffer();
  int _state = _normal;
  int _stringDepth = 0;
  bool _escape = false;
  int _nest = 0;
  int _cmSerial = 0;

  /// Path construction operators since the last painting operator, and the
  /// pending clipping operator (`W`/`W*`): clipping paths written directly
  /// on the page (jsPDF `clip()`) are part of the replayed state.
  final List<String> _pathOps = <String>[];
  String? _clipOp;
  int _clipSerial = 0;
  int _p1 = 32;
  int _p2 = 32;
  int _p3 = 32;

  /// Whether the scanned content paints anything.
  bool paints = false;

  /// Number of `q` levels left open by the scanned content.
  int get depth => _levels.length - 1;

  /// Scans `lines[start..end)` (joined by newlines, like the page content
  /// stream).
  void addAll(List<String> lines, [int start = 0, int? end]) {
    final int stop = end ?? lines.length;
    for (int i = start; i < stop; i++) {
      _scan(lines[i]);
      _char(10, '', 0);
    }
  }

  /// Operators that re-establish the current state from the default page
  /// state, including the open `q` levels.
  List<String> replay() {
    final List<String> out = <String>[];
    Map<String, String> parent = const <String, String>{};
    for (int level = 0; level < _levels.length; level++) {
      if (level > 0) out.add('q');
      final Map<String, String> current = _levels[level];
      for (final MapEntry<String, String> entry in current.entries) {
        if (parent[entry.key] != entry.value) out.add(entry.value);
      }
      parent = current;
    }
    return out;
  }

  void _scan(String text) {
    for (int i = 0; i < text.length; i++) {
      i = _char(text.codeUnitAt(i), text, i);
    }
  }

  static bool _isWhite(int c) =>
      c == 32 || c == 10 || c == 13 || c == 9 || c == 12 || c == 0;

  static bool _isDelimiter(int c) =>
      c == 0x28 ||
      c == 0x29 ||
      c == 0x3c ||
      c == 0x3e ||
      c == 0x5b ||
      c == 0x5d ||
      c == 0x7b ||
      c == 0x7d ||
      c == 0x2f ||
      c == 0x25;

  /// Processes the character [c] at [i] of [text]; returns the index of the
  /// last consumed character.
  int _char(int c, String text, int i) {
    switch (_state) {
      case _comment:
        if (c == 10 || c == 13) _state = _normal;
        return i;
      case _string:
        if (_escape) {
          _escape = false;
        } else if (c == 0x5c) {
          _escape = true;
        } else if (c == 0x28) {
          _stringDepth++;
        } else if (c == 0x29 && --_stringDepth == 0) {
          _state = _normal;
          _operand('()');
        }
        return i;
      case _hex:
        if (c == 0x3e) {
          _state = _normal;
          _operand('<>');
        }
        return i;
      case _inlineData:
        if ((_isWhite(c) || _isDelimiter(c)) &&
            _p1 == 0x49 &&
            _p2 == 0x45 &&
            _isWhite(_p3)) {
          _state = _normal;
          paints = true;
          _operands.clear();
        }
        _p3 = _p2;
        _p2 = _p1;
        _p1 = c;
        return i;
    }
    if (_isWhite(c)) {
      _flush();
      return i;
    }
    final int next = i + 1 < text.length ? text.codeUnitAt(i + 1) : -1;
    switch (c) {
      case 0x25: // %
        _flush();
        _state = _comment;
        return i;
      case 0x28: // (
        _flush();
        _state = _string;
        _stringDepth = 1;
        return i;
      case 0x3c: // <
        _flush();
        if (next == 0x3c) {
          _open('<<');
          return i + 1;
        }
        _state = _hex;
        return i;
      case 0x3e: // >
        _flush();
        if (next == 0x3e) {
          _close('>>');
          return i + 1;
        }
        return i;
      case 0x5b: // [
        _flush();
        _open('[');
        return i;
      case 0x5d: // ]
        _flush();
        _close(']');
        return i;
      case 0x7b: // {
      case 0x7d: // }
        _flush();
        return i;
      case 0x2f: // /
        _flush();
        _token.writeCharCode(c);
        return i;
    }
    _token.writeCharCode(c);
    return i;
  }

  void _open(String delimiter) {
    _nest++;
    _raw.write(delimiter);
  }

  void _close(String delimiter) {
    if (_nest == 0) return;
    _raw.write(delimiter);
    _nest--;
    if (_nest == 0) {
      _operands.add(_raw.toString());
      _raw.clear();
    }
  }

  void _operand(String value) {
    if (_nest > 0) {
      _raw
        ..write(value)
        ..write(' ');
    } else {
      _operands.add(value);
    }
  }

  void _flush() {
    if (_token.isEmpty) return;
    final String token = _token.toString();
    _token.clear();
    final int first = token.codeUnitAt(0);
    final bool operand = first == 0x2f ||
        (first >= 0x30 && first <= 0x39) ||
        first == 0x2b ||
        first == 0x2d ||
        first == 0x2e ||
        token == 'true' ||
        token == 'false' ||
        token == 'null';
    if (operand || _nest > 0) {
      _operand(token);
      return;
    }
    _operator(token);
    _operands.clear();
  }

  void _set(String key, String line) {
    final Map<String, String> level = _levels.last;
    level.remove(key);
    level[key] = line;
  }

  void _operator(String op) {
    String line() => <String>[..._operands, op].join(' ');
    switch (op) {
      case 'q':
        _levels.add(Map<String, String>.of(_levels.last));
        return;
      case 'Q':
        if (_levels.length > 1) _levels.removeLast();
        return;
      case 'cm':
        _set('cm#${_cmSerial++}', line());
        return;
      case 'gs':
        _set('gs ${_operands.isEmpty ? '' : _operands.last}', line());
        return;
      case 'CS':
        _levels.last.remove('SC');
        _set('CS', line());
        return;
      case 'cs':
        _levels.last.remove('sc');
        _set('cs', line());
        return;
      case 'SC':
      case 'SCN':
        _set('SC', line());
        return;
      case 'sc':
      case 'scn':
        _set('sc', line());
        return;
      case 'G':
      case 'RG':
      case 'K':
        _levels.last.remove('CS');
        _set('SC', line());
        return;
      case 'g':
      case 'rg':
      case 'k':
        _levels.last.remove('cs');
        _set('sc', line());
        return;
      case 'ID':
        _state = _inlineData;
        _p1 = _p2 = _p3 = 32;
        return;
    }
    if (_pathConstructionOperators.contains(op)) {
      _pathOps.add(line());
      return;
    }
    if (op == 'W' || op == 'W*') {
      _clipOp = op;
      return;
    }
    if (op == 'n' || _pathPaintingOperators.contains(op)) {
      if (_clipOp != null && _pathOps.isNotEmpty) {
        _set('clip#${_clipSerial++}',
            <String>[..._pathOps, _clipOp!, 'n'].join('\n'));
      }
      _pathOps.clear();
      _clipOp = null;
    }
    if (_simpleStateOperators.contains(op)) {
      _set(op, line());
    } else if (_paintOperators.contains(op)) {
      paints = true;
    }
  }

  static const Set<String> _pathConstructionOperators = <String>{
    'm', 'l', 'c', 'v', 'y', 'h', 're', //
  };

  static const Set<String> _pathPaintingOperators = <String>{
    'f', 'F', 'f*', 'B', 'B*', 'b', 'b*', 'S', 's', //
  };
}

/// Porter-Duff compositing of drawing operations (see the file comment).
extension _Context2DCompositing on Context2D {
  /// Runs [emit] (one self-contained drawing block on the current page of
  /// [target]) with the current `globalCompositeOperation`.
  ///
  /// Source-over and blend modes run [emit] directly. Porter-Duff operators
  /// capture the page content emitted so far and the block into form
  /// XObjects and replace them with their composition. [enabled] false
  /// (clearRect) always paints directly.
  void _composite(_PageTarget target, void Function() emit,
      {bool enabled = true}) {
    final String operation = globalCompositeOperation;
    final JsPdf? doc = _doc;
    if (!enabled || doc == null || !_porterDuffOperations.contains(operation)) {
      emit();
      return;
    }
    final PdfDocumentBuilder internal = doc.internal;
    final int pageNumber = internal.currentPage;
    if (pageNumber < 1 ||
        pageNumber >= internal.pages.length ||
        pageNumber >= internal.pagesContext.length) {
      emit();
      return;
    }
    final List<String> page = internal.pages[pageNumber];
    final List<String> destination = List<String>.of(page);
    page.clear();
    bool emitted = false;
    try {
      emit();
      emitted = true;
    } finally {
      if (!emitted) page.insertAll(0, destination);
    }
    if (page.isEmpty) {
      page.addAll(destination);
      return;
    }
    final List<String> source = List<String>.of(page);
    page.clear();

    // The page may start with the composition of the previous capture.
    final _PageComposite? previous = _pageComposites[page];
    int compositionLength = 0;
    if (previous != null && destination.length >= previous.ops.length) {
      compositionLength = previous.ops.length;
      for (int i = 0; i < compositionLength; i++) {
        if (destination[i] != previous.ops[i]) {
          compositionLength = 0;
          break;
        }
      }
    }
    final _ContentStateTracker tracker = _ContentStateTracker()
      ..addAll(destination, 0, compositionLength);
    tracker.paints = false;
    tracker.addAll(destination, compositionLength);
    final bool restPaints = tracker.paints;
    if (compositionLength == 0 && !restPaints) {
      // Transparent destination: the result is the source or nothing.
      _pageComposites[page] = null;
      page.addAll(destination);
      if (_sourceOverTransparent.contains(operation)) page.addAll(source);
      return;
    }
    final List<String> sourcePrefix = tracker.replay();
    final int depth = tracker.depth;
    tracker.addAll(source);
    final List<String> trailing = tracker.replay();
    final List<String> balance = List<String>.filled(depth, 'Q');

    if (previous != null &&
        compositionLength > 0 &&
        !restPaints &&
        depth == 0 &&
        previous.operation == operation &&
        _mergeableOperations.contains(operation)) {
      // Same operator again with nothing painted in between: extend the
      // previous source (its state lines, then the new block on top).
      previous.source.content
        ..addAll(destination.skip(compositionLength))
        ..addAll(source);
      page
        ..addAll(previous.ops)
        ..addAll(trailing);
      return;
    }

    _ensureBuildListener(doc);
    final MediaBox box = internal.pagesContext[pageNumber]!.mediaBox;
    final _Compositor c = _Compositor(
      this,
      doc,
      <double>[box.bottomLeftX, box.bottomLeftY, box.topRightX, box.topRightY],
      _blockPrefix(target, _pageMatrix(target)).sublist(1),
    );
    final bool clipped = c.clipOps.isNotEmpty;

    // Destination form and its alpha.
    final _CompositeForm d;
    final _AlphaSource alphaD;
    if (compositionLength > 0 && restPaints) {
      final _CompositeForm rest = c.form(<String>[
        for (int i = compositionLength; i < destination.length; i++)
          destination[i],
        ...balance,
      ]);
      d = c.form(<String>[...previous!.ops, c.paint(rest)]);
      alphaD = c.gray(() => <String>[
            ...c.grayOps(previous.alpha),
            c.white(_AlphaSource(rest)),
          ]);
    } else {
      d = c.form(destination..addAll(balance));
      alphaD = compositionLength > 0 ? previous!.alpha : _AlphaSource(d);
    }
    final _CompositeForm s = c.form(<String>[
      ...sourcePrefix,
      ...source,
      ...balance,
    ]);
    final _AlphaSource alphaS = _AlphaSource(s);

    final List<String> ops = <String>[];
    _AlphaSource alpha = alphaD;
    switch (operation) {
      case 'copy':
        final _AlphaSource? outside = clipped ? c.clipMask() : null;
        if (outside != null) ops.add(c.paint(d, outside));
        ops.add(c.paint(s));
        alpha = c.gray(() => <String>[
              if (outside != null) c.paint(c.grayOf(alphaD), outside),
              c.white(alphaS),
            ]);
        break;
      case 'source-in':
        if (clipped) ops.add(c.paint(d, c.clipMask()));
        ops.add(c.paint(s, alphaD));
        alpha = c.gray(() => <String>[
              c.paint(c.grayOf(alphaD),
                  clipped ? c.clipMask(inside: alphaS) : alphaS),
            ]);
        break;
      case 'source-out':
        if (clipped) ops.add(c.paint(d, c.clipMask()));
        ops.add(c.paint(s, alphaD, _MaskKind.inverse));
        // b outside the clip, (1 − b)·a inside it.
        alpha = c.gray(() => <String>[
              ...c.grayOps(alphaD),
              'q',
              ...c.clipOps,
              '/${c.blend('Difference')} gs 1 g ${c.rect}',
              'Q',
              'q',
              ...c.clipOps,
              '/${c.mask(alphaS, _MaskKind.inverse)} gs 0 g ${c.rect}',
              'Q',
            ]);
        break;
      case 'source-atop':
        ops
          ..add(c.paint(d, alphaS, _MaskKind.step))
          ..add(c.paint(s, alphaD));
        break;
      case 'destination-over':
        ops
          ..add(c.paint(s))
          ..add(c.paint(d));
        alpha = c.gray(() => <String>[...c.grayOps(alphaD), c.white(alphaS)]);
        break;
      case 'destination-in':
        final _AlphaSource keep = clipped ? c.clipMask(inside: alphaS) : alphaS;
        ops.add(c.paint(d, keep));
        alpha = c.gray(() => <String>[c.paint(c.grayOf(alphaD), keep)]);
        break;
      case 'destination-out':
        ops.add(c.paint(d, alphaS, _MaskKind.inverse));
        alpha = c.gray(() => <String>[
              c.paint(c.grayOf(alphaD), alphaS, _MaskKind.inverse),
            ]);
        break;
      case 'destination-atop':
        ops
          ..add(c.paint(s, alphaD, _MaskKind.step))
          ..add(c.paint(d, clipped ? c.clipMask(inside: alphaS) : alphaS));
        alpha = c.gray(() => <String>[
              if (clipped) c.paint(c.grayOf(alphaD), c.clipMask()),
              c.white(alphaS),
            ]);
        break;
      case 'xor':
        ops
          ..add(c.paint(d, alphaS, _MaskKind.inverse))
          ..add(c.paint(s, alphaD, _MaskKind.inverse));
        // lerp(b, 1 − b, a) = a + b − 2ab.
        alpha = c.gray(() => <String>[
              ...c.grayOps(alphaD),
              'q /${c.mask(alphaS)} gs /${c.blend('Difference')} gs '
                  '1 g ${c.rect} Q',
            ]);
        break;
      case 'lighter':
        // D's content is inlined in the isolated group (one nesting level
        // per operation instead of two).
        final _CompositeForm group = c.form(<String>[
          ...d.content,
          'q /${c.blend('Screen')} gs /${c.xObject(s)} Do Q',
        ]);
        ops.add(c.paint(group));
        alpha = c.gray(() => <String>[...c.grayOps(alphaD), c.white(alphaS)]);
        break;
    }
    page
      ..addAll(ops)
      ..addAll(trailing);
    _pageComposites[page] = _PageComposite(ops, alpha, operation, s);
  }
}

/// Writes the ExtGState of a soft mask built from the form [formId].
int _writeCompositeMask(
    PdfDocumentBuilder out, int formId, bool luminosity, _MaskKind kind) {
  String transfer(int exponent) =>
      ' /TR << /FunctionType 2 /Domain [0 1] /C0 [1] /C1 [0] /N $exponent >>';
  final String tr = switch (kind) {
    _MaskKind.inverse => transfer(1),
    _MaskKind.step => transfer(_compositeStepExponent),
    _MaskKind.normal => '',
  };
  final int id = out.newObject();
  out.out('<< /Type /ExtGState /SMask << /Type /Mask '
      '/S ${luminosity ? '/Luminosity' : '/Alpha'} /G $formId 0 R$tr >> >>');
  out.out('endobj');
  return id;
}
