import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import '../core/file_download.dart';
import '../core/models.dart';
import '../core/print_layout.dart';
import '../core/repository.dart';
import '../theme.dart';
import 'common.dart';
import 'layout.dart';

/// Optional non-PDF exports of the same records shown in a preview.
typedef PreviewDownload = ({
  String label,
  IconData icon,
  Future<void> Function() save,
});

/// Read-only PDF preview with separate Print and Save PDF actions.
///
/// Mirrors the backend's `TabangPdfPreviewPage` (`tabang-wbackend`): the
/// document is rendered inside the page, **Print** opens the platform print
/// dialog, and **Save PDF** downloads the same bytes as a file. It is used for
/// two jobs:
///
///  * **Preview only** — a form still missing required information. The page
///    shows exactly what would print (blank fields read `Not provided`) and
///    the actions are disabled until the record is completed.
///  * **Confirm before printing** — records and register outputs open here
///    first so the user sees the document before printing or saving it.
///
/// The bytes are built once per selected layout and reused for the preview, Print and
/// Save PDF, without reassembling the same record.
class TabangPdfPreviewPage extends StatefulWidget {
  const TabangPdfPreviewPage({
    super.key,
    required this.title,
    required this.buildBytes,
    this.initialLandscape = false,
    this.originalPdf = false,
    this.fileName,
    this.canPrint = true,
    this.previewOnlyReason,
    this.onRemove,
    this.initialPaper = PrintPaper.a4,
    this.source,
    this.reportSnapshot,
    this.onOutput,
    this.additionalDownloads = const [],
  });

  final String title;
  final PdfBuilder buildBytes;
  final bool initialLandscape;
  final bool originalPdf;

  /// File name offered to the Save PDF download and the print dialog.
  final String? fileName;

  /// False for documents that are intentionally preview only.
  final bool canPrint;

  /// Why the document cannot be printed yet, e.g. the missing field labels.
  final String? previewOnlyReason;

  /// Optional source-document removal action. A successful removal closes
  /// this preview; callers own confirmation and persistence.
  final Future<bool> Function()? onRemove;

  final PrintPaper initialPaper;
  final ExportSource? source;
  final ReportSnapshot? reportSnapshot;
  final void Function(ExportAction, PrintPaper, bool)? onOutput;
  final List<PreviewDownload> additionalDownloads;

  @override
  State<TabangPdfPreviewPage> createState() => _TabangPdfPreviewPageState();
}

class _TabangPdfPreviewPageState extends State<TabangPdfPreviewPage> {
  late PrintPaper _paper = widget.initialPaper;
  final _actorId = TabangRepository.instance.currentUser?.id;
  late bool _landscape = widget.initialLandscape;
  PrintLayout? _layout;
  Timer? _pending;
  bool _updating = false;
  // Keep only a pair of small, completed previews for quick toggles. Never
  // share bytes or rendered pages across records or preview visits.
  final _recent = <PdfPageFormat, (PrintLayout, List<PdfPreviewPageData>)>{};
  bool _printing = false;
  bool _saving = false;
  bool _removing = false;

  /// Rasterized pages, or null while the preview is still being prepared.
  List<PdfPreviewPageData>? _pages;

  /// Why the document could not be rasterized on this device.
  Object? _error;

  @override
  void initState() {
    super.initState();
    _ensureLayout();
  }

  void _changeFormat({PrintPaper? paper, bool? landscape}) {
    final format = (paper ?? _paper).format(landscape ?? _landscape);
    if (format == _paper.format(_landscape)) return;
    _pending?.cancel();
    setState(() {
      _paper = paper ?? _paper;
      _landscape = landscape ?? _landscape;
      _error = null;
      final cached = _recent.remove(format);
      _layout = cached?.$1;
      _updating = cached == null;
      if (cached != null) {
        _recent[format] = cached;
        _showPages(cached.$2);
      } else {
        // Let the menu close before PDF generation starts on the web UI thread.
        _pending = Timer(const Duration(milliseconds: 150), _ensureLayout);
      }
    });
  }

