// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/id.dart';
import '../models/study_session_record.dart';
import 'app_paths.dart';
import 'file_utils.dart';

/// Cronómetro de estudio y sus estadísticas, guardados en
/// `<appSupport>/inklus/study_timer.json`.
///
/// Función añadida sobre Inklus. Es un archivo propio, al lado de los que ya
/// escribe la app: no toca el canvas, ni los cuadernos, ni cómo se guardan las
/// notas. Borrar este archivo deja la app como estaba.
class StudyTimerService extends ChangeNotifier {
  StudyTimerService._();

  static final StudyTimerService instance = StudyTimerService._();

  /// Sesiones guardadas, de la más antigua a la más reciente.
  final List<StudySessionRecord> sessions = [];

  /// Duración del bloque de estudio, en minutos.
  int focusMinutes = 25;

  /// Duración del descanso corto, en minutos (solo informativa: el descanso
  /// no se guarda como sesión).
  int breakMinutes = 5;

  /// Duración del descanso largo, en minutos.
  int longBreakMinutes = 15;

  /// Bloques seguidos antes del descanso largo.
  int cyclesBeforeLongBreak = 4;

  /// Bloques completados desde el último descanso largo.
  int blocksInCycle = 0;

  bool _loaded = false;
  bool get loaded => _loaded;

  /// Reloj de la sesión. Se inyecta en las pruebas para poder avanzar el
  /// tiempo sin esperar de verdad.
  @visibleForTesting
  DateTime Function() clock = DateTime.now;

  /// Sesiones completadas desde que arrancó la app (para avisar en la UI).
  int completedBlocks = 0;

  Timer? _ticker;
  DateTime? _segmentStart;
  Duration _accumulated = Duration.zero;
  bool _paused = false;
  String? _notebookId;
  String? _notebookTitle;

  bool get running => _segmentStart != null;
  bool get paused => _paused;

  /// Cuaderno elegido para la sesión en curso.
  String? get notebookId => _notebookId;
  String? get notebookTitle => _notebookTitle;

  Duration get blockLength => Duration(minutes: focusMinutes);

  /// Tiempo estudiado del bloque actual (sin contar las pausas).
  Duration get elapsed {
    if (_segmentStart == null) return _accumulated;
    if (_paused) return _accumulated;
    return _accumulated + clock().difference(_segmentStart!);
  }

  Duration get remaining {
    final left = blockLength - elapsed;
    return left.isNegative ? Duration.zero : left;
  }

  double get progress {
    final total = blockLength.inSeconds;
    if (total <= 0) return 0;
    final done = elapsed.inSeconds / total;
    return done.clamp(0.0, 1.0).toDouble();
  }

  Future<File> _file() async {
    final root = await AppPaths.root();
    return File('${root.path}/study_timer.json');
  }

