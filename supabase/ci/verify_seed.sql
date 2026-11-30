-- Verificación del esquema y los seeds (job "base-de-datos" del CI, E6).
-- Cada bloque lanza una excepción si algo no cumple; con ON_ERROR_STOP=1
-- psql termina con código distinto de 0 y el job falla.

SET search_path = public, extensions;

DO $$
DECLARE
  total_places    INTEGER;
  osm_places      INTEGER;
  zero_vectors    INTEGER;
  nearby_count    INTEGER;
  farthest_meters DOUBLE PRECISION;
  district_count  INTEGER;
BEGIN
  -- 1. Catálogo: 48 etiquetas y categorías nuevas del E8
  IF (SELECT count(*) FROM tags) <> 48 THEN
    RAISE EXCEPTION 'Se esperaban 48 etiquetas, hay %', (SELECT count(*) FROM tags);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM categories WHERE slug = 'mercado')
     OR NOT EXISTS (SELECT 1 FROM categories WHERE slug = 'artesania') THEN
    RAISE EXCEPTION 'Faltan las categorías mercado o artesania';
  END IF;

  -- 2. Lugares curados + importados de OpenStreetMap
  SELECT count(*) INTO total_places FROM places;
  SELECT count(*) INTO osm_places FROM places WHERE source = 'osm';
  IF osm_places < 300 THEN
    RAISE EXCEPTION 'Se esperaban al menos 300 lugares de OSM, hay %', osm_places;
  END IF;
  IF total_places - osm_places < 18 THEN
    RAISE EXCEPTION 'Faltan lugares curados: % de 18', total_places - osm_places;
  END IF;

  -- 3. El trigger de place_tags calculó embedding y tag_weights
  SELECT count(*) INTO zero_vectors
  FROM places WHERE embedding IS NULL OR tag_weights = '{}'::jsonb;
  IF zero_vectors > 0 THEN
    RAISE EXCEPTION '% lugares sin vector de etiquetas', zero_vectors;
  END IF;

  -- 4. Distritos de la provincia de Cusco
  SELECT count(DISTINCT district) INTO district_count
  FROM places
  WHERE district IN ('Cusco', 'Wanchaq', 'San Sebastián', 'San Jerónimo',
                     'Santiago', 'Saylla', 'Poroy', 'Ccorca');
  IF district_count < 8 THEN
    RAISE EXCEPTION 'Solo % de los 8 distritos de la provincia', district_count;
  END IF;

  -- 5. RPC places_nearby: radio, orden y tope de 500 (RNF-01)
  SELECT count(*), max(ST_Distance(
           location, ST_SetSRID(ST_MakePoint(-71.9788, -13.5167), 4326)::geography))
    INTO nearby_count, farthest_meters
  FROM places_nearby(-13.5167, -71.9788, 1000, 500);
  IF nearby_count = 0 THEN
    RAISE EXCEPTION 'places_nearby no devolvió lugares en la Plaza de Armas';
  END IF;
  IF farthest_meters > 1000 THEN
    RAISE EXCEPTION 'places_nearby devolvió un lugar a % m (radio 1000)', farthest_meters;
  END IF;
  IF (SELECT count(*) FROM places_nearby(-13.5167, -71.9788, 50000, 5000)) > 500 THEN
    RAISE EXCEPTION 'places_nearby no respeta el tope de 500';
  END IF;

  RAISE NOTICE 'OK: % lugares (% de OSM), % en 1 km de la Plaza de Armas',
    total_places, osm_places, nearby_count;
END $$;

-- 6. El seed de OSM es idempotente: aplicarlo de nuevo no duplica.
\set QUIET on
CREATE TEMP TABLE conteo_antes AS SELECT count(*) AS n FROM places;
\i supabase/seed_places_osm.sql
\set QUIET off
DO $$
BEGIN
  IF (SELECT count(*) FROM places) <> (SELECT n FROM conteo_antes) THEN
    RAISE EXCEPTION 'Reaplicar seed_places_osm.sql cambió el número de lugares';
  END IF;
  RAISE NOTICE 'OK: reaplicar seed_places_osm.sql no duplica lugares';
END $$;

-- 7. E7: crear una cuenta en auth.users crea su fila en public.users.
DO $$
DECLARE
  new_account UUID := gen_random_uuid();
  created_name TEXT;
BEGIN
  INSERT INTO auth.users (id, email, raw_user_meta_data, aud, role)
  VALUES (new_account, 'viajera@example.com',
          '{"full_name": "Viajera de Prueba"}'::jsonb,
          'authenticated', 'authenticated');
  SELECT display_name INTO created_name FROM public.users WHERE id = new_account;
  IF created_name IS DISTINCT FROM 'Viajera de Prueba' THEN
    RAISE EXCEPTION 'handle_new_user no creó el perfil (display_name = %)', created_name;
  END IF;
  DELETE FROM auth.users WHERE id = new_account;
  IF EXISTS (SELECT 1 FROM public.users WHERE id = new_account) THEN
    RAISE EXCEPTION 'Borrar la cuenta no borró su perfil (ON DELETE CASCADE)';
  END IF;
  RAISE NOTICE 'OK: handle_new_user crea el perfil y el borrado es en cascada';
END $$;

-- 8. E9: la señal "calendar_add" existe en el ENUM de interacciones.
DO $$
BEGIN
  IF NOT 'calendar_add' = ANY (enum_range(NULL::interaction_type)::TEXT[]) THEN
    RAISE EXCEPTION 'Falta calendar_add en interaction_type';
  END IF;
  RAISE NOTICE 'OK: interaction_type incluye calendar_add';
END $$;

-- 9. Invitados (rol anon): leen el catalogo, pero no datos personales.
SET ROLE anon;
DO $$
BEGIN
  IF (SELECT count(*) FROM places_nearby(-13.5167, -71.9788, 1000, 50)) = 0 THEN
    RAISE EXCEPTION 'Un invitado (anon) no puede leer lugares';
  END IF;
  IF (SELECT count(*) FROM users) > 0 THEN
    RAISE EXCEPTION 'Un invitado (anon) puede leer perfiles de usuarios';
  END IF;
  RAISE NOTICE 'OK: el invitado lee el catalogo y no ve perfiles';
END $$;
RESET ROLE;
