# Entregable 7: Inicio de sesión con Google

**Proyecto:** VibeTrip
**Trazabilidad:** RF-01, RF-16, RNF-07, RNF-09, backlog #30 y #32. Rúbrica: *Integración (API)*, *Patrones de diseño*
**Plan:** [`docs/plan-mejoras/PLAN_MEJORAS.md`](../plan-mejoras/PLAN_MEJORAS.md) §E7

---

## 1. Qué se implementó

| Requisito | Implementación |
|---|---|
| **RF-01** Iniciar sesión con Google | `google_sign_in` 7.2 (Credential Manager en Android) → ID token → `supabase.auth.signInWithIdToken` |
| **Modo invitado** | «Seguir como invitado» se recuerda; la app funciona igual que antes, sin cuenta |
| **HU-07** No repetir el onboarding | Al iniciar sesión, el perfil de invitado se **adopta** con el id de la cuenta y se sube a la nube |
| **#32** Sincronizar el perfil | Cada guardado se sube a `users` y `user_preference_vectors` sin bloquear la interfaz |
| **RF-16** Privacidad | «Cerrar sesión» borra el perfil y la cola de telemetría del celular (siguen en la cuenta). «Eliminar mis datos» borra también la nube |
| **RNF-07** Aislamiento | RLS `id = auth.uid()` en `users` y `user_preference_vectors`, que ya existía; el perfil usa el mismo id que la cuenta |

Si la app se compila **sin** `SUPABASE_URL` o sin `GOOGLE_WEB_CLIENT_ID`, el login no aparece y todo sigue en modo local, como en los entregables anteriores.

### Historia de usuario HU-07

```gherkin
# language: es
Característica: Inicio de sesión con Google
  Escenario: Primer inicio de sesión
    Dado que abro VibeTrip sin sesión
    Cuando toco "Continuar con Google" y elijo mi cuenta
    Entonces veo el onboarding
    Y mi perfil queda a nombre de mi cuenta

  Escenario: Migrar el perfil de invitado
    Dado que completé el onboarding como invitado
    Cuando inicio sesión desde "Mi perfil"
    Entonces conservo mis gustos y no repito el onboarding

  Escenario: Cerrar sesión
    Dado que tengo una sesión activa
    Cuando toco "Cerrar sesión" y confirmo
    Entonces vuelvo a la pantalla de inicio de sesión
    Y los gustos de mi cuenta ya no están en este celular
```

## 2. Arquitectura

```mermaid
flowchart TB
    subgraph presentation
      LS[LoginScreen] --> AC[AuthController]
      PS[ProfileScreen · sección Cuenta] --> AC
      R[app_router · redirect] --> NL[needsLoginProvider]
      UPC[UserProfileController] --> AU[authUserProvider]
    end
    subgraph domain
      AR[[AuthRepository]]
      PAL[ProfileAccountLinker]
      APU[AppUser]
    end
    subgraph data
      SAR[SupabaseAuthRepository] --> GIS[[GoogleIdTokenSource]]
      GIS --> NGS[NativeGoogleIdTokenSource<br/>google_sign_in 7]
      LAR[LocalAuthRepository<br/>modo local]
      SUP[SyncedUserProfileRepository<br/>Decorator] --> LUP[LocalUserProfileRepository]
      SUP --> PRD[SupabaseProfileRemoteDataSource]
    end
    AC --> AR
    UPC --> PAL
    SAR -.implementa.-> AR
    LAR -.implementa.-> AR
```

| Patrón | Dónde | Por qué |
|---|---|---|
| **Repository + Strategy** | `AuthRepository` con `SupabaseAuthRepository` y `LocalAuthRepository` | La app elige la implementación en la inyección de dependencias según la configuración |
| **Decorator** | `SyncedUserProfileRepository` envuelve al repositorio local | Agrega la nube sin tocar el código Offline-First existente (igual que `CachedPlaceRepository`) |
| **Adapter** | `GoogleIdTokenSource` | Aísla el plugin nativo para poder probar el flujo sin Google |
| **Observer** | `authUserProvider` (stream de Supabase) y `refreshListenable` del router | La redirección y el perfil reaccionan al iniciar o cerrar sesión |

