// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:fsrs/fsrs.dart' show Rating;
import 'package:material_ui/material_ui.dart';

import '../models/deck.dart';
import '../services/decks_service.dart';
import 'theme/tokens.dart';
import 'widgets/dialogs.dart';

/// Tarjetas escritas a mano con repetición espaciada FSRS.
///
/// Función añadida sobre Inklus. Vive en su propia pantalla y en su propio
/// archivo de datos: no cambia el canvas, ni los cuadernos, ni las tarjetas de
/// recorte que ya tenían las notas. Si se quita esta pantalla, la app queda
/// como estaba.
class DecksScreen extends StatefulWidget {
  const DecksScreen({super.key});

  @override
  State<DecksScreen> createState() => _DecksScreenState();
}

class _DecksScreenState extends State<DecksScreen> {
  final DecksService _service = DecksService.instance;

  @override
  void initState() {
    super.initState();
    _service.load();
    _service.addListener(_onChanged);
  }

  @override
  void dispose() {
    _service.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _newDeck() async {
    final name = await showTextPrompt(
      context,
      title: 'Nuevo mazo',
      hint: 'Biología, Vocabulario…',
      confirmLabel: 'Crear',
    );
    if (name == null || name.trim().isEmpty) return;
    await _service.addDeck(name);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final decks = _service.decks;
    return Scaffold(
      appBar: AppBar(title: const Text('Tarjetas')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _newDeck,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Nuevo mazo'),
      ),
      body: decks.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(Spacing.xl),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.style_outlined,
                      size: 56,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(height: Spacing.md),
                    Text(
                      'Todavía no hay mazos',
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: Spacing.xs),
                    Text(
                      'Crea un mazo y escribe tus tarjetas: la app decide '
                      'cuándo toca repasarlas.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(
                Spacing.lg,
                Spacing.lg,
                Spacing.lg,
                Spacing.xxxl,
              ),
              itemCount: decks.length,
              separatorBuilder: (_, _) => const SizedBox(height: Spacing.sm),
              itemBuilder: (context, i) {
                final deck = decks[i];
                final due = _service.dueCount(deck.id);
                final total = _service.cardsCount(deck.id);
                return Card(
                  elevation: 0,
                  color: theme.colorScheme.surfaceContainerHighest,
                  shape: const RoundedRectangleBorder(borderRadius: Radii.lgAll),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: Spacing.lg,
                      vertical: Spacing.sm,
                    ),
                    leading: Icon(
                      Icons.style_rounded,
                      color: theme.colorScheme.primary,
                    ),
                    title: Text(deck.name),
                    subtitle: Text(
                      total == 0
                          ? 'Sin tarjetas'
                          : '$total ${total == 1 ? 'tarjeta' : 'tarjetas'}'
                              '${due > 0 ? ' · $due para hoy' : ''}',
                    ),
                    trailing: due > 0
                        ? Badge(
                            label: Text('$due'),
                            backgroundColor: theme.colorScheme.primary,
                          )
                        : const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => DeckScreen(deckId: deck.id),
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

/// Las tarjetas de un mazo: listarlas, escribirlas y empezar el repaso.
class DeckScreen extends StatefulWidget {
  const DeckScreen({super.key, required this.deckId});

  final String deckId;

  @override
  State<DeckScreen> createState() => _DeckScreenState();
}

class _DeckScreenState extends State<DeckScreen> {
  final DecksService _service = DecksService.instance;

  @override
  void initState() {
    super.initState();
    _service.load();
    _service.addListener(_onChanged);
  }

  @override
  void dispose() {
    _service.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  Deck? get _deck {
    for (final d in _service.decks) {
      if (d.id == widget.deckId) return d;
    }
    return null;
  }

  Future<void> _edit({TypedCard? card}) async {
    final front = TextEditingController(text: card?.front ?? '');
    final back = TextEditingController(text: card?.back ?? '');
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(card == null ? 'Nueva tarjeta' : 'Editar tarjeta'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: front,
              autofocus: true,
              maxLines: 3,
              minLines: 1,
              decoration: const InputDecoration(
                labelText: 'Delante (la pregunta)',
              ),
            ),
            const SizedBox(height: Spacing.md),
            TextField(
              controller: back,
              maxLines: 4,
              minLines: 1,
              decoration: const InputDecoration(
                labelText: 'Detrás (la respuesta)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    if (saved == true && front.text.trim().isNotEmpty) {
      if (card == null) {
        await _service.addCard(
          deckId: widget.deckId,
          front: front.text,
          back: back.text,
        );
      } else {
        await _service.updateCard(card.id, front: front.text, back: back.text);
      }
    }
    front.dispose();
    back.dispose();
  }

  Future<void> _delete(TypedCard card) async {
    final ok = await showConfirmDialog(
      context,
      title: 'Borrar la tarjeta',
      message: 'Se borra «${card.front}» y su historial de repasos.',
      confirmLabel: 'Borrar',
      destructive: true,
    );
    if (ok) await _service.deleteCard(card.id);
  }

  String _dueLabel(TypedCard card) {
    final days = card.daysUntilDue;
    if (card.isDue(DateTime.now())) return 'Para hoy';
    if (days <= 0) return 'Pronto';
    return days == 1 ? 'En 1 día' : 'En $days días';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final deck = _deck;
    final cards = _service.cardsOf(widget.deckId);
    final due = _service.dueCards(deckId: widget.deckId).length;
    return Scaffold(
      appBar: AppBar(
        title: Text(deck?.name ?? 'Mazo'),
        actions: [
          if (due > 0)
            Padding(
              padding: const EdgeInsets.only(right: Spacing.md),
              child: FilledButton.tonalIcon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ReviewScreen(deckId: widget.deckId),
                  ),
                ),
                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                label: Text('Repasar ($due)'),
              ),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Nueva tarjeta'),
      ),
      body: cards.isEmpty
          ? Center(
              child: Text(
                'Este mazo está vacío',
                style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(
                Spacing.lg,
                Spacing.lg,
                Spacing.lg,
                Spacing.xxxl,
              ),
              itemCount: cards.length,
              separatorBuilder: (_, _) => const SizedBox(height: Spacing.sm),
              itemBuilder: (context, i) {
                final card = cards[i];
                return Card(
                  elevation: 0,
                  color: theme.colorScheme.surfaceContainerHighest,
                  shape: const RoundedRectangleBorder(borderRadius: Radii.lgAll),
                  child: ListTile(
                    title: Text(
                      card.front,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      card.back.isEmpty ? _dueLabel(card) : '${card.back}\n${_dueLabel(card)}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    isThreeLine: card.back.isNotEmpty,
                    onTap: () => _edit(card: card),
                    trailing: IconButton(
                      tooltip: 'Borrar',
                      icon: const Icon(Icons.delete_outline_rounded),
                      onPressed: () => _delete(card),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

/// Repaso del día: pregunta, respuesta y cuatro botones con lo que pasará.
class ReviewScreen extends StatefulWidget {
  const ReviewScreen({super.key, required this.deckId});

  final String deckId;

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  final DecksService _service = DecksService.instance;

  late final List<String> _queue = [
    for (final c in _service.dueCards(deckId: widget.deckId)) c.id,
  ];

  bool _showBack = false;
  int _done = 0;

  TypedCard? get _card {
    final byId = {for (final c in _service.cards) c.id: c};
    _queue.removeWhere((id) => !byId.containsKey(id));
    return _queue.isEmpty ? null : byId[_queue.first];
  }

  Future<void> _grade(Rating rating) async {
    final card = _card;
    if (card == null) return;
    await _service.review(card.id, rating);
    if (!mounted) return;
    setState(() {
      _queue.removeAt(0);
      if (rating == Rating.again) {
        _queue.add(card.id);
      } else {
        _done++;
      }
      _showBack = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final card = _card;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Repaso'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(28),
          child: Padding(
            padding: const EdgeInsets.only(bottom: Spacing.sm),
            child: Text(
              '$_done hechas · ${_queue.length} en la cola',
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        ),
      ),
      body: card == null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.check_circle_rounded,
                    size: 56,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(height: Spacing.md),
                  Text('Repaso terminado', style: theme.textTheme.titleMedium),
                  const SizedBox(height: Spacing.xs),
                  Text(
                    'Vuelve mañana: el planificador decide cuándo toca.',
                    style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(Spacing.lg),
              children: [
                Card(
                  elevation: 0,
                  color: theme.colorScheme.surfaceContainerHighest,
                  shape: const RoundedRectangleBorder(borderRadius: Radii.lgAll),
                  child: Padding(
                    padding: const EdgeInsets.all(Spacing.xl),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          card.front,
                          style: theme.textTheme.headlineSmall,
                        ),
                        if (_showBack) ...[
                          const Divider(height: Spacing.xxl),
                          Text(card.back, style: theme.textTheme.titleMedium),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: Spacing.lg),
                if (!_showBack)
                  FilledButton.icon(
                    onPressed: () => setState(() => _showBack = true),
                    icon: const Icon(Icons.visibility_outlined),
                    label: const Text('Mostrar respuesta'),
                  )
                else
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: Spacing.sm,
                    runSpacing: Spacing.sm,
                    children: [
                      for (final p in _service.previews(card))
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: switch (p.rating) {
                              Rating.again => theme.colorScheme.error,
                              Rating.hard => theme.colorScheme.tertiary,
                              Rating.good => theme.colorScheme.primary,
                              Rating.easy => theme.colorScheme.secondary,
                            },
                          ),
                          onPressed: () => _grade(p.rating),
                          child: Text('${p.label}\n${p.when}'),
                        ),
                    ],
                  ),
              ],
            ),
    );
  }
}
