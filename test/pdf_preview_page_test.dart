import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:printing/printing.dart';
// The plugin does not re-export its test platform interface.
// ignore: implementation_imports
import 'package:printing/src/interface.dart';
import 'package:tabang/core/pdf_export.dart';
import 'package:tabang/theme.dart';
import 'package:tabang/widgets/tabang_pdf_preview_page.dart';

/// 1×1 transparent PNG: stands in for a rasterized PDF page.
final Uint8List _pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

class _RasterPage extends PdfRaster {
  _RasterPage() : super(1, 1, Uint8List(4));
  @override
  Future<Uint8List> toPng() async => _pixel;
}

class _TestPrinting extends PrintingPlatform {
  final streams = <StreamController<PdfRaster>>[];
  @override
  Future<PrintingInfo> info() async => const PrintingInfo(canRaster: true);
  @override
  Stream<PdfRaster> raster(Uint8List document, List<int>? pages, double dpi) {
    final stream = StreamController<PdfRaster>();
    streams.add(stream);
    return stream.stream;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

List<PdfPreviewPageData> _pages(int count) => [
  for (var i = 0; i < count; i++)
    PdfPreviewPageData(image: MemoryImage(_pixel), width: 595, height: 842),
];

Future<void> _renderView(WidgetTester tester, Size size) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: TabangTheme.light,
      home: Scaffold(body: TabangPdfPagesView(pages: _pages(2))),
    ),
  );
  await tester.pumpAndSettle();
}

String _zoomLabel(WidgetTester tester) => tester
    .widget<Text>(find.byKey(const ValueKey('pdfPreviewZoomLabel')))
    .data!;

