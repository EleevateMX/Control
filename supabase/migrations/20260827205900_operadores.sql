-- Eleevate Control — quien puede mirar
--
-- Va primero porque todas las politicas de RLS del resto del esquema
-- preguntan por estas dos funciones, y Postgres resuelve la expresion de una
-- politica al crearla: si la funcion no existe todavia, el `create policy`
-- falla.

create table public.operadores (
  id        uuid primary key references auth.users (id) on delete cascade,
  correo    text not null unique,
  nombre    text not null,
  rol       text not null default 'operador'
              check (rol in ('dueno', 'operador', 'lectura')),
  activo    boolean not null default true,
  creado_en timestamptz not null default now()
);

comment on table public.operadores is
  'Padron de gente de Eleevate con acceso al tablero. Sin fila aqui, un usuario autenticado no ve nada.';

-- STABLE para que el planner la evalue una vez por consulta y no una vez por
-- fila. SECURITY DEFINER porque la propia tabla tiene RLS y la politica de
-- operadores se llamaria a si misma.
create or replace function public.fn_es_operador()
returns boolean
language sql
stable
security definer
set search_path = public, pg_catalog
as $$
  select exists (
    select 1 from public.operadores
    where id = auth.uid() and activo
  );
$$;

create or replace function public.fn_es_dueno()
returns boolean
language sql
stable
security definer
set search_path = public, pg_catalog
as $$
  select exists (
    select 1 from public.operadores
    where id = auth.uid() and activo and rol = 'dueno'
  );
$$;

alter table public.operadores enable row level security;

create policy "operadores se ven entre ellos"
  on public.operadores for select to authenticated
  using (public.fn_es_operador());

create policy "solo el dueno toca el padron"
  on public.operadores for all to authenticated
  using (public.fn_es_dueno()) with check (public.fn_es_dueno());

-- La primera fila del padron no la puede insertar nadie con RLS puesto (no
-- hay operador todavia para que fn_es_operador() diga true). Se siembra con
-- service_role desde el script de alta: scripts/alta-operador.mjs
