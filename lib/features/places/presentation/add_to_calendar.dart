import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../domain/entities/place.dart';

/// Pide fecha y hora y abre Google Calendar con el evento ya rellenado.
Future<void> addPlaceToCalendar(BuildContext context, Place place) async {
  final DateTime now = DateTime.now();
  final DateTime? day = await showDatePicker(
    context: context,
    initialDate: now,
    firstDate: now,
    lastDate: now.add(const Duration(days: 365)),
  );
  if (day == null || !context.mounted) return;
  final TimeOfDay? time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.now(),
  );
  if (time == null) return;

  final DateTime start =
      DateTime(day.year, day.month, day.day, time.hour, time.minute);
  String stamp(DateTime date) =>
      date.toUtc().toIso8601String().replaceAll(RegExp(r'[-:]|\.\d+'), '');

  await launchUrl(
    Uri.https('calendar.google.com', '/calendar/render', <String, String>{
      'action': 'TEMPLATE',
      'text': 'Visitar ${place.name}',
      'dates': '${stamp(start)}/${stamp(start.add(const Duration(hours: 1)))}',
      'details': place.description,
      'location': place.address ?? place.name,
    }),
    mode: LaunchMode.externalApplication,
  );
}
