# Entregable 6: Integración y entrega continua (CI/CD v2)

**Proyecto:** VibeTrip
**Trazabilidad:** RNF-11, RNF-12, RNF-15 (nuevo), backlog #31 y #35. Rúbrica: *Control de versiones y entrega*, *Pruebas automatizadas*
**Plan:** [`docs/plan-mejoras/PLAN_MEJORAS.md`](../plan-mejoras/PLAN_MEJORAS.md) §E6

---

## 1. Antes y después

| Aspecto | Antes (E5) | Ahora (E6) |
|---|---|---|
| Versión de Flutter en el CI | `stable` sin fijar; se rompió cuando salió la 3.50 | Fijada en **3.47.6**, la misma del equipo |
| PRs encadenados (`feat/a` → `feat/b`) | El CI no corría | Corre en **todos** los PR |
| Base de datos | Migraciones nunca ejecutadas | Job **`base-de-datos`**: Supabase local, migraciones, seeds y verificación |
| Prueba de extremo a extremo | No había (backlog #35) | Job **`integracion`** en un emulador Android |
| Entrega | APK debug como artefacto | **`release.yml`**: GitHub Release con el APK al crear una etiqueta |
| Dependencias | Manual | **Dependabot** semanal (pub y GitHub Actions) |
| Lints | `flutter_lints` 4.0.0 | `flutter_lints` **6.0.0** (sin avisos nuevos) |

## 2. Pipeline

```mermaid
flowchart LR
    PR[Pull Request / push a main] --> C[calidad<br/>formato · analyze · test · cobertura ≥ 90 %]
    PR --> DB[base-de-datos<br/>supabase db start · verify_seed.sql · db lint]
    C --> I[integracion<br/>emulador API 34]
    C --> B[build-android<br/>APK debug]
    T[git tag vX.Y.Z] --> R[release<br/>test · APK release · GitHub Release]
    M[cron mensual] --> O[import-places<br/>OSM → PR]
    D[cron semanal] --> DP[Dependabot → PR]
```

### 2.1 `calidad`
Formato (`dart format --set-exit-if-changed`, que ahora incluye `integration_test/`), `flutter analyze --fatal-infos --fatal-warnings`, `flutter test --coverage` y el *quality gate* de cobertura ≥ 90 % en las capas `/domain/`.

### 2.2 `base-de-datos` (backlog #31)
1. `supabase db start` levanta Postgres 17 con las extensiones de Supabase (pgvector, PostGIS) y aplica `supabase/migrations/*` y los tres seeds declarados en [`supabase/config.toml`](../../supabase/config.toml).
2. [`supabase/ci/verify_seed.sql`](../../supabase/ci/verify_seed.sql) comprueba:
   - 48 etiquetas y las categorías `mercado` y `artesania`;
   - ≥ 300 lugares de OSM y los 18 curados;
   - que el trigger de `place_tags` llenó `embedding` y `tag_weights`;
   - los 8 distritos de la provincia de Cusco;
   - que `places_nearby` respeta el radio y el tope de 500;
   - que **reaplicar `seed_places_osm.sql` no duplica lugares** (idempotencia).
3. `supabase db lint` revisa las funciones PL/pgSQL.

### 2.3 `integracion` (backlog #35)
[`integration_test/app_flow_test.dart`](../../integration_test/app_flow_test.dart) corre en un emulador Android (API 34, x86_64 con KVM) y usa los **datos semilla reales**: los 18 curados y los 1 669 de OSM. Solo fija la ubicación, el clima y la hora. Recorre:

onboarding completo (vibe, 12 cartas, 3 dilemas y ajustes) → feed con `% match` → mapa con su capa de marcadores → detalle con «Cómo llegar».

Localmente: `flutter test integration_test` con un emulador o celular conectado.

### 2.4 `release.yml` (entrega continua)

```bash
git tag v0.3.0
git push origin v0.3.0
```

Corre las pruebas, compila el APK release con los `--dart-define` de los secretos (si existen) y publica un **GitHub Release** con `vibetrip-v0.3.0.apk` y notas generadas desde los commits.

**Firma** (`android/app/build.gradle.kts`): si existe `android/key.properties`, se firma con la clave del equipo; si no, con la de depuración. El workflow crea `key.properties` a partir de estos secretos:

| Secreto | Contenido |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | `base64 -w0 upload-keystore.jks` |
| `ANDROID_KEYSTORE_PASSWORD` | Contraseña del keystore |
| `ANDROID_KEY_PASSWORD` | Contraseña de la clave |
| `ANDROID_KEY_ALIAS` | Alias (p. ej. `upload`) |

Generar el keystore (una sola vez, **nunca se sube al repo**: `*.jks` y `key.properties` ya están en `android/.gitignore`):

```bash
keytool -genkey -v -keystore upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

Sin esos secretos, el Release sale igual, con el APK firmado con la clave de depuración y un aviso en las notas.

### 2.5 Dependabot
[`.github/dependabot.yml`](../../.github/dependabot.yml) abre cada lunes PRs `chore(deps)` y `ci(deps)`. El CI los valida antes del merge.

## 3. Configuración pendiente en GitHub (requiere permisos de administradora)

La cuenta del equipo que subió este entregable no es administradora del repositorio. La dueña debe activar:

1. **Settings → Branches → Add branch protection rule** para `main`:
   - *Require a pull request before merging* con 1 aprobación;
   - *Require status checks to pass*: `Formato, análisis y pruebas`, `Migraciones y seeds (Supabase local)`, `Prueba de integración (emulador Android)` y `Build APK (debug)`;
   - *Require branches to be up to date before merging*.
2. **Settings → Actions → General → Allow GitHub Actions to create and approve pull requests**, para el workflow mensual del E8.
3. (Opcional) Los secretos de la §2.4 para firmar con la clave del equipo.

## 4. Resultados

Ejecución del 2026-11-30 en el PR #8 ([run 46335153285](https://github.com/JanelaCusi-03/VibeTrip/actions/runs/46335153285)):

| Job | Resultado | Duración |
|---|---|---|
| Formato, análisis y pruebas | ✅ 180 pruebas, cobertura de dominio ≥ 90 % | 1 min 9 s |
| Migraciones y seeds (Supabase local) | ✅ 9 migraciones y 3 seeds aplicados; `No schema errors found` | 1 min 5 s |
| Prueba de integración (emulador Android) | ✅ onboarding → feed → mapa → detalle | 6 min 16 s |
| Build APK (debug) | ✅ | 5 min 5 s |

Salida de la verificación de la base de datos:

```text
NOTICE:  OK: 1687 lugares (1669 de OSM), 497 en 1 km de la Plaza de Armas
NOTICE:  OK: reaplicar seed_places_osm.sql no duplica lugares
Linting schema: public
No schema errors found
```

### Errores que el pipeline encontró y se corrigieron

| Problema | Cómo se detectó | Corrección |
|---|---|---|
| Flutter 3.50 (nueva *stable*) depreca `package:flutter/material.dart` y rompía `flutter analyze` | El CI del PR #7 falló sin cambios de código | Versión fija 3.47.6 |
| PostGIS y pgvector instalados en `public`: `db lint` reportaba 6 errores internos de PostGIS y Supabase lo marca como riesgo | Job `base-de-datos` | Extensiones en el esquema `extensions` y `search_path` fijo en las funciones del proyecto (migración `20261128000002`) |
| En pantallas pequeñas, los botones del detalle no se construían hasta hacer *scroll* | Job `integracion` en el emulador | La prueba se desplaza hasta los botones |

Esto confirma el valor del CI: **por primera vez las migraciones del E1 y el E8 se ejecutaron contra Postgres real** (backlog #31) y pasaron.
