# Entregable 9: Agendar visitas en Google Calendar

**Proyecto:** VibeTrip
**Trazabilidad:** RF-19 (nuevo), HU-08, RF-04 (señal `calendar_add`). Rúbrica: *Integración (API)*, *Patrones de diseño*
**Plan:** [`docs/plan-mejoras/PLAN_MEJORAS.md`](../plan-mejoras/PLAN_MEJORAS.md) §E9

---

## 1. Qué se implementó

En el detalle de cada lugar hay un botón **«Agendar visita»**:

1. Se abre una hoja con un **horario sugerido** según las mejores franjas del lugar (un mirador al atardecer, un bar de noche) y una duración típica por categoría.
2. El usuario puede cambiar el **día** y la **hora**.
3. Al confirmar, la visita se agenda en uno de dos destinos:

| Destino | Cuándo | Cómo |
|---|---|---|
| **Google Calendar** | Con sesión de Google (E7) | API REST v3 `events.insert` con permiso **incremental** `calendar.events`: Google lo pide solo la primera vez que se agenda, no al iniciar sesión. Recordatorio 1 h antes |
| **App de calendario del celular** | Invitado | `add_2_calendar` abre el formulario «Nuevo evento» ya completado. No pide cuenta ni permisos |

4. El botón cambia a **«Agendado: Dom 25 oct · 17:30 ✓»**.
5. Agendar es una **señal explícita fuerte** (`calendar_add`, +0.90) que actualiza el vector de gustos.
6. **Sin duplicados:** la misma visita (lugar y hora) no se agenda dos veces.

### Historia de usuario HU-08

```gherkin
# language: es
Característica: Agendar una visita
  Escenario: Agendar un lugar recomendado
    Dado que estoy en el detalle de "Mirador de San Cristóbal"
    Cuando toco "Agendar visita"
    Entonces veo sugerido el próximo atardecer a las 17:30
    Cuando confirmo
    Entonces la visita queda en mi calendario con un recordatorio 1 hora antes
    Y el botón cambia a "Agendado ✓"

  Escenario: No duplicar
    Dado que ya agendé ese lugar para el domingo a las 17:30
    Cuando vuelvo a agendarlo para el mismo día y hora
    Entonces la app me avisa que ya estaba agendado y no crea otro evento
```

## 2. Arquitectura

```mermaid
flowchart LR
    D[PlaceDetailScreen<br/>Agendar visita] --> S[ScheduleVisitSheet]
    S --> VP[VisitPlanner<br/>horario sugerido]
    S --> SVS[ScheduleVisitService]
    SVS --> ST[[ScheduledVisitStore]]
    SVS --> CR[[CalendarRepository]]
    CR -.con sesión.-> G[GoogleCalendarApiRepository<br/>POST /calendar/v3/…/events]
    CR -.invitado.-> DC[DeviceCalendarRepository<br/>add_2_calendar]
    G --> T[GoogleIdTokenSource<br/>authorizeScopes]
    D --> TEL[Telemetría<br/>calendar_add +0.90]
```

| Patrón | Dónde |
|---|---|
| **Strategy** | `CalendarRepository`: `calendarRepositoryProvider` elige Google Calendar o el celular según haya sesión |
| **Idempotencia** | `ScheduleVisitService` + `deduplicationKey` (lugar@hora): misma idea que el `event_id` de la telemetría |
| **Adapter** | `GoogleIdTokenSource.obtainAccessToken`: aísla `google_sign_in` y lo comparte con el login, porque solo se puede inicializar una vez |

Decisiones:
- Se usa `http`, que ya era dependencia, contra la API REST en lugar del paquete `googleapis`: es más liviano y se prueba con `MockClient`.
- **Permiso mínimo:** `calendar.events` permite crear eventos, pero no leer el resto del calendario del usuario.
- La zona horaria es `America/Lima` (UTC−5, sin horario de verano), la de Cusco.

### Base de datos
Migración `20261205000001_calendar_add_interaction.sql`: agrega `calendar_add` al ENUM `interaction_type`, en su propia migración porque un valor nuevo de un ENUM no se puede usar en la misma transacción en que se crea. El job `base-de-datos` lo verifica.

### Android
`AndroidManifest.xml`: `<queries>` para `android.intent.action.INSERT` con `vnd.android.cursor.item/event`. Desde Android 11 es necesario para abrir la app de calendario.

## 3. Configuración adicional en Google Cloud

Además de la guía del [E7](../entregable-7/ENTREGABLE_7.md#3-guía-de-configuración-una-sola-vez):

1. *APIs & Services → Library → **Google Calendar API** → Enable*.
2. *OAuth consent screen → Data access → Add scope* `.../auth/calendar.events`.

`calendar.events` es un **scope sensible**. Con la pantalla de consentimiento en modo **Testing** funciona para los *test users* registrados (hasta 100), lo que alcanza para el curso y la exposición. Publicar la app para cualquier usuario requeriría la verificación de Google.

El modo invitado (app de calendario del celular) **funciona sin ninguna configuración**.

## 4. Pruebas

| Archivo | Pruebas | Qué valida |
|---|---|---|
| `test/features/calendar/calendar_test.dart` | 16 | `CalendarEntry`, `VisitPlanner` (franjas, anticipación de 1 h, día siguiente, duración, descripción con enlace), `ScheduleVisitService` (sin duplicados), `LocalScheduledVisitStore`, `GoogleCalendarApiRepository` con `MockClient` (token Bearer, zona horaria, recordatorio, 401/403, 500 y sin red), `DeviceCalendarRepository`, formato de fecha y peso de `calendar_add` |
| `test/features/calendar/schedule_visit_flow_test.dart` | 1 | La app completa: detalle → horario sugerido (Dom 25 oct · 17:30) → agendar → «Agendado ✓» → telemetría → aviso de duplicado |

Resultado local: **223 pruebas en verde**; cobertura de dominio 99,7 % (`calendar/domain`: 100 %).

## 5. Pendientes

| Pendiente | Motivo |
|---|---|
| Probar con una cuenta real de Google | Requiere el proyecto de Supabase y las credenciales (E7 §3 y §3 de este documento) |
| Sincronizar las visitas agendadas entre dispositivos | Por ahora el registro anti-duplicados vive en el celular |
| Editar o cancelar desde la app una visita ya agendada | Se hace desde Google Calendar |