  // Print and Save can skip the delay, but never use the previous document.
  PrintLayout _ensureLayout() {
    _pending?.cancel();
    if (_layout case final layout?) return layout;
    final layout = PrintLayout(
      _paper.format(_landscape),
      widget.buildBytes,
      original: widget.originalPdf,
    );
    _layout = layout;
    _rasterize(layout);
    return layout;
  }

  void _evict(List<PdfPreviewPageData> pages) {
    for (final page in pages) {
      page.image.evict();
    }
  }

  void _showPages(List<PdfPreviewPageData> pages) {
    final old = _pages;
    if (old != null &&
        old != pages &&
        !_recent.values.any((entry) => entry.$2 == old)) {
      _evict(old);
    }
    _pages = pages;
  }

  @override
  void dispose() {
    _pending?.cancel();
    for (final pages in {
      if (_pages != null) _pages!,
      for (final entry in _recent.values) entry.$2,
    }) {
      _evict(pages);
    }
    super.dispose();
  }

  Future<void> _rasterize(PrintLayout layout) async {
    bool current() => mounted && _layout == layout;
    try {
      final bytes = await layout.bytes;
      if (!current()) return;
      final info = await Printing.info();
      if (!current()) return;
      if (!info.canRaster) {
        throw StateError('This device cannot display a PDF preview.');
      }
      final pages = <PdfPreviewPageData>[];
      final dpi = math.min(
        144.0,
        1600 * 72 / math.max(layout.format.width, layout.format.height),
      );
      await for (final page in Printing.raster(bytes, dpi: dpi)) {
        if (!current()) return;
        final png = await page.toPng();
        if (!current()) return;
        pages.add(
          PdfPreviewPageData(
            image: MemoryImage(png),
            width: page.width,
            height: page.height,
          ),
        );
        // Retain the previous view until the first replacement is ready. Batch
        // later additions so a long ledger doesn't rebuild on every page.
        if (pages.length == 1 || pages.length % 4 == 0) {
          setState(() => _showPages(pages));
        }
      }
      if (!current()) return;
      if (pages.isEmpty) throw StateError('No PDF pages available.');
      if (pages.length <= 3 &&
          bytes.lengthInBytes <= 4 * 1024 * 1024 &&
          !layout.original) {
        _recent[layout.format] = (layout, pages);
        if (_recent.length > 2) _evict(_recent.remove(_recent.keys.first)!.$2);
      }
      setState(() => _updating = false);
    } catch (error) {
      if (current()) {
        setState(() {
          _updating = false;
          _error = error;
        });
      }
    }
  }

  // Capture settings and callbacks before any asynchronous save or system dialog.
  VoidCallback _afterOutput(ExportAction action) {
    final page = widget;
    final paper = _paper;
    final landscape = _landscape;
    return () {
      final repo = TabangRepository.instance;
      if (_actorId == null || _actorId != repo.currentUser?.id) return;
      page.onOutput?.call(action, paper, landscape);
      if (page.source case final source?) {
        repo.logDocumentExport(
          source: source,
          reportSnapshot: page.reportSnapshot,
          action: action,
          fileName: page.fileName ?? 'tabang-document.pdf',
          paper: page.originalPdf ? null : paper,
          landscape: page.originalPdf ? null : landscape,
        );
      }
    };
  }

