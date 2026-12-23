// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:share_plus/share_plus.dart';

import '../models/study_session_record.dart';
import '../services/app_paths.dart';
import '../services/storage_service.dart';
import '../services/study_timer_service.dart';
import 'theme/tokens.dart';
import 'widgets/dialogs.dart';

/// Cronómetro de estudio con estadísticas.
///
/// Función añadida sobre Inklus. Vive en su propia pantalla y en su propio
/// archivo de datos: no cambia el canvas, ni los cuadernos, ni cómo se guardan
/// las notas. Si se quita esta pantalla, la app queda como estaba.
class StudyTimerScreen extends StatefulWidget {
  const StudyTimerScreen({super.key});

  @override
  State<StudyTimerScreen> createState() => _StudyTimerScreenState();
}

class _StudyTimerScreenState extends State<StudyTimerScreen> {
  final StudyTimerService _service = StudyTimerService.instance;

  List<({String id, String title})> _notebooks = const [];
  String _selectedNotebookId = '';

  static const _presets = [15, 25, 45, 50];

  @override
  void initState() {
    super.initState();
    _service.load();
    _service.addListener(_onChanged);
    _lastBlockCount = _service.completedBlocks;
    _loadNotebooks();
  }

  int _lastBlockCount = 0;

  final GlobalKey _cardKey = GlobalKey();
  bool _sharing = false;

