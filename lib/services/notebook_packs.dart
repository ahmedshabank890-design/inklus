// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show rootBundle;

import '../models/id.dart';
import '../models/page.dart';
import '../models/template.dart';
import '../models/text_item.dart';
import 'app_paths.dart';
import 'file_utils.dart';

/// Un cuaderno listo para usar: un pack de páginas ya montadas.
///
/// Los packs son **datos** (`assets/packs/packs.json`), no código: cada pack
/// describe sus páginas y cada página su plantilla de fondo y sus cajas de
/// texto. Añadir un pack nuevo es añadir un objeto al JSON.
class NotebookPack {
  const NotebookPack({
    required this.id,
    required this.icon,
    required this.names,
    required this.descriptions,
    required this.pages,
  });

  final String id;
  final String icon;
  final Map<String, String> names;
  final Map<String, String> descriptions;
  final List<PackPage> pages;

  /// Nombre en el idioma pedido, con el español como respaldo.
  String name(String language) => names[language] ?? names['es'] ?? id;

  String description(String language) => descriptions[language] ?? descriptions['es'] ?? '';
}

/// Una página de un pack: su plantilla de fondo y las cajas de texto que lleva.
class PackPage {
  const PackPage({
    required this.template,
    required this.name,
    required this.items,
    required this.images,
  });

  final TemplateType template;
  final Map<String, String> name;
  final List<PackItem> items;

  /// Imagen de plantilla por idioma (`assets/packs/images/...`). La página se
  /// crea con esa imagen como fondo fijo; si falta, queda la plantilla normal.
  final Map<String, String> images;

  String pageName(String language, int index) =>
      name[language] ?? name['es'] ?? 'Página ${index + 1}';
}

/// Una caja de texto colocada en la página, en coordenadas de mundo.
class PackItem {
  const PackItem({
    required this.text,
    required this.x,
    required this.y,
    required this.width,
    required this.size,
    required this.bold,
  });

  final Map<String, String> text;
  final double x;
  final double y;
  final double width;
  final double size;
  final bool bold;

  String resolve(String language) => text[language] ?? text['es'] ?? '';
}

/// Carga los packs y los convierte en páginas de verdad.
/// Interruptor de la función «Cuadernos listos».
///
/// Apagado: el código y los datos siguen aquí, pero la pantalla de crear
/// cuaderno no ofrece ningún cuaderno listo (los mazos todavía no traen sus
/// plantillas de imagen, así que elegirlos daría una página en blanco).
const bool kShowNotebookPacks = false;

abstract final class NotebookPacks {
  static List<NotebookPack>? _cache;

  static Future<List<NotebookPack>> load() async {
    final cached = _cache;
    if (cached != null) return cached;
    final raw = await rootBundle.loadString('assets/packs/packs.json');
    final data = jsonDecode(raw) as Map<String, dynamic>;
    final packs = <NotebookPack>[];
    for (final entry in (data['packs'] as List<dynamic>? ?? const [])) {
      if (entry is! Map<String, dynamic>) continue;
      packs.add(
        NotebookPack(
          id: entry['id'] as String? ?? '',
          icon: entry['icon'] as String? ?? 'book',
          names: _strings(entry['names']),
          descriptions: _strings(entry['descriptions']),
          pages: [
            for (final page in (entry['pages'] as List<dynamic>? ?? const []))
              if (page is Map<String, dynamic>)
                PackPage(
                  template: templateTypeFromName(page['template'] as String? ?? 'ruled'),
                  name: _strings(page['name']),
                  images: _strings(page['images']),
                  items: [
                    for (final item in (page['items'] as List<dynamic>? ?? const []))
                      if (item is Map<String, dynamic>)
                        PackItem(
                          text: _strings(item['text']),
                          x: (item['x'] as num?)?.toDouble() ?? 0,
                          y: (item['y'] as num?)?.toDouble() ?? 0,
                          width: (item['width'] as num?)?.toDouble() ?? 400,
                          size: (item['size'] as num?)?.toDouble() ?? 20,
                          bold: item['bold'] as bool? ?? false,
                        ),
                  ],
                ),
          ],
        ),
      );
    }
    _cache = packs;
    return packs;
  }

  /// Convierte un pack en las páginas que espera `StorageService.createNotebook`.
  ///
  /// Una página con imagen se crea con esa imagen como fondo fijo (el mismo
  /// `PageTemplate.image` que produce el selector de plantillas al elegir una
  /// foto), copiada antes a la carpeta de plantillas de la app. La capa de
  /// tinta queda libre: la estructura de la página es el fondo, no trazos.
  static Future<List<Page>> buildPages(NotebookPack pack, String language) async {
    final pages = <Page>[];
    for (var index = 0; index < pack.pages.length; index++) {
      final source = pack.pages[index];
      final template = await _templateFor(source, language) ?? PageTemplate(type: source.template);
      final page = Page.blank(
        id: newId('page'),
        name: source.pageName(language, index),
        template: template,
      );
      for (final item in source.items) {
        final text = item.resolve(language);
        if (text.isEmpty) continue;
        page.textItems.add(
          TextItem(
            id: newId('txt'),
            x: item.x,
            y: item.y,
            width: item.width,
            text: text,
            fontSize: item.size,
            bold: item.bold,
          ),
        );
      }
      pages.add(page);
    }
    return pages;
  }

  /// Copia la imagen del pack a la app (una sola vez) y devuelve su plantilla.
  static Future<PageTemplate?> _templateFor(PackPage page, String language) async {
    final asset = page.images[language] ?? page.images['es'];
    if (asset == null || asset.isEmpty) return null;
    try {
      final bytes = await rootBundle.load(asset);
      final data = bytes.buffer.asUint8List();
      final image = await decodeImage(data);
      if (image == null) return null;
      final root = await AppPaths.root();
      final directory = Directory('${root.path}/templates/packs');
      final file = File('${directory.path}/${asset.split('/').last}');
      if (!await file.exists()) {
        await writeAtomic(file, data);
      }
      return PageTemplate.image(file.path, image.$1, image.$2);
    } catch (_) {
      // Sin imagen (pack a medio instalar, archivo dañado): la página sale con
      // su plantilla normal en vez de romper la creación del cuaderno.
      return null;
    }
  }

  /// Ancho y alto de una imagen en píxeles.
  static Future<(int, int)?> decodeImage(List<int> bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(Uint8List.fromList(bytes));
      final frame = await codec.getNextFrame();
      final image = frame.image;
      final size = (image.width, image.height);
      image.dispose();
      codec.dispose();
      return size;
    } catch (_) {
      return null;
    }
  }

  static Map<String, String> _strings(Object? value) {
    if (value is Map<String, dynamic>) {
      return {
        for (final entry in value.entries)
          if (entry.value is String) entry.key: entry.value as String,
      };
    }
    if (value is String) return {'es': value};
    return const {};
  }
}