  Future<void> _print() async {
    if (_printing || !widget.canPrint) return;
    setState(() => _printing = true);
    try {
      final record = _afterOutput(ExportAction.print);
      final printed = await _ensureLayout().printPdf(
        widget.fileName ?? 'tabang-document.pdf',
      );
      if (printed) record();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const TabangSnackBar(
            content: Text(
              'Could not open the print dialog. Check your printer settings.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  Future<void> _save() async {
    if (_saving || !widget.canPrint) return;
    setState(() => _saving = true);
    final fileName = widget.fileName ?? 'tabang-document.pdf';
    try {
      final record = _afterOutput(ExportAction.download);
      final bytes = await _ensureLayout().bytes;
      await saveBinaryFile(
        fileName: fileName,
        bytes: bytes,
        mimeType: 'application/pdf',
      );
      record();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(TabangSnackBar(content: Text('Saved $fileName')));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const TabangSnackBar(
            content: Text('Could not save the PDF. Please try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _removeSourceDocument() async {
    final remove = widget.onRemove;
    if (remove == null || _removing) return;
    setState(() => _removing = true);
    try {
      final removed = await remove();
      if (removed && mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _removing = false);
    }
  }

  Widget _pageSetup(bool compact) {
    final busy = _printing || _saving || _removing;
    final orientation = _landscape ? 'Landscape' : 'Portrait';
    final icon = _landscape ? Icons.crop_landscape : Icons.crop_portrait;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        PopupMenuButton<PrintPaper>(
          key: const ValueKey('pdfPaper'),
          tooltip: 'Paper size: ${_paper.label}',
          enabled: !busy,
          position: PopupMenuPosition.under,
          initialValue: _paper,
          itemBuilder: (_) => [
            for (final p in PrintPaper.values)
              PopupMenuItem(value: p, child: Text(p.label)),
            if (widget.canPrint) ...[
              const PopupMenuDivider(),
              PopupMenuItem(
                enabled: false,
                child: SizedBox(
                  width: 200,
                  child: Text(
                    'Use the same paper size in the print dialog.',
                    style: TextStyle(fontSize: 13, color: context.textMuted),
                  ),
                ),
              ),
            ],
          ],
          onSelected: (paper) => _changeFormat(paper: paper),
          child: compact
              ? const SizedBox.square(
                  dimension: 44,
                  child: Icon(Icons.description_outlined, size: 20),
                )
              : _SetupLabel(
                  icon: Icons.description_outlined,
                  text: _paper.label.split(' ').first,
                ),
        ),
        if (!compact) const SizedBox(width: 8),
        PopupMenuButton<bool>(
          key: const ValueKey('pdfOrientation'),
          tooltip: 'Orientation: $orientation',
          enabled: !busy,
          position: PopupMenuPosition.under,
          initialValue: _landscape,
          itemBuilder: (_) => const [
            PopupMenuItem(value: false, child: Text('Portrait')),
            PopupMenuItem(value: true, child: Text('Landscape')),
          ],
          onSelected: (value) => _changeFormat(landscape: value),
          child: compact
              ? SizedBox.square(dimension: 44, child: Icon(icon, size: 20))
              : _SetupLabel(icon: icon, text: orientation),
        ),
        SizedBox(width: compact ? 4 : 16),
      ],
    );
  }

  Widget _downloadMenu(bool wide) {
    final options = <PreviewDownload>[
      (label: 'PDF', icon: Icons.picture_as_pdf_outlined, save: _save),
      ...widget.additionalDownloads,
    ];
    return PopupMenuButton<PreviewDownload>(
      key: const ValueKey('pdfPreviewDownload'),
      tooltip: 'Download',
      position: PopupMenuPosition.under,
      enabled: !_saving && !_printing,
      onSelected: (option) => option.save(),
      itemBuilder: (_) => [
        for (final option in options)
          PopupMenuItem(
            value: option,
            key: ValueKey('previewDownload-${option.label.toLowerCase()}'),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(option.icon, size: 18),
                const SizedBox(width: 12),
                Text(option.label),
              ],
            ),
          ),
      ],
      child: wide
          ? const _SetupLabel(icon: Icons.download_rounded, text: 'Download')
          : const SizedBox.square(
              dimension: 44,
              child: Icon(Icons.download_rounded),
            ),
    );
  }

  Widget _busyGlyph(double size) => SizedBox(
    width: size,
    height: size,
    child: const CircularProgressIndicator(strokeWidth: 2),
  );

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final wide = width >= 620 * scale;
    final compact = width < 880 * scale;
    final printHint = widget.originalPdf
        ? 'Original PDF · Choose Fit in the print dialog.'
        : 'Print · Select ${_paper.label} in the print dialog.';
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 4,
        title: Text(
          widget.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        actions: [
          if (!widget.originalPdf) _pageSetup(compact),
          if (widget.onRemove != null)
            IconButton(
              tooltip: 'Remove uploaded document',
              onPressed: _removing ? null : _removeSourceDocument,
              icon: _removing
                  ? _busyGlyph(18)
                  : const Icon(Icons.delete_outline),
            ),
          if (widget.canPrint)
            Padding(
              padding: const EdgeInsets.only(right: TabangSpace.sm),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.additionalDownloads.isNotEmpty)
                    _downloadMenu(wide)
                  else if (wide)
                    OutlinedButton.icon(
                      key: const ValueKey('pdfPreviewSaveButton'),
                      onPressed: _saving ? null : _save,
                      icon: _saving
                          ? _busyGlyph(16)
                          : const Icon(Icons.download_rounded, size: 18),
                      label: Text(_saving ? 'Saving…' : 'Save PDF'),
                    )
                  else
                    IconButton(
                      key: const ValueKey('pdfPreviewSaveButton'),
                      tooltip: 'Save PDF',
                      onPressed: _saving ? null : _save,
                      icon: _saving
                          ? _busyGlyph(18)
                          : const Icon(Icons.download_rounded),
                    ),
                  const SizedBox(width: 8),
                  if (wide)
                    Tooltip(
                      message: printHint,
                      child: FilledButton.tonalIcon(
                        key: const ValueKey('pdfPreviewPrintButton'),
                        onPressed: _printing ? null : _print,
                        icon: _printing
                            ? _busyGlyph(16)
                            : const Icon(Icons.print_outlined, size: 18),
                        label: Text(_printing ? 'Preparing…' : 'Print'),
                      ),
                    )
                  else
                    IconButton(
                      key: const ValueKey('pdfPreviewPrintButton'),
                      tooltip: 'Print',
                      onPressed: _printing ? null : _print,
                      icon: _printing
                          ? _busyGlyph(18)
                          : const Icon(Icons.print_outlined),
                    ),
                ],
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          if (!widget.canPrint)
            _PreviewOnlyBanner(reason: widget.previewOnlyReason),
          Expanded(
            child: ColoredBox(
              color: theme.scaffoldBackgroundColor,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  switch ((_error, _pages)) {
                    (final Object _, _) => _PreviewUnavailable(
                      canPrint: widget.canPrint,
                      onPrint: _printing ? null : _print,
                      onSave: _saving ? null : _save,
                    ),
                    (null, final List<PdfPreviewPageData> pages) =>
                      TabangPdfPagesView(pages: pages),
                    _ => const _PreviewLoading(),
                  },
                  if (_updating && _pages != null)
                    const Positioned(
                      left: 0,
                      top: 0,
                      right: 0,
                      child: LinearProgressIndicator(
                        minHeight: 2,
                        semanticsLabel: 'Updating preview',
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SetupLabel extends StatelessWidget {
  const _SetupLabel({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 40),
    padding: const EdgeInsets.symmetric(horizontal: 8),
    decoration: BoxDecoration(
      border: Border.all(color: context.border),
      borderRadius: BorderRadius.circular(TabangRadius.sm),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
        ),
        const Icon(Icons.arrow_drop_down, size: 20),
      ],
    ),
  );
}

/// Scrollable, zoomable view of rasterized PDF pages.
///
/// 100% fits the page to the pane width. Zooming in widens the page past the
/// pane and pans horizontally; the vertical scrollbar stays on the pane's
/// right edge. The zoom bar floats at the bottom right (−, %, +, fit) and
/// Ctrl + mouse wheel zooms as well, matching PDF viewers on the web.
class TabangPdfPagesView extends StatefulWidget {
  const TabangPdfPagesView({super.key, required this.pages});

  final List<PdfPreviewPageData> pages;

  @override
  State<TabangPdfPagesView> createState() => _TabangPdfPagesViewState();
}

class _TabangPdfPagesViewState extends State<TabangPdfPagesView> {
  static const double _minZoom = 0.5;
  static const double _maxZoom = 2.5;
  static const double _zoomStep = 0.25;

  /// Fit-width zoom factor. 1.0 fits the page to the preview pane; larger
  /// values widen the page and scroll horizontally.
  double _zoom = 1.0;

  final ScrollController _vertical = ScrollController();
  final ScrollController _horizontal = ScrollController();

  @override
  void dispose() {
    _vertical.dispose();
    _horizontal.dispose();
    super.dispose();
  }

  void _setZoom(double value, [Offset? focus]) {
    final next = value.clamp(_minZoom, _maxZoom).toDouble();
    if (next == _zoom) return;
    final ratio = next / _zoom;
    setState(() => _zoom = next);
    if (focus == null) return;
    // Keep the part being read under the pointer as the page grows.
    final y = (_vertical.offset + focus.dy - 14) * ratio - focus.dy + 14;
    final center = _horizontal.position.viewportDimension / 2;
    final x =
        (_horizontal.offset -
            _horizontal.position.maxScrollExtent / 2 +
            focus.dx -
            center) *
        ratio;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_vertical.hasClients || !_horizontal.hasClients) return;
      final maxX = _horizontal.position.maxScrollExtent;
      _horizontal.jumpTo((maxX / 2 + x - focus.dx + center).clamp(0.0, maxX));
      _vertical.jumpTo(y.clamp(0.0, _vertical.position.maxScrollExtent));
    });
  }

  void _onPointerSignal(PointerSignalEvent event) {
    // Flutter web converts Ctrl+wheel to a scale signal on Windows/Linux.
    final double delta;
    if (event is PointerScaleEvent && event.scale != 1) {
      delta = math.log(event.scale).clamp(-_zoomStep, _zoomStep);
    } else if (event is PointerScrollEvent &&
        event.scrollDelta.dy != 0 &&
        HardwareKeyboard.instance.isControlPressed) {
      delta = -event.scrollDelta.dy.sign * _zoomStep;
    } else {
      return;
    }
    GestureBinding.instance.pointerSignalResolver.register(
      event,
      (_) => _setZoom(_zoom + delta, event.localPosition),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(
      child: Stack(
        children: [
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final viewport = constraints.maxWidth;
                // 100% is fit-width: the page fills the pane minus a margin for
                // the scrollbar and breathing room.
                final fitWidth = math.max(
                  1.0,
                  viewport - (viewport < 600 ? 32 : 72),
                );
                final pageWidth = fitWidth * _zoom;
                final side = math.max(16.0, (viewport - pageWidth) / 2);
                return Scrollbar(
                  key: const ValueKey('pdfPreviewScrollbar'),
                  controller: _vertical,
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                    key: const ValueKey('pdfPreviewScroll'),
                    controller: _vertical,
                    padding: const EdgeInsets.only(top: 14, bottom: 26),
                    child: SingleChildScrollView(
                      controller: _horizontal,
                      scrollDirection: Axis.horizontal,
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: side),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (var i = 0; i < widget.pages.length; i++)
                              _PreviewPage(
                                key: ValueKey('pdfPreviewPage-$i'),
                                page: widget.pages[i],
                                width: pageWidth,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          // Claim zoom before either Scrollable registers for the same signal.
          // Translucency still lets wheel, drag and scrollbar hits through.
          Positioned.fill(
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerSignal: _onPointerSignal,
            ),
          ),
          Positioned(
            right: 22,
            bottom: 14,
            child: _ZoomBar(
              zoom: _zoom,
              canZoomOut: _zoom > _minZoom,
              canZoomIn: _zoom < _maxZoom,
              onZoomOut: () => _setZoom(_zoom - _zoomStep),
              onZoomIn: () => _setZoom(_zoom + _zoomStep),
              onFit: () => _setZoom(1.0),
            ),
          ),
        ],
      ),
    );
  }
}

/// One rasterized PDF page, drawn at [width] with the document's aspect ratio.
class _PreviewPage extends StatelessWidget {
  const _PreviewPage({super.key, required this.page, required this.width});

  final PdfPreviewPageData page;
  final double width;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Container(
        width: width,
        decoration: BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.24),
              offset: const Offset(0, 3),
              blurRadius: 8,
            ),
          ],
        ),
        child: AspectRatio(
          aspectRatio: page.aspectRatio,
          child: Image(
            image: page.image,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
            gaplessPlayback: true,
          ),
        ),
      ),
    );
  }
}

