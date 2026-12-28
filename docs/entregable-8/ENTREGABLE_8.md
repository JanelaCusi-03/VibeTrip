# Entregable 8: Carga masiva de lugares desde OpenStreetMap

**Proyecto:** VibeTrip
**Trazabilidad:** RF-13, RF-15, RF-18 (nuevo), RNF-01, RNF-05, RNF-16 (nuevo)
**Plan:** [`docs/plan-mejoras/PLAN_MEJORAS.md`](../plan-mejoras/PLAN_MEJORAS.md) §E8

---

## 1. Resultado

El catálogo pasó de **18 lugares curados** a **1 687 lugares**: los 18 curados y **1 669 importados de OpenStreetMap**, en 21 distritos de las provincias de Cusco, Calca y Urubamba.

| Distrito | Lugares | Distrito | Lugares | Distrito | Lugares |
|---|---:|---|---:|---|---:|
| Cusco | 575 | Calca | 69 | Maras | 33 |
| Urubamba | 238 | Pisac | 69 | Chinchero | 33 |
| Machupicchu | 144 | San Sebastián | 59 | Lamay | 11 |
| Ollantaytambo | 143 | San Jerónimo | 39 | Poroy | 6 |
| Wanchaq | 123 | Huayllabamba | 37 | San Salvador | 6 |
| | | Yucay | 36 | Taray | 5 |
| | | Santiago | 34 | Saylla | 4 |
| | | | | Coya | 3 |
| | | | | Ccorca | 2 |

| Categoría | Lugares |
|---|---:|
| Restaurantes | 936 |
| Cafeterías | 229 |
| Sitios históricos | 228 |
| Bares | 84 |
| Parques | 68 |
| Mercados *(nueva)* | 41 |
| Museos | 41 |
| Miradores | 26 |
| Artesanía *(nueva)* | 11 |
| Discotecas | 5 |

Datos descargados el 2026-11-28. El importador reporta:

| Paso | Cantidad |
|---|---:|
| Elementos devueltos por Overpass | 1 711 |
| Descartados por repetir un lugar curado | 16 |
| Descartados por repetirse entre importados | 26 |
| **Escritos en `assets/seed/places_osm.json`** | **1 669** |

### Capturas (emulador `Pixel_API_35`, APK release, modo local)

| Feed con lugares importados | Mapa con burbujas por zona | Detalle con atribución OSM |
|---|---|---|
| ![](capturas/01-feed.png) | ![](capturas/02-mapa-burbujas.png) | ![](capturas/03-detalle-osm.png) |

## 2. Por qué OpenStreetMap y no Google Maps

Las políticas de la Places API de Google prohíben descargar en masa y guardar nombres, direcciones, reseñas y fotos en una base propia. Solo permiten guardar el `place_id`. OpenStreetMap publica sus datos con licencia **ODbL**, que permite guardarlos si se muestra la atribución «© OpenStreetMap contributors». La app ya usaba los mapas de OpenStreetMap.

## 3. Pipeline

```mermaid
flowchart LR
    OV[Overpass API] -->|JSON por distrito| P[parseOverpassResponse]
    P --> M[mapOsmPlace<br/>categoría + 48 etiquetas]
    M --> D[deduplicatePlaces<br/>contra los 18 curados]
    D --> J[assets/seed/places_osm.json]
    J --> G[generate_seed_sql.dart]
    G --> S[supabase/seed_places_osm.sql<br/>UPSERT idempotente]
    S --> DB[(Supabase)]
    DB -->|RPC places_nearby| APP[App]
    J -.modo local.-> APP
```

| Archivo | Responsabilidad |
|---|---|
| `tool/osm/overpass_client.dart` | Consulta Overpass QL por distrito, dentro del departamento de Cusco para evitar homónimos. Reintenta con espera exponencial (2 s, 4 s, 8 s…) y rota entre 3 servidores públicos |
| `tool/osm/osm_place.dart` | Convierte la respuesta y asigna a cada lugar el distrito del área que lo precede |
| `tool/osm/osm_place_mapper.dart` | Reglas de categoría, etiquetas, precio, franjas, compañía y descripción. Genera un id UUID v5 determinista |
| `tool/osm/place_deduplicator.dart` | Detecta duplicados por nombre normalizado y distancia: 150 m en general, 600 m en sitios extensos y 200 m si un nombre contiene al otro |
| `tool/import_osm_places.dart` | Script principal (`--from-file`, `--save-raw`) |
| `tool/generate_seed_sql.dart` | Ahora acepta `--input`/`--output` y hace UPSERT de los importados |

### Uso

```bash
dart run tool/import_osm_places.dart
dart run tool/generate_seed_sql.dart --input assets/seed/places_osm.json --output supabase/seed_places_osm.sql
```

### Reimportar sin duplicar

