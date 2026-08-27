-- Eleevate Control — que tiene cada cliente, y que deberia tener
--
-- Aqui vive el "estado deseado": Control declara que nucleo y que modulos le
-- tocan a cada cliente, y cada instalacion se encarga de parecerse a eso.
-- Es el modelo de reconciliacion: el tablero no ejecuta migraciones por SSH,
-- publica una intencion y la instalacion la aplica.
--
-- Consecuencia practica: activar un modulo desde el tablero no puede romper
-- nada en el instante. Escribe una fila; el cliente la recoge en su siguiente
-- consulta y reporta si pudo.

-- ---------------------------------------------------------------------------
-- Modulos activos por cliente
-- ---------------------------------------------------------------------------

create table public.cliente_modulos (
  cliente_id    uuid not null references public.clientes (id) on delete cascade,
  modulo_id     text not null references public.modulos (id),

  activo        boolean not null default true,

  -- Version que Control QUIERE que tenga. La que realmente corre llega por
  -- latido y se compara contra esta.
  version       text,

  -- Ajustes del modulo para este cliente (puntos por peso, compras para
  -- premio, cada cuanto imprime). Configuracion, no codigo.
  ajustes       jsonb not null default '{}'::jsonb,

  activado_en   timestamptz not null default now(),
  activado_por  uuid references public.operadores (id),
  desactivado_en timestamptz,
  notas         text,

  primary key (cliente_id, modulo_id)
);

comment on table public.cliente_modulos is
  'El estado deseado por cliente. Lo que realmente corre llega por latido (dispositivos.modulos) y se contrasta.';

create index idx_cliente_modulos_activos
  on public.cliente_modulos (cliente_id) where activo;

-- Un modulo no se activa sin sus dependencias, y no convive con algo con lo
-- que es incompatible. Esto se valida aqui y no en el tablero: la regla tiene
-- que valer tambien para un script o una llamada directa a la API.
-- Ojo con `x = any ((select arreglo from ...))`: Postgres lee la subconsulta
-- como un CONJUNTO de arreglos, no como un arreglo de textos, y compara
-- text = text[]. Por eso el arreglo se trae a una variable.
create or replace function public.fn_validar_modulo_cliente()
returns trigger
language plpgsql
set search_path = public, pg_catalog
as $$
declare
  v_requiere  text[];
  v_incompat  text[];
  v_faltantes text[];
  v_choques   text[];
begin
  if not new.activo then
    return new;
  end if;

  select requiere, incompatible_con
    into v_requiere, v_incompat
  from public.modulos where id = new.modulo_id;

  select array_agg(dep)
    into v_faltantes
  from unnest(coalesce(v_requiere, '{}')) as dep
  where not exists (
    select 1 from public.cliente_modulos cm
    where cm.cliente_id = new.cliente_id and cm.modulo_id = dep and cm.activo
  );

  if v_faltantes is not null then
    raise exception 'El modulo % necesita antes: %', new.modulo_id, array_to_string(v_faltantes, ', ')
      using errcode = 'check_violation';
  end if;

  select array_agg(cm.modulo_id)
    into v_choques
  from public.cliente_modulos cm
  join public.modulos m2 on m2.id = cm.modulo_id
  where cm.cliente_id = new.cliente_id
    and cm.activo
    and cm.modulo_id <> new.modulo_id
    and (cm.modulo_id = any (coalesce(v_incompat, '{}'))
         or new.modulo_id = any (coalesce(m2.incompatible_con, '{}')));

  if v_choques is not null then
    raise exception 'El modulo % no convive con: %', new.modulo_id, array_to_string(v_choques, ', ')
      using errcode = 'check_violation';
  end if;

  return new;
end;
$$;

create trigger tg_validar_modulo_cliente
  before insert or update on public.cliente_modulos
  for each row execute function public.fn_validar_modulo_cliente();

-- Apagar un modulo del que cuelga otro deja al de arriba sin piso. Se avisa
-- en vez de dejarlo pasar en silencio.
create or replace function public.fn_proteger_dependencias()
returns trigger
language plpgsql
set search_path = public, pg_catalog
as $$
declare
  v_dependientes text[];
begin
  if new.activo or not old.activo then
    return new;
  end if;

  select array_agg(cm.modulo_id)
    into v_dependientes
  from public.cliente_modulos cm
  join public.modulos m on m.id = cm.modulo_id
  where cm.cliente_id = new.cliente_id
    and cm.activo
    and new.modulo_id = any (m.requiere);

  if v_dependientes is not null then
    raise exception 'No se puede apagar % porque de el cuelgan: %',
      new.modulo_id, array_to_string(v_dependientes, ', ')
      using errcode = 'check_violation';
  end if;

  return new;
end;
$$;

create trigger tg_proteger_dependencias
  before update on public.cliente_modulos
  for each row execute function public.fn_proteger_dependencias();

-- ---------------------------------------------------------------------------
-- Despliegues
--
-- Toda subida de version queda escrita antes de pasar, no despues. Si algo
-- sale mal a media noche, la pregunta "que le cambiamos hoy a este cliente"
-- tiene respuesta.
-- ---------------------------------------------------------------------------

