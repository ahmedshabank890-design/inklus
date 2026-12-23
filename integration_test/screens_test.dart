// SPDX-License-Identifier: GPL-3.0-or-later
// Deja una pantalla añadida en el emulador y la mantiene ahí, para capturarla
// desde fuera con `adb exec-out screencap -p`. No usa la API de capturas del
// harness (se cuelga con el GPU por software).
//
//   flutter test integration_test/screens_test.dart -d <dispositivo> \
//     --plain-name "shot timer"
//
// Usa una carpeta de datos temporal con historial de ejemplo.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:inklus/app.dart';
import 'package:inklus/services/app_paths.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Directory data;

  setUp(() {
    data = Directory.systemTemp.createTempSync('inklus_shots_');
    AppPaths.rootOverride = data;
    SharedPreferences.setMockInitialValues({});
    _seed(data);
  });

  tearDown(() {
    AppPaths.rootOverride = null;
    if (data.existsSync()) data.deleteSync(recursive: true);
  });

  Future<void> waitFor(WidgetTester tester, Finder finder,
      {Duration timeout = const Duration(seconds: 25)}) async {
    final end = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(end)) {
      await tester.pump(const Duration(milliseconds: 100));
      if (finder.evaluate().isNotEmpty) {
        await tester.pump(const Duration(milliseconds: 700));
        return;
      }
    }
    throw TestFailure('No apareció: $finder');
  }

  /// Mantiene el fotograma vivo [seconds] segundos de tiempo real.
  Future<void> hold(WidgetTester tester, int seconds) async {
    final end = DateTime.now().add(Duration(seconds: seconds));
    while (DateTime.now().isBefore(end)) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await tester.pump();
    }
  }

  Future<void> openLibrary(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = FakeViewPadding.zero;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const InklusApp(locale: Locale('es')));
    await waitFor(tester, find.text('Saltar'));
    await tester.tap(find.text('Saltar'));
    await waitFor(tester, find.text('Mis cuadernos'));
  }

  testWidgets('shot timer', (tester) async {
    await openLibrary(tester);
    await tester.tap(find.text('Temporizador de estudio'));
    await waitFor(tester, find.text('Empezar'));
    await tester.tap(find.text('Empezar'));
    await Future<void>.delayed(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 300));
    debugPrint('SHOT_READY timer');
    await hold(tester, 120);
  });

  testWidgets('shot tasks', (tester) async {
    await openLibrary(tester);
    await tester.tap(find.text('Tareas y horario'));
    await waitFor(tester, find.text('Resumen del tema 4'));
    debugPrint('SHOT_READY tasks');
    await hold(tester, 120);
  });
}

/// Historial de ejemplo para que las pantallas no salgan vacías.
void _seed(Directory data) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  String iso(DateTime d) => d.toIso8601String();

  File('${data.path}/study_timer.json').writeAsStringSync(jsonEncode({
    'version': 1,
    'focusMinutes': 25,
    'breakMinutes': 5,
    'longBreakMinutes': 15,
    'cyclesBeforeLongBreak': 4,
    'blocksInCycle': 2,
    'sessions': [
      for (final (days, minutes) in [(0, 45), (1, 30), (2, 25), (3, 50), (5, 20)])
        {
          'id': 'study_shot_$days',
          'startedAt': iso(today.subtract(Duration(days: days)).add(const Duration(hours: 9))),
          'seconds': minutes * 60,
          'notebookTitle': 'Biología',
          'completed': true,
        },
    ],
  }));

  File('${data.path}/tasks.json').writeAsStringSync(jsonEncode({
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