  @override
  void dispose() {
    _service.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (!mounted) return;
    if (_service.completedBlocks != _lastBlockCount) {
      _lastBlockCount = _service.completedBlocks;
      final theme = Theme.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Bloque completado. Buen trabajo.'),
          backgroundColor: theme.colorScheme.primary,
        ),
      );
    }
    setState(() {});
  }

  Future<void> _loadNotebooks() async {
    try {
      final metas = await StorageService.instance.loadIndex();
      if (!mounted) return;
      setState(() {
        _notebooks = [for (final m in metas) (id: m.id, title: m.title)];
      });
    } catch (error) {
      debugPrint('StudyTimerScreen._loadNotebooks: $error');
    }
  }

  String _mmss(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (d.inHours >= 1) return '${d.inHours}:${m.padLeft(2, '0')}:${s.padLeft(2, '0')}';
    return '$m:$s';
  }

  String _human(int seconds) {
    if (seconds < 60) return '${seconds}s';
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    if (h == 0) return '$m min';
    return m == 0 ? '$h h' : '$h h $m min';
  }

  static const _weekdayShort = ['L', 'M', 'X', 'J', 'V', 'S', 'D'];

  String _startedLabel(StudySessionRecord s) {
    final now = DateTime.now();
    final sameDay = s.startedAt.year == now.year &&
        s.startedAt.month == now.month &&
        s.startedAt.day == now.day;
    final hm =
        '${s.startedAt.hour.toString().padLeft(2, '0')}:${s.startedAt.minute.toString().padLeft(2, '0')}';
    if (sameDay) return 'Hoy $hm';
    return '${s.startedAt.day}/${s.startedAt.month} $hm';
  }

  Future<void> _startSession() async {
    final chosen = _selectedNotebookId;
    String? title;
    for (final n in _notebooks) {
      if (n.id == chosen) title = n.title;
    }
    _service.start(
      notebookId: chosen.isEmpty ? null : chosen,
      notebookTitle: title,
    );
  }

  Future<void> _finishSession() async {
    final saved = await _service.finish();
    if (!mounted) return;
    if (saved == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sesión muy corta: no se guardó.')),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Guardado: ${_human(saved.seconds)} de estudio.')),
      );
    }
  }

  Future<void> _durationsDialog() async {
    final focus = TextEditingController(text: '${_service.focusMinutes}');
    final rest = TextEditingController(text: '${_service.breakMinutes}');
    final longRest = TextEditingController(text: '${_service.longBreakMinutes}');
    final cycles = TextEditingController(text: '${_service.cyclesBeforeLongBreak}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Duración del bloque'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: focus,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Minutos de estudio',
                helperText: 'De 1 a 180',
              ),
            ),
            const SizedBox(height: Spacing.md),
            TextField(
              controller: rest,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Minutos de descanso corto',
                helperText: 'Solo para tu referencia',
              ),
            ),
            const SizedBox(height: Spacing.md),
            TextField(
              controller: longRest,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Minutos de descanso largo',
              ),
            ),
            const SizedBox(height: Spacing.md),
            TextField(
              controller: cycles,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Bloques antes del descanso largo',
                helperText: 'Ciclos Pomodoro, de 2 a 8',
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
    if (ok == true) {
      final f = int.tryParse(focus.text.trim());
      final r = int.tryParse(rest.text.trim());
      final lr = int.tryParse(longRest.text.trim());
      final c = int.tryParse(cycles.text.trim());
      _service.setDurations(
        focusMinutes: f?.clamp(1, 180),
        breakMinutes: r?.clamp(1, 60),
        longBreakMinutes: lr?.clamp(1, 90),
        cyclesBeforeLongBreak: c?.clamp(2, 8),
      );
    }
    focus.dispose();
    rest.dispose();
    longRest.dispose();
    cycles.dispose();
  }

  Future<void> _clearHistory() async {
    final ok = await showConfirmDialog(
      context,
      title: 'Borrar el historial',
      message: 'Se borran todas las sesiones guardadas. Esta acción no se puede deshacer.',
      confirmLabel: 'Borrar',
      destructive: true,
    );
    if (ok) await _service.clearHistory();
  }

  /// Guarda la tarjeta como imagen y abre la hoja de compartir del sistema.
  Future<void> _shareCard() async {
    final boundary =
        _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return;
    setState(() => _sharing = true);
    try {
      final image = await boundary.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) return;
      final dir = await AppPaths.exports();
      final file = File(
        '${dir.path}/estudio_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],
          text: 'Mi estudio en Inklus',
        ),
      );
    } catch (error) {
      debugPrint('StudyTimerScreen._shareCard: $error');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo crear la tarjeta.')),
        );
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final running = _service.running;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Temporizador de estudio'),
        actions: [
          IconButton(
            tooltip: 'Duraciones',
            icon: const Icon(Icons.tune_rounded),
            onPressed: running ? null : _durationsDialog,
          ),
          IconButton(
            tooltip: 'Borrar historial',
            icon: const Icon(Icons.delete_outline_rounded),
            onPressed: _service.sessions.isEmpty ? null : _clearHistory,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(Spacing.lg),
        children: [
          _timerCard(scheme),
          const SizedBox(height: Spacing.lg),
          if (!running) ...[
            Text('Duración del bloque', style: theme.textTheme.titleSmall),
            const SizedBox(height: Spacing.sm),
            Wrap(
              spacing: Spacing.sm,
              runSpacing: Spacing.sm,
              children: [
                for (final m in _presets)
                  ChoiceChip(
                    label: Text('$m min'),
                    selected: _service.focusMinutes == m,
                    onSelected: (_) => _service.setDurations(focusMinutes: m),
                  ),
              ],
            ),
            const SizedBox(height: Spacing.lg),
            Text('Cuaderno', style: theme.textTheme.titleSmall),
            const SizedBox(height: Spacing.sm),
            DropdownButtonFormField<String>(
              initialValue: _selectedNotebookId,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                isDense: true,
              ),
              items: [
                const DropdownMenuItem(value: '', child: Text('Sin cuaderno')),
                for (final n in _notebooks)
                  DropdownMenuItem(value: n.id, child: Text(n.title)),
              ],
              onChanged: (v) => setState(() => _selectedNotebookId = v ?? ''),
            ),
          ],
          const SizedBox(height: Spacing.xl),
          Row(
            children: [
              Expanded(
                child: _statCard(
                  scheme,
                  Icons.today_rounded,
                  'Hoy',
                  _human(_service.todaySeconds),
                ),
              ),
              const SizedBox(width: Spacing.md),
              Expanded(
                child: _statCard(
                  scheme,
                  Icons.date_range_rounded,
                  'Esta semana',
                  _human(_service.weekSeconds),
                ),
              ),
              const SizedBox(width: Spacing.md),
              Expanded(
                child: _statCard(
                  scheme,
                  Icons.local_fire_department_rounded,
                  'Racha',
                  '${_service.streakDays} d',
                ),
              ),
            ],
          ),
          const SizedBox(height: Spacing.md),
          Row(
            children: [
              Expanded(
                child: _statCard(
                  scheme,
                  Icons.insights_rounded,
                  'Media por día (semana)',
                  _human(_service.weekAverageSeconds),
                ),
              ),
              const SizedBox(width: Spacing.md),
              Expanded(
                child: _statCard(
                  scheme,
                  Icons.emoji_events_rounded,
                  'Mejor día',
                  _human(_service.bestDaySeconds),
                ),
              ),
              const SizedBox(width: Spacing.md),
              Expanded(
                child: _statCard(
                  scheme,
                  Icons.layers_rounded,
                  'Bloques',
                  '${_service.completedBlocksTotal}',
                ),
              ),
            ],
          ),
          const SizedBox(height: Spacing.xl),
          Text('Últimos 7 días', style: theme.textTheme.titleSmall),
          const SizedBox(height: Spacing.sm),
          _weekChart(scheme),
          const SizedBox(height: Spacing.xl),
          Text('Logros', style: theme.textTheme.titleSmall),
          const SizedBox(height: Spacing.sm),
          Wrap(
            spacing: Spacing.sm,
            runSpacing: Spacing.sm,
            children: [
              for (final b in _service.badges)
                Tooltip(
                  message: b.detail,
                  child: Chip(
                    avatar: Icon(
                      b.earned
                          ? Icons.emoji_events_rounded
                          : Icons.lock_outline_rounded,
                      size: 18,
                      color: b.earned ? scheme.primary : scheme.onSurfaceVariant,
                    ),
                    label: Text(b.title),
                    backgroundColor: b.earned
                        ? scheme.primaryContainer
                        : scheme.surfaceContainerHighest,
                    side: BorderSide.none,
                  ),
                ),
            ],
          ),
          const SizedBox(height: Spacing.xl),
          Row(
            children: [
              Expanded(
                child: Text('Tu tarjeta', style: theme.textTheme.titleSmall),
              ),
              FilledButton.tonalIcon(
                onPressed: _sharing ? null : _shareCard,
                icon: const Icon(Icons.ios_share_rounded, size: 18),
                label: const Text('Compartir'),
              ),
            ],
          ),
          const SizedBox(height: Spacing.sm),
          RepaintBoundary(key: _cardKey, child: _cardWidget(scheme)),
          if (_service.sessions.isNotEmpty) ...[
            const SizedBox(height: Spacing.xl),
            Text('Historial por día', style: theme.textTheme.titleSmall),
            const SizedBox(height: Spacing.sm),
            for (final (day, seconds) in _service.historyByDay.take(14))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: Spacing.xs),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${day.day}/${day.month}/${day.year}',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                    Text(_human(seconds), style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
            const SizedBox(height: Spacing.xl),
            Text('Por cuaderno', style: theme.textTheme.titleSmall),
            const SizedBox(height: Spacing.sm),
            for (final row in _service.byNotebook())
              Padding(
                padding: const EdgeInsets.symmetric(vertical: Spacing.xs),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        row.$1.isEmpty ? 'Sin cuaderno' : row.$1,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(_human(row.$2), style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
            const SizedBox(height: Spacing.xl),
            Text('Sesiones recientes', style: theme.textTheme.titleSmall),
            const SizedBox(height: Spacing.sm),
            for (final s in _service.recent(8))
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  s.completed ? Icons.check_circle_rounded : Icons.timelapse_rounded,
                  color: s.completed ? scheme.primary : scheme.onSurfaceVariant,
                ),
                title: Text(_human(s.seconds)),
                subtitle: Text(
                  [
                    _startedLabel(s),
                    if ((s.notebookTitle ?? '').isNotEmpty) s.notebookTitle!,
                  ].join(' · '),
                ),
              ),
          ],
        ],
      ),
    );
  }

  /// La tarjeta que se guarda como imagen para compartir.
  Widget _cardWidget(ColorScheme scheme) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(Spacing.xl),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: Radii.xlAll,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_stories_rounded, color: scheme.onPrimaryContainer),
              const SizedBox(width: Spacing.sm),
              Text(
                'Inklus',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: scheme.onPrimaryContainer,
                ),
              ),
            ],
          ),
          const SizedBox(height: Spacing.lg),
          Text(
            _human(_service.todaySeconds),
            style: TextStyle(
              fontSize: 40,
              fontWeight: FontWeight.w700,
              color: scheme.onPrimaryContainer,
            ),
          ),
          Text(
            'estudiados hoy',
            style: TextStyle(fontSize: 14, color: scheme.onPrimaryContainer),
          ),
          const SizedBox(height: Spacing.lg),
          Row(
            children: [
              _cardStat(scheme, 'Esta semana', _human(_service.weekSeconds)),
              _cardStat(scheme, 'Racha', '${_service.streakDays} d'),
              _cardStat(
                scheme,
                'Logros',
                '${_service.badges.where((b) => b.earned).length}'
                    '/${_service.badges.length}',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _cardStat(ColorScheme scheme, String label, String value) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w600,
              color: scheme.onPrimaryContainer,
            ),
          ),
          Text(
            label,
            style: TextStyle(fontSize: 12, color: scheme.onPrimaryContainer),
          ),
        ],
      ),
    );
  }

  Widget _timerCard(ColorScheme scheme) {
    final running = _service.running;
    final paused = _service.paused;
    return Card(
      elevation: 0,
      color: scheme.surfaceContainerHighest,
      shape: const RoundedRectangleBorder(borderRadius: Radii.xlAll),
      child: Padding(
        padding: const EdgeInsets.all(Spacing.xl),
        child: Column(
          children: [
            SizedBox(
              height: 200,
              width: 200,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  SizedBox(
                    height: 200,
                    width: 200,
                    child: CircularProgressIndicator(
                      value: running ? _service.progress : 0,
                      strokeWidth: 10,
                      backgroundColor: scheme.surfaceContainerHigh,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        paused ? scheme.onSurfaceVariant : scheme.primary,
                      ),
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _mmss(running ? _service.remaining : _service.blockLength),
                        style: const TextStyle(
                          fontSize: 44,
                          fontFeatures: [FontFeature.tabularFigures()],
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        paused
                            ? 'En pausa'
                            : running
                                ? 'Estudiando'
                                : 'Listo para empezar',
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: Spacing.xxs),
                      Text(
                        'Bloque ${_service.currentBlockNumber} de '
                        '${_service.cyclesBeforeLongBreak}',
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: Spacing.xl),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (!running)
                  FilledButton.icon(
                    onPressed: _startSession,
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('Empezar'),
                  )
                else ...[
                  FilledButton.icon(
                    onPressed: paused ? _service.resume : _service.pause,
                    icon: Icon(
                      paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                    ),
                    label: Text(paused ? 'Seguir' : 'Pausar'),
                  ),
                  const SizedBox(width: Spacing.md),
                  OutlinedButton.icon(
                    onPressed: _finishSession,
                    icon: const Icon(Icons.stop_rounded),
                    label: const Text('Terminar'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _statCard(ColorScheme scheme, IconData icon, String label, String value) {
    return Card(
      elevation: 0,
      color: scheme.surfaceContainerHighest,
      shape: const RoundedRectangleBorder(borderRadius: Radii.lgAll),
      child: Padding(
        padding: const EdgeInsets.all(Spacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: Sizes.toolIcon, color: scheme.primary),
            const SizedBox(height: Spacing.sm),
            Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            Text(label, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }

  Widget _weekChart(ColorScheme scheme) {
    final days = _service.lastDays(7);
    final maxSeconds = days.fold<int>(0, (m, d) => d.$2 > m ? d.$2 : m);
    return SizedBox(
      height: 120,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final (day, seconds) in days)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Spacing.xxs),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      seconds == 0 ? '' : _human(seconds),
                      style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: Spacing.xxs),
                    Container(
                      height: maxSeconds == 0
                          ? 4
                          : 4 + (72 * (seconds / maxSeconds)).roundToDouble(),
                      decoration: BoxDecoration(
                        color: seconds == 0
                            ? scheme.surfaceContainerHigh
                            : scheme.primary,
                        borderRadius: Radii.smAll,
                      ),
                    ),
                    const SizedBox(height: Spacing.xs),
                    Text(
                      _weekdayShort[day.weekday - 1],
                      style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
