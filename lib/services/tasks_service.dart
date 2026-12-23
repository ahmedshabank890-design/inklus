// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/id.dart';
import '../models/task.dart';
import 'app_paths.dart';
import 'file_utils.dart';

/// Guarda materias, tareas y horario en `<appSupport>/inklus/tasks.json`.
///
/// Es un archivo propio, al lado de los que ya escribe Inklus: los cuadernos,
/// las notas y el canvas no se tocan, y borrar este archivo deja la app como
/// estaba antes de la función.
class TasksService extends ChangeNotifier {
  TasksService._();

  static final TasksService instance = TasksService._();

  final List<Subject> subjects = [];
  final List<Assignment> assignments = [];
  final List<TimetableSlot> slots = [];

  bool _loaded = false;
  bool get loaded => _loaded;

  Future<File> _file() async {
    final root = await AppPaths.root();
    return File('${root.path}/tasks.json');
  }

  /// Lee el archivo. Se llama una vez al arrancar la pantalla de tareas.
  Future<void> load() async {
    if (_loaded) return;
    final file = await _file();
    if (await file.exists()) {
      try {
        final data = jsonDecode(await file.readAsString());
        if (data is Map<String, dynamic>) {
          subjects
            ..clear()
            ..addAll(
              (data['subjects'] as List<dynamic>? ?? const [])
                  .whereType<Map<String, dynamic>>()
                  .map(Subject.fromJson),
            );
          assignments
            ..clear()
            ..addAll(
              (data['assignments'] as List<dynamic>? ?? const [])
                  .whereType<Map<String, dynamic>>()
                  .map(Assignment.fromJson),
            );
          slots
            ..clear()
            ..addAll(
              (data['slots'] as List<dynamic>? ?? const [])
                  .whereType<Map<String, dynamic>>()
                  .map(TimetableSlot.fromJson),
            );
        }
      } catch (error) {
        // Un archivo ilegible no debe romper la app: se empieza vacío y se
        // sobrescribe en el siguiente guardado.
        debugPrint('TasksService.load: $error');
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
        'subjects': [for (final s in subjects) s.toJson()],
        'assignments': [for (final a in assignments) a.toJson()],
        'slots': [for (final s in slots) s.toJson()],
      }),
    );
    notifyListeners();
  }

  // ---- materias -----------------------------------------------------------------------------

  Subject? subjectById(String? id) {
    if (id == null) return null;
    for (final subject in subjects) {
      if (subject.id == id) return subject;
    }
    return null;
  }

  Future<Subject> addSubject(String name, {int? color, String teacher = ''}) async {
    final subject = Subject(
      id: newId('subj'),
      name: name.trim().isEmpty ? 'Materia' : name.trim(),
      color: color,
      teacher: teacher,
    );
    subjects.add(subject);
    await _save();
    return subject;
  }

  Future<void> updateSubject(Subject subject) async {
    final index = subjects.indexWhere((s) => s.id == subject.id);
    if (index >= 0) {
      subjects[index] = subject;
      await _save();
    }
  }

  Future<void> deleteSubject(String id) async {
    subjects.removeWhere((s) => s.id == id);
    for (final assignment in assignments) {
      if (assignment.subjectId == id) assignment.subjectId = null;
    }
    slots.removeWhere((slot) => slot.subjectId == id);
    await _save();
  }

  // ---- tareas -------------------------------------------------------------------------------

  Future<Assignment> addAssignment({
    required String title,
    String? subjectId,
    DateTime? dueAt,
    TaskPriority priority = TaskPriority.normal,
    String notes = '',
  }) async {
    final assignment = Assignment(
      id: newId('task'),
      title: title.trim().isEmpty ? 'Tarea' : title.trim(),
      subjectId: subjectId,
      dueAt: dueAt,
      priority: priority,
      notes: notes,
    );
    assignments.add(assignment);
    await _save();
    return assignment;
  }

  Future<void> updateAssignment(Assignment assignment) async {
    final index = assignments.indexWhere((a) => a.id == assignment.id);
    if (index >= 0) {
      assignments[index] = assignment;
      await _save();
    }
  }

  Future<void> setDone(Assignment assignment, bool done) async {
    assignment.done = done;
    assignment.completedAt = done ? DateTime.now() : null;
    await _save();
  }

  Future<void> deleteAssignment(String id) async {
    assignments.removeWhere((a) => a.id == id);
    await _save();
  }

  /// Pendientes primero, con la entrega más próxima arriba y las que no
  /// tienen fecha al final. Las hechas van abajo.
  List<Assignment> get sorted {
    final pending = assignments.where((a) => !a.done).toList()
      ..sort((a, b) {
        final dueA = a.dueAt;
        final dueB = b.dueAt;
        if (dueA == null && dueB == null) return a.createdAt.compareTo(b.createdAt);
        if (dueA == null) return 1;
        if (dueB == null) return -1;
        return dueA.compareTo(dueB);
      });
    final done = assignments.where((a) => a.done).toList()
      ..sort((a, b) => (b.completedAt ?? b.createdAt).compareTo(a.completedAt ?? a.createdAt));
    return [...pending, ...done];
  }

  int get pendingCount => assignments.where((a) => !a.done).length;

  int get overdueCount => assignments.where((a) => a.overdue).length;

  /// Tareas cuya entrega cae en los próximos [days] días.
  List<Assignment> dueWithin(int days) {
    final now = DateTime.now();
    final limit = now.add(Duration(days: days));
    return assignments
        .where((a) => !a.done && a.dueAt != null && a.dueAt!.isAfter(now) && a.dueAt!.isBefore(limit))
        .toList()
      ..sort((a, b) => a.dueAt!.compareTo(b.dueAt!));
  }

  // ---- horario ------------------------------------------------------------------------------

  Future<TimetableSlot> addSlot({
    required int day,
    required int startMinute,
    required int endMinute,
    String? subjectId,
    String room = '',
  }) async {
    final slot = TimetableSlot(
      id: newId('slot'),
      day: day,
      startMinute: startMinute,
      endMinute: endMinute,
      subjectId: subjectId,
      room: room,
    );
    slots.add(slot);
    await _save();
    return slot;
  }

  Future<void> updateSlot(TimetableSlot slot) async {
    final index = slots.indexWhere((s) => s.id == slot.id);
    if (index >= 0) {
      slots[index] = slot;
      await _save();
    }
  }

  Future<void> deleteSlot(String id) async {
    slots.removeWhere((s) => s.id == id);
    await _save();
  }

  List<TimetableSlot> slotsForDay(int day) =>
      slots.where((s) => s.day == day).toList()..sort((a, b) => a.startMinute.compareTo(b.startMinute));

  /// La clase de hoy a la que toca ir ahora, si hay alguna.
  TimetableSlot? currentSlot() {
    final now = DateTime.now();
    final minute = now.hour * 60 + now.minute;
    final today = now.weekday - 1;
    for (final slot in slotsForDay(today)) {
      if (minute >= slot.startMinute && minute < slot.endMinute) return slot;
    }
    return null;
  }

  /// Franjas distintas del horario, ordenadas: las filas de la rejilla.
  List<({int start, int end})> get periods {
    final seen = <String>{};
    final rows = <({int start, int end})>[];
    for (final slot in slots) {
      final key = '${slot.startMinute}-${slot.endMinute}';
      if (seen.add(key)) rows.add((start: slot.startMinute, end: slot.endMinute));
    }
    rows.sort((a, b) => a.start.compareTo(b.start));
    return rows;
  }
}
