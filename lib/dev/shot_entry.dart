// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../services/app_paths.dart';
import '../ui/decks_screen.dart';
import '../ui/study_timer_screen.dart';
import '../ui/tasks_screen.dart';

/// Solo para capturas de pantalla en el emulador.
///
/// Se arranca con `--dart-define=INKLUS_SHOT=timer|tasks|decks`: escribe unos
/// datos de ejemplo y abre esa pantalla encima de lo que haya. Sin la
/// definición no hace nada, así que no afecta a la app normal.
const String kShotScreen = String.fromEnvironment('INKLUS_SHOT');

Future<void> maybeOpenShotScreen() async {
  if (kShotScreen.isEmpty) return;
  try {
    await _seed();
  } catch (error) {
    debugPrint('shot_entry: no se pudo sembrar: $error');
  }
  // Deja que la app monte su primera pantalla.
  await Future<void>.delayed(const Duration(seconds: 3));
  final navigator = InklusApp.navigatorKey.currentState;
  if (navigator == null) return;
  final Widget screen = switch (kShotScreen) {
    'tasks' => const TasksScreen(),
    'timetable' => const TasksScreen(initialTab: 1),
    'decks' => const DecksScreen(),
    _ => const StudyTimerScreen(),
  };
  await navigator.push(MaterialPageRoute<void>(builder: (_) => screen));
}

Future<void> _seed() async {
  final root = await AppPaths.root();
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  String iso(DateTime d) => d.toIso8601String();

  await File('${root.path}/study_timer.json').writeAsString(jsonEncode({
    'version': 1,
    'focusMinutes': 25,
    'breakMinutes': 5,
    'longBreakMinutes': 15,
    'cyclesBeforeLongBreak': 4,
    'blocksInCycle': 2,
    'sessions': [
      for (final (days, minutes) in [(0, 45), (1, 30), (2, 25), (3, 50), (5, 20)])
        {
          'id': 'shot_$days',
          'startedAt': iso(today.subtract(Duration(days: days)).add(const Duration(hours: 9))),
          'seconds': minutes * 60,
          'notebookTitle': 'Biología',
          'completed': true,
        },
    ],
  }));

  await File('${root.path}/tasks.json').writeAsString(jsonEncode({
    'version': 1,
    'subjects': [
      {'id': 'sub_1', 'name': 'Biología', 'color': 0xFF3F7D5B, 'teacher': 'Marta'},
      {'id': 'sub_2', 'name': 'Historia', 'color': 0xFF8A5A2B, 'teacher': 'Luis'},
      {'id': 'sub_3', 'name': 'Matemáticas', 'color': 0xFF3F5B8A, 'teacher': ''},
    ],
    'assignments': [
      {
        'id': 'as_1',
        'title': 'Resumen del tema 4',
        'subjectId': 'sub_1',
        'dueAt': iso(today.add(const Duration(days: 1, hours: 18))),
        'priority': 'high',
        'done': false,
        'notes': '',
        'createdAt': iso(now),
      },
      {
        'id': 'as_2',
        'title': 'Ejercicios de integrales',
        'subjectId': 'sub_3',
        'dueAt': iso(today.add(const Duration(days: 3, hours: 20))),
        'priority': 'normal',
        'done': false,
        'notes': '',
        'createdAt': iso(now),
      },
      {
        'id': 'as_3',
        'title': 'Leer capítulo 7',
        'subjectId': 'sub_2',
        'dueAt': iso(today.add(const Duration(days: 5))),
        'priority': 'low',
        'done': true,
        'notes': '',
        'createdAt': iso(now),
        'completedAt': iso(now),
      },
    ],
    'slots': [
      {'id': 'sl_1', 'day': 0, 'start': 480, 'end': 540, 'subjectId': 'sub_1', 'room': 'Aula 12'},
      {'id': 'sl_2', 'day': 0, 'start': 600, 'end': 660, 'subjectId': 'sub_3', 'room': 'Aula 7'},
      {'id': 'sl_3', 'day': 2, 'start': 540, 'end': 600, 'subjectId': 'sub_2', 'room': 'Aula 3'},
      {'id': 'sl_4', 'day': 3, 'start': 480, 'end': 540, 'subjectId': 'sub_3', 'room': 'Aula 7'},
      {'id': 'sl_5', 'day': 4, 'start': 660, 'end': 720, 'subjectId': 'sub_1', 'room': 'Laboratorio'},
    ],
  }));
}
