// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:material_ui/material_ui.dart';

import '../models/task.dart';
import '../services/tasks_service.dart';
import 'theme/tokens.dart';

/// Tareas y horario semanal.
///
/// Función añadida sobre Inklus. Vive en su propia pantalla y en su propio
/// archivo de datos: no cambia el canvas, ni los cuadernos, ni cómo se guardan
/// las notas. Si se quita esta pantalla, la app queda como estaba.
class TasksScreen extends StatefulWidget {
  const TasksScreen({super.key, this.initialTab = 0});

  /// Pestaña inicial: 0 = tareas, 1 = horario. Solo lo usa el arranque de
  /// capturas (`lib/dev/shot_entry.dart`).
  final int initialTab;

  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> with SingleTickerProviderStateMixin {
  final TasksService _service = TasksService.instance;
  late final TabController _tabs =
      TabController(length: 2, vsync: this, initialIndex: widget.initialTab.clamp(0, 1));

  static const _weekdays = ['Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes', 'Sábado', 'Domingo'];
  static const _months = [
    'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio',
    'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre',
  ];

  @override
  void initState() {
    super.initState();
    _service.load();
    _service.addListener(_onChanged);
  }

  @override
  void dispose() {
    _service.removeListener(_onChanged);
    _tabs.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Tareas y horario'),
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(icon: Icon(Icons.checklist_rounded), text: 'Tareas'),
            Tab(icon: Icon(Icons.grid_on_rounded), text: 'Horario'),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Materias',
            icon: const Icon(Icons.school_outlined),
            onPressed: _subjectsDialog,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _tabs.index == 0 ? _assignmentDialog() : _slotDialog(),
        icon: const Icon(Icons.add_rounded),
        label: Text(_tabs.index == 0 ? 'Nueva tarea' : 'Nueva clase'),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          _assignmentsTab(theme),
          _timetableTab(theme),
        ],
      ),
    );
  }

  // ---- tareas ---------------------------------------------------------------------------------

  Widget _assignmentsTab(ThemeData theme) {
    if (!_service.loaded) {
      return const Center(child: CircularProgressIndicator());
    }
    final rows = _service.sorted;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_service.overdueCount > 0)
          Container(
            width: double.infinity,
            color: theme.colorScheme.errorContainer,
            padding: const EdgeInsets.symmetric(horizontal: Spacing.lg, vertical: Spacing.sm),
            child: Text(
              '${_service.overdueCount} tarea(s) con la fecha pasada',
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onErrorContainer),
            ),
          ),
        Expanded(
          child: rows.isEmpty
              ? const _EmptyState(
                  icon: Icons.task_alt_rounded,
                  title: 'Sin tareas todavía',
                  hint: 'Añade una tarea con su materia y su fecha de entrega.',
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(Spacing.lg),
                  itemCount: rows.length,
                  separatorBuilder: (_, _) => const SizedBox(height: Spacing.sm),
                  itemBuilder: (context, index) => _AssignmentTile(
                    assignment: rows[index],
                    subject: _service.subjectById(rows[index].subjectId),
                    dueLabel: _dueLabel(rows[index].dueAt),
                    onToggle: (value) => _service.setDone(rows[index], value),
                    onTap: () => _assignmentDialog(existing: rows[index]),
                  ),
                ),
        ),
      ],
    );
  }

  String _dueLabel(DateTime? due) {
    if (due == null) return 'Sin fecha';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(due.year, due.month, due.day);
    final diff = day.difference(today).inDays;
    final time = '${due.hour.toString().padLeft(2, '0')}:${due.minute.toString().padLeft(2, '0')}';
    if (diff == 0) return 'Hoy · $time';
    if (diff == 1) return 'Mañana · $time';
    if (diff == -1) return 'Ayer · $time';
    if (diff < 0) return 'Hace ${-diff} días · $time';
    if (diff < 7) return 'En $diff días · $time';
    return '${due.day} de ${_months[due.month - 1]} · $time';
  }

  // ---- horario --------------------------------------------------------------------------------

  Widget _timetableTab(ThemeData theme) {
    if (!_service.loaded) {
      return const Center(child: CircularProgressIndicator());
    }
    final periods = _service.periods;
    if (periods.isEmpty) {
      return const _EmptyState(
        icon: Icons.calendar_view_week_rounded,
        title: 'Horario vacío',
        hint: 'Añade una clase con su día y su hora; la rejilla se construye sola.',
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.all(Spacing.lg),
      child: SingleChildScrollView(
        child: DataTable(
          columnSpacing: Spacing.lg,
          headingRowHeight: 44,
          dataRowMinHeight: 56,
          dataRowMaxHeight: 72,
          columns: [
            const DataColumn(label: Text('Hora')),
            for (final day in _weekdays) DataColumn(label: Text(day)),
          ],
          rows: [
            for (final period in periods)
              DataRow(
                cells: [
                  DataCell(
                    Text(
                      '${TimetableSlot.formatMinute(period.start)}\n${TimetableSlot.formatMinute(period.end)}',
                      style: theme.textTheme.labelSmall,
                    ),
                  ),
                  for (var day = 0; day < 7; day++)
                    DataCell(_cell(theme, day, period.start, period.end)),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _cell(ThemeData theme, int day, int start, int end) {
    final slot = _service
        .slotsForDay(day)
        .where((s) => s.startMinute == start && s.endMinute == end)
        .firstOrNull;
    if (slot == null) {
      return InkWell(
        onTap: () => _slotDialog(day: day, startMinute: start, endMinute: end),
        child: Icon(Icons.add_rounded, size: 18, color: theme.colorScheme.outline),
      );
    }
    final subject = _service.subjectById(slot.subjectId);
    final color = subject?.color != null ? Color(subject!.color!) : theme.colorScheme.primary;
    return InkWell(
      onTap: () => _slotDialog(existing: slot),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.sm, vertical: Spacing.xs),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: Radii.smAll,
          border: Border.all(color: color.withValues(alpha: 0.45)),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              subject?.name ?? 'Clase',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(color: color),
            ),
            if (slot.room.isNotEmpty)
              Text(
                slot.room,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall,
              ),
          ],
        ),
      ),
    );
  }

  // ---- diálogos -------------------------------------------------------------------------------

  Future<void> _assignmentDialog({Assignment? existing}) async {
    final titleController = TextEditingController(text: existing?.title ?? '');
    var subjectId = existing?.subjectId;
    var priority = existing?.priority ?? TaskPriority.normal;
    var due = existing?.dueAt;

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(existing == null ? 'Nueva tarea' : 'Editar tarea'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: titleController,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Título', border: OutlineInputBorder()),
                ),
                const SizedBox(height: Spacing.md),
                DropdownButtonFormField<String?>(
                  initialValue: subjectId,
                  decoration: const InputDecoration(labelText: 'Materia', border: OutlineInputBorder()),
                  items: [
                    const DropdownMenuItem<String?>(value: null, child: Text('Sin materia')),
                    for (final subject in _service.subjects)
                      DropdownMenuItem<String?>(value: subject.id, child: Text(subject.name)),
                  ],
                  onChanged: (value) => setDialogState(() => subjectId = value),
                ),
                const SizedBox(height: Spacing.md),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.event_rounded),
                        label: Text(due == null ? 'Sin fecha' : _dueLabel(due)),
                        onPressed: () async {
                          final now = DateTime.now();
                          final pickerContext = context;
                          final date = await showDatePicker(
                            context: pickerContext,
                            initialDate: due ?? now,
                            firstDate: DateTime(now.year - 1),
                            lastDate: DateTime(now.year + 3),
                          );
                          if (date == null || !context.mounted) return;
                          final time = await showTimePicker(
                            context: pickerContext,
                            initialTime: TimeOfDay.fromDateTime(due ?? DateTime(now.year, now.month, now.day, 18)),
                          );
                          setDialogState(() {
                            due = DateTime(
                              date.year,
                              date.month,
                              date.day,
                              time?.hour ?? 18,
                              time?.minute ?? 0,
                            );
                          });
                        },
                      ),
                    ),
                    if (due != null)
                      IconButton(
                        tooltip: 'Quitar fecha',
                        icon: const Icon(Icons.clear_rounded),
                        onPressed: () => setDialogState(() => due = null),
                      ),
                  ],
                ),
                const SizedBox(height: Spacing.md),
                SegmentedButton<TaskPriority>(
                  segments: const [
                    ButtonSegment(value: TaskPriority.low, label: Text('Baja')),
                    ButtonSegment(value: TaskPriority.normal, label: Text('Normal')),
                    ButtonSegment(value: TaskPriority.high, label: Text('Alta')),
                  ],
                  selected: {priority},
                  onSelectionChanged: (value) => setDialogState(() => priority = value.first),
                ),
              ],
            ),
          ),
          actions: [
            if (existing != null)
              TextButton(
                onPressed: () {
                  _service.deleteAssignment(existing.id);
                  Navigator.pop(context, false);
                },
                child: const Text('Borrar'),
              ),
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Guardar')),
          ],
        ),
      ),
    );

    if (saved != true) return;
    final title = titleController.text.trim();
    if (title.isEmpty) return;
    if (existing == null) {
      await _service.addAssignment(title: title, subjectId: subjectId, dueAt: due, priority: priority);
    } else {
      existing
        ..title = title
        ..subjectId = subjectId
        ..dueAt = due
        ..priority = priority;
      await _service.updateAssignment(existing);
    }
  }

  Future<void> _slotDialog({TimetableSlot? existing, int? day, int? startMinute, int? endMinute}) async {
    var selectedDay = existing?.day ?? day ?? 0;
    var start = existing?.startMinute ?? startMinute ?? 8 * 60;
    var end = existing?.endMinute ?? endMinute ?? 9 * 60;
    var subjectId = existing?.subjectId;
    final roomController = TextEditingController(text: existing?.room ?? '');

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(existing == null ? 'Nueva clase' : 'Editar clase'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<int>(
                  initialValue: selectedDay,
                  decoration: const InputDecoration(labelText: 'Día', border: OutlineInputBorder()),
                  items: [
                    for (var i = 0; i < _weekdays.length; i++)
                      DropdownMenuItem(value: i, child: Text(_weekdays[i])),
                  ],
                  onChanged: (value) => setDialogState(() => selectedDay = value ?? 0),
                ),
                const SizedBox(height: Spacing.md),
                DropdownButtonFormField<String?>(
                  initialValue: subjectId,
                  decoration: const InputDecoration(labelText: 'Materia', border: OutlineInputBorder()),
                  items: [
                    const DropdownMenuItem<String?>(value: null, child: Text('Sin materia')),
                    for (final subject in _service.subjects)
                      DropdownMenuItem<String?>(value: subject.id, child: Text(subject.name)),
                  ],
                  onChanged: (value) => setDialogState(() => subjectId = value),
                ),
                const SizedBox(height: Spacing.md),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () async {
                          final picked = await showTimePicker(
                            context: context,
                            initialTime: TimeOfDay(hour: start ~/ 60, minute: start % 60),
                          );
                          if (picked != null) {
                            setDialogState(() => start = picked.hour * 60 + picked.minute);
                          }
                        },
                        child: Text('Empieza ${TimetableSlot.formatMinute(start)}'),
                      ),
                    ),
                    const SizedBox(width: Spacing.sm),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () async {
                          final picked = await showTimePicker(
                            context: context,
                            initialTime: TimeOfDay(hour: end ~/ 60, minute: end % 60),
                          );
                          if (picked != null) {
                            setDialogState(() => end = picked.hour * 60 + picked.minute);
                          }
                        },
                        child: Text('Termina ${TimetableSlot.formatMinute(end)}'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Spacing.md),
                TextField(
                  controller: roomController,
                  decoration: const InputDecoration(labelText: 'Aula (opcional)', border: OutlineInputBorder()),
                ),
              ],
            ),
          ),
          actions: [
            if (existing != null)
              TextButton(
                onPressed: () {
                  _service.deleteSlot(existing.id);
                  Navigator.pop(context, false);
                },
                child: const Text('Borrar'),
              ),
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Guardar')),
          ],
        ),
      ),
    );

    if (saved != true) return;
    if (end <= start) end = start + 60;
    if (existing == null) {
      await _service.addSlot(
        day: selectedDay,
        startMinute: start,
        endMinute: end,
        subjectId: subjectId,
        room: roomController.text.trim(),
      );
    } else {
      existing
        ..day = selectedDay
        ..startMinute = start
        ..endMinute = end
        ..subjectId = subjectId
        ..room = roomController.text.trim();
      await _service.updateSlot(existing);
    }
  }

  Future<void> _subjectsDialog() async {
    final controller = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Materias'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_service.subjects.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: Spacing.md),
                    child: Text('Añade tus asignaturas para agrupar tareas y clases.'),
                  ),
                for (final subject in _service.subjects)
                  ListTile(
                    dense: true,
                    leading: CircleAvatar(
                      radius: 10,
                      backgroundColor: subject.color != null
                          ? Color(subject.color!)
                          : Theme.of(context).colorScheme.primary,
                    ),
                    title: Text(subject.name),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline_rounded),
                      onPressed: () async {
                        await _service.deleteSubject(subject.id);
                        setDialogState(() {});
                      },
                    ),
                  ),
                const SizedBox(height: Spacing.sm),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: controller,
                        decoration: const InputDecoration(labelText: 'Nueva materia'),
                        onSubmitted: (value) async {
                          if (value.trim().isEmpty) return;
                          await _service.addSubject(value);
                          controller.clear();
                          setDialogState(() {});
                        },
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.add_rounded),
                      onPressed: () async {
                        if (controller.text.trim().isEmpty) return;
                        await _service.addSubject(controller.text);
                        controller.clear();
                        setDialogState(() {});
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cerrar')),
          ],
        ),
      ),
    );
  }
}

