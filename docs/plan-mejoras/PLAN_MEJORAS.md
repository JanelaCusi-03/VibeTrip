# Plan de mejoras de VibeTrip — Entregables 6 a 9

> Hoja de ruta para seguir mejorando VibeTrip después del Entregable 5.
> Cubre: **integración continua con GitHub Actions**, **inicio de sesión con Google**, **carga masiva de lugares a la base de datos** y **Google Calendar**.
> Fecha: 2026-11-28.

---

## 0. Análisis del estado actual

### 0.1 Qué hay en cada carpeta

| Carpeta | Contenido | Uso |
|---|---|---|
| `Proyecto/` | `prompt.md` (prompt original de los 5 entregables) y `docs/ENTREGABLE_1.md` (≈95 KB: requisitos, método de captura, modelo de datos) | Es el **origen del diseño**. No tiene código. |
| `VibeTrip/` | App Flutter completa (repo `JanelaCusi-03/VibeTrip`) con los Entregables 1 a 5 ya fusionados en `main` (PR #1 a #5) | Es **donde se implementan las mejoras**. |

### 0.2 Arquitectura actual (lo que ya funciona)

- **Clean Architecture Feature-First** con Riverpod 3 y go_router:
  `lib/features/{places, profile, recommendation, telemetry}/{domain, data, presentation}`.
- **Motor híbrido** (`RecommendationEngineService`) con estrategias de afinidad (coseno), cercanía (Haversine) y contexto (patrón Strategy).
- **Telemetría implícita** con cola local idempotente (`event_id` UUID) y actualización del vector de gustos.
- **Offline-First**: `CachedPlaceRepository` decora al repositorio remoto; sin Supabase usa el seed `assets/seed/places.json`.
- **Mapa con OpenStreetMap** (`flutter_map`), con atribución «OpenStreetMap contributors».
- **Supabase preparado pero no conectado**: 7 migraciones SQL con pgvector, PostGIS y RLS; `main.dart` solo inicializa Supabase si se pasan `--dart-define`.
- **CI ya existe** (`.github/workflows/ci.yml`): formato → `flutter analyze` → pruebas con cobertura → quality gate ≥ 90 % en `/domain/` → APK debug.
- **Pruebas**: 13 archivos de test (dominio, datos, widgets y evaluación Precision@K).

### 0.3 Brechas encontradas

| # | Hallazgo | Dónde | Impacto en este plan |
|---|---|---|---|
| B1 | **RF-01 (login con correo y Google) no está implementado**: el perfil usa un UUID local | `user_profile_controller.dart:31`, `ENTREGABLE_5.md §6` | Es la base del E7 y del E9 |
| B2 | No existe un proyecto Supabase real; migraciones y `seed_places.sql` nunca se ejecutaron | `ENTREGABLE_3.md:166` | Bloquea login, carga masiva y sincronización |
| B3 | El perfil solo vive en `SharedPreferences`; no se sincroniza con `users` / `user_preference_vectors` | `LocalUserProfileRepository` | Se resuelve en E7 |
| B4 | **Solo hay 18 lugares**, cargados a mano. La tabla `places` no registra de dónde viene cada lugar (`source`, `source_id`) y no hay proceso de importación | `assets/seed/places.json`, `20261024000004_tables.sql` | Se resuelve en E8 |
| B5 | La app descarga **todos** los lugares activos (`getActivePlaces`). Con miles de lugares eso no escala | `place_remote_data_source.dart:41` | Se resuelve en E8 con una consulta por radio |
| B6 | Con muchos lugares, los pines del mapa se superponen (backlog #37) | `map_screen.dart` | Pasa a ser obligatorio en E8 |
| B7 | El CI no valida las migraciones SQL | `ci.yml` | Se resuelve en E6 |
| B8 | No hay `integration_test` (backlog #35) | `test/` | Se agrega en E6 |
| B9 | El README dice «cola local en SQLite», pero la implementación usa `SharedPreferences` | `README.md` vs `local_interaction_queue.dart` | Corregir la documentación en E6 |
| B10 | `flutter_lints` 4.0.0 (hay 6.x) y el CI usa `channel: stable` sin fijar versión | `pubspec.yaml`, `ci.yml` | Se fija en E6 para builds reproducibles |
| B11 | La rama `origin/docs/roles-equipo` sigue sin fusionar | git | Revisar antes de empezar |

### 0.4 Orden recomendado y dependencias

```mermaid
flowchart LR
    P0[Paso 0<br/>Supabase + Google Cloud] --> E6
    E6[E6 · CI/CD v2] --> E7[E7 · Login con Google]
    E6 --> E8[E8 · Carga masiva de lugares]
    E7 --> E9[E9 · Google Calendar]
```

Primero va el CI, porque protege todo lo que viene después. **E7 y E8 son independientes y pueden avanzar en paralelo**: uno lo hace el Mobile Lead y el otro el Data/Backend Engineer. Calendar necesita el login, porque usa el token de Google.

---

## Paso 0 — Preparación (una sola vez, ≈1 h)

Lo hace la persona con rol **Data/Backend Engineer**.

1. **Supabase** (backlog #31)
   1. Crear proyecto en <https://supabase.com> (región `sa-east-1`, São Paulo).
   2. Instalar la CLI: `npm i -g supabase` (o `scoop install supabase` en Windows).
   3. `supabase init` (genera `supabase/config.toml`, versionarlo) y `supabase link --project-ref <ref>`.
   4. `supabase db push` para aplicar las 7 migraciones y luego cargar `supabase/seed_places.sql`.
   5. Guardar `SUPABASE_URL` y `SUPABASE_PUBLISHABLE_KEY` (nunca la `service_role`).
2. **Google Cloud Console**
   1. Crear proyecto `vibetrip`.
   2. **Pantalla de consentimiento OAuth**: tipo *External*, estado *Testing*, agregar como *test users* los correos del equipo y del docente.
   3. Habilitar **Google Calendar API**.
   4. Crear credenciales OAuth:
      - **Web application** → su *Client ID* y *Client secret* van a Supabase. URI de redirección: `https://<ref>.supabase.co/auth/v1/callback`.
      - **Android** → paquete `pe.edu.unsaac.vibetrip` + huella SHA-1 de debug (`cd android && ./gradlew signingReport`) y, más adelante, la de release.
3. **Supabase → Authentication → Providers → Google**: activar, pegar Client ID/secret web y, en *Authorized Client IDs*, el Client ID web (el que usará `serverClientId`).
4. **OpenStreetMap**: no necesita cuenta ni API key (se usa en E8).

> Ningún secreto se sube a GitHub. Los valores públicos (URL, publishable key, Client ID web) se pasan con `--dart-define` y como *GitHub Secrets* en el CI.

---

## ENTREGABLE 6 — Integración continua y entrega continua (CI/CD v2)

> **Estado (2026-11-30): implementado en el PR #8 (`chore/ci-cd-v2`), con los 4 jobs en verde.** Detalle en [`docs/entregable-6/ENTREGABLE_6.md`](../entregable-6/ENTREGABLE_6.md). La protección de `main` queda pendiente: requiere permisos de administradora.

**Rama:** `chore/ci-cd-v2` · **Tamaño:** 5 pts · **Responsable sugerido:** Scrum Master

### Objetivo
Pasar de «CI que compila» a un pipeline que también valide la base de datos, corra una prueba de integración y publique releases firmados.

### Historia de usuario
```gherkin
# language: es
Característica: Pipeline de CI/CD
  Escenario: Un PR con migraciones rotas no se puede fusionar
    Dado un Pull Request hacia main que agrega una migración SQL con un error
    Cuando GitHub Actions ejecuta el job "base-de-datos"
    Entonces el job falla
    Y la regla de protección de main bloquea el botón de merge

  Escenario: Publicar una versión
    Dado que el equipo crea la etiqueta "v0.3.0"
    Cuando se ejecuta el workflow "release"
    Entonces se publica un GitHub Release con el APK firmado adjunto
```

### Tareas
- [ ] **Fijar la versión de Flutter** en `ci.yml` (`flutter-version: 3.x.y` en lugar de solo `channel: stable`).
- [ ] Nuevo job **`base-de-datos`**: levanta Postgres con la CLI de Supabase y aplica migraciones + seed.
- [ ] Nuevo job **`integracion`**: `integration_test` onboarding → feed en un emulador Android (backlog #35).
- [ ] Workflow **`release.yml`**: al crear tag `v*`, compila APK/AAB **firmado** con el keystore guardado en secretos y crea el GitHub Release.
- [ ] **Dependabot** para `pub` y `github-actions`.
- [ ] **Protección de rama** en `main`: requerir los checks `calidad`, `base-de-datos` y 1 revisión.
- [ ] Subir `flutter_lints` a `^6.0.0` y corregir los avisos nuevos.
- [ ] Corregir B9 en el README (SQLite → SharedPreferences).

> El workflow que actualiza los lugares desde OpenStreetMap cada mes se agrega en el **E8**, porque depende del script de importación.

### Archivos

**`.github/workflows/ci.yml`** — jobs que se agregan al actual:

```yaml
  base-de-datos:
    name: Migraciones y seed (Supabase local)
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: supabase/setup-cli@v1
        with:
          version: latest
      - name: Levantar Postgres y aplicar migraciones + seed
        run: supabase db start && supabase db reset
      - name: Lint de esquema
        run: supabase db lint --level warning

  integracion:
    name: Prueba de integración (emulador)
    needs: calidad
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-java@v4
        with: { distribution: temurin, java-version: "17" }
      - uses: subosito/flutter-action@v2
        with: { channel: stable, cache: true }
      - name: Habilitar KVM
        run: |
          echo 'KERNEL=="kvm", GROUP="kvm", MODE="0666", OPTIONS+="static_node=kvm"' | sudo tee /etc/udev/rules.d/99-kvm4all.rules
          sudo udevadm control --reload-rules && sudo udevadm trigger --name-match=kvm
      - uses: reactivecircus/android-emulator-runner@v2
        with:
          api-level: 34
          arch: x86_64
          script: flutter test integration_test
```

> `supabase db reset` aplica `supabase/migrations/*` y luego el seed. Para cargar también los archivos de lugares, declararlos en `config.toml`: `[db.seed] sql_paths = ["./seed.sql", "./seed_places.sql", "./seed_places_osm.sql"]`.

**`.github/workflows/release.yml`**

```yaml
name: Release
on:
  push:
    tags: ["v*"]
permissions:
  contents: write
jobs:
  apk-firmado:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-java@v4
        with: { distribution: temurin, java-version: "17" }
      - uses: subosito/flutter-action@v2
        with: { channel: stable, cache: true }
      - name: Restaurar keystore
        run: |
          echo "${{ secrets.ANDROID_KEYSTORE_BASE64 }}" | base64 -d > android/app/upload-keystore.jks
          cat > android/key.properties <<EOF
          storePassword=${{ secrets.ANDROID_KEYSTORE_PASSWORD }}
          keyPassword=${{ secrets.ANDROID_KEY_PASSWORD }}
          keyAlias=${{ secrets.ANDROID_KEY_ALIAS }}
          storeFile=upload-keystore.jks
          EOF
      - run: flutter pub get
      - name: Compilar APK release
        run: >
          flutter build apk --release
          --dart-define=SUPABASE_URL=${{ secrets.SUPABASE_URL }}
          --dart-define=SUPABASE_PUBLISHABLE_KEY=${{ secrets.SUPABASE_PUBLISHABLE_KEY }}
          --dart-define=GOOGLE_WEB_CLIENT_ID=${{ secrets.GOOGLE_WEB_CLIENT_ID }}
      - uses: softprops/action-gh-release@v2
        with:
          files: build/app/outputs/flutter-apk/app-release.apk
          generate_release_notes: true
```

> Requiere configurar `signingConfigs` en `android/app/build.gradle.kts` leyendo `key.properties`, y agregar `*.jks` y `key.properties` al `.gitignore`. La huella SHA-1 del keystore de release se registra también en Google Cloud (Paso 0).

**`.github/dependabot.yml`**

```yaml
version: 2
updates:
  - package-ecosystem: pub
    directory: /
    schedule: { interval: weekly }
  - package-ecosystem: github-actions
    directory: /
    schedule: { interval: weekly }
```

**`integration_test/onboarding_to_feed_test.dart`**: recorre el onboarding (vibes → swipes → A/B → presupuesto) reutilizando `test/helpers/app_harness.dart` y verifica que el feed muestre tarjetas con `% Match`. Agregar `integration_test: { sdk: flutter }` en `dev_dependencies`.

### Secretos de GitHub a crear
`SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, `SUPABASE_DB_URL` (para E8), `GOOGLE_WEB_CLIENT_ID`, `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_PASSWORD`, `ANDROID_KEY_ALIAS`.

### Commits sugeridos
```
ci: pin Flutter version and add Supabase migration job
ci: add integration test job with Android emulator
test(integration): add onboarding to feed integration test
ci: add signed release workflow on version tags
ci: add Dependabot for pub and GitHub Actions
chore(deps): bump flutter_lints to 6.0.0
docs(readme): fix telemetry queue storage description
```

### Evidencias (capturas)
1. Pestaña **Actions** con todos los jobs en verde.
2. Un PR con una migración rota y el check en rojo bloqueando el merge.
3. **Settings → Branches** con la regla de protección.
4. Página del **Release v0.3.0** con el APK adjunto.

---

## ENTREGABLE 7 — Inicio de sesión con Google (RF-01)

> **Estado (2026-11-30): implementado en la rama `feat/auth-google`.** Para que funcione en un celular falta crear el proyecto en Supabase y las credenciales de Google ([guía](../entregable-7/ENTREGABLE_7.md#3-guía-de-configuración-una-sola-vez)).

**Rama:** `feat/auth-google` · **Tamaño:** 8 pts · **Responsable sugerido:** Mobile Lead

### Objetivo
Que el usuario inicie sesión con su cuenta de Google mediante **Supabase Auth**, que su perfil y vector de gustos se guarden en la nube (con RLS) y que se mantenga un **modo invitado** para usar la app sin cuenta (y para que las pruebas actuales sigan pasando).

### Historias de usuario
```gherkin
# language: es
Característica: Inicio de sesión con Google
  Escenario: Primer inicio de sesión
    Dado que abro VibeTrip sin sesión
    Cuando toco "Continuar con Google" y elijo mi cuenta
    Entonces veo el onboarding
    Y se crea mi fila en "users" con mi id de auth.users

  Escenario: Migrar el perfil de invitado
    Dado que completé el onboarding como invitado
    Cuando inicio sesión con Google
    Entonces mi vector de gustos se sube a "user_preference_vectors"
    Y no tengo que repetir el onboarding

  Escenario: Cerrar sesión
    Dado que tengo una sesión activa
    Cuando toco "Cerrar sesión" en Perfil
    Entonces vuelvo a la pantalla de inicio de sesión
```

### Diseño

```mermaid
flowchart TB
    subgraph presentation
      LS[LoginScreen] --> AC[AuthController<br/>AsyncNotifier]
      R[app_router<br/>redirect] --> AC
    end
    subgraph domain
      AR[[AuthRepository]]
      AU[AppUser]
    end
    subgraph data
      SAR[SupabaseAuthRepository] --> GS[google_sign_in]
      SAR --> SB[Supabase Auth<br/>signInWithIdToken]
      SPR[SupabaseUserProfileRepository]
    end
    AC --> AR
    SAR -.implementa.-> AR
    SPR -.implementa.-> UPR[[UserProfileRepository]]
```

### Tareas
- [ ] Dependencia `google_sign_in: ^7.2.0` en `pubspec.yaml` (justificarla como las demás).
- [ ] `AppConfig.googleWebClientId` (`String.fromEnvironment('GOOGLE_WEB_CLIENT_ID')`).
- [ ] Capa de dominio: `AppUser` (id, email, displayName, photoUrl) y contrato `AuthRepository`.
- [ ] Capa de datos: `SupabaseAuthRepository` y `GuestAuthRepository` (modo local).
- [ ] `SupabaseUserProfileRepository`: lee/escribe `users` + `user_preference_vectors` con concurrencia optimista por `version` (backlog #32). Decorarlo con el repositorio local, igual que `CachedPlaceRepository`.
- [ ] `AuthController` (Riverpod) + `LoginScreen` (botón «Continuar con Google» y «Seguir como invitado»).
- [ ] `redirect` en `app_router.dart`: sin sesión → `/login`; con sesión → `HomeGate`.
- [ ] En `UserProfileController.build()`: si hay usuario autenticado, usar `user.id` en lugar del UUID local y migrar el perfil invitado.
- [ ] Botón **Cerrar sesión** y **Eliminar cuenta** (RF-16) en `ProfileScreen`.
- [ ] Migración `20261201000001_handle_new_user.sql`: trigger en `auth.users` que crea la fila en `users`.
- [ ] Pruebas con `mocktail`: `AuthController`, redirect del router y migración del perfil invitado.

### Código clave

**`lib/features/auth/domain/repositories/auth_repository.dart`**
```dart
import '../entities/app_user.dart';

abstract interface class AuthRepository {
  Stream<AppUser?> authStateChanges();
  AppUser? get currentUser;
  Future<AppUser> signInWithGoogle();
  Future<void> signOut();
}
```

**`lib/features/auth/data/supabase_auth_repository.dart`** (fragmento)
```dart
class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository(this._client, {required String webClientId})
      : _webClientId = webClientId;

  final SupabaseClient _client;
  final String _webClientId;
  bool _initialized = false;

  Future<void> _ensureInitialized() async {
    if (_initialized) return;
    await GoogleSignIn.instance.initialize(serverClientId: _webClientId);
    _initialized = true;
  }

  @override
  Future<AppUser> signInWithGoogle() async {
    await _ensureInitialized();
    final GoogleSignInAccount account =
        await GoogleSignIn.instance.authenticate();
    final String? idToken = account.authentication.idToken;
    if (idToken == null) {
      throw const AuthException('Google no devolvió un idToken');
    }
    final AuthResponse response = await _client.auth.signInWithIdToken(
      provider: OAuthProvider.google,
      idToken: idToken,
    );
    return AppUserMapper.fromSupabase(response.user!);
  }

  @override
  Future<void> signOut() async {
    await GoogleSignIn.instance.signOut();
    await _client.auth.signOut();
  }
  // authStateChanges() y currentUser mapean _client.auth.onAuthStateChange.
}
```

> La API de `google_sign_in` cambió en la versión 7 (`GoogleSignIn.instance`, `initialize`, `authenticate`). Revisar el `CHANGELOG` del paquete al implementar; los tutoriales con `GoogleSignIn().signIn()` son de la versión 6.

**`supabase/migrations/20261201000001_handle_new_user.sql`**
```sql
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  INSERT INTO public.users (id, display_name)
  VALUES (NEW.id, COALESCE(LEFT(NEW.raw_user_meta_data->>'full_name', 60), 'Viajero'))
  ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END $$;

CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();
```

### Commits sugeridos
```
feat(auth): add AppUser entity and AuthRepository contract
feat(auth): implement Google sign-in with Supabase signInWithIdToken
feat(auth): add login screen and router redirect
feat(profile): sync profile and preference vector with Supabase
feat(db): create users row on auth signup trigger
test(auth): cover auth controller, redirect and guest migration
docs(entregable-7): document Google authentication
```

### Evidencias
1. Pantalla de login en el celular.
2. Selector de cuentas de Google.
3. **Supabase → Authentication → Users** con el usuario creado.
4. Tablas `users` y `user_preference_vectors` con la fila del usuario.
5. CI en verde con la cobertura de dominio ≥ 90 %.

---

## ENTREGABLE 8 — Carga masiva de lugares (de 18 a miles)

> **Estado (2026-11-28): implementado en la rama `feat/places-import`.** Se importaron 1 669 lugares de 21 distritos. Detalle en [`docs/entregable-8/ENTREGABLE_8.md`](../entregable-8/ENTREGABLE_8.md).

**Rama:** `feat/places-import` · **Tamaño:** 13 pts · **Responsable sugerido:** Data/Backend Engineer

### Objetivo
Llenar la base de datos con **cientos o miles de lugares reales** de la provincia de Cusco (sus 8 distritos: Cusco, Wanchaq, San Sebastián, Santiago, San Jerónimo, Saylla, Poroy y Ccorca) y del Valle Sagrado (restaurantes, cafés, bares, museos, miradores, sitios arqueológicos, parques, mercados y tiendas de artesanía) mediante un **proceso automático y repetible**. Cada lugar debe tener su vector de 48 etiquetas para que el motor de recomendación funcione igual que hoy.

### 8.1 ¿Se puede traer todo desde Google Maps?

**No para guardarlo en nuestra base.** Las políticas de la Places API de Google lo prohíben de forma explícita:

- No se permite *«pre-fetch, index, store, or redistribute Google Maps Content»* ni hacer *«bulk download … places information»*.
- Lo único que se puede guardar sin límite es el **`place_id`**. Las coordenadas se pueden guardar como máximo **30 días** y después hay que borrarlas.
- Nombres, direcciones, reseñas y fotos no se pueden copiar a una base propia.
- Si los datos se muestran en un mapa que no es de Google (el nuestro es OpenStreetMap), hay que mostrar la atribución **«Google Maps»**.
- Además, la API exige activar la **facturación** con tarjeta en Google Cloud.

Fuente: <https://developers.google.com/maps/documentation/places/web-service/policies>

### 8.2 Fuentes de datos comparadas

| Fuente | ¿Se puede guardar en nuestra base? | Costo | Qué aporta | Decisión |
|---|---|---|---|---|
| **OpenStreetMap (Overpass API)** | ✅ Sí, con licencia **ODbL**: dar atribución «© OpenStreetMap contributors» y mantener los datos derivados bajo la misma licencia | Gratis, sin API key | Nombre, coordenadas, tipo, cocina, horario, terraza, accesibilidad, wifi, web | **Fuente principal** |
| Google Places API (New) | ❌ Solo el `place_id` | De pago (con una cuota mensual gratuita) | Rating, número de reseñas, fotos y horario actualizados | **Opcional**: solo para mostrar datos en vivo en el detalle (§8.8) |
| Foursquare Open Source Places | ✅ Dataset abierto (revisar su licencia y su cobertura en Cusco antes de usarlo) | Gratis (descarga grande) | Categorías detalladas | Alternativa si OSM se queda corto |
| Curaduría manual del equipo | ✅ | Tiempo | Descripciones de calidad y pesos finos | Se mantiene para los 18 actuales y los lugares «estrella» |

> OpenStreetMap encaja con la arquitectura actual: la app **ya usa sus mapas** (`flutter_map`) y ya muestra su atribución.

### 8.3 Arquitectura del proceso de importación

```mermaid
flowchart LR
    OV[Overpass API<br/>OpenStreetMap] -->|JSON| IMP[tool/import_osm_places.dart]
    subgraph IMP_STEPS[Pipeline en Dart]
      direction TB
      N[1. Normalizar<br/>nombre, coordenadas, horario] --> M[2. Mapear etiquetas OSM<br/>→ categoría + 48 tags]
      M --> D[3. Deduplicar<br/>contra los 18 curados]
      D --> V[4. Validar<br/>nombre, bbox, precio]
    end
    IMP --> IMP_STEPS
    IMP_STEPS --> J[assets/seed/places_osm.json]
    J --> G[tool/generate_seed_sql.dart]
    G --> S[supabase/seed_places_osm.sql<br/>UPSERT idempotente]
    S --> DB[(Supabase<br/>places + place_tags)]
    DB -->|RPC places_nearby| APP[App Flutter]
    J -.modo local.-> APP
```

Se reutiliza la convención actual: el JSON es la fuente para el modo local y el SQL se genera desde ese JSON con `tool/generate_seed_sql.dart`. Así la app sin conexión y Supabase tienen los mismos lugares.

### 8.4 Consulta Overpass

En lugar de un rectángulo de coordenadas se usa el **límite oficial de la provincia de Cusco** que tiene OpenStreetMap (`admin_level=6`). Así entran **sus 8 distritos completos**. Lo verifiqué con una consulta real a Overpass el 2026-11-28:

| Distrito | Centro aproximado (lat, lon) |
|---|---|
| Cusco | -13.498, -71.989 |
| Wanchaq | -13.530, -71.956 |
| San Sebastián | -13.535, -71.926 |
| Santiago | -13.570, -71.973 |
| San Jerónimo | -13.559, -71.866 |
| Saylla | -13.548, -71.833 |
| Poroy | -13.500, -72.034 |
| Ccorca | -13.589, -72.076 |

> Un rectángulo como `(-13.60,-72.05,-13.48,-71.90)` **dejaría fuera** San Jerónimo, Saylla y Ccorca, porque están al este o al oeste de esos límites. Por eso se consulta por provincia.

```text
[out:json][timeout:180];
area["name"="Cusco"]["boundary"="administrative"]["admin_level"="6"]->.cusco;
(
  nwr["name"]["tourism"~"^(museum|attraction|viewpoint|gallery)$"](area.cusco);
  nwr["name"]["historic"~"^(archaeological_site|monument|ruins|church|building)$"](area.cusco);
  nwr["name"]["amenity"~"^(restaurant|cafe|bar|pub|nightclub|fast_food|ice_cream|marketplace)$"](area.cusco);
  nwr["name"]["leisure"~"^(park|garden)$"](area.cusco);
  nwr["name"]["shop"~"^(craft|art|souvenir)$"](area.cusco);
);
out center tags;
```

- **Valle Sagrado** (Pisac, Calca, Urubamba, Ollantaytambo): repetir la misma consulta con las provincias `Calca` y `Urubamba`. Para evitar homónimos en otras regiones del Perú, filtrar dentro del departamento: `area["name"="Cusco"]["admin_level"="4"]->.dep; area(area.dep)["name"="Urubamba"]["admin_level"="6"]->.uru;`.
- El importador guarda en cada lugar el **distrito** al que pertenece (columna `district`, obtenida con `is_in` o calculada con PostGIS contra los límites). Así el feed puede filtrar por «San Sebastián», «San Jerónimo», etc.
- `nwr` trae nodos, vías y relaciones; `out center` devuelve un punto central para los polígonos (parques, sitios arqueológicos).
- El servidor público `overpass-api.de` **suele estar saturado**: en la prueba devolvió `502 … at capacity`. Por eso el importador debe reintentar con espera exponencial (2 s, 4 s, 8 s…) y probar servidores espejo. Además, el JSON resultante se **versiona en el repo**, para que el CI y la app nunca dependan de que Overpass responda.
- Se puede probar primero en <https://overpass-turbo.eu> para ver cuántos resultados salen y capturarlo como evidencia.
- Overpass es un servicio público gratuito: hay que hacer **pocas consultas grandes** (no una por lugar), mandar un `User-Agent` propio del proyecto y respetar los errores 429 esperando antes de reintentar.

### 8.5 Mapeo de etiquetas OSM al modelo de VibeTrip

**Categoría** (se agregan 2 subcategorías nuevas: `mercado` y `artesania`):

| Etiqueta OSM | `category_slug` |
|---|---|
| `tourism=museum`, `tourism=gallery` | `museo` |
| `tourism=viewpoint` | `mirador` |
| `historic=*`, `tourism=attraction` | `sitio_historico` |
| `amenity=restaurant`, `amenity=fast_food` | `restaurante` |
| `amenity=cafe`, `amenity=ice_cream` | `cafeteria` |
| `amenity=bar`, `amenity=pub` | `bar` |
| `amenity=nightclub` | `discoteca` |
| `leisure=park`, `leisure=garden` | `parque` |
| `amenity=marketplace` | `mercado` *(nueva)* |
| `shop=craft`, `shop=art`, `shop=souvenir` | `artesania` *(nueva)* |

**Vector de 48 etiquetas** (reglas deterministas y fáciles de probar):

| Regla OSM | Etiquetas VibeTrip (peso) |
|---|---|
| Base por categoría `restaurante` | `comida_local` 0.5, `casual` 0.5 |
| `cuisine=peruvian\|regional\|local` | `comida_local` 1.0, `tradicion_local` 0.6 |
| `cuisine=pizza\|italian\|burger\|…` | `comida_internacional` 0.9 |
| `diet:vegetarian=yes\|only`, `diet:vegan=*` | `vegetariano` 1.0 |
| `amenity=cafe` | `cafeteria` 1.0, `tranquilo` 0.6, `postres` 0.4 |
| `amenity=bar\|pub` | `bar` 1.0, `vida_nocturna` 0.7, `animado` 0.6, `bebidas_artesanales` 0.4 |
| `amenity=nightclub` | `discoteca` 1.0, `vida_nocturna` 1.0, `animado` 0.9, `para_grupos` 0.7 |
| `live_music=yes` | `musica_en_vivo` 0.9 |
| `tourism=viewpoint` | `vista_panoramica` 1.0, `fotografico` 0.9, `aire_libre` 0.8 |
| `historic=archaeological_site` | `historico` 1.0, `mistico` 0.7, `cultural` 0.8, `aire_libre` 0.7 |
| `historic=church` | `arquitectura` 0.9, `historico` 0.8, `cultural` 0.7 |
| `tourism=museum` | `museo` 1.0, `cultural` 0.9 |
| `leisure=park\|garden` | `naturaleza` 0.8, `aire_libre` 1.0, `tranquilo` 0.7, `familiar` 0.6 |
| `amenity=marketplace` | `mercado` 1.0, `comida_local` 0.7, `street_food` 0.7, `economico` 0.8 |
| `shop=craft\|art\|souvenir` | `artesania` 1.0, `compras` 0.8, `arte` 0.5 |
| `outdoor_seating=yes` | `terraza` 0.8 |
| `wheelchair=yes` | `accesible` 0.9 |
| `internet_access=wlan\|yes` | `wifi_trabajo` 0.7 |
| `dog=yes` | `pet_friendly` 0.8 |

- Si dos reglas asignan la misma etiqueta, se queda el **peso máximo**. Luego se limita todo a `[0, 1]`.
- **`price_level`**: OSM casi nunca trae precio. Se asigna un valor por defecto según la categoría (mercado 1, café 2, restaurante 2, discoteca 3) y se marca `needs_review = true` para que el equipo lo corrija en los lugares más vistos.
- **`is_outdoor`**: `true` para mirador, parque y sitio arqueológico.
- **`best_time_buckets`** y **`companion_fit`**: reglas por categoría (bar/discoteca → `night` y `friends`; parque → `morning`/`afternoon` y `family`).
- **`opening_hours`**: se guarda el texto OSM tal cual en el JSONB (`{"osm": "Mo-Sa 09:00-18:00"}`). Interpretarlo queda como mejora futura.

### 8.6 Cambios en la base de datos — `supabase/migrations/20261210000001_places_import.sql`

```sql
-- Origen de cada lugar, para reimportar sin duplicar
CREATE TYPE place_source AS ENUM ('manual', 'osm', 'foursquare');

ALTER TABLE places
  ADD COLUMN source          place_source NOT NULL DEFAULT 'manual',
  ADD COLUMN source_id       TEXT,                 -- p. ej. 'node/123456'
  ADD COLUMN google_place_id TEXT,                 -- único dato de Google que se puede guardar
  ADD COLUMN district        TEXT,                 -- 'San Sebastián', 'San Jerónimo', ...
  ADD COLUMN needs_review    BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN last_synced_at  TIMESTAMPTZ;

CREATE UNIQUE INDEX places_source_uk ON places (source, source_id)
  WHERE source_id IS NOT NULL;

-- Nuevas subcategorías
INSERT INTO categories (parent_id, slug, name, icon_key, color_hex)
SELECT p.id, s.slug, s.name, s.icon_key, s.color_hex
FROM (VALUES
  ('gastronomia',     'mercado',   'Mercados',  'store',   '#F39C12'),
  ('turismo_cultura', 'artesania', 'Artesanía', 'palette', '#A569BD')
) AS s(parent_slug, slug, name, icon_key, color_hex)
JOIN categories p ON p.slug = s.parent_slug
ON CONFLICT (slug) DO NOTHING;

-- Consulta por radio: la app deja de descargar todo el catálogo
CREATE OR REPLACE FUNCTION places_nearby(
  lat DOUBLE PRECISION, lon DOUBLE PRECISION,
  radius_m INTEGER DEFAULT 3000, max_results INTEGER DEFAULT 500
) RETURNS SETOF places
LANGUAGE sql STABLE SECURITY INVOKER AS $$
  SELECT *
  FROM places
  WHERE is_active
    AND ST_DWithin(location, ST_SetSRID(ST_MakePoint(lon, lat), 4326)::geography, radius_m)
  ORDER BY location <-> ST_SetSRID(ST_MakePoint(lon, lat), 4326)::geography
  LIMIT LEAST(max_results, 500);
$$;
```

- `SECURITY INVOKER` mantiene las políticas RLS que ya existen en `places`.
- El índice GIST sobre `location` ya existe en las migraciones, así que `ST_DWithin` es rápido.
- El tope de 500 candidatos coincide con la meta de **RNF-01** (ranking de 500 candidatos en p95 ≤ 150 ms).

**SQL generado e idempotente** (`supabase/seed_places_osm.sql`):

```sql
INSERT INTO places (id, source, source_id, category_id, name, latitude, longitude,
                    price_level, is_outdoor, opening_hours, needs_review, last_synced_at)
SELECT 'b7f3…'::uuid, 'osm', 'node/123456', c.id, 'Café de ejemplo', -13.5170, -71.9785,
       2, FALSE, '{"osm":"Mo-Su 08:00-21:00"}'::jsonb, TRUE, NOW()
FROM categories c WHERE c.slug = 'cafeteria'
ON CONFLICT (source, source_id) WHERE source_id IS NOT NULL DO UPDATE
  SET name = EXCLUDED.name, latitude = EXCLUDED.latitude, longitude = EXCLUDED.longitude,
      opening_hours = EXCLUDED.opening_hours, last_synced_at = NOW();
-- Después: DELETE + INSERT en place_tags; el trigger existente recalcula embedding y tag_weights.
```

- **ID determinista**: `Uuid().v5(Namespace.url.value, 'osm:node/123456')`. Al reimportar, el mismo lugar OSM recibe siempre el mismo UUID. Es la misma idea de idempotencia que ya usa la telemetría con `event_id`.
- El `UPDATE` **no pisa** `price_level` ni `description` cuando `needs_review = false`, para no borrar las correcciones manuales del equipo.

### 8.7 Cambios en la app Flutter

- [ ] `Place`: agregar `source`, `sourceId` y `needsReview` (y actualizar `PlaceJsonMapper`).
- [ ] `PlaceRepository`: nuevo método `getPlacesNear(GeoPoint center, int radiusInMeters)`.
- [ ] `SupabasePlaceDataSource`: usar `client.rpc('places_nearby', params: {...})` en lugar de traer todo.
- [ ] `SeedPlaceDataSource` (modo local): cargar `places.json` + `places_osm.json` y filtrar por Haversine (ya existe `geo_distance.dart`).
- [ ] `CachedPlaceRepository`: cachear **por zona** (redondear el centro a ~1 km) para que el modo sin conexión siga funcionando.
- [x] **Agrupamiento de pines** propio por cuadrícula, `grid_clusterer.dart` (backlog #37). `flutter_map_marker_cluster` no es compatible con `latlong2 ^0.10.1`.
- [ ] Detalle del lugar: mostrar «Datos: © OpenStreetMap contributors» y un enlace a `https://www.openstreetmap.org/<source_id>`. Agregar también el botón **«Reportar un error»**, que abre el editor de OSM para corregir el dato en la fuente.
- [ ] Filtro de categorías en el feed, porque con miles de lugares hace falta.
- [ ] Repetir la evaluación **Precision@K y latencia** con el catálogo grande y registrar el resultado en `docs/perf/`.

### 8.8 (Opcional) Datos en vivo de Google en el detalle

Sirve si el equipo quiere mostrar **rating y fotos de Google**, respetando sus términos:

1. Supabase Edge Function `place-google-details` que guarda la **API key de Google** como secreto. La key nunca va en la app.
2. La primera vez que se abre un lugar: *Text Search* con su nombre y coordenadas para obtener el `place_id`, que se guarda en `places.google_place_id` (permitido).
3. Cada vez que se abre el detalle: *Place Details* con **field mask** mínimo (`rating,userRatingCount,photos,googleMapsUri`). Se muestra en pantalla y **no se guarda**.
4. Mostrar el texto «Google Maps» junto a esos datos y el autor de cada foto.

> Prioridad baja (C): requiere tarjeta en Google Cloud y agrega costo por cada consulta.

### 8.9 Actualización automática con GitHub Actions

**`.github/workflows/import-places.yml`**: una vez al mes vuelve a importar los lugares y **abre un PR** con los cambios para que el equipo los revise antes de fusionar.

```yaml
name: Importar lugares de OpenStreetMap
on:
  schedule:
    - cron: "0 6 1 * *"      # día 1 de cada mes, 06:00 UTC
  workflow_dispatch: {}        # también se puede lanzar a mano
permissions:
  contents: write
  pull-requests: write
jobs:
  importar:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: subosito/flutter-action@v2
        with: { channel: stable, cache: true }
      - run: flutter pub get
      - name: Descargar de Overpass y generar JSON
        run: dart run tool/import_osm_places.dart
      - name: Generar SQL
        run: dart run tool/generate_seed_sql.dart --input assets/seed/places_osm.json --output supabase/seed_places_osm.sql
      - uses: peter-evans/create-pull-request@v7
        with:
          branch: chore/actualizar-lugares-osm
          title: "chore(seed): actualizar lugares desde OpenStreetMap"
          commit-message: "chore(seed): refresh OpenStreetMap places"
          body: "Importación automática mensual. Revisar altas, bajas y lugares con needs_review."
```

Después del merge, aplicar el SQL a Supabase con `psql "$SUPABASE_DB_URL" -f supabase/seed_places_osm.sql`, a mano o con un job que se active al fusionar en `main`.

### 8.10 Pruebas

| Prueba | Qué valida |
|---|---|
| `osm_tag_mapper_test.dart` | Cada regla de la tabla §8.5 produce las etiquetas y la categoría esperadas |
| `osm_place_normalizer_test.dart` | Descarta lugares sin nombre o fuera del bbox, y usa `center` para las vías |
| `place_deduplicator_test.dart` | Mismo nombre normalizado y < 75 m de distancia → se conserva el lugar curado |
| `deterministic_id_test.dart` | El mismo `source_id` genera siempre el mismo UUID |
| `generate_seed_sql_test.dart` | El SQL tiene `ON CONFLICT` y escapa bien las comillas (`'Paddy''s'`) |
| Job `base-de-datos` (E6) | `supabase db reset` carga `seed_places_osm.sql` sin errores y `SELECT count(*) FROM places` > 300 |
| Fixture | Guardar una respuesta real recortada de Overpass en `test/fixtures/overpass_sample.json`, para no llamar a la red en el CI |

### Historia de usuario
```gherkin
# language: es
Característica: Catálogo amplio de lugares
  Escenario: Ver lugares reales cerca de mí
    Dado que estoy en San Blas, Cusco
    Cuando abro el feed con radio de 1 km
    Entonces veo al menos 30 lugares recomendados
    Y cada uno tiene categoría y porcentaje de Match

  Escenario: Reimportar sin duplicar
    Dado que la base ya tiene los lugares importados de OSM
    Cuando el workflow mensual vuelve a importar
    Entonces el número de lugares duplicados es 0
    Y las correcciones manuales de precio se conservan
```

### Commits sugeridos
```
feat(db): add place source columns, new categories and places_nearby RPC
feat(tool): add OpenStreetMap Overpass importer with tag mapping
feat(tool): deduplicate imported places against curated seed
feat(seed): import Cusco and Sacred Valley places from OpenStreetMap
feat(places): query places by radius and cache per zone
feat(map): cluster nearby markers
feat(places): show OpenStreetMap attribution and report-error link
ci: add monthly OpenStreetMap import workflow
test(tool): cover OSM mapping, dedup and deterministic ids
docs(entregable-8): document bulk place import
```

### Evidencias
1. Consulta en **overpass-turbo** con los resultados sobre el mapa.
2. `SELECT category_id, count(*) FROM places GROUP BY 1;` en Supabase (de 18 a cientos o miles).
3. Mapa de la app con **clusters** de pines.
4. Feed mostrando lugares importados, con la atribución de OSM en el detalle.
5. PR automático creado por el workflow mensual.
6. Nueva medición de Precision@K y latencia con el catálogo grande.

---

## ENTREGABLE 9 — Integración con Google Calendar

> **Estado (2026-11-30): implementado en la rama `feat/google-calendar`.** Detalle en [`docs/entregable-9/ENTREGABLE_9.md`](../entregable-9/ENTREGABLE_9.md). Diferencia con el plan: el registro anti-duplicados es local (`shared_preferences`), no una tabla `user_calendar_entries`.

**Rama:** `feat/google-calendar` · **Tamaño:** 5 pts · **Responsable sugerido:** Mobile Lead

### Objetivo
Que el usuario agende la **visita a un lugar** en su Google Calendar con un toque (por ejemplo: «Cena en … el sábado a las 20:00»), con confirmación previa, sin duplicados y con recordatorio.

### Estrategia en dos niveles

| Nivel | Cómo | Para quién |
|---|---|---|
| **A. Sin permisos** | Paquete `add_2_calendar`: abre la app de calendario del celular con la visita prellenada | Invitados (sin cuenta) |
| **B. Google Calendar API** | Scope `calendar.events` + paquete `googleapis` → `events.insert` | Usuarios con sesión de Google (E7) |

El permiso de calendario se pide **solo cuando el usuario toca «Agendar» por primera vez** (permiso incremental), no al iniciar sesión.

### Historia de usuario
```gherkin
# language: es
Característica: Agendar una visita en Google Calendar
  Escenario: Agendar un lugar recomendado
    Dado que inicié sesión con Google
    Y estoy en el detalle de "Mirador de San Cristóbal"
    Cuando toco "Agendar", elijo el sábado a las 17:30 y confirmo
    Entonces se crea el evento en mi Google Calendar con un recordatorio 1 hora antes
    Y el botón cambia a "Agendado ✓"

  Escenario: No duplicar
    Dado que ya agendé ese lugar para el sábado a las 17:30
    Cuando vuelvo a agendarlo para la misma fecha y hora
    Entonces la app me avisa que ya está en mi calendario y no crea otro
```

### Tareas
- [ ] Dependencias: `googleapis`, `googleapis_auth`, `add_2_calendar`.
- [ ] Dominio: `CalendarEntry` (título, descripción, inicio, fin, dirección, `placeId`) y contrato `CalendarRepository` (`addEntry`, `isAlreadyAdded`).
- [ ] Datos: `GoogleCalendarRepository` (nivel B) y `DeviceCalendarRepository` (nivel A). El provider elige según haya sesión de Google.
- [ ] Hoja inferior para elegir fecha y hora. Proponer la franja según `best_time_buckets` del lugar (miradores al atardecer, bares de noche).
- [ ] Tabla `user_calendar_entries (user_id, place_id, starts_at, google_event_id, created_at, UNIQUE(user_id, place_id, starts_at))` con RLS. Evita duplicados, con la misma idea de idempotencia de la telemetría.
- [ ] Botón «Agendar» en el detalle del lugar y en las tarjetas del feed.
- [ ] Nuevo `InteractionType.calendarAdd` (`calendar_add`, +0.90): agendar es una señal fuerte de interés y actualiza el vector. Agregarlo también al ENUM `interaction_type` en una migración.
- [ ] Pruebas con un `FakeCalendarRepository`.

### Código clave — `GoogleCalendarRepository` (fragmento)
```dart
class GoogleCalendarRepository implements CalendarRepository {
  static const List<String> _scopes = <String>[
    cal.CalendarApi.calendarEventsScope,
  ];

  @override
  Future<String> addEntry(CalendarEntry entry) async {
    final GoogleSignInAccount account =
        await GoogleSignIn.instance.authenticate();
    final GoogleSignInClientAuthorization authorization =
        await account.authorizationClient.authorizeScopes(_scopes);

    final http.Client client = authenticatedClient(
      http.Client(),
      AccessCredentials(
        AccessToken(
          'Bearer',
          authorization.accessToken,
          DateTime.now().toUtc().add(const Duration(minutes: 50)),
        ),
        null,
        _scopes,
      ),
    );
    try {
      final cal.Event created = await cal.CalendarApi(client).events.insert(
            cal.Event(
              summary: entry.title,
              description: '${entry.description}\n\nAgendado con VibeTrip',
              location: entry.address,
              start: cal.EventDateTime(
                dateTime: entry.startsAt.toUtc(), timeZone: 'America/Lima'),
              end: cal.EventDateTime(
                dateTime: entry.endsAt.toUtc(), timeZone: 'America/Lima'),
              reminders: cal.EventReminders(
                useDefault: false,
                overrides: <cal.EventReminder>[
                  cal.EventReminder(method: 'popup', minutes: 60),
                ],
              ),
            ),
            'primary',
          );
      return created.id!;
    } finally {
      client.close();
    }
  }
}
```

> `calendar.events` es un **scope sensible**. Con la pantalla de consentimiento en modo *Testing* funciona para los *test users* registrados (hasta 100), que alcanza para el curso y la exposición. Publicar la app para cualquier usuario exigiría la verificación de Google.

### Commits sugeridos
```
feat(calendar): add CalendarEntry and CalendarRepository contract
feat(calendar): add Google Calendar API repository with incremental scope
feat(calendar): add device calendar fallback for guests
feat(db): add user_calendar_entries table to prevent duplicates
feat(places): add schedule visit sheet with suggested time
feat(telemetry): add calendar_add interaction signal
test(calendar): cover scheduling flow and duplicate prevention
docs(entregable-9): document Google Calendar integration
```

### Evidencias
1. Diálogo de permiso de Google pidiendo acceso al calendario.
2. Hoja para elegir fecha y hora, y el botón «Agendado ✓».
3. El evento visible en Google Calendar (web o celular) con el recordatorio.
4. Fila en `user_calendar_entries`.

---

## 10. Flujo de trabajo en GitHub (igual que los PR #1 a #5)

1. Desde `main` actualizado: `git checkout -b <rama-del-entregable>`.
2. Commits pequeños con **Conventional Commits** (lista sugerida en cada entregable).
3. `git push -u origin <rama>` y abrir el PR hacia `main` con: objetivo, HU cubiertas, capturas y checklist de la DoD.
4. Esperar el **CI en verde** y una revisión; el merge lo hace el equipo.
5. Mover la tarjeta en el tablero Kanban (`docs/metodologia-kanban/KANBAN.md`) a **Done**.
6. Documentar cada entregable en `docs/entregable-N/ENTREGABLE_N.md` con el mismo formato de los anteriores.

### Nuevas tarjetas para el backlog Kanban

| # | Tarjeta | Tipo | Pts | Prioridad | Trazabilidad |
|---|---|---|---|---|---|
| 39 | CI/CD v2: migraciones, integración, release firmado, Dependabot | ci | 5 | 🔴 Alta | RNF-11, RNF-12 |
| 40 | Login con Google + sincronización del perfil | feat | 8 | 🔴 Alta | RF-01, API E1 |
| 41 | Migración `places_import` + RPC `places_nearby` | feat | 3 | 🔴 Alta | RF-18, RNF-01 |
| 42 | Importador OpenStreetMap (mapeo de etiquetas, dedup, ids deterministas) | feat | 5 | 🔴 Alta | RF-18 |
| 43 | App: consulta por radio, caché por zona, clustering y atribución | feat | 5 | 🟠 Media | RF-13, RF-18 |
| 44 | Workflow mensual de importación con PR automático | ci | 2 | 🟠 Media | RF-18 |
| 45 | Agendar visitas en Google Calendar | feat | 5 | 🟠 Media | RF-19 |
| 46 | (Opcional) Rating y fotos de Google en vivo en el detalle | feat | 3 | 🟢 Baja | RF-20 |

### Requisitos nuevos para agregar al README

| ID | Requerimiento | Prio. |
|---|---|---|
| RF-18 | Catálogo de al menos 300 lugares reales de Cusco y el Valle Sagrado, importados de fuentes abiertas y actualizados cada mes | M |
| RF-19 | Agendar visitas a lugares en Google Calendar con confirmación y sin duplicados | S |
| RF-20 | Mostrar rating y fotos de Google en el detalle, en vivo y sin guardarlos | C |
| RNF-15 | Ningún secreto (API keys, client secret, keystore) en el repositorio ni en el APK | M |
| RNF-16 | Cumplir las licencias de los datos: atribución de OSM (ODbL) y no guardar contenido de Google salvo el `place_id` | M |

---

## 11. Checklist de seguridad y licencias (revisar en cada PR)

- [ ] No hay API keys, `client_secret`, `service_role` ni keystores en el repo (`git grep -i "service_role\|BEGIN PRIVATE\|AIza"`).
- [ ] `*.jks`, `key.properties` y `.env` están en `.gitignore`.
- [ ] Toda tabla nueva tiene **RLS** activado y políticas por `auth.uid()`.
- [ ] Los datos de OpenStreetMap se muestran con «© OpenStreetMap contributors».
- [ ] No se guarda contenido de Google en la base (solo `google_place_id`).
- [ ] La telemetría sigue respetando `telemetry_consent` (RNF-09).
