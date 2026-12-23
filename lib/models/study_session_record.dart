// SPDX-License-Identifier: GPL-3.0-or-later

/// Una sesión de estudio cronometrada.
///
/// Se guarda tal cual en `study_timer.json`: es un registro histórico, no se
/// edita después. `seconds` son los segundos realmente estudiados (una sesión
/// terminada a mano guarda lo que llevaba; una completada, el bloque entero).
class StudySessionRecord {
  const StudySessionRecord({
    required this.id,
    required this.startedAt,
    required this.seconds,
    this.notebookId,
    this.notebookTitle,
    this.completed = false,
  });

  final String id;
  final DateTime startedAt;
  final int seconds;

  /// Cuaderno en el que se estudiaba, si se eligió alguno.
  final String? notebookId;
  final String? notebookTitle;

  /// El bloque llegó a su fin (no se cortó antes).
  final bool completed;

  DateTime get endedAt => startedAt.add(Duration(seconds: seconds));

  factory StudySessionRecord.fromJson(Map<String, dynamic> json) => StudySessionRecord(
        id: json['id'] as String? ?? '',
        startedAt: DateTime.tryParse(json['startedAt'] as String? ?? '') ?? DateTime.now(),
        seconds: (json['seconds'] as num?)?.toInt() ?? 0,
        notebookId: json['notebookId'] as String?,
        notebookTitle: json['notebookTitle'] as String?,
        completed: json['completed'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'startedAt': startedAt.toIso8601String(),
        'seconds': seconds,
        if (notebookId != null) 'notebookId': notebookId,
        if (notebookTitle != null) 'notebookTitle': notebookTitle,
        'completed': completed,
      };
}