### Base de datos

Migración `20261201000001_handle_new_user.sql`: un trigger en `auth.users` crea la fila de `public.users` con el nombre de Google (recortado a 60 caracteres) al registrarse. Es `SECURITY DEFINER` con `search_path` fijo, y se revoca su ejecución desde la API.

El job `base-de-datos` del CI (E6) lo verifica: crea una cuenta, comprueba el perfil y comprueba que borrar la cuenta lo borra en cascada.

## 3. Guía de configuración (una sola vez)

El login **no funciona hasta completar estos pasos**: el código ya está, pero Google y Supabase necesitan las credenciales del proyecto.

### 3.1 Supabase
1. Crear el proyecto en <https://supabase.com> (región `sa-east-1`).
2. `supabase link --project-ref <ref>` y `supabase db push`: aplica las 10 migraciones.
3. `psql "<cadena de conexión>" -f supabase/seed.sql -f supabase/seed_places.sql -f supabase/seed_places_osm.sql`.
4. Anotar **Project URL** y **Publishable key** (*Settings → API*).

### 3.2 Google Cloud Console
1. Crear el proyecto `vibetrip`.
2. *APIs & Services → OAuth consent screen*: tipo **External**, estado **Testing**. Agregar como *test users* los correos del equipo y del docente.
3. *Credentials → Create credentials → OAuth client ID*:
   - **Web application**: en *Authorized redirect URIs* poner `https://<ref>.supabase.co/auth/v1/callback`. Guardar el **Client ID** y el **Client secret**.
   - **Android**: paquete `pe.edu.unsaac.vibetrip` y la huella **SHA-1**. Sale de `cd android && ./gradlew signingReport`: primero la de *debug* y, para el APK del Release, la del keystore del equipo.

### 3.3 Supabase → Authentication → Providers → Google
- *Enable*, pegar el **Client ID** y el **Client secret** web.
- *Skip nonce check*: **activado**, porque los ID tokens nativos de Android no traen *nonce*.

### 3.4 Ejecutar la app

```bash
flutter run \
  --dart-define=SUPABASE_URL=https://<ref>.supabase.co \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=<publishable key> \
  --dart-define=GOOGLE_WEB_CLIENT_ID=<client id web>.apps.googleusercontent.com
```

Para los Releases (E6), guardar esos tres valores como secretos del repositorio con los mismos nombres. Ninguno es secreto en sentido estricto, porque van dentro del APK, pero así no se escriben en el código. El **Client secret** de Google va **solo** en el panel de Supabase, nunca en la app ni en el repositorio.

## 4. Pruebas

| Archivo | Pruebas | Qué valida |
|---|---|---|
| `test/features/auth/auth_test.dart` | 22 | `AppUser`, los 5 casos de `ProfileAccountLinker`, `adoptedBy`, modo local, `SupabaseAuthRepository` con `GoTrueClient` simulado (canje del token, cancelación, rechazo, stream de sesión y cierre), mapper de filas con pgvector como texto, y sincronización con y sin red |
| `test/features/auth/login_flow_test.dart` | 4 | La app completa: login → invitado → onboarding; login con Google; cancelar o fallar; invitado que inicia sesión desde Perfil sin repetir el onboarding y cierre de sesión |
| `supabase/ci/verify_seed.sql` §7 | — | El trigger `handle_new_user` y el borrado en cascada en Postgres real |

Resultado local: **206 pruebas en verde**; cobertura de dominio 99,3 % (`auth/domain`: 100 %).

## 5. Pendientes

| Pendiente | Motivo |
|---|---|
| Probar el login real en un celular | Requiere completar la §3 (proyecto de Supabase y credenciales de Google) |
| Capturas de la pantalla de login para la exposición | La pantalla solo aparece con Supabase configurado |
| Sincronizar favoritos y descartes (`user_favorites`) | Por ahora se guardan solo en el celular |
| Borrar también la fila de `auth.users` al eliminar la cuenta | Necesita la `service_role`: hacerlo desde una Edge Function |
