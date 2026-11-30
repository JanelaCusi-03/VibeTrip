import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/core_providers.dart';
import '../../places/domain/entities/place.dart';
import '../domain/entities/calendar_entry.dart';
import '../domain/repositories/calendar_repository.dart';
import '../domain/services/schedule_visit_service.dart';
import 'calendar_providers.dart';

/// Próxima visita agendada a un lugar (para mostrar «Agendado ✓»).
final nextScheduledVisitProvider =
    Provider.autoDispose.family<ScheduledVisit?, String>(
  (ref, placeId) => ref.watch(scheduledVisitStoreProvider).nextVisitTo(
        placeId,
        now: ref.watch(clockProvider)(),
      ),
);

/// «Sáb 6 dic · 17:30» sin depender del paquete intl.
String formatVisitDate(DateTime dateTime) {
  const List<String> weekdays = <String>[
    'Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom', //
  ];
  const List<String> months = <String>[
    'ene', 'feb', 'mar', 'abr', 'may', 'jun', //
    'jul', 'ago', 'sep', 'oct', 'nov', 'dic', //
  ];
  final String hour = dateTime.hour.toString().padLeft(2, '0');
  final String minute = dateTime.minute.toString().padLeft(2, '0');
  return '${weekdays[dateTime.weekday - 1]} ${dateTime.day} '
      '${months[dateTime.month - 1]} · $hour:$minute';
}

/// Abre la hoja para agendar una visita (HU-08). Devuelve la visita agendada
/// o `null` si el usuario la cerró sin confirmar.
Future<ScheduledVisit?> showScheduleVisitSheet(
  BuildContext context, {
  required Place place,
  String? recommendationReason,
}) =>
    showModalBottomSheet<ScheduledVisit>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => ScheduleVisitSheet(
        place: place,
        recommendationReason: recommendationReason,
      ),
    );

class ScheduleVisitSheet extends ConsumerStatefulWidget {
  const ScheduleVisitSheet({
    required this.place,
    this.recommendationReason,
    super.key,
  });

  final Place place;
  final String? recommendationReason;

  @override
  ConsumerState<ScheduleVisitSheet> createState() => _ScheduleVisitSheetState();
}

class _ScheduleVisitSheetState extends ConsumerState<ScheduleVisitSheet> {
  late CalendarEntry _entry;
  bool _isSaving = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _entry = ref.read(visitPlannerProvider).plan(
          widget.place,
          now: ref.read(clockProvider)(),
          recommendationReason: widget.recommendationReason,
        );
  }

  Future<void> _pickDate() async {
    final DateTime now = ref.read(clockProvider)();
    final DateTime? date = await showDatePicker(
      context: context,
      initialDate: _entry.startsAt,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365)),
      helpText: 'Día de la visita',
    );
    if (date == null) return;
    setState(() {
      _entry = _entry.rescheduledTo(
        DateTime(
          date.year,
          date.month,
          date.day,
          _entry.startsAt.hour,
          _entry.startsAt.minute,
        ),
      );
    });
  }

  Future<void> _pickTime() async {
    final TimeOfDay? time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_entry.startsAt),
      helpText: 'Hora de la visita',
    );
    if (time == null) return;
    final DateTime start = _entry.startsAt;
    setState(() {
      _entry = _entry.rescheduledTo(
        DateTime(start.year, start.month, start.day, time.hour, time.minute),
      );
    });
  }

  Future<void> _confirm() async {
    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });
    final ScheduleVisitService service = ref.read(scheduleVisitServiceProvider);
    try {
      final ScheduledVisit visit = await service.schedule(_entry);
      if (mounted) Navigator.of(context).pop(visit);
    } on DuplicateVisitException {
      _showError('Ya tenías esta visita agendada para ese día y hora.');
    } on CalendarPermissionDeniedException {
      _showError(
        'Sin permiso para tu calendario no podemos agendar la visita.',
      );
    } on CalendarUnavailableException catch (error) {
      _showError(error.message);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    setState(() {
      _isSaving = false;
      _errorMessage = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final CalendarDestination destination =
        ref.watch(scheduleVisitServiceProvider).destination;
    final int minutes = _entry.duration.inMinutes;
    final String durationLabel = minutes % 60 == 0
        ? '${minutes ~/ 60} h'
        : '${minutes ~/ 60} h ${minutes % 60} min';

    return Padding(
      padding: EdgeInsets.fromLTRB(
        24,
        0,
        24,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text('Agendar visita', style: theme.textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(widget.place.name, style: theme.textTheme.titleMedium),
          const SizedBox(height: 16),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.calendar_today),
            title: const Text('Día'),
            subtitle: Text(formatVisitDate(_entry.startsAt).split(' · ').first),
            trailing: const Icon(Icons.edit),
            onTap: _isSaving ? null : _pickDate,
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.schedule),
            title: const Text('Hora'),
            subtitle: Text(
              '${formatVisitDate(_entry.startsAt).split(' · ').last} '
              '· duración aprox. $durationLabel',
            ),
            trailing: const Icon(Icons.edit),
            onTap: _isSaving ? null : _pickTime,
          ),
          const SizedBox(height: 8),
          Text(
            destination == CalendarDestination.googleCalendar
                ? 'Se agregará a tu Google Calendar con un recordatorio 1 hora '
                    'antes. La primera vez Google te pedirá permiso.'
                : 'Se abrirá tu app de calendario con la visita lista para '
                    'guardar.',
            style: theme.textTheme.bodySmall,
          ),
          if (_errorMessage != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              _errorMessage!,
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _isSaving ? null : _confirm,
            icon: _isSaving
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.event_available),
            label: Text('Agendar en ${destination.label}'),
          ),
        ],
      ),
    );
  }
}