/// Una fila de tarea: casilla, título, materia y fecha.
class _AssignmentTile extends StatelessWidget {
  const _AssignmentTile({
    required this.assignment,
    required this.subject,
    required this.dueLabel,
    required this.onToggle,
    required this.onTap,
  });

  final Assignment assignment;
  final Subject? subject;
  final String dueLabel;
  final ValueChanged<bool> onToggle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final overdue = assignment.overdue;
    final color = subject?.color != null ? Color(subject!.color!) : theme.colorScheme.primary;
    return Card(
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        borderRadius: Radii.mdAll,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Spacing.sm, vertical: Spacing.xs),
          child: Row(
            children: [
              Checkbox(value: assignment.done, onChanged: (value) => onToggle(value ?? false)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      assignment.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        decoration: assignment.done ? TextDecoration.lineThrough : null,
                        color: assignment.done ? theme.colorScheme.outline : null,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        if (subject != null) ...[
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                          ),
                          const SizedBox(width: Spacing.xs),
                          Text(subject!.name, style: theme.textTheme.labelSmall),
                          const SizedBox(width: Spacing.sm),
                        ],
                        Icon(
                          Icons.schedule_rounded,
                          size: 13,
                          color: overdue ? theme.colorScheme.error : theme.colorScheme.outline,
                        ),
                        const SizedBox(width: 2),
                        Text(
                          dueLabel,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: overdue ? theme.colorScheme.error : null,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (assignment.priority != TaskPriority.normal)
                Padding(
                  padding: const EdgeInsets.only(left: Spacing.sm),
                  child: Icon(
                    assignment.priority == TaskPriority.high
                        ? Icons.priority_high_rounded
                        : Icons.low_priority_rounded,
                    size: 20,
                    color: assignment.priority == TaskPriority.high
                        ? theme.colorScheme.error
                        : theme.colorScheme.outline,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.icon, required this.title, required this.hint});

  final IconData icon;
  final String title;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: theme.colorScheme.outline),
            const SizedBox(height: Spacing.md),
            Text(title, style: theme.textTheme.titleMedium),
            const SizedBox(height: Spacing.xs),
            Text(
              hint,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
            ),
          ],
        ),
      ),
    );
  }
}