- El id de cada lugar es `uuid.v5(url, "https://www.openstreetmap.org/node/123")`, así que el mismo elemento OSM recibe siempre el mismo id.
- El SQL usa `ON CONFLICT (source, source_id) DO UPDATE`.
- Mientras `needs_review = true`, la reimportación actualiza categoría, descripción, precio y etiquetas. Cuando el equipo revisa un lugar y pone `needs_review = false`, esos campos ya no se pisan.

## 4. Base de datos

Migración `supabase/migrations/20261128000001_places_import.sql`:

- ENUM `place_source` (`manual`, `osm`, `foursquare`) y columnas `source`, `source_id`, `district`, `google_place_id`, `needs_review`, `last_synced_at`.
- Índice único parcial `(source, source_id)` y un CHECK que valida el formato `node|way|relation/<id>`.
- RPC **`places_nearby(lat, lon, radius_m, max_results)`**: usa `ST_DWithin` y el índice GIST que ya existía, ordena por distancia y devuelve como máximo 500 lugares (RNF-01). Es `SECURITY INVOKER`, así que respeta las políticas RLS.
- `seed.sql`: subcategorías nuevas `mercado` (Gastronomía) y `artesania` (Turismo y cultura).

## 5. Cambios en la app

| Cambio | Archivo |
|---|---|
| `PlaceSource`, `SearchArea` y `Place.sourceUrl` / `district` / `needsReview` | `lib/features/places/domain/entities/` |
| `getActivePlaces(area:)`: pide solo los lugares de la zona | `place_repository.dart` |
| Supabase usa la RPC `places_nearby`; el modo local filtra con Haversine | `place_remote_data_source.dart` |
| Caché en memoria por celda de ~1 km; sin red, filtra la caché en disco a la zona | `cached_place_repository.dart` |
| El feed y el mapa piden la zona del usuario con su radio de búsqueda | `feed_providers.dart` |
| **Agrupamiento de pines por cuadrícula** que depende del zoom; tocar una burbuja acerca el mapa (backlog #37) | `grid_clusterer.dart`, `map_screen.dart` |
| Detalle: distrito, «Datos: © OpenStreetMap contributors» y **Reportar un error**, que abre el lugar en osm.org | `place_detail_screen.dart` |
| Enlace directo a un lugar fuera de la zona actual (`placeByIdProvider`) | `feed_providers.dart` |

> El paquete `flutter_map_marker_cluster` no es compatible con `latlong2 ^0.10.1`, que usa el proyecto. Por eso se implementó un agrupamiento propio: O(n), determinista y con pruebas.

## 6. Actualización automática

`.github/workflows/import-places.yml` corre el día 1 de cada mes (o a mano con *Run workflow*):

1. Descarga los lugares de Overpass y regenera el JSON y el SQL.
2. Valida los datos con `flutter test test/features/places test/tool`.
3. Abre un PR `chore(seed): actualizar lugares desde OpenStreetMap` para revisarlo.

> Requisito: en *Settings → Actions → General* activar **«Allow GitHub Actions to create and approve pull requests»**. Los PR creados con `GITHUB_TOKEN` no disparan el CI automáticamente; hay que lanzarlo a mano o cerrar y reabrir el PR.

## 7. Pruebas

| Archivo | Qué valida |
|---|---|
| `test/tool/osm_import_test.dart` (41 pruebas) | Parseo de distritos y `center`, cada regla de categoría y etiquetas, precio, descripción, dirección, UUID v5, deduplicación, consulta Overpass, reintentos con `MockClient` y SQL (UPSERT y escape de comillas) |
| `test/features/places/places_import_test.dart` (20 pruebas) | `places_osm.json` (≥ 300 lugares, ids únicos, 8 distritos de la provincia, etiquetas válidas), `SearchArea`, `PlaceSource`, `GridClusterer`, filtro por zona, tope de 500 y caché por zona sin red |

## 8. Pendientes

| Pendiente | Motivo |
|---|---|
| Ejecutar la migración y `seed_places_osm.sql` contra Postgres real | En esta PC no hay Docker ni Postgres; se valida en el job `base-de-datos` del E6 o con `supabase db reset` |
| Revisar a mano precio y descripción de los lugares más vistos (`needs_review`) | Las reglas asignan precio por categoría; OSM casi nunca lo trae |
| Medir el arranque en frío y repetir Precision@K y latencia con 500 candidatos en un celular | RNF-01 a RNF-03. En el emulador el feed tardó unos 13 s en aparecer, pero esa cifra incluye ~2,4 s por cada lectura de pantalla con `uiautomator`. Parsear `places_osm.json` toma 43 ms en la PC. Ahora los lugares se piden después de conocer la ubicación, porque dependen de la zona |
| Captura del PR automático | Se genera la primera vez que corra el workflow en GitHub |
