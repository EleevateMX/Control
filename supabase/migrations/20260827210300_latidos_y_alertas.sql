-- Eleevate Control — latidos y alertas
--
-- El latido es push: cada instalacion le reporta a Control. Control no anda
-- consultando 40 bases. Asi no hay que guardar el service_role de nadie, y
-- funciona detras de cualquier NAT domestico, que es donde vive una caja.
--
-- Regla heredada de la operacion de Shakeaholic, y no es negociable:
--
--   Un indicador que no puede volver a verde deja de leerse.
--
-- Por eso toda alerta de aqui se cierra sola cuando su causa desaparece, y
-- ninguna cuenta historia vieja e irremediable. Un contador que miente es
-- peor que no tener contador.

-- ---------------------------------------------------------------------------
-- Historia de latidos
--
-- No se guarda un renglon por latido: con 40 dispositivos latiendo cada
-- minuto serian 57 mil filas al dia para mirar una grafica que nadie mira.
-- Se guarda cuando algo cambia, y si nada cambia, una muestra cada 5 min.
-- ---------------------------------------------------------------------------

create table public.latidos (
  id             bigint generated always as identity primary key,
  cliente_id     uuid not null references public.clientes (id) on delete cascade,
  dispositivo_id uuid not null references public.dispositivos (id) on delete cascade,
  en             timestamptz not null default now(),
  version_app    text,
  salud          jsonb,
  metricas       jsonb
);

create index idx_latidos_dispositivo on public.latidos (dispositivo_id, en desc);
create index idx_latidos_en on public.latidos (en);

-- ---------------------------------------------------------------------------
-- Alertas
-- ---------------------------------------------------------------------------

create table public.alertas (
  id             bigint generated always as identity primary key,
  cliente_id     uuid not null references public.clientes (id) on delete cascade,
  dispositivo_id uuid references public.dispositivos (id) on delete cascade,

  regla          text not null,
  severidad      text not null check (severidad in ('roja', 'ambar')),
  titulo         text not null,
  detalle        jsonb,

  abierta_en     timestamptz not null default now(),
  cerrada_en     timestamptz,

  -- Silenciar no es cerrar: la alerta sigue abierta, solo deja de gritar
  -- hasta esa hora. Para el caso real de "ya se que esta caido, el tecnico
  -- va en camino".
  silenciada_hasta timestamptz,
  nota           text
);

-- Una alerta viva por regla y por objeto. Sin esto, un dispositivo caido
-- genera una alerta por minuto y el tablero se vuelve ilegible.
create unique index uq_alerta_viva
  on public.alertas (cliente_id, coalesce(dispositivo_id, '00000000-0000-0000-0000-000000000000'::uuid), regla)
  where cerrada_en is null;

create index idx_alertas_abiertas on public.alertas (cliente_id) where cerrada_en is null;

-- ---------------------------------------------------------------------------
-- El negocio, esta abierto?
--
-- Sin esto, el tablero amanece en rojo todos los dias: a las 6 am ningun
-- local esta vendiendo y ninguna caja esta prendida, y eso no es una falla.
-- ---------------------------------------------------------------------------

create or replace function public.fn_negocio_abierto(
  p_cliente_id uuid,
  p_momento    timestamptz default now()
) returns boolean
language plpgsql
stable
set search_path = public, pg_catalog
as $$
declare
  v_horario  jsonb;
  v_tz       text;
  v_local    timestamp;
  v_dia      text;
  v_rango    jsonb;
begin
  select horario, zona_horaria into v_horario, v_tz
  from public.clientes where id = p_cliente_id;

  -- Sin horario declarado se asume abierto siempre: mas ruido, pero nunca un
  -- silencio falso. Un local caido que no avisa es peor que una alerta de mas.
  if v_horario is null then
    return true;
  end if;

  v_local := p_momento at time zone coalesce(v_tz, 'America/Merida');
  v_dia := (array['dom','lun','mar','mie','jue','vie','sab'])[extract(dow from v_local)::int + 1];
  v_rango := v_horario -> v_dia;

  if v_rango is null or jsonb_typeof(v_rango) <> 'array' then
    return false;   -- dia cerrado
  end if;

  return v_local::time >= (v_rango ->> 0)::time
     and v_local::time <  (v_rango ->> 1)::time;
