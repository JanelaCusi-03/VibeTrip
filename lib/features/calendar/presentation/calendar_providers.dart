import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/core_providers.dart';
import '../../../core/providers/dependency_providers.dart';
import '../../auth/data/supabase_auth_repository.dart';
import '../../auth/domain/entities/app_user.dart';
import '../../auth/domain/repositories/auth_repository.dart';
import '../../auth/presentation/auth_providers.dart';
import '../data/device_calendar_repository.dart';
import '../data/google_calendar_api_repository.dart';
import '../data/local_scheduled_visit_store.dart';
import '../domain/repositories/calendar_repository.dart';
import '../domain/services/schedule_visit_service.dart';
import '../domain/services/visit_planner.dart';

final Provider<VisitPlanner> visitPlannerProvider =
    Provider<VisitPlanner>((ref) => const VisitPlanner());

final Provider<ScheduledVisitStore> scheduledVisitStoreProvider =
    Provider<ScheduledVisitStore>(
  (ref) => LocalScheduledVisitStore(ref.watch(sharedPreferencesProvider)),
);

/// Strategy: con sesión de Google se usa la API de Google Calendar (permiso
/// incremental `calendar.events`); como invitado, la app de calendario del
/// celular, que no pide permisos.
final Provider<CalendarRepository> calendarRepositoryProvider =
    Provider<CalendarRepository>((ref) {
  final AppUser? user = ref.watch(authUserProvider).value;
  final GoogleIdTokenSource? googleIdTokenSource =
      ref.watch(googleIdTokenSourceProvider);
  if (user == null || googleIdTokenSource == null) {
    return const DeviceCalendarRepository();
  }
  return GoogleCalendarApiRepository(
    httpClient: ref.watch(httpClientProvider),
    obtainAccessToken: () async {
      try {
        return await googleIdTokenSource.obtainAccessToken(
          const <String>[GoogleCalendarApiRepository.calendarEventsScope],
        );
      } on SignInCancelledException {
        throw const CalendarPermissionDeniedException();
      } on SignInFailedException catch (error) {
        throw CalendarUnavailableException(error.message, cause: error);
      }
    },
  );
});

final Provider<ScheduleVisitService> scheduleVisitServiceProvider =
    Provider<ScheduleVisitService>(
  (ref) => ScheduleVisitService(
    calendarRepository: ref.watch(calendarRepositoryProvider),
    visitStore: ref.watch(scheduledVisitStoreProvider),
  ),
);
