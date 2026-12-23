// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:pdfrx/pdfrx.dart';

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
  const PdfSearchHit({required this.page, required this.snippet});

  final int page;
  final String snippet;
}

/// Lee un PDF para el lector: páginas, índice y texto para buscar.
///
/// Función añadida sobre Inklus. No cambia la importación de PDF que ya
/// existe (esas páginas se siguen rasterizando igual para escribir encima);
/// esto solo lee el archivo para mostrarlo.
class PdfReaderDocument {
  PdfReaderDocument._(this.path, this.document);

  final String path;
  final PdfDocument document;

  /// Texto ya leído, por página (se llena al buscar).
  final Map<int, String> _texts = {};

  int get pageCount => document.pages.length;

  static Future<PdfReaderDocument> open(String path) async {
    final document = await PdfDocument.openFile(path);
    return PdfReaderDocument._(path, document);
  }

  Future<void> dispose() => document.dispose();

  /// Índice del documento (marcadores), aplanado con su nivel.
  Future<List<PdfOutlineEntry>> outline() async {
    final nodes = await document.loadOutline();
    final out = <PdfOutlineEntry>[];
    void walk(List<PdfOutlineNode> list, int level) {
      if (level > 6) return;
      for (final node in list) {
        out.add(
          PdfOutlineEntry(
            title: node.title,
            page: (node.dest?.pageNumber ?? 1) - 1,
            level: level,
          ),
        );
        walk(node.children, level + 1);
      }
    }

    walk(nodes, 0);
    return out;
  }

  /// Texto de una página (se guarda para no repetir el trabajo).
  Future<String> textOf(int page) async {
    final cached = _texts[page];
    if (cached != null) return cached;
    try {
      final structured = await document.pages[page].loadStructuredText();
      final value = structured.fullText;
      _texts[page] = value;
      return value;
    } catch (error) {
      debugPrint('PdfReaderDocument.textOf($page): $error');
      return '';
    }
  }

  /// Busca [query] en todas las páginas, sin distinguir mayúsculas.
  Future<List<PdfSearchHit>> search(String query, {int limit = 200}) async {
    final needle = query.trim().toLowerCase();
    if (needle.isEmpty) return const [];
    final hits = <PdfSearchHit>[];
    for (var i = 0; i < pageCount && hits.length < limit; i++) {
      final text = await textOf(i);
      if (text.isEmpty) continue;
      final haystack = text.toLowerCase();
      var from = 0;
      while (hits.length < limit) {
        final at = haystack.indexOf(needle, from);
        if (at < 0) break;
        final start = (at - 40).clamp(0, text.length);
        final end = (at + needle.length + 40).clamp(0, text.length);
        hits.add(
          PdfSearchHit(
            page: i,
            snippet: text.substring(start, end).replaceAll('\n', ' ').trim(),
          ),
        );
        from = at + needle.length;
      }
    }
    return hits;
  }

  /// Miniatura de una página como imagen, para la rejilla.
  Future<PdfImage?> renderPage(int page, {int width = 220}) async {
    if (page < 0 || page >= pageCount) return null;
    try {
      return await document.pages[page].render(width: width);
    } catch (error) {
      debugPrint('PdfReaderDocument.renderPage($page): $error');
      return null;
    }
  }

  /// Si el archivo sigue existiendo (por si se borra mientras se lee).
  bool get exists => File(path).existsSync();
}
