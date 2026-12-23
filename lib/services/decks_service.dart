// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:fsrs/fsrs.dart';

import '../models/deck.dart';
import '../models/id.dart';
import 'app_paths.dart';
import 'file_utils.dart';

/// Mazos de tarjetas escritas, con repetición espaciada FSRS.
///
/// Guarda todo en `<appSupport>/inklus/decks.json`. Es un archivo propio: las
/// tarjetas de recorte de las notas, el canvas y los cuadernos no se tocan, y
/// borrar este archivo deja la app como estaba.
class DecksService extends ChangeNotifier {
  DecksService._();

  static final DecksService instance = DecksService._();

  final List<Deck> decks = [];
  final List<TypedCard> cards = [];

  /// Planificador FSRS con los parámetros por defecto del paquete oficial.
  final Scheduler scheduler = Scheduler();

  bool _loaded = false;
  bool get loaded => _loaded;

  Future<File> _file() async {
    final root = await AppPaths.root();
    return File('${root.path}/decks.json');
  }

  Future<void> load() async {
    if (_loaded) return;
    final file = await _file();
    if (await file.exists()) {
      try {
        final data = jsonDecode(await file.readAsString());
        if (data is Map<String, dynamic>) {
          decks
            ..clear()
            ..addAll(
              (data['decks'] as List<dynamic>? ?? const [])
                  .whereType<Map<String, dynamic>>()
                  .map(Deck.fromJson),
            );
          cards
            ..clear()
            ..addAll(
              (data['cards'] as List<dynamic>? ?? const [])
                  .whereType<Map<String, dynamic>>()
                  .map(TypedCard.fromJson),
            );
        }
      } catch (error) {
        debugPrint('DecksService.load: $error');
      }
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _save() async {
    final file = await _file();
    await writeAtomic(
      file,
      jsonEncode({
        'version': 1,
        'decks': [for (final d in decks) d.toJson()],
        'cards': [for (final c in cards) c.toJson()],
      }),
    );
  }

  // ------------------------------------------------------------------ mazos

  List<TypedCard> cardsOf(String deckId) =>
      [for (final c in cards) if (c.deckId == deckId) c];

  /// Tarjetas que tocan hoy en un mazo (o en todos si [deckId] es null).
  List<TypedCard> dueCards({String? deckId, DateTime? now}) {
    final moment = now ?? DateTime.now();
    final list = [
      for (final c in cards)
        if (deckId == null || c.deckId == deckId)
          if (c.isDue(moment)) c,
    ]..sort((a, b) => a.due.compareTo(b.due));
    return list;
  }

  int dueCount(String deckId) => dueCards(deckId: deckId).length;

  int get totalDue => dueCards().length;

  int cardsCount(String deckId) => cardsOf(deckId).length;

  Future<Deck> addDeck(String name) async {
    final deck = Deck(id: newId('deck'), name: name.trim());
    decks.add(deck);
    notifyListeners();
    await _save();
    return deck;
  }

  Future<void> renameDeck(String deckId, String name) async {
    for (final d in decks) {
      if (d.id == deckId) d.name = name.trim();
    }
    notifyListeners();
    await _save();
  }

  Future<void> deleteDeck(String deckId) async {
    decks.removeWhere((d) => d.id == deckId);
    cards.removeWhere((c) => c.deckId == deckId);
    notifyListeners();
    await _save();
  }

  // --------------------------------------------------------------- tarjetas

  /// Crea una tarjeta nueva. El planificador la deja lista para hoy.
  Future<TypedCard> addCard({
    required String deckId,
    required String front,
    required String back,
  }) async {
    final state = await Card.create();
    final card = TypedCard(
      id: newId('card'),
      deckId: deckId,
      front: front.trim(),
      back: back.trim(),
      fsrs: state.toMap(),
    );
    cards.add(card);
    notifyListeners();
    await _save();
    return card;
  }

  Future<void> updateCard(String cardId, {String? front, String? back}) async {
    for (final c in cards) {
      if (c.id != cardId) continue;
      if (front != null) c.front = front.trim();
      if (back != null) c.back = back.trim();
    }
    notifyListeners();
    await _save();
  }

  Future<void> deleteCard(String cardId) async {
    cards.removeWhere((c) => c.id == cardId);
    notifyListeners();
    await _save();
  }

  /// Aplica una respuesta y guarda el nuevo estado de la tarjeta.
  Future<void> review(String cardId, Rating rating) async {
    for (final c in cards) {
      if (c.id != cardId) continue;
      final result = scheduler.reviewCard(c.card, rating);
      c.fsrs = result.card.toMap();
      break;
    }
    notifyListeners();
    await _save();
  }

  /// Qué pasaría con cada botón: el intervalo que saldría en cada uno.
  List<GradePreview> previews(TypedCard card) {
    final now = DateTime.now().toUtc();
    const labels = {
      Rating.again: 'Otra vez',
      Rating.hard: 'Difícil',
      Rating.good: 'Bien',
      Rating.easy: 'Fácil',
    };
    return [
      for (final rating in Rating.values)
        () {
          final result = scheduler.reviewCard(card.card, rating);
          final seconds = result.card.due.difference(now).inSeconds;
          return GradePreview(
            rating,
            labels[rating] ?? rating.name,
            shortInterval(seconds < 0 ? 0 : seconds),
          );
        }(),
    ];
  }
}
