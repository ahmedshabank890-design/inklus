// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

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
  final PdfViewerController _controller = PdfViewerController();

  PdfReaderDocument? _document;
  String? _error;
  int _index = 0;
  int _pageCount = 0;

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void dispose() {
    _document?.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    try {
      final document = await PdfReaderDocument.open(widget.path);
      if (!mounted) return;
      setState(() {
        _document = document;
        _pageCount = document.pageCount;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '$error');
    }
  }

  void _goTo(int page) {
    if (_pageCount == 0) return;
    final target = page.clamp(0, _pageCount - 1);
    _controller.goToPage(pageNumber: target + 1);
    setState(() => _index = target);
  }

  Future<void> _openContents() async {
    final document = _document;
    if (document == null) return;
    final entries = await document.outline();
    if (!mounted) return;
    if (entries.isEmpty) {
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
          for (final entry in entries)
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
                  maxCrossAxisExtent: 150,
                  childAspectRatio: 0.7,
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
                          child: _Thumb(document: document, index: i),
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
    final page = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => _SearchSheet(document: document),
    );
    if (page != null) _goTo(page);
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.title ?? widget.path.split('/').last;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(
              _pageCount == 0
                  ? 'Abriendo…'
                  : 'Página ${_index + 1} de $_pageCount',
              style: const TextStyle(fontSize: 12),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Índice',
            icon: const Icon(Icons.toc_rounded),
            onPressed: _document == null ? null : _openContents,
          ),
          IconButton(
            tooltip: 'Miniaturas',
            icon: const Icon(Icons.grid_view_rounded),
            onPressed: _document == null ? null : _openThumbnails,
          ),
          IconButton(
            tooltip: 'Buscar',
            icon: const Icon(Icons.search_rounded),
            onPressed: _document == null ? null : _openSearch,
          ),
        ],
      ),
      body: _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(Spacing.xl),
                child: Text('No se pudo abrir el PDF.\n$_error'),
              ),
            )
          : Stack(
              children: [
                PdfViewer.file(
                  widget.path,
                  controller: _controller,
                  params: PdfViewerParams(
                    backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
                    onPageChanged: (page) {
                      final index = (page ?? 1) - 1;
                      if (index != _index && mounted) setState(() => _index = index);
                    },
                    onDocumentChanged: (document) {
                      if (document != null && mounted) {
                        setState(() => _pageCount = document.pages.length);
                      }
                    },
                  ),
                ),
                // Zonas para pasar de página: un cuarto del ancho a cada lado.
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width: MediaQuery.of(context).size.width * 0.22,
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: () => _goTo(_index - 1),
                  ),
                ),
                Positioned(
                  right: 0,
                  top: 0,
                  bottom: 0,
                  width: MediaQuery.of(context).size.width * 0.22,
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: () => _goTo(_index + 1),
                  ),
                ),
              ],
            ),
      bottomNavigationBar: _pageCount == 0
          ? null
          : BottomAppBar(
              height: 56,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    tooltip: 'Página anterior',
                    icon: const Icon(Icons.chevron_left_rounded),
                    onPressed: _index > 0 ? () => _goTo(_index - 1) : null,
                  ),
                  Text('${_index + 1} / $_pageCount'),
                  IconButton(
                    tooltip: 'Página siguiente',
                    icon: const Icon(Icons.chevron_right_rounded),
                    onPressed: _index < _pageCount - 1 ? () => _goTo(_index + 1) : null,
                  ),
                ],
              ),
            ),
    );
  }
}

/// Miniatura bajo demanda.
class _Thumb extends StatefulWidget {
  const _Thumb({required this.document, required this.index});

  final PdfReaderDocument document;
  final int index;

  @override
  State<_Thumb> createState() => _ThumbState();
}

class _ThumbState extends State<_Thumb> {
  ui.Image? _image;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rendered = await widget.document.renderPage(widget.index);
    final image = await rendered?.createImage();
    if (mounted) setState(() => _image = image);
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    if (image == null) {
      return const Center(
        child: SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    return RawImage(image: image, fit: BoxFit.cover);
  }
}

/// Hoja de búsqueda: escribe, busca en todas las páginas y salta al resultado.
class _SearchSheet extends StatefulWidget {
  const _SearchSheet({required this.document});

  final PdfReaderDocument document;

  @override
  State<_SearchSheet> createState() => _SearchSheetState();
}

class _SearchSheetState extends State<_SearchSheet> {
  final TextEditingController _query = TextEditingController();
  List<PdfSearchHit> _hits = const [];
  bool _searching = false;
  int _generation = 0;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final generation = ++_generation;
    final text = _query.text.trim();
    if (text.isEmpty) {
      setState(() {
        _hits = const [];
        _searching = false;
      });
      return;
    }
    setState(() => _searching = true);
    final hits = await widget.document.search(text);
    if (!mounted || generation != _generation) return;
    setState(() {
      _hits = hits;
      _searching = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.7,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(Spacing.lg),
              child: TextField(
                controller: _query,
                autofocus: true,
                onChanged: (_) => _search(),
                decoration: const InputDecoration(
                  labelText: 'Buscar en el documento',
                  prefixIcon: Icon(Icons.search_rounded),
                ),
              ),
            ),
            Expanded(
              child: _hits.isEmpty
                  ? Center(
                      child: Text(
                        _query.text.trim().isEmpty
                            ? 'Escribe algo para buscar'
                            : (_searching ? 'Buscando…' : 'Sin resultados'),
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                    )
                  : ListView.builder(
                      itemCount: _hits.length,
                      itemBuilder: (context, i) => ListTile(
                        dense: true,
                        leading: CircleAvatar(
                          radius: 16,
                          child: Text(
                            '${_hits[i].page + 1}',
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                        title: Text(
                          _hits[i].snippet,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () => Navigator.pop(context, _hits[i].page),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