void main() {
  group('PDF preview pages view', () {
    testWidgets('shows each page fitted to the pane with a zoom bar', (
      tester,
    ) async {
      await _renderView(tester, const Size(1000, 800));
      expect(find.byKey(const ValueKey('pdfPreviewPage-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('pdfPreviewPage-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('pdfPreviewScrollbar')), findsOneWidget);
      expect(find.byKey(const ValueKey('pdfPreviewScroll')), findsOneWidget);
      expect(_zoomLabel(tester), '100%');

      // 100% is fit-width: 928 px wide A4-proportioned page inside the pane.
      final page = tester.getRect(
        find.byKey(const ValueKey('pdfPreviewPage-0')),
      );
      expect(page.width, closeTo(928, 1));
      expect(page.height, closeTo(928 * 842 / 595 + 18, 2));
    });

    testWidgets('zoom in, zoom out and fit change the page width', (
      tester,
    ) async {
      await _renderView(tester, const Size(1000, 800));
      final zoomIn = find.byKey(const ValueKey('pdfPreviewZoomIn'));
      final zoomOut = find.byKey(const ValueKey('pdfPreviewZoomOut'));
      final fit = find.byKey(const ValueKey('pdfPreviewZoomFit'));

      await tester.tap(zoomIn);
      await tester.pumpAndSettle();
      expect(_zoomLabel(tester), '125%');
      expect(
        tester.getRect(find.byKey(const ValueKey('pdfPreviewPage-0'))).width,
        closeTo(1160, 2),
      );

      await tester.tap(zoomOut);
      await tester.pumpAndSettle();
      expect(_zoomLabel(tester), '100%');

      for (var i = 0; i < 3; i++) {
        await tester.tap(zoomOut);
        await tester.pumpAndSettle();
      }
      expect(_zoomLabel(tester), '50%');
      expect(
        tester.getRect(find.byKey(const ValueKey('pdfPreviewPage-0'))).width,
        closeTo(464, 2),
      );

      // Zoom out is disabled at the floor; the tap does nothing.
      await tester.tap(zoomOut);
      await tester.pumpAndSettle();
      expect(_zoomLabel(tester), '50%');

      await tester.tap(zoomIn);
      await tester.pumpAndSettle();
      expect(_zoomLabel(tester), '75%');

      await tester.tap(fit);
      await tester.pumpAndSettle();
      expect(_zoomLabel(tester), '100%');
    });

    testWidgets(
      'Ctrl wheel beats nested scrolling, plain wheel still scrolls',
      (tester) async {
        await _renderView(tester, const Size(1000, 800));
        final scroll = tester
            .widget<SingleChildScrollView>(
              find.byKey(const ValueKey('pdfPreviewScroll')),
            )
            .controller!;
        Future<void> wheel(double dy) async {
          await tester.sendEventToBinding(
            PointerScrollEvent(
              position: const Offset(400, 300),
              scrollDelta: Offset(0, dy),
            ),
          );
          await tester.pumpAndSettle();
        }

        await wheel(200);
        expect(scroll.offset, 200);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await wheel(-100);
        expect(_zoomLabel(tester), '125%');
        await wheel(100);
        expect(_zoomLabel(tester), '100%');
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        expect(scroll.offset, closeTo(200, 1));
        await wheel(100);
        expect(scroll.offset, closeTo(300, 1));
      },
    );

    testWidgets('web Ctrl wheel scale signals zoom the PDF both ways', (
      tester,
    ) async {
      await _renderView(tester, const Size(1000, 800));
      for (final scale in [1.5, 0.65]) {
        await tester.sendEventToBinding(
          PointerScaleEvent(position: const Offset(400, 300), scale: scale),
        );
        await tester.pumpAndSettle();
        expect(_zoomLabel(tester), scale > 1 ? '125%' : '100%');
      }
    });

    testWidgets('zoom in button disables at the 250% ceiling', (tester) async {
      await _renderView(tester, const Size(1000, 800));
      final zoomIn = find.byKey(const ValueKey('pdfPreviewZoomIn'));
      for (var i = 0; i < 6; i++) {
        await tester.tap(zoomIn);
        await tester.pumpAndSettle();
      }
      expect(_zoomLabel(tester), '250%');
      await tester.tap(zoomIn);
      await tester.pumpAndSettle();
      expect(_zoomLabel(tester), '250%');
    });
  });

  group('PDF preview page', () {
    Future<Uint8List> samplePdf() => buildTabangFormPdfBytes(
      title: 'Preview probe',
      fields: const [TabangPdfField('Field', 'Value')],
    );

    Future<void> pumpPage(
      WidgetTester tester, {
      Size size = const Size(1000, 800),
      bool canPrint = true,
    }) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: TabangPdfPreviewPage(
            title: 'Probe preview',
            fileName: 'probe.pdf',
            canPrint: canPrint,
            previewOnlyReason: canPrint ? null : 'Missing required info.',
            buildBytes: (_) => samplePdf(),
          ),
        ),
      );
      // The platform rasterizer is unavailable in widget tests, so the page
      // stays on its preparing state; the actions in the app bar are already
      // live and are what this group checks.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      // Let the printing package's 20-minute font-cache timer elapse so the
      // fake-async test zone ends with no pending timers.
      await tester.pump(const Duration(minutes: 21));
    }

    testWidgets(
      'streams early, keeps the old page visible and reuses recent layouts',
      (tester) async {
        final previous = PrintingPlatform.instance;
        final fake = _TestPrinting();
        PrintingPlatform.instance = fake;
        addTearDown(() => PrintingPlatform.instance = previous);
        var builds = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: TabangTheme.light,
            home: TabangPdfPreviewPage(
              title: 'Preview',
              buildBytes: (_) async => Uint8List.fromList([++builds]),
            ),
          ),
        );
        await tester.pump();
        final first = fake.streams.single;
        first.add(_RasterPage());
        await tester.pump();
        await tester.pump();
        final page = find.byKey(const ValueKey('pdfPreviewPage-0'));
        expect(page, findsOneWidget);
        first.add(_RasterPage());
        first.close();
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('pdfPreviewPage-1')), findsOneWidget);
        expect(find.textContaining('Use the same paper'), findsNothing);
        final menu = tester.widget<PopupMenuButton<bool>>(
          find.byKey(const ValueKey('pdfOrientation')),
        );
        menu.onSelected!(true);
        await tester.pump(const Duration(milliseconds: 180));
        expect(page, findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsOneWidget);
        final second = fake.streams.last;
        second.add(_RasterPage());
        second.close();
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('pdfPreviewPage-1')), findsNothing);
        menu.onSelected!(false);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('pdfPreviewPage-1')), findsOneWidget);
        expect(builds, 2);
        expect(fake.streams, hasLength(2));
      },
    );

    testWidgets('wide layout keeps Print and Save PDF as separate actions', (
      tester,
    ) async {
      await pumpPage(tester);
      final save = find.byKey(const ValueKey('pdfPreviewSaveButton'));
      final print = find.byKey(const ValueKey('pdfPreviewPrintButton'));
      expect(save, findsOneWidget);
      expect(print, findsOneWidget);
      expect(
        find.descendant(of: save, matching: find.text('Save PDF')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: print, matching: find.text('Print')),
        findsOneWidget,
      );
      // They are two different buttons, not one menu.
      expect(
        tester.getRect(print).left,
        greaterThanOrEqualTo(tester.getRect(save).right),
      );
    });

    testWidgets('narrow layout keeps both actions as icon buttons', (
      tester,
    ) async {
      await pumpPage(tester, size: const Size(420, 760));
      expect(
        find.byTooltip('Save PDF'),
        findsOneWidget,
        reason: 'Save PDF stays reachable on a phone',
      );
      expect(
        find.byTooltip('Print'),
        findsOneWidget,
        reason: 'Print stays reachable on a phone',
      );
    });

    testWidgets('preview-only documents explain what is missing', (
      tester,
    ) async {
      await pumpPage(tester, canPrint: false);
      expect(
        find.textContaining('Preview only. ', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.textContaining('Missing required info.', findRichText: true),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('pdfPreviewPrintButton')), findsNothing);
      expect(find.byKey(const ValueKey('pdfPreviewSaveButton')), findsNothing);
    });
  });
}
