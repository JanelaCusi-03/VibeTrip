-- Entregable 8: carga masiva de lugares desde OpenStreetMap.
-- Agrega el origen de cada lugar (para reimportar sin duplicar), el distrito
-- y una consulta por radio para no descargar el catálogo completo.

-- ---------- origen de los datos
CREATE TYPE place_source AS ENUM ('manual', 'osm', 'foursquare');

ALTER TABLE places
  ADD COLUMN source          place_source NOT NULL DEFAULT 'manual',
  ADD COLUMN source_id       TEXT,
  ADD COLUMN district        TEXT CHECK (char_length(district) <= 60),
  ADD COLUMN google_place_id TEXT,             -- único dato de Google que se puede guardar
  ADD COLUMN needs_review    BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN last_synced_at  TIMESTAMPTZ,
  ADD CONSTRAINT ck_places_osm_source_id
    CHECK (source <> 'osm' OR source_id ~ '^(node|way|relation)/[0-9]+$');

COMMENT ON COLUMN places.source_id IS
  'Id del elemento en la fuente; para OSM, "node/123" (https://www.openstreetmap.org/node/123).';
COMMENT ON COLUMN places.needs_review IS
  'TRUE mientras precio, descripción y pesos sean los asignados por reglas; '
  'al revisarlo a mano pasa a FALSE y la reimportación ya no los pisa.';

CREATE UNIQUE INDEX uq_places_source ON places (source, source_id)
  WHERE source_id IS NOT NULL;
CREATE INDEX idx_places_district ON places (district) WHERE is_active;

-- ---------- consulta por radio (RNF-01: máximo 500 candidatos)
CREATE OR REPLACE FUNCTION places_nearby(
  lat         DOUBLE PRECISION,
  lon         DOUBLE PRECISION,
  radius_m    INTEGER DEFAULT 3000,
  max_results INTEGER DEFAULT 500
) RETURNS SETOF places
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = public, extensions AS $$
  SELECT p.*
  FROM places p
  WHERE p.is_active
    AND ST_DWithin(
      p.location,
      ST_SetSRID(ST_MakePoint(lon, lat), 4326)::geography,
      LEAST(GREATEST(radius_m, 100), 50000)
    )
  ORDER BY p.location <-> ST_SetSRID(ST_MakePoint(lon, lat), 4326)::geography
  LIMIT LEAST(GREATEST(max_results, 1), 500);
$$;

COMMENT ON FUNCTION places_nearby IS
  'Lugares activos dentro de radius_m metros, del más cercano al más lejano. '
  'SECURITY INVOKER: respeta las políticas RLS de places.';

GRANT EXECUTE ON FUNCTION places_nearby(DOUBLE PRECISION, DOUBLE PRECISION, INTEGER, INTEGER)
  TO authenticated;
