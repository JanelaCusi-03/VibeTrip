-- El catalogo de lugares es informacion publica (OpenStreetMap + seed del
-- equipo). Con el modo invitado del E7, quien no inicia sesion usa el rol
-- `anon`: sin estas politicas veria el feed vacio. Los datos personales
-- (users, vectores, interacciones, favoritos) siguen protegidos por RLS.
CREATE POLICY places_anon_read     ON places     FOR SELECT TO anon USING (is_active);
CREATE POLICY categories_anon_read ON categories FOR SELECT TO anon USING (TRUE);
CREATE POLICY tags_anon_read       ON tags       FOR SELECT TO anon USING (TRUE);
CREATE POLICY place_tags_anon_read ON place_tags FOR SELECT TO anon USING (TRUE);

GRANT EXECUTE ON FUNCTION places_nearby(DOUBLE PRECISION, DOUBLE PRECISION, INTEGER, INTEGER)
  TO anon;
