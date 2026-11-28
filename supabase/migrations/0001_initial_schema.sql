-- Ramas · Esquema inicial para Supabase (PostgreSQL)
-- Ejecutar en Supabase SQL Editor o con `supabase db push`.

create extension if not exists pgcrypto;

-- 1. Cuentas y perfil financiero (1 por usuario)
create table if not exists public.accounts (
  user_id uuid primary key references auth.users(id) on delete cascade,
  pesos numeric(14, 2) not null default 788,
  dolares numeric(14, 2) not null default 871,
  rendimiento numeric(14, 2) not null default 415,
  rate numeric(12, 2) not null default 1280,
  mode text not null default 'demo',
  belotag text,
  income numeric(14, 2) not null default 1200,
  income_every text not null default 'una vez por mes',
  spend numeric(14, 2) not null default 840,
  goal_saved numeric(14, 2) not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- 2. Planes (activo y ramas pasadas)
create table if not exists public.plans (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  kind text not null check (
    kind in (
      'save_pct',
      'save_fixed',
      'yield_idle',
      'convert_on_rate',
      'buy_on_rate',
      'buy_monthly',
      'save_goal'
    )
  ),
  value numeric(14, 2) not null,
  limit_usd numeric(14, 2) not null default 500,
  cushion_ars numeric(14, 2) not null default 200000,
  goal_usd numeric(14, 2) not null default 0,
  status text not null default 'active' check (status in ('active', 'past')),
  paused boolean not null default false,
  since_label text not null default 'hoy',
  until_label text,
  simulation_hash text,
  activated_at timestamptz not null default now(),
  ended_at timestamptz
);

create unique index if not exists plans_one_active_per_user_idx
  on public.plans (user_id)
  where status = 'active';

create index if not exists plans_user_status_idx
  on public.plans (user_id, status, activated_at desc);

-- 3. Propuestas del agente (nada se mueve sin aprobación del usuario)
create table if not exists public.proposals (
  id text primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  plan_id uuid references public.plans(id) on delete set null,
  status text not null default 'pending' check (
    status in ('pending', 'executed', 'rejected', 'expired', 'cancelled')
  ),
  title text not null,
  action text not null,
  done_title text not null,
  rejected_title text not null,
  lines jsonb not null default '[]'::jsonb,
  reason text not null,
  rate numeric(12, 2) not null,
  expires_at timestamptz not null,
  d_pesos numeric(14, 2) not null default 0,
  d_dolares numeric(14, 2) not null default 0,
  d_rend numeric(14, 2) not null default 0,
  idempotency_key text,
  replacement_proposal_id text,
  created_at timestamptz not null default now(),
  decided_at timestamptz
);

create index if not exists proposals_user_status_idx
  on public.proposals (user_id, status, created_at desc);

create unique index if not exists proposals_user_idempotency_idx
  on public.proposals (user_id, idempotency_key)
  where idempotency_key is not null;

-- 4. Historial y auditoría
create table if not exists public.history_items (
  id text primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  day_label text not null,
  time_label text not null,
  title text not null,
  sub text not null,
  amount numeric(14, 2) not null default 0,
  status text not null check (
    status in ('waiting', 'done', 'rejected', 'expired', 'plan')
  ),
  icon text not null check (
    icon in ('guardar', 'rend', 'no', 'espera', 'plan', 'pesos')
  ),
  why text not null,
  kv jsonb not null default '[]'::jsonb,
  tech text not null default 'demo',
  created_at timestamptz not null default now()
);

create index if not exists history_items_user_created_idx
  on public.history_items (user_id, created_at desc);

-- 5. Simulaciones validadas (evita activar un plan sin haberlo simulado)
create table if not exists public.simulations (
  user_id uuid not null references auth.users(id) on delete cascade,
  simulation_hash text not null,
  rule jsonb not null,
  result jsonb not null,
  created_at timestamptz not null default now(),
  primary key (user_id, simulation_hash)
);

-- Trigger para updated_at en accounts
create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists accounts_set_updated_at on public.accounts;
create trigger accounts_set_updated_at
  before update on public.accounts
  for each row execute function public.set_updated_at();

-- Row Level Security (el backend usa service_role; RLS protege acceso directo desde clientes)
alter table public.accounts enable row level security;
alter table public.plans enable row level security;
alter table public.proposals enable row level security;
alter table public.history_items enable row level security;
alter table public.simulations enable row level security;

drop policy if exists "accounts_own" on public.accounts;
create policy "accounts_own" on public.accounts
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "plans_own" on public.plans;
create policy "plans_own" on public.plans
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "proposals_own" on public.proposals;
create policy "proposals_own" on public.proposals
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "history_items_own" on public.history_items;
create policy "history_items_own" on public.history_items
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "simulations_own" on public.simulations;
create policy "simulations_own" on public.simulations
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);
