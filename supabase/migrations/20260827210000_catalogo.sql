-- Eleevate Control — catalogo de modulos, giros y versiones
--
-- Esta es la mitad "Creador" del plano de control. La idea de fondo:
--
--   Deja de existir "el sistema de Lily". Existe nucleo 1.x + una lista de
--   modulos. Lo que hoy se hace clonando 140 migraciones y podando lo que
--   no aplica (`quitar_categorias_del_motor_original`) se vuelve elegir
--   filas de una tabla.
--
-- Va antes que el nucleo porque `clientes.giro` apunta aqui.

-- ---------------------------------------------------------------------------
-- Modulos
-- ---------------------------------------------------------------------------

create table public.modulos (
  id              text primary key
                    check (id ~ '^[a-z][a-z0-9-]{2,31}$'),
  nombre          text not null,
  descripcion     text not null,

  categoria       text not null
                    check (categoria in ('nucleo', 'operacion', 'crecimiento', 'integracion')),

  -- El nucleo no se desactiva. Sin esto, un clic en el tablero podria dejar
  -- a un local sin poder cobrar.
  obligatorio     boolean not null default false,

  requiere        text[] not null default '{}',
  incompatible_con text[] not null default '{}',

  -- Que tablas crea. Sirve para dos cosas: saber que se instala antes de
  -- instalarlo, y detectar deriva (una tabla que existe en un cliente que
  -- no tiene el modulo activo es una senal de que alguien parcho a mano).
  tablas          text[] not null default '{}',

  version_actual  text not null default '0.1.0',
  estado          text not null default 'beta'
                    check (estado in ('beta', 'estable', 'archivado')),

  precio_mensual  numeric(10,2),

  -- Ruta de las migraciones del modulo en el repo del producto.
  ruta            text,

  creado_en       timestamptz not null default now()
);

comment on table public.modulos is
  'Catalogo de lo que se puede vender. Un modulo es codigo + migraciones + precio, no una carpeta que alguien copio.';
comment on column public.modulos.tablas is
  'Tablas que crea el modulo. Se compara contra el proyecto real del cliente para detectar deriva.';

-- ---------------------------------------------------------------------------
-- Giros
--
-- Un giro es un preset: que modulos y que semillas. NO es un fork. Vender a
-- una panaderia deja de ser "clonar la jugueria y quitarle los scoops".
-- ---------------------------------------------------------------------------

create table public.giros (
  clave       text primary key
                check (clave ~ '^[a-z][a-z0-9-]{2,31}$'),
  nombre      text not null,
  descripcion text,
  modulos     text[] not null default '{}',

  -- Categorias, estaciones de cocina y parametros con los que arranca el
  -- cliente. Lo que hoy son migraciones como `categorias_de_panaderia`.
  semillas    jsonb not null default '{}'::jsonb,

  creado_en   timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- Versiones publicadas
-- ---------------------------------------------------------------------------

create table public.versiones (
  id          uuid primary key default gen_random_uuid(),

  -- 'nucleo' o el id de un modulo.
  componente  text not null,
  version     text not null,
  canal       text not null default 'beta' check (canal in ('beta', 'estable')),
  notas       text,
  publicada_en timestamptz not null default now(),
  unique (componente, version)
);

create index idx_versiones_componente on public.versiones (componente, publicada_en desc);

-- ---------------------------------------------------------------------------
-- RLS
-- ---------------------------------------------------------------------------

alter table public.modulos   enable row level security;
alter table public.giros     enable row level security;
alter table public.versiones enable row level security;

create policy "operadores leen el catalogo"
  on public.modulos for select to authenticated using (public.fn_es_operador());
create policy "operadores editan el catalogo"
  on public.modulos for all to authenticated
  using (public.fn_es_operador()) with check (public.fn_es_operador());

create policy "operadores leen giros"
  on public.giros for select to authenticated using (public.fn_es_operador());
create policy "operadores editan giros"
  on public.giros for all to authenticated
  using (public.fn_es_operador()) with check (public.fn_es_operador());

create policy "operadores leen versiones"
  on public.versiones for select to authenticated using (public.fn_es_operador());
create policy "operadores publican versiones"
  on public.versiones for all to authenticated
  using (public.fn_es_operador()) with check (public.fn_es_operador());