/// Floating zoom controls: −, current percentage, + and fit-to-width.
class _ZoomBar extends StatelessWidget {
  const _ZoomBar({
    required this.zoom,
    required this.canZoomOut,
    required this.canZoomIn,
    required this.onZoomOut,
    required this.onZoomIn,
    required this.onFit,
  });

  final double zoom;
  final bool canZoomOut;
  final bool canZoomIn;
  final VoidCallback onZoomOut;
  final VoidCallback onZoomIn;
  final VoidCallback onFit;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      padding: const EdgeInsets.all(4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _zoomButton(
            context,
            key: const ValueKey('pdfPreviewZoomOut'),
            icon: Icons.remove_rounded,
            tooltip: 'Zoom out',
            onTap: canZoomOut ? onZoomOut : null,
          ),
          Tooltip(
            message: 'Zoom · Ctrl + scroll',
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 46),
              child: Text(
                '${(zoom * 100).round()}%',
                key: const ValueKey('pdfPreviewZoomLabel'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: context.textColor,
                ),
              ),
            ),
          ),
          _zoomButton(
            context,
            key: const ValueKey('pdfPreviewZoomIn'),
            icon: Icons.add_rounded,
            tooltip: 'Zoom in',
            onTap: canZoomIn ? onZoomIn : null,
          ),
          Container(
            width: 1,
            height: 20,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            color: context.border,
          ),
          _zoomButton(
            context,
            key: const ValueKey('pdfPreviewZoomFit'),
            icon: Icons.fit_screen_outlined,
            tooltip: 'Fit page to width',
            onTap: zoom == 1.0 ? null : onFit,
          ),
        ],
      ),
    );
  }

  Widget _zoomButton(
    BuildContext context, {
    required Key key,
    required IconData icon,
    required String tooltip,
    required VoidCallback? onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(TabangRadius.sm),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: key,
          onTap: onTap,
          child: SizedBox(
            width: 34,
            height: 34,
            child: Icon(
              icon,
              size: 18,
              color: onTap == null
                  ? context.textMuted.withValues(alpha: 0.45)
                  : context.textColor,
            ),
          ),
        ),
      ),
    );
  }
}

