-- Eleevate Control — nucleo del plano de control
--
-- Este esquema NO guarda ventas de nadie. Guarda quien tiene que sistema,
-- en que version, y si esta vivo. Los datos de cada negocio siguen viviendo
-- en el proyecto Supabase de ese negocio.
--
-- Tres tablas:
--   clientes      -> un negocio al que le vendimos un POS
--   sucursales    -> sus locales
--   dispositivos  -> cada cosa que late: caja, kiosko, pantalla, agente
--
-- Los dispositivos NO se dan de alta a mano: se registran solos la primera
-- vez que mandan un latido con el token del cliente. Dar de alta una caja
-- nueva no puede depender de que alguien en Eleevate capture una fila.

-- ---------------------------------------------------------------------------
-- Clientes
-- ---------------------------------------------------------------------------

create table public.clientes (
  id              uuid primary key default gen_random_uuid(),

  -- Clave corta y estable. Es la que viaja en los latidos y en las URLs del
  -- tablero, asi que se elige una vez y no se cambia.
  clave           text not null unique
                    check (clave ~ '^[a-z][a-z0-9-]{2,31}$'),
  nombre          text not null,
  giro            text not null references public.giros (clave),
  ciudad          text,

  -- Referencia del proyecto Supabase del cliente (ej. 'zyjtnaystsporbuzcmqk').
  -- Solo para poder abrirlo de un clic desde el tablero; Control nunca guarda
  -- su service_role.
  proyecto_ref    text,
  repositorio     text,
  dominio         text,

  -- Canal de actualizaciones. Se empuja a 'beta' en un cliente dispuesto,
  -- se miran 48 h de latidos verdes, y hasta entonces se promueve.
  canal           text not null default 'estable'
                    check (canal in ('estable', 'beta')),

  estado          text not null default 'implementacion'
                    check (estado in ('prospecto', 'implementacion', 'activo', 'pausado', 'baja')),

  -- Credencial de escritura del latido. Vive en el .env de las apps del
  -- cliente. Solo sirve para POST /latido: no lee nada.
  token_latido    uuid not null unique default gen_random_uuid(),

  -- Horario de operacion, para no gritar que "no hay ventas" un lunes a las
  -- 6 de la manana con el local cerrado. Formato:
  --   {"lun": ["09:00","21:00"], "dom": null}
  -- null en un dia = cerrado. Si la columna entera es null, se asume abierto
  -- siempre (mas ruido, pero nunca un silencio falso).
  horario         jsonb,
  zona_horaria    text not null default 'America/Merida',

  contacto_nombre text,
  contacto_tel    text,
  contacto_correo text,

  plan            text,
  precio_mensual  numeric(10,2),

  alta_en         timestamptz not null default now(),
  baja_en         timestamptz,
  notas           text,

  creado_en       timestamptz not null default now(),
  actualizado_en  timestamptz not null default now()
);

comment on column public.clientes.token_latido is
  'Credencial de escritura del latido. Va en el .env del cliente. Rotarla con fn_rotar_token_latido().';
comment on column public.clientes.horario is
  'Horario por dia ({"lun":["09:00","21:00"]}). null en un dia = cerrado. Evita alertas de "sin ventas" con el local cerrado.';

create index idx_clientes_estado on public.clientes (estado) where estado <> 'baja';

-- ---------------------------------------------------------------------------
-- Sucursales
-- ---------------------------------------------------------------------------

create table public.sucursales (
  id          uuid primary key default gen_random_uuid(),
  cliente_id  uuid not null references public.clientes (id) on delete cascade,
  clave       text not null,
  nombre      text not null,
  direccion   text,
  activa      boolean not null default true,
  creada_en   timestamptz not null default now(),
  unique (cliente_id, clave)
);

-- ---------------------------------------------------------------------------
-- Dispositivos
-- ---------------------------------------------------------------------------

create table public.dispositivos (
  id            uuid primary key default gen_random_uuid(),
  cliente_id    uuid not null references public.clientes (id) on delete cascade,
  sucursal_id   uuid references public.sucursales (id) on delete set null,

  -- La manda el propio dispositivo en el latido. Estable entre reinicios.
  clave         text not null,
  tipo          text not null
                  check (tipo in ('caja', 'kiosko', 'cocina', 'pantalla',
                                  'agente-impresion', 'admin', 'backend', 'otro')),
  nombre        text,

  -- Cada cuanto se espera su latido. Se da por perdido a los 3 intervalos.
  intervalo_seg integer not null default 60 check (intervalo_seg between 15 and 3600),

  -- Estado actual, pisado en cada latido. Esto es lo que lee el tablero:
  -- la tabla de latidos es historia, esta es el ahora.
  visto_en      timestamptz,
  version_app   text,
  version_nucleo text,
  modulos       text[] not null default '{}',
  salud         jsonb,
  metricas      jsonb,

  activo        boolean not null default true,
  -- Un dispositivo dado de baja deja de generar alertas sin borrar su historia.
  -- La caja que se cambio en marzo no puede seguir en rojo para siempre.
  retirado_en   timestamptz,

  registrado_en timestamptz not null default now(),
  unique (cliente_id, clave)
);

comment on table public.dispositivos is
  'Se registran solos con el primer latido. La fila guarda el estado ACTUAL; la historia esta en latidos.';

create index idx_dispositivos_cliente on public.dispositivos (cliente_id) where retirado_en is null;
create index idx_dispositivos_visto on public.dispositivos (visto_en desc);

-- ---------------------------------------------------------------------------
-- actualizado_en automatico
-- ---------------------------------------------------------------------------

create or replace function public.fn_marcar_actualizado()
returns trigger
language plpgsql
set search_path = public, pg_catalog
as $$
begin
  new.actualizado_en := now();
  return new;
end;
$$;

create trigger tg_clientes_actualizado
  before update on public.clientes
  for each row execute function public.fn_marcar_actualizado();

-- ---------------------------------------------------------------------------
-- RLS
--
-- Todo cerrado por defecto. anon no ve nada (el latido entra por edge
-- function con service_role, no por PostgREST). authenticated solo ve si
-- esta en el padron de operadores.
-- ---------------------------------------------------------------------------

alter table public.clientes     enable row level security;
alter table public.sucursales   enable row level security;
alter table public.dispositivos enable row level security;

create policy "operadores leen clientes"
  on public.clientes for select to authenticated
  using (public.fn_es_operador());

create policy "operadores escriben clientes"
  on public.clientes for all to authenticated
  using (public.fn_es_operador()) with check (public.fn_es_operador());

create policy "operadores leen sucursales"
  on public.sucursales for select to authenticated
  using (public.fn_es_operador());

create policy "operadores escriben sucursales"
  on public.sucursales for all to authenticated
  using (public.fn_es_operador()) with check (public.fn_es_operador());

create policy "operadores leen dispositivos"
  on public.dispositivos for select to authenticated
  using (public.fn_es_operador());

create policy "operadores escriben dispositivos"
  on public.dispositivos for all to authenticated
  using (public.fn_es_operador()) with check (public.fn_es_operador());
