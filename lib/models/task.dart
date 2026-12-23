// SPDX-License-Identifier: GPL-3.0-or-later

/// Tareas, materias y horario semanal.
///
/// Añadido sobre Inklus: nada de lo que ya existe (cuadernos, canvas, notas)
/// depende de estos modelos, y si se borran estos archivos la app sigue igual.
library;

/// Prioridad de una tarea, de menos a más urgente.
enum TaskPriority {
  low,
  normal,
  high;

  static TaskPriority fromName(String? value) => TaskPriority.values.firstWhere(
        (p) => p.name == value,
        orElse: () => TaskPriority.normal,
      );
}

/// Una materia o asignatura: el eje al que se cuelgan tareas y clases.
class Subject {
  Subject({
    required this.id,
    required this.name,
    this.color,
    this.teacher = '',
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  final String id;
  String name;

  /// Color ARGB de la materia, o null para usar el del tema.
  int? color;
  String teacher;
  final DateTime createdAt;

  factory Subject.fromJson(Map<String, dynamic> json) => Subject(
        id: json['id'] as String,
        name: json['name'] as String? ?? '',
        color: json['color'] as int?,
        teacher: json['teacher'] as String? ?? '',
        createdAt: DateTime.tryParse(json['createdAt'] as String? ?? ''),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'color': color,
        'teacher': teacher,
        'createdAt': createdAt.toIso8601String(),
      };
}

/// Un trabajo con fecha de entrega y prioridad.
class Assignment {
  Assignment({
    required this.id,
    required this.title,
    this.subjectId,
    this.dueAt,
    this.priority = TaskPriority.normal,
    this.done = false,
    this.notes = '',
    DateTime? createdAt,
    this.completedAt,
  }) : createdAt = createdAt ?? DateTime.now();

  final String id;
  String title;
  String? subjectId;
  DateTime? dueAt;
  TaskPriority priority;
  bool done;
  String notes;
  final DateTime createdAt;
  DateTime? completedAt;

  bool get overdue {
    final due = dueAt;
    if (due == null || done) return false;
    return due.isBefore(DateTime.now());
  }

  factory Assignment.fromJson(Map<String, dynamic> json) => Assignment(
        id: json['id'] as String,
        title: json['title'] as String? ?? '',
        subjectId: json['subjectId'] as String?,
        dueAt: DateTime.tryParse(json['dueAt'] as String? ?? ''),
        priority: TaskPriority.fromName(json['priority'] as String?),
        done: json['done'] as bool? ?? false,
        notes: json['notes'] as String? ?? '',
        createdAt: DateTime.tryParse(json['createdAt'] as String? ?? ''),
        completedAt: DateTime.tryParse(json['completedAt'] as String? ?? ''),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'subjectId': subjectId,
        'dueAt': dueAt?.toIso8601String(),
        'priority': priority.name,
        'done': done,
        'notes': notes,
        'createdAt': createdAt.toIso8601String(),
        'completedAt': completedAt?.toIso8601String(),
      };
}

/// Una celda del horario semanal: materia en un día y una franja.
class TimetableSlot {
  TimetableSlot({
    required this.id,
    required this.day,
    required this.startMinute,
    required this.endMinute,
    this.subjectId,
    this.room = '',
  });

  final String id;

  /// 0 = lunes … 6 = domingo.
  int day;

  /// Minutos desde medianoche.
  int startMinute;
  int endMinute;
  String? subjectId;
  String room;

  String get startLabel => formatMinute(startMinute);
  String get endLabel => formatMinute(endMinute);

  static String formatMinute(int minute) {
    final h = (minute ~/ 60).toString().padLeft(2, '0');
    final m = (minute % 60).toString().padLeft(2, '0');
    return '$h:$m';
  }

  factory TimetableSlot.fromJson(Map<String, dynamic> json) => TimetableSlot(
        id: json['id'] as String,
        day: json['day'] as int? ?? 0,
        startMinute: json['start'] as int? ?? 8 * 60,
        endMinute: json['end'] as int? ?? 9 * 60,
        subjectId: json['subjectId'] as String?,
        room: json['room'] as String? ?? '',
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'day': day,
        'start': startMinute,
        'end': endMinute,
        'subjectId': subjectId,
        'room': room,
      };
}