class _PreviewOnlyBanner extends StatelessWidget {
  const _PreviewOnlyBanner({this.reason});

  final String? reason;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: context.warningBg,
      padding: const EdgeInsets.symmetric(
        horizontal: TabangSpace.lg,
        vertical: TabangSpace.sm,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.visibility_outlined,
            size: 18,
            color: context.isDark
                ? TabangColors.warningOnDark
                : TabangColors.warning,
          ),
          const SizedBox(width: TabangSpace.sm),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  const TextSpan(
                    text: 'Preview only. ',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  TextSpan(
                    text: reason ?? 'Required information is missing, so this document cannot be printed yet.',
                  ),
                ],
              ),
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: context.textColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PreviewLoading extends StatelessWidget {
  const _PreviewLoading();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(strokeWidth: 2.6),
          ),
          const SizedBox(height: TabangSpace.md),
          Text(
            'Preparing preview…',
            style: TextStyle(fontSize: 13, color: context.textMuted),
          ),
        ],
      ),
    );
  }
}

class _PreviewUnavailable extends StatelessWidget {
  const _PreviewUnavailable({
    required this.canPrint,
    this.onPrint,
    this.onSave,
  });

  final bool canPrint;
  final VoidCallback? onPrint;
  final VoidCallback? onSave;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: context.pagePadding,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: SurfaceCard(
              padding: const EdgeInsets.all(TabangSpace.xl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: context.dangerBg,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.picture_as_pdf_outlined,
                      size: 28,
                      color: context.isDark
                          ? TabangColors.brandOnDark
                          : TabangColors.crimson,
                    ),
                  ),
                  const SizedBox(height: TabangSpace.md),
                  Text(
                    'Preview is unavailable on this device',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: context.textColor,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    canPrint
                        ? 'You can still print the document or save it as a PDF file.'
                        : 'The print and save actions unlock once the missing information is complete.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.45,
                      color: context.textMuted,
                    ),
                  ),
                  if (canPrint) ...[
                    const SizedBox(height: TabangSpace.lg),
                    Wrap(
                      spacing: TabangSpace.sm,
                      runSpacing: TabangSpace.sm,
                      alignment: WrapAlignment.center,
                      children: [
                        OutlinedButton.icon(
                          onPressed: onSave,
                          icon: const Icon(Icons.download_rounded, size: 18),
                          label: const Text('Save PDF'),
                        ),
                        FilledButton.icon(
                          onPressed: onPrint,
                          icon: const Icon(Icons.print_outlined, size: 18),
                          label: const Text('Print'),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
