// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:printing/printing.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

/// Una entrada del índice del PDF (marcadores del documento).
class PdfOutlineEntry {
  const PdfOutlineEntry({required this.title, required this.page, this.level = 0});

  final String title;

  /// Página a la que lleva (0 = primera).
  final int page;
  final int level;
}

/// Un resultado de búsqueda dentro del documento.
class PdfSearchHit {
  const PdfSearchHit({required this.page, required this.snippet, required this.matchStart});

  final int page;
  final String snippet;

  /// Posición del término dentro de [snippet] (para resaltarlo).
  final int matchStart;
}

/// Lee un PDF para el lector: páginas, índice y texto para buscar.
///
/// Función añadida sobre Inklus. No cambia la importación de PDF que ya
/// existe (esas páginas se siguen rasterizando igual para escribir encima);
/// esto solo lee el archivo para mostrarlo.
class PdfReaderDocument {
  PdfReaderDocument._(this.path, this.bytes, this.pageCount, this.outline, this._texts);

  final String path;
  final Uint8List bytes;
  final int pageCount;
  final List<PdfOutlineEntry> outline;

  /// Texto de cada página, en minúsculas, para buscar sin repetir trabajo.
  final List<String> _texts;

  /// Texto original de cada página (para enseñar el contexto del resultado).
  final List<String> _rawTexts = [];

  static Future<PdfReaderDocument> open(String path) async {
    final bytes = await File(path).readAsBytes();
    var pageCount = 0;
    final outline = <PdfOutlineEntry>[];
    final texts = <String>[];
    final raw = <String>[];
    try {
      final doc = sf.PdfDocument(inputBytes: bytes);
      pageCount = doc.pages.count;
      final extractor = sf.PdfTextExtractor(doc);
      for (var i = 0; i < pageCount; i++) {
        String text;
        try {
          text = extractor.extractText(startPageIndex: i, endPageIndex: i);
        } catch (error) {
          debugPrint('PdfReaderDocument: texto de la página $i: $error');
          text = '';
        }
        raw.add(text);
        texts.add(text.toLowerCase());
      }
      _readBookmarks(doc, doc.bookmarks, outline, 0);
      doc.dispose();
    } catch (error) {
      debugPrint('PdfReaderDocument.open: $error');
    }
    if (pageCount == 0) {
      // Sin lector de estructura: al menos se puede hojear con el rasterizador.
      pageCount = 1;
    }
    final result = PdfReaderDocument._(path, bytes, pageCount, outline, texts);
    result._rawTexts.addAll(raw);
    return result;
  }

  static void _readBookmarks(
    sf.PdfDocument doc,
    sf.PdfBookmarkBase bookmarks,
    List<PdfOutlineEntry> out,
    int level,
  ) {
    if (level > 6) return;
    for (var i = 0; i < bookmarks.count; i++) {
      final bookmark = bookmarks[i];
      var page = 0;
      try {
        final destination = bookmark.destination;
        final target = destination?.page;
        if (target != null) {
          final index = doc.pages.indexOf(target);
          if (index > 0) page = index;
        }
      } catch (error) {
        debugPrint('PdfReaderDocument: marcador sin página: $error');
      }
      out.add(PdfOutlineEntry(title: bookmark.title, page: page, level: level));
    }
  }

  /// Dibuja una página como imagen PNG. El lector la cachea por página.
  Future<Uint8List?> renderPage(int index, {double scale = 2}) async {
    if (index < 0 || index >= pageCount) return null;
    Uint8List? png;
    try {
      await for (final page in Printing.raster(
        bytes,
        pages: [index],
        dpi: 72 * scale,
      )) {
        png = await page.toPng();
        break;
      }
    } catch (error) {
      debugPrint('PdfReaderDocument.renderPage($index): $error');
    }
    return png;
  }

  /// Busca [query] en todas las páginas. Sin distinguir mayúsculas ni acentos
  /// de tamaño; devuelve como mucho [limit] resultados.
  List<PdfSearchHit> search(String query, {int limit = 200}) {
    final needle = query.trim().toLowerCase();
    if (needle.isEmpty) return const [];
    final hits = <PdfSearchHit>[];
    for (var i = 0; i < _texts.length && hits.length < limit; i++) {
      final text = _rawTexts.length > i ? _rawTexts[i] : _texts[i];
      final haystack = text.toLowerCase();
      var from = 0;
      while (hits.length < limit) {
        final at = haystack.indexOf(needle, from);
        if (at < 0) break;
        final start = (at - 40).clamp(0, text.length);
        final end = (at + needle.length + 40).clamp(0, text.length);
        final snippet = text.substring(start, end).replaceAll('\n', ' ').trim();
        hits.add(
          PdfSearchHit(
            page: i,
            snippet: snippet,
            matchStart: (at - start).clamp(0, snippet.length),
          ),
        );
        from = at + needle.length;
      }
    }
    return hits;
  }

  /// Texto de una página (vacío si no se pudo leer).
  String textOf(int index) =>
      index >= 0 && index < _rawTexts.length ? _rawTexts[index] : '';
}
