// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../services/pdf_reader_service.dart';
import 'theme/tokens.dart';

/// Lector de PDF: hojear, acercar, índice, miniaturas y búsqueda de texto.
///
/// Función añadida sobre Inklus. No cambia la importación de PDF que ya
/// existe (esas páginas se siguen rasterizando igual para escribir encima);
/// este lector solo abre un archivo para leerlo.
class PdfReaderScreen extends StatefulWidget {
  const PdfReaderScreen({super.key, required this.path, this.title});

  final String path;
  final String? title;

  @override
  State<PdfReaderScreen> createState() => _PdfReaderScreenState();
}

class _PdfReaderScreenState extends State<PdfReaderScreen> {
  PdfReaderDocument? _document;
  String? _error;

  late final PageController _pages = PageController();
  int _index = 0;
  bool _chrome = true;

  /// Imágenes ya dibujadas, por página.
  final Map<int, Uint8List> _rendered = {};

  /// Página ampliada con doble toque.
  bool _zoomed = false;
  final TransformationController _zoom = TransformationController();

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void dispose() {
    _pages.dispose();
    _zoom.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    try {
      final document = await PdfReaderDocument.open(widget.path);
      if (!mounted) return;
      setState(() => _document = document);
      unawaited(_render(0));
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '$error');
    }
  }

  Future<void> _render(int index) async {
    final document = _document;
    if (document == null || _rendered.containsKey(index)) return;
    final bytes = await document.renderPage(index);
    if (!mounted || bytes == null) return;
    setState(() => _rendered[index] = bytes);
  }

  void _goTo(int index) {
    final document = _document;
    if (document == null) return;
    final target = index.clamp(0, document.pageCount - 1);
    if (_pages.hasClients) {
      _pages.jumpToPage(target);
    }
    setState(() {
      _index = target;
      _zoomed = false;
      _zoom.value = Matrix4.identity();
    });
    _render(target);
    _render(target + 1);
  }

  void _toggleZoom() {
    setState(() {
      _zoomed = !_zoomed;
      _zoom.value = _zoomed
          ? (Matrix4.identity()..scaleByDouble(2.2, 2.2, 2.2, 1))
          : Matrix4.identity();
    });
  }

  Future<void> _openContents() async {
    final document = _document;
    if (document == null) return;
    if (document.outline.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Este PDF no trae índice.')),
      );
      return;
    }
    final page = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (context) => ListView(
        padding: const EdgeInsets.only(bottom: Spacing.xl),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(Spacing.lg, 0, Spacing.lg, Spacing.sm),
            child: Text('Índice', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
          ),
          for (final entry in document.outline)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.only(
                left: Spacing.lg + entry.level * Spacing.lg,
                right: Spacing.lg,
              ),
              title: Text(entry.title, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text('Página ${entry.page + 1}'),
              onTap: () => Navigator.pop(context, entry.page),
            ),
        ],
      ),
    );
    if (page != null) _goTo(page);
  }

  Future<void> _openThumbnails() async {
    final document = _document;
    if (document == null) return;
    final page = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SizedBox(
        height: MediaQuery.of(context).size.height * 0.7,
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.all(Spacing.lg),
              child: Text('Miniaturas', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            ),
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsets.all(Spacing.md),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 140,
                  childAspectRatio: 0.72,
                  crossAxisSpacing: Spacing.md,
                  mainAxisSpacing: Spacing.md,
                ),
                itemCount: document.pageCount,
                itemBuilder: (context, i) => InkWell(
                  onTap: () => Navigator.pop(context, i),
                  child: Column(
                    children: [
                      Expanded(
                        child: Container(
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.surfaceContainerHighest,
                            borderRadius: Radii.smAll,
                            border: Border.all(
                              color: i == _index
                                  ? Theme.of(context).colorScheme.primary
                                  : Colors.transparent,
                              width: 2,
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: _rendered[i] != null
                              ? Image.memory(_rendered[i]!, fit: BoxFit.cover)
                              : _Thumb(document: document, index: i),
                        ),
                      ),
                      const SizedBox(height: Spacing.xs),
                      Text('${i + 1}', style: const TextStyle(fontSize: 11)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (page != null) _goTo(page);
  }

  Future<void> _openSearch() async {
    final document = _document;
    if (document == null) return;
    final controller = TextEditingController();
    final page = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheet) {
          final hits = controller.text.trim().isEmpty
              ? const <PdfSearchHit>[]
              : document.search(controller.text);
          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(context).viewInsets.bottom,
            ),
            child: SizedBox(
              height: MediaQuery.of(context).size.height * 0.7,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(Spacing.lg),
                    child: TextField(
                      controller: controller,
                      autofocus: true,
                      onChanged: (_) => setSheet(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Buscar en el documento',
                        prefixIcon: Icon(Icons.search_rounded),
                      ),
                    ),
                  ),
                  Expanded(
                    child: hits.isEmpty
                        ? Center(
                            child: Text(
                              controller.text.trim().isEmpty
                                  ? 'Escribe algo para buscar'
                                  : 'Sin resultados',
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.onSurfaceVariant,
                              ),
                            ),
                          )
                        : ListView.builder(
                            itemCount: hits.length,
                            itemBuilder: (context, i) => ListTile(
                              dense: true,
                              leading: CircleAvatar(
                                radius: 16,
                                child: Text('${hits[i].page + 1}', style: const TextStyle(fontSize: 11)),
                              ),
                              title: Text(
                                hits[i].snippet,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onTap: () => Navigator.pop(context, hits[i].page),
                            ),
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    controller.dispose();
    if (page != null) _goTo(page);
  }

  @override
  Widget build(BuildContext context) {
    final document = _document;
    final theme = Theme.of(context);
    final name = widget.title ?? widget.path.split('/').last;
    return Scaffold(
      backgroundColor: theme.colorScheme.surfaceContainerHighest,
      appBar: _chrome
          ? AppBar(
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  if (document != null)
                    Text(
                      'Página ${_index + 1} de ${document.pageCount}',
                      style: const TextStyle(fontSize: 12),
                    ),
                ],
              ),
              actions: [
                IconButton(
                  tooltip: 'Índice',
                  icon: const Icon(Icons.toc_rounded),
                  onPressed: document == null ? null : _openContents,
                ),
                IconButton(
                  tooltip: 'Miniaturas',
                  icon: const Icon(Icons.grid_view_rounded),
                  onPressed: document == null ? null : _openThumbnails,
                ),
                IconButton(
                  tooltip: 'Buscar',
                  icon: const Icon(Icons.search_rounded),
                  onPressed: document == null ? null : _openSearch,
                ),
              ],
            )
          : null,
      body: _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(Spacing.xl), child: Text('No se pudo abrir el PDF.\n$_error')))
          : document == null
              ? const Center(child: CircularProgressIndicator())
              : PageView.builder(
                  controller: _pages,
                  itemCount: document.pageCount,
                  onPageChanged: (i) {
                    setState(() {
                      _index = i;
                      _zoomed = false;
                      _zoom.value = Matrix4.identity();
                    });
                    _render(i);
                    _render(i + 1);
                  },
                  itemBuilder: (context, i) => _PageView(
                    image: _rendered[i],
                    document: document,
                    index: i,
                    zoom: _zoom,
                    onTapZones: (position, size) {
                      // Zonas: borde izquierdo = anterior, derecho = siguiente,
                      // centro = mostrar u ocultar los mandos.
                      final x = position.dx / size.width;
                      if (x < 0.25 && i > 0) {
                        _goTo(i - 1);
                      } else if (x > 0.75 && i < document.pageCount - 1) {
                        _goTo(i + 1);
                      } else {
                        setState(() => _chrome = !_chrome);
                      }
                    },
                    onDoubleTap: _toggleZoom,
                    onVisible: () => _render(i),
                  ),
                ),
      bottomNavigationBar: _chrome && document != null
          ? BottomAppBar(
              height: 56,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    tooltip: 'Página anterior',
                    icon: const Icon(Icons.chevron_left_rounded),
                    onPressed: _index > 0 ? () => _goTo(_index - 1) : null,
                  ),
                  Text('${_index + 1} / ${document.pageCount}'),
                  IconButton(
                    tooltip: 'Página siguiente',
                    icon: const Icon(Icons.chevron_right_rounded),
                    onPressed: _index < document.pageCount - 1
                        ? () => _goTo(_index + 1)
                        : null,
                  ),
                ],
              ),
            )
          : null,
    );
  }
}

