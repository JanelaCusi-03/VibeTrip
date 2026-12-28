-- Extensiones requeridas: vectores (pgvector) y geografia (PostGIS).
-- Se instalan en el esquema `extensions` (recomendacion de Supabase): asi sus
-- cientos de funciones no se mezclan con las tablas del proyecto en `public`
-- ni las expone la API REST. Las funciones del proyecto fijan
-- search_path = public, extensions.
CREATE SCHEMA IF NOT EXISTS extensions;
CREATE EXTENSION IF NOT EXISTS vector  WITH SCHEMA extensions;
CREATE EXTENSION IF NOT EXISTS postgis WITH SCHEMA extensions;
