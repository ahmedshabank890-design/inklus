// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:fsrs/fsrs.dart';

/// Un mazo de tarjetas escritas a mano (no recortes de una página).
///
/// Función añadida sobre Inklus: las tarjetas de recorte que ya existen en las
/// notas (`Flashcard`) siguen igual; esto es un sistema aparte, con sus propios
/// modelos y su propio archivo.
class Deck {
  Deck({required this.id, required this.name, DateTime? createdAt})
      : createdAt = createdAt ?? DateTime.now();

  final String id;
  String name;
  final DateTime createdAt;

  factory Deck.fromJson(Map<String, dynamic> json) => Deck(
        id: json['id'] as String,
        name: json['name'] as String? ?? '',
        createdAt: DateTime.tryParse(json['createdAt'] as String? ?? ''),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'createdAt': createdAt.toIso8601String(),
      };
}

/// Una tarjeta escrita: pregunta delante, respuesta detrás, y su estado de
/// repetición espaciada (FSRS) guardado tal cual lo devuelve el planificador.
class TypedCard {
  TypedCard({
    required this.id,
    required this.deckId,
    required this.front,
    required this.back,
    required this.fsrs,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  final String id;
  final String deckId;
  String front;
  String back;

  /// Estado del planificador (`Card.toMap()`), para no reinterpretarlo.
  Map<String, dynamic> fsrs;

  final DateTime createdAt;

  /// El planificador solo trabaja en UTC.
  Card get card => Card.fromMap(fsrs);

  DateTime get due => card.due;

  bool isDue(DateTime now) => !due.isAfter(now.toUtc());

  /// Días que faltan para el próximo repaso (negativo = atrasada).
  int get daysUntilDue =>
      due.difference(DateTime.now().toUtc()).inHours ~/ 24;

  factory TypedCard.fromJson(Map<String, dynamic> json) => TypedCard(
        id: json['id'] as String,
        deckId: json['deckId'] as String? ?? '',
        front: json['front'] as String? ?? '',
        back: json['back'] as String? ?? '',
        fsrs: Map<String, dynamic>.from(
          json['fsrs'] as Map? ?? const <String, dynamic>{},
        ),
        createdAt: DateTime.tryParse(json['createdAt'] as String? ?? ''),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'deckId': deckId,
        'front': front,
        'back': back,
        'fsrs': fsrs,
        'createdAt': createdAt.toIso8601String(),
      };
}

/// Lo que el planificador dice de cada botón, para enseñarlo antes de pulsar.
class GradePreview {
  const GradePreview(this.rating, this.label, this.when);

  final Rating rating;
  final String label;

  /// Texto corto del próximo repaso («10 min», «3 días»).
  final String when;
}

/// Texto corto de un intervalo en segundos: minutos, horas, días, meses, años.
String shortInterval(int seconds) {
  if (seconds < 60) return '${seconds}s';
  final minutes = seconds ~/ 60;
  if (minutes < 60) return '$minutes min';
  final hours = minutes ~/ 60;
  if (hours < 24) return '$hours h';
  final days = hours ~/ 24;
  if (days < 31) return days == 1 ? '1 día' : '$days días';
  final months = (days / 30).round();
  if (months < 12) return months == 1 ? '1 mes' : '$months meses';
  final years = (days / 365).round();
  return years == 1 ? '1 año' : '$years años';
}