  /// Lee el archivo. Se llama una vez al abrir la pantalla.
  Future<void> load() async {
    if (_loaded) return;
    final file = await _file();
    if (await file.exists()) {
      try {
        final data = jsonDecode(await file.readAsString());
        if (data is Map<String, dynamic>) {
          focusMinutes = (data['focusMinutes'] as num?)?.toInt() ?? 25;
          breakMinutes = (data['breakMinutes'] as num?)?.toInt() ?? 5;
          longBreakMinutes = (data['longBreakMinutes'] as num?)?.toInt() ?? 15;
          cyclesBeforeLongBreak = (data['cyclesBeforeLongBreak'] as num?)?.toInt() ?? 4;
          blocksInCycle = (data['blocksInCycle'] as num?)?.toInt() ?? 0;
          sessions
            ..clear()
            ..addAll(
              (data['sessions'] as List<dynamic>? ?? const [])
                  .whereType<Map<String, dynamic>>()
                  .map(StudySessionRecord.fromJson)
                  .where((s) => s.seconds > 0),
            );
        }
      } catch (error) {
        // Un archivo ilegible no debe romper la app: se empieza vacío.
        debugPrint('StudyTimerService.load: $error');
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
        'focusMinutes': focusMinutes,
        'breakMinutes': breakMinutes,
        'longBreakMinutes': longBreakMinutes,
        'cyclesBeforeLongBreak': cyclesBeforeLongBreak,
        'blocksInCycle': blocksInCycle,
        'sessions': [for (final s in sessions) s.toJson()],
      }),
    );
  }

  /// Arranca un bloque nuevo. Si ya había uno en curso, se descarta.
  void start({String? notebookId, String? notebookTitle}) {
    _accumulated = Duration.zero;
    _paused = false;
    _segmentStart = clock();
    _notebookId = notebookId;
    _notebookTitle = notebookTitle;
    _startTicker();
    notifyListeners();
  }

  void pause() {
    if (_segmentStart == null || _paused) return;
    _accumulated += clock().difference(_segmentStart!);
    _paused = true;
    _stopTicker();
    notifyListeners();
  }

  void resume() {
    if (_segmentStart == null || !_paused) return;
    _segmentStart = clock();
    _paused = false;
    _startTicker();
    notifyListeners();
  }

  /// Termina el bloque y guarda lo estudiado. Devuelve la sesión guardada, o
  /// null si no hubo tiempo que guardar.
  Future<StudySessionRecord?> finish() async {
    if (_segmentStart == null) return null;
    final studied = elapsed;
    final startedAt = _segmentStart!;
    _reset();
    if (studied.inSeconds < 1) {
      notifyListeners();
      return null;
    }
    final record = StudySessionRecord(
      id: newId('study'),
      startedAt: startedAt,
      seconds: studied.inSeconds,
      notebookId: _lastNotebookId,
      notebookTitle: _lastNotebookTitle,
      completed: false,
    );
    sessions.add(record);
    notifyListeners();
    await _save();
    return record;
  }

  // El cuaderno se borra al reiniciar el bloque, así que se recuerda aparte
  // para poder guardarlo al terminar.
  String? _lastNotebookId;
  String? _lastNotebookTitle;

  void _reset() {
    _lastNotebookId = _notebookId;
    _lastNotebookTitle = _notebookTitle;
    _stopTicker();
    _segmentStart = null;
    _paused = false;
    _accumulated = Duration.zero;
    _notebookId = null;
    _notebookTitle = null;
  }

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (elapsed >= blockLength) {
        unawaited(_complete());
        return;
      }
      notifyListeners();
    });
  }

  void _stopTicker() {
    _ticker?.cancel();
    _ticker = null;
  }

  /// El bloque llegó a su fin: se guarda como completado y se avisa.
  Future<void> _complete() async {
    if (_segmentStart == null) return;
    final studied = elapsed;
    final startedAt = _segmentStart!;
    final notebookId = _notebookId;
    final notebookTitle = _notebookTitle;
    _reset();
    completedBlocks++;
    blocksInCycle++;
    final record = StudySessionRecord(
      id: newId('study'),
      startedAt: startedAt,
      seconds: studied.inSeconds,
      notebookId: notebookId,
      notebookTitle: notebookTitle,
      completed: true,
    );
    sessions.add(record);
    notifyListeners();
    await _save();
  }

  /// Descarta el bloque en curso sin guardarlo.
  void cancel() {
    if (_segmentStart == null) return;
    _reset();
    notifyListeners();
  }

  void setDurations({
    int? focusMinutes,
    int? breakMinutes,
    int? longBreakMinutes,
    int? cyclesBeforeLongBreak,
  }) {
    if (focusMinutes != null && focusMinutes > 0) this.focusMinutes = focusMinutes;
    if (breakMinutes != null && breakMinutes > 0) this.breakMinutes = breakMinutes;
    if (longBreakMinutes != null && longBreakMinutes > 0) {
      this.longBreakMinutes = longBreakMinutes;
    }
    if (cyclesBeforeLongBreak != null && cyclesBeforeLongBreak > 0) {
      this.cyclesBeforeLongBreak = cyclesBeforeLongBreak;
    }
    notifyListeners();
    unawaited(_save());
  }

  /// Borra todo el historial (el bloque en curso no se toca).
  Future<void> clearHistory() async {
    sessions.clear();
    notifyListeners();
    await _save();
  }

  // ---------------------------------------------------------------- consultas

  static DateTime _dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

  /// Segundos estudiados en un día concreto.
  int secondsOn(DateTime day) {
    final target = _dayOf(day);
    var total = 0;
    for (final s in sessions) {
      if (_dayOf(s.startedAt) == target) total += s.seconds;
    }
    return total;
  }

  int get todaySeconds => secondsOn(DateTime.now());

  /// Lunes de esta semana a las 00:00.
  static DateTime startOfWeek(DateTime d) {
    final day = _dayOf(d);
    return day.subtract(Duration(days: day.weekday - 1));
  }

  int get weekSeconds {
    final start = startOfWeek(DateTime.now());
    var total = 0;
    for (final s in sessions) {
      if (!_dayOf(s.startedAt).isBefore(start)) total += s.seconds;
    }
    return total;
  }

  int get totalSeconds {
    var total = 0;
    for (final s in sessions) {
      total += s.seconds;
    }
    return total;
  }

  /// Días seguidos con estudio, contando desde hoy (o desde ayer, si hoy
  /// todavía no hay nada).
  int get streakDays {
    final days = <DateTime>{for (final s in sessions) _dayOf(s.startedAt)};
    if (days.isEmpty) return 0;
    final today = _dayOf(DateTime.now());
    var cursor = days.contains(today) ? today : today.subtract(const Duration(days: 1));
    if (!days.contains(cursor)) return 0;
    var streak = 0;
    while (days.contains(cursor)) {
      streak++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return streak;
  }

  /// Los últimos [count] días, del más antiguo a hoy: (día, segundos).
  List<(DateTime, int)> lastDays(int count) {
    final today = _dayOf(DateTime.now());
    return [
      for (var i = count - 1; i >= 0; i--)
        (
          today.subtract(Duration(days: i)),
          secondsOn(today.subtract(Duration(days: i))),
        ),
    ];
  }

  /// Segundos por cuaderno, de mayor a menor. Las sesiones sin cuaderno van
  /// bajo la clave vacía.
  List<(String, int)> byNotebook() {
    final totals = <String, int>{};
    for (final s in sessions) {
      final key = s.notebookTitle ?? '';
      totals[key] = (totals[key] ?? 0) + s.seconds;
    }
    final entries = totals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return [for (final e in entries) (e.key, e.value)];
  }

  /// Número del bloque en el ciclo actual (1..cyclesBeforeLongBreak).
  int get currentBlockNumber =>
      cyclesBeforeLongBreak <= 0 ? 1 : (blocksInCycle % cyclesBeforeLongBreak) + 1;

  /// Bloques completados en total.
  int get completedBlocksTotal => sessions.where((s) => s.completed).length;

  /// Media de estudio por día de esta semana (minutos ya estudiados entre los
  /// días transcurridos, lunes incluido).
  int get weekAverageSeconds {
    final days = DateTime.now().weekday; // 1 = lunes
    return days <= 0 ? 0 : weekSeconds ~/ days;
  }

  /// Mejor día registrado (segundos).
  int get bestDaySeconds {
    final totals = <DateTime, int>{};
    for (final s in sessions) {
      final day = _dayOf(s.startedAt);
      totals[day] = (totals[day] ?? 0) + s.seconds;
    }
    return totals.values.fold<int>(0, (m, v) => v > m ? v : m);
  }

  /// Historial por día, del más reciente al más antiguo.
  List<(DateTime, int)> get historyByDay {
    final totals = <DateTime, int>{};
    for (final s in sessions) {
      final day = _dayOf(s.startedAt);
      totals[day] = (totals[day] ?? 0) + s.seconds;
    }
    final days = totals.keys.toList()..sort((a, b) => b.compareTo(a));
    return [for (final d in days) (d, totals[d]!)];
  }

  /// Logros: se calculan del historial, no se guardan aparte.
  List<StudyBadge> get badges {
    final completed = completedBlocksTotal;
    final best = bestDaySeconds;
    return [
      StudyBadge('Primera sesión', sessions.isNotEmpty, 'Termina tu primera sesión'),
      StudyBadge('Bloque completo', completed >= 1, 'Completa un bloque entero'),
      StudyBadge('Una hora en un día', best >= 3600, 'Estudia 60 min en un mismo día'),
      StudyBadge('Cinco horas', totalSeconds >= 5 * 3600, 'Acumula 5 h de estudio'),
      StudyBadge('Racha de 3 días', streakDays >= 3, 'Estudia tres días seguidos'),
      StudyBadge('Racha de 7 días', streakDays >= 7, 'Estudia una semana seguida'),
      StudyBadge('Diez bloques', completed >= 10, 'Completa diez bloques'),
      StudyBadge('Veinticinco sesiones', sessions.length >= 25, 'Guarda 25 sesiones'),
    ];
  }

  /// Sesiones más recientes primero.
  List<StudySessionRecord> recent(int count) {
    final sorted = [...sessions]..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    return sorted.take(count).toList();
  }
}

/// Un logro del cronómetro: se muestra conseguido o pendiente.
class StudyBadge {
  const StudyBadge(this.title, this.earned, this.detail);

  final String title;
  final bool earned;
  final String detail;
}
