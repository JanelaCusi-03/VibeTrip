-- Entregable 7: al crearse una cuenta en auth.users (primer inicio de sesión
-- con Google) se crea su perfil en public.users con el nombre de Google.
-- SECURITY DEFINER: el trigger corre como el dueño de la función porque el
-- rol de Auth no tiene permisos sobre public.users.
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
BEGIN
  INSERT INTO public.users (id, display_name)
  VALUES (
    NEW.id,
    COALESCE(
      NULLIF(LEFT(TRIM(NEW.raw_user_meta_data ->> 'full_name'), 60), ''),
      NULLIF(LEFT(SPLIT_PART(NEW.email, '@', 1), 60), ''),
      'Viajero'
    )
  )
  ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END;
$$;

-- Nadie debe llamarla directamente por la API.
REVOKE EXECUTE ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();
