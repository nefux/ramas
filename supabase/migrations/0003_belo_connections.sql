-- Ramas · Conexiones OAuth2 con belo MCP por usuario (tokens + estado PKCE web)
-- 0003: va después de 0002_user_registration (antes ambas eran 0002 y chocaban).
-- access_token/refresh_token se guardan cifrados por el backend (prefijo enc:v1:,
-- ver api/_ramas/secrets_box.py); nunca en texto plano.
-- Ejecutar en Supabase SQL Editor si se quiere persistir la autorización belo por usuario en producción.

create table if not exists public.belo_connections (
  user_id uuid primary key references auth.users(id) on delete cascade,
  access_token text,
  refresh_token text,
  client_id text,
  token_endpoint text not null default 'https://bifrost.belo.app/oauth/token',
  belotag text,
  last_synced_tx_id text,
  updated_at timestamptz not null default now()
);

drop trigger if exists belo_connections_set_updated_at on public.belo_connections;
create trigger belo_connections_set_updated_at
  before update on public.belo_connections
  for each row execute function public.set_updated_at();

alter table public.belo_connections enable row level security;

create table if not exists public.belo_oauth_states (
  state text primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  code_verifier text not null,
  client_id text not null,
  token_endpoint text not null,
  redirect_uri text not null,
  expires_at timestamptz not null,
  created_at timestamptz not null default now()
);

alter table public.belo_oauth_states enable row level security;
