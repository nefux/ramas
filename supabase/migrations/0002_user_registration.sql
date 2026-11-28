-- Ramas · Registro de usuarios (username único + cuenta limpia en $0)
-- Ejecutar en Supabase SQL Editor o con `supabase db push`.

-- 1. Columna username y restricciones en public.accounts
alter table public.accounts
  add column if not exists username text;

alter table public.accounts
  drop constraint if exists accounts_username_format_chk;

alter table public.accounts
  add constraint accounts_username_format_chk
  check (username is null or username ~ '^[a-z0-9_]{3,20}$');

create unique index if not exists accounts_username_lower_uidx
  on public.accounts (lower(username))
  where username is not null;

-- 2. Trigger atómico al registrar un usuario en auth.users
--    - Usuarios anónimos ("Probar sin cuenta"): no crean fila aquí; el backend
--      los inicializa con ensure_seeded() en modo 'demo'.
--    - Usuarios registrados (email + password + raw_user_meta_data.username):
--      crean su fila limpia en $0 con mode = 'live'. Si el username falta, tiene
--      formato inválido o ya existe, el trigger falla y revierte el alta en auth.users.
create or replace function public.handle_new_registered_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  normalized_username text;
begin
  if coalesce(new.is_anonymous, false) then
    return new;
  end if;

  normalized_username := lower(trim(coalesce(new.raw_user_meta_data ->> 'username', '')));

  if normalized_username = '' then
    raise exception 'username_required: El username es obligatorio.'
      using errcode = '22023';
  end if;

  if normalized_username !~ '^[a-z0-9_]{3,20}$' then
    raise exception 'invalid_username: El username debe tener entre 3 y 20 caracteres (minúsculas, números o guion bajo).'
      using errcode = '22023';
  end if;

  insert into public.accounts (
    user_id,
    username,
    pesos,
    dolares,
    rendimiento,
    rate,
    mode,
    belotag,
    income,
    income_every,
    spend,
    goal_saved
  ) values (
    new.id,
    normalized_username,
    0,
    0,
    0,
    1280,
    'live',
    null,
    0,
    'una vez por mes',
    0,
    0
  );

  return new;
end;
$$;

drop trigger if exists on_auth_user_created_register on auth.users;
create trigger on_auth_user_created_register
  after insert on auth.users
  for each row execute function public.handle_new_registered_user();
