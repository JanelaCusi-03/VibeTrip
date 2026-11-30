-- Fija el search_path de las funciones del proyecto (E6).
-- Sin esto, el resultado de una funcion depende del search_path de quien la
-- llama (advertencia "function_search_path_mutable" del Security Advisor de
-- Supabase) y los tipos de las extensiones (VECTOR, GEOGRAPHY) podrian no
-- resolverse al estar en el esquema `extensions`.
ALTER FUNCTION refresh_place_vector(UUID)       SET search_path = public, extensions;
ALTER FUNCTION trg_place_tags_refresh_vector()  SET search_path = public, extensions;
ALTER FUNCTION set_updated_at()                 SET search_path = public, extensions;