create table public.despliegues (
  id              uuid primary key default gen_random_uuid(),
  cliente_id      uuid not null references public.clientes (id) on delete cascade,

  componente      text not null,            -- 'nucleo' o el id del modulo
  version_antes   text,
  version_despues text not null,

  estado          text not null default 'pendiente'
                    check (estado in ('pendiente', 'aplicando', 'aplicado', 'fallido', 'revertido')),

  solicitado_en   timestamptz not null default now(),
  solicitado_por  uuid references public.operadores (id),
  aplicado_en     timestamptz,
  resultado       jsonb,
  error           text
);

create index idx_despliegues_cliente on public.despliegues (cliente_id, solicitado_en desc);
create index idx_despliegues_pendientes on public.despliegues (cliente_id) where estado = 'pendiente';

-- ---------------------------------------------------------------------------
-- Bitacora
--
-- Cada cambio hecho desde el tablero. Quien, que, cuando, y como estaba antes.
-- ---------------------------------------------------------------------------

create table public.bitacora (
  id          bigint generated always as identity primary key,
  en          timestamptz not null default now(),
  -- ON DELETE SET NULL a proposito: si un operador se va, su historial no
  -- puede retenerlo para siempre, y borrar la bitacora para poder borrarlo a
  -- el es justo lo que una bitacora no debe permitir. El correo queda
  -- congelado en actor_texto, asi que el hecho sobrevive al enlace.
  actor       uuid references public.operadores (id) on delete set null,
  actor_texto text,
  accion      text not null,
  objeto_tipo text not null,
  objeto_id   text,
  antes       jsonb,
  despues     jsonb
);

create index idx_bitacora_en on public.bitacora (en desc);
create index idx_bitacora_objeto on public.bitacora (objeto_tipo, objeto_id, en desc);

-- plpgsql resuelve TODAS las referencias a campos de NEW/OLD antes de evaluar
-- el CASE, asi que `new.cliente_id` revienta al disparar sobre `clientes`,
-- que no tiene esa columna. Se arma el identificador desde el jsonb de la
-- fila, que no tiene ese problema.
-- plpgsql resuelve TODAS las referencias a campos de NEW/OLD antes de evaluar
-- un CASE, asi que `new.cliente_id` revienta al disparar sobre `clientes`,
-- que no tiene esa columna. Se arma el identificador desde el jsonb de la
-- fila, que no tiene ese problema.
create or replace function public.fn_anotar_bitacora()
returns trigger
language plpgsql
security definer
set search_path = public, pg_catalog
as $$
declare
  v_antes   jsonb := case when tg_op = 'INSERT' then null else to_jsonb(old) end;
  v_despues jsonb := case when tg_op = 'DELETE' then null else to_jsonb(new) end;
  v_fila    jsonb := coalesce(v_despues, v_antes);
  v_objeto  text;
  v_correo  text;
begin
  if tg_table_name = 'cliente_modulos' then
    v_objeto := (v_fila ->> 'cliente_id') || ':' || (v_fila ->> 'modulo_id');
  else
    v_objeto := v_fila ->> 'id';
  end if;

  -- El correo se congela aqui: si manana se da de baja al operador, la fila
  -- sigue diciendo quien movio esto.
  select correo into v_correo from public.operadores where id = auth.uid();

  insert into public.bitacora
    (actor, actor_texto, accion, objeto_tipo, objeto_id, antes, despues)
  values
    (auth.uid(), coalesce(v_correo, 'sistema'), lower(tg_op), tg_table_name,
     v_objeto, v_antes, v_despues);

  return coalesce(new, old);
end;
$$;

create trigger tg_bitacora_clientes
  after insert or update or delete on public.clientes
  for each row execute function public.fn_anotar_bitacora();

create trigger tg_bitacora_cliente_modulos
  after insert or update or delete on public.cliente_modulos
  for each row execute function public.fn_anotar_bitacora();

-- ---------------------------------------------------------------------------
-- RLS
-- ---------------------------------------------------------------------------

alter table public.cliente_modulos enable row level security;
alter table public.despliegues     enable row level security;
alter table public.bitacora        enable row level security;

create policy "operadores leen modulos por cliente"
  on public.cliente_modulos for select to authenticated using (public.fn_es_operador());
create policy "operadores activan modulos"
  on public.cliente_modulos for all to authenticated
  using (public.fn_es_operador()) with check (public.fn_es_operador());

create policy "operadores leen despliegues"
  on public.despliegues for select to authenticated using (public.fn_es_operador());
create policy "operadores piden despliegues"
  on public.despliegues for all to authenticated
  using (public.fn_es_operador()) with check (public.fn_es_operador());

-- La bitacora se lee, no se edita. Ni siquiera el dueno: una bitacora que se
-- puede corregir no sirve para lo unico que sirve una bitacora.
create policy "operadores leen la bitacora"
  on public.bitacora for select to authenticated using (public.fn_es_operador());