/// Una página: imagen rasterizada, zoom con dos dedos y doble toque.
class _PageView extends StatelessWidget {
  const _PageView({
    required this.image,
    required this.document,
    required this.index,
    required this.zoom,
    required this.onTapZones,
    required this.onDoubleTap,
    required this.onVisible,
  });

  final Uint8List? image;
  final PdfReaderDocument document;
  final int index;
  final TransformationController zoom;
  final void Function(Offset position, Size size) onTapZones;
  final VoidCallback onDoubleTap;
  final VoidCallback onVisible;

  @override
  Widget build(BuildContext context) {
    Widget page = image != null
        ? Image.memory(image!, fit: BoxFit.contain, gaplessPlayback: true)
        : const Center(child: CircularProgressIndicator());
    page = InteractiveViewer(
      transformationController: zoom,
      minScale: 1,
      maxScale: 5,
      child: page,
    );
    return LayoutBuilder(
      builder: (context, constraints) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (details) => onTapZones(
          details.localPosition,
          Size(constraints.maxWidth, constraints.maxHeight),
        ),
        onDoubleTap: onDoubleTap,
        child: page,
      ),
    );
  }
}

/// Miniatura bajo demanda (para la rejilla).
class _Thumb extends StatefulWidget {
  const _Thumb({required this.document, required this.index});

  final PdfReaderDocument document;
  final int index;

  @override
  State<_Thumb> createState() => _ThumbState();
}

class _ThumbState extends State<_Thumb> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final bytes = await widget.document.renderPage(widget.index, scale: 0.35);
    if (mounted) setState(() => _bytes = bytes);
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes == null) return const Center(child: SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)));
    return Image.memory(bytes, fit: BoxFit.cover);
  }
}