end;
$$;

-- ---------------------------------------------------------------------------
-- Estado deseado
-- ---------------------------------------------------------------------------

create or replace function public.fn_estado_deseado(p_cliente_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = public, pg_catalog
as $$
  select jsonb_build_object(
    'canal', c.canal,
    'nucleo', (
      select v.version from public.versiones v
      where v.componente = 'nucleo'
        and (c.canal = 'beta' or v.canal = 'estable')
      order by v.publicada_en desc limit 1
    ),
    'modulos', coalesce((
      select jsonb_object_agg(cm.modulo_id, jsonb_build_object(
        'version', coalesce(cm.version, m.version_actual),
        'ajustes', cm.ajustes
      ))
      from public.cliente_modulos cm
      join public.modulos m on m.id = cm.modulo_id
      where cm.cliente_id = c.id and cm.activo
    ), '{}'::jsonb)
  )
  from public.clientes c
  where c.id = p_cliente_id;
$$;

-- ---------------------------------------------------------------------------
-- Registrar un latido
--
-- La llama la edge function con service_role. Hace tres cosas: registra el
-- dispositivo si es nuevo, pisa su estado actual, y guarda historia solo si
-- vale la pena.
-- ---------------------------------------------------------------------------

create or replace function public.fn_registrar_latido(
  p_token     uuid,
  p_clave     text,
  p_tipo      text,
  p_nombre    text default null,
  p_sucursal  text default null,
  p_version_app text default null,
  p_version_nucleo text default null,
  p_modulos   text[] default '{}',
  p_salud     jsonb default null,
  p_metricas  jsonb default null,
  p_intervalo integer default 60
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_catalog
as $$
declare
  v_cliente     public.clientes%rowtype;
  v_sucursal_id uuid;
  v_disp        public.dispositivos%rowtype;
  v_guardar     boolean := false;
begin
  select * into v_cliente from public.clientes where token_latido = p_token;
  if not found then
    raise exception 'Token de latido desconocido' using errcode = '28000';
  end if;

  if v_cliente.estado = 'baja' then
    raise exception 'Cliente dado de baja' using errcode = '28000';
  end if;

  if p_sucursal is not null then
    insert into public.sucursales (cliente_id, clave, nombre)
    values (v_cliente.id, p_sucursal, p_sucursal)
    on conflict (cliente_id, clave) do update set clave = excluded.clave
    returning id into v_sucursal_id;
  end if;

  -- Alta automatica. Conectar una caja nueva no puede exigir que alguien en
  -- Eleevate capture una fila antes.
  insert into public.dispositivos as d
    (cliente_id, sucursal_id, clave, tipo, nombre, intervalo_seg,
     visto_en, version_app, version_nucleo, modulos, salud, metricas)
  values
    (v_cliente.id, v_sucursal_id, p_clave, p_tipo, p_nombre, p_intervalo,
     now(), p_version_app, p_version_nucleo, coalesce(p_modulos, '{}'), p_salud, p_metricas)
  on conflict (cliente_id, clave) do update set
    sucursal_id    = coalesce(excluded.sucursal_id, d.sucursal_id),
    tipo           = excluded.tipo,
    nombre         = coalesce(excluded.nombre, d.nombre),
    intervalo_seg  = excluded.intervalo_seg,
    visto_en       = now(),
    version_app    = excluded.version_app,
    version_nucleo = excluded.version_nucleo,
    modulos        = excluded.modulos,
    salud          = excluded.salud,
    metricas       = excluded.metricas,
    -- Un dispositivo que vuelve a latir deja de estar retirado.
    retirado_en    = null
  returning * into v_disp;

  -- Historia: solo si cambio algo que importa, o si ya pasaron 5 minutos.
  select not exists (
    select 1 from public.latidos l
    where l.dispositivo_id = v_disp.id
      and l.en > now() - interval '5 minutes'
      and l.version_app is not distinct from p_version_app
      and l.salud is not distinct from p_salud
  ) into v_guardar;

  if v_guardar then
    insert into public.latidos (cliente_id, dispositivo_id, version_app, salud, metricas)
    values (v_cliente.id, v_disp.id, p_version_app, p_salud, p_metricas);
  end if;

  -- La respuesta trae el estado deseado: la instalacion se entera aqui de que
  -- modulos y que version le tocan, sin una segunda llamada.
  return jsonb_build_object(
    'ok', true,
    'cliente', v_cliente.clave,
    'dispositivo', v_disp.clave,
    'deseado', public.fn_estado_deseado(v_cliente.id)
  );
end;
$$;

revoke all on function public.fn_registrar_latido(uuid, text, text, text, text, text, text, text[], jsonb, jsonb, integer)
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Que contadores de salud son una alerta
--
-- fn_salud_sistema() del POS devuelve un objeto plano de contadores, y no
-- todos son malos: `impresoras_conectadas: 2` es la mejor noticia del dia.
-- Alertar sobre todo lo que sea > 0 seria justo el contador que miente que
-- ya nos costo caro una vez.
--
-- Esta tabla dice cuales importan. Agregar una senal nueva es un INSERT, no
-- un despliegue.
-- ---------------------------------------------------------------------------

create table public.senales_salud (
  clave      text primary key,
  titulo     text not null,
  severidad  text not null default 'ambar' check (severidad in ('roja', 'ambar')),

  -- Se alerta cuando el contador pasa de aqui. Casi siempre 0.
  umbral     numeric not null default 0,
  activa     boolean not null default true,
  ayuda      text
);

comment on table public.senales_salud is
  'Los contadores de fn_salud_sistema() que si son accionables. Lo que no esta aqui, no genera alerta.';

insert into public.senales_salud (clave, titulo, severidad, umbral, ayuda) values
  ('pagos_pendientes',                 'Pagos colgados',                    'ambar', 0,
   'Cobros que quedaron esperando confirmacion de la terminal. El barrido los cierra solo; si suben y no bajan, la terminal no responde.'),
  ('pagos_desconocidos',               'Pagos en estado desconocido',       'roja',  0,
   'Cobros que ni se aprobaron ni se cancelaron. Hay que reconciliar a mano contra el corte de Clip.'),
  ('ordenes_esperando_caja',           'Ordenes esperando en caja',         'ambar', 3,
   'Normal que haya alguna en hora pico. Si se acumulan, la caja dejo de cobrar.'),
  ('ordenes_expiradas_24h',            'Ordenes expiradas en 24 h',         'ambar', 5,
   'Clientes que armaron pedido y no pagaron. Muchas seguidas apuntan a la terminal o al kiosko.'),
  ('trabajos_impresion_fallidos',      'Comandas que no salieron',          'roja',  0,
   'Papel, tapa o sensor. La cocina no esta viendo pedidos que si se cobraron.'),
  ('pedidos_sin_comanda',              'Pedidos sin comanda',               'roja',  0,
   'Se cobro y no se genero comanda. Es el peor caso: el cliente pago y nadie lo esta preparando.'),
  ('ventas_sin_movimiento_inventario', 'Ventas que no descontaron insumos', 'ambar', 0,
   'Se vendio sin receta ligada. El inventario y el costo del dia van a salir mal.');

-- `impresoras_activas` e `impresoras_conectadas` NO estan aqui a proposito:
-- son buenas noticias. Que una baje se detecta con la regla sin_latido del
-- agente, que es la que de verdad dice si hay papel saliendo.

-- ---------------------------------------------------------------------------
-- Evaluar alertas
--
-- Idempotente y completa: abre lo que falta, cierra lo que ya se arreglo.
-- Corre por cron cada minuto. No recibe parametros a proposito — una
-- evaluacion parcial deja alertas zombis.
-- ---------------------------------------------------------------------------

create or replace function public.fn_evaluar_alertas()
returns integer
language plpgsql
security definer
set search_path = public, pg_catalog
as $$
declare
  v_abiertas integer := 0;
begin
  -- Lo que la evaluacion de hoy considera "malo". Todo lo demas que este
  -- abierto y no aparezca aqui, se cierra al final.
  drop table if exists _vivas;
  create temporary table _vivas (
    cliente_id     uuid,
    dispositivo_id uuid,
    regla          text,
    severidad      text,
    titulo         text,
    detalle        jsonb
  ) on commit drop;

  -- 1. Dispositivo sin latir. Tres intervalos de gracia, y solo con el
  --    negocio abierto: nadie prende la caja un domingo a las 7 am.
  insert into _vivas
  select d.cliente_id, d.id, 'sin_latido', 'roja',
         coalesce(d.nombre, d.clave) || ' lleva ' ||
           case
             when d.visto_en is null then 'sin latir nunca'
             else extract(epoch from now() - d.visto_en)::int / 60 || ' min sin latir'
           end,
         jsonb_build_object('visto_en', d.visto_en, 'intervalo_seg', d.intervalo_seg)
  from public.dispositivos d
  join public.clientes c on c.id = d.cliente_id
  where d.activo
    and d.retirado_en is null
    and c.estado = 'activo'
    and public.fn_negocio_abierto(c.id)
    and (d.visto_en is null or d.visto_en < now() - (d.intervalo_seg * 3 || ' seconds')::interval);

  -- 2. Abierto y sin vender. La mas util de todas: detecta "esta prendido
  --    pero no estan cobrando", que es invisible para un ping.
  --    Tres horas despues de abrir, sin una sola venta del dia.
  insert into _vivas
  select c.id, null, 'sin_ventas', 'roja',
         'Abierto hace rato y sin ventas hoy',
         jsonb_build_object('ultima_venta_en', maximo.ultima)
  from public.clientes c
  left join lateral (
    select max((d.metricas ->> 'ultima_venta_en')::timestamptz) as ultima
    from public.dispositivos d
    where d.cliente_id = c.id and d.retirado_en is null
  ) maximo on true
  where c.estado = 'activo'
    and public.fn_negocio_abierto(c.id)
    and public.fn_negocio_abierto(c.id, now() - interval '3 hours')   -- lleva rato abierto
    and (maximo.ultima is null
         or maximo.ultima < date_trunc('day', now() at time zone c.zona_horaria)
                            at time zone c.zona_horaria);

  -- 3. Salud del sistema: solo los contadores que el catalogo declara
  --    accionables, y solo si pasan su umbral.
  insert into _vivas
  select d.cliente_id, d.id, 'salud_' || sen.clave, sen.severidad,
         sen.titulo || ': ' || s.valor,
         jsonb_build_object('contador', sen.clave, 'valor', s.valor::numeric,
                            'umbral', sen.umbral, 'ayuda', sen.ayuda)
  from public.dispositivos d
  join public.clientes c on c.id = d.cliente_id
  cross join lateral jsonb_each_text(coalesce(d.salud, '{}'::jsonb)) as s(clave, valor)
  join public.senales_salud sen on sen.clave = s.clave and sen.activa
  where d.retirado_en is null
    and c.estado = 'activo'
    and d.visto_en > now() - interval '30 minutes'
    and s.valor ~ '^[0-9]+(\.[0-9]+)?$'
    and s.valor::numeric > sen.umbral;

  -- 4. Version atrasada respecto a lo que Control declara para su canal.
  insert into _vivas
  select d.cliente_id, d.id, 'version_atrasada', 'ambar',
         coalesce(d.nombre, d.clave) || ' corre ' || coalesce(d.version_app, 'sin version') ||
           ' y toca ' || (deseado ->> 'nucleo'),
         jsonb_build_object('corre', d.version_app, 'toca', deseado ->> 'nucleo')
  from public.dispositivos d
  join public.clientes c on c.id = d.cliente_id
  cross join lateral public.fn_estado_deseado(c.id) as deseado
  where d.retirado_en is null
    and c.estado = 'activo'
    and d.visto_en > now() - interval '30 minutes'
    and deseado ->> 'nucleo' is not null
    and d.version_app is distinct from (deseado ->> 'nucleo');

  -- 5. Deriva de modulos: corre algo que Control no le asigno, o le falta
  --    algo que si. Es la senal de que alguien parcho a mano.
  insert into _vivas
  select d.cliente_id, d.id, 'deriva_modulos', 'ambar',
         'Los modulos que corren no son los asignados',
         jsonb_build_object(
           'corre', d.modulos,
           'asignado', array(select cm.modulo_id from public.cliente_modulos cm
                             where cm.cliente_id = d.cliente_id and cm.activo order by 1))
  from public.dispositivos d
  join public.clientes c on c.id = d.cliente_id
  where d.retirado_en is null
    and c.estado = 'activo'
    and d.tipo = 'backend'                    -- solo el que sabe el esquema entero
    and d.visto_en > now() - interval '30 minutes'
    and cardinality(d.modulos) > 0
    and (select array_agg(x order by x) from unnest(d.modulos) x)
        is distinct from
        array(select cm.modulo_id from public.cliente_modulos cm
              where cm.cliente_id = d.cliente_id and cm.activo order by 1);

  -- Abrir lo nuevo. El indice unico parcial se encarga de no duplicar; una
  -- alerta que sigue viva conserva su abierta_en para poder decir "lleva 40
  -- minutos asi".
  insert into public.alertas (cliente_id, dispositivo_id, regla, severidad, titulo, detalle)
  select cliente_id, dispositivo_id, regla, severidad, titulo, detalle from _vivas
  on conflict do nothing;

  get diagnostics v_abiertas = row_count;

  -- Cerrar lo que se arreglo. Esto es lo que mantiene el tablero legible.
  update public.alertas a
     set cerrada_en = now()
   where a.cerrada_en is null
     and not exists (
       select 1 from _vivas v
       where v.cliente_id = a.cliente_id
         and v.regla = a.regla
         and v.dispositivo_id is not distinct from a.dispositivo_id
     );

  return v_abiertas;
end;
$$;

-- ---------------------------------------------------------------------------
-- Limpieza
-- ---------------------------------------------------------------------------

create or replace function public.fn_purgar_historia()
returns void
language sql
security definer
set search_path = public, pg_catalog
as $$
  delete from public.latidos where en < now() - interval '30 days';
  delete from public.alertas where cerrada_en < now() - interval '90 days';
$$;

-- ---------------------------------------------------------------------------
-- Cron
-- ---------------------------------------------------------------------------

create extension if not exists pg_cron;

select cron.unschedule('evaluar-alertas')
where exists (select 1 from cron.job where jobname = 'evaluar-alertas');

select cron.schedule('evaluar-alertas', '* * * * *',
  $cron$select public.fn_evaluar_alertas()$cron$);

select cron.unschedule('purgar-historia')
where exists (select 1 from cron.job where jobname = 'purgar-historia');

-- 23:17 de Merida, despues de que cierran los locales.
select cron.schedule('purgar-historia', '17 5 * * *',
  $cron$select public.fn_purgar_historia()$cron$);

-- ---------------------------------------------------------------------------
-- RLS
-- ---------------------------------------------------------------------------

alter table public.latidos       enable row level security;
alter table public.alertas       enable row level security;
alter table public.senales_salud enable row level security;

create policy "operadores leen senales"
  on public.senales_salud for select to authenticated using (public.fn_es_operador());
create policy "operadores editan senales"
  on public.senales_salud for all to authenticated
  using (public.fn_es_operador()) with check (public.fn_es_operador());

create policy "operadores leen latidos"
  on public.latidos for select to authenticated using (public.fn_es_operador());

create policy "operadores leen alertas"
  on public.alertas for select to authenticated using (public.fn_es_operador());

-- Un operador puede silenciar o anotar una alerta, no inventarla ni borrarla.
create policy "operadores atienden alertas"
  on public.alertas for update to authenticated
  using (public.fn_es_operador()) with check (public.fn_es_operador());
