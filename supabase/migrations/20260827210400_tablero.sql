-- Eleevate Control — lo que lee el tablero
--
-- Todo lo que el tablero muestra sale de aqui, no de consultas armadas en el
-- navegador. Dos razones: el semaforo se define UNA vez (si se calcula en el
-- frontend, el dia que agregues una regla vas a tener dos verdades), y la
-- pantalla de flota es una sola llamada aunque haya 40 clientes.

-- ---------------------------------------------------------------------------
-- El semaforo
--
-- rojo  -> algo esta impidiendo vender AHORA
-- ambar -> algo esta mal pero el local sigue operando
-- verde -> abierto, latiendo y sin pendientes
-- gris  -> cerrado, pausado o todavia en implementacion. No es una falla.
--
-- El gris es importante: sin el, el tablero pasa la noche en rojo y deja de
-- mirarse. Un tablero que grita cuando no pasa nada no sirve.
-- ---------------------------------------------------------------------------

-- SECURITY DEFINER se salta RLS, asi que la funcion checa el padron ella
-- misma antes de devolver una sola fila.
create or replace function public.fn_flota()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_catalog
as $$
begin
  if not public.fn_es_operador() then
    raise exception 'Sin acceso al tablero' using errcode = '42501';
  end if;

  return (
  with alertas_vivas as (
    select a.cliente_id,
           count(*) filter (where a.severidad = 'roja'
                              and (a.silenciada_hasta is null or a.silenciada_hasta < now())) as rojas,
           count(*) filter (where a.severidad = 'ambar'
                              and (a.silenciada_hasta is null or a.silenciada_hasta < now())) as ambares,
           count(*) filter (where a.silenciada_hasta >= now())                                as silenciadas
    from public.alertas a
    where a.cerrada_en is null
    group by a.cliente_id
  ),
  flota as (
    select d.cliente_id,
           count(*)                                                                as total,
           count(*) filter (where d.visto_en > now() - (d.intervalo_seg * 3 || ' seconds')::interval) as vivos,
           max(d.visto_en)                                                         as ultimo_latido,
           max((d.metricas ->> 'ultima_venta_en')::timestamptz)                    as ultima_venta,
           sum(coalesce((d.metricas ->> 'ventas_hoy')::numeric, 0))                as ventas_hoy,
           max(d.version_app)                                                      as version
    from public.dispositivos d
    where d.retirado_en is null and d.activo
    group by d.cliente_id
  )
  select coalesce(jsonb_agg(fila order by fila ->> 'orden', fila ->> 'nombre'), '[]'::jsonb)
  from (
    select jsonb_build_object(
      'clave',          c.clave,
      'nombre',         c.nombre,
      'giro',           g.nombre,
      'ciudad',         c.ciudad,
      'estado',         c.estado,
      'canal',          c.canal,
      'abierto',        public.fn_negocio_abierto(c.id),
      'proyecto_ref',   c.proyecto_ref,
      'dispositivos',   coalesce(f.total, 0),
      'dispositivos_vivos', coalesce(f.vivos, 0),
      'ultimo_latido',  f.ultimo_latido,
      'ultima_venta',   f.ultima_venta,
      'ventas_hoy',     coalesce(f.ventas_hoy, 0),
      'version',        f.version,
      'rojas',          coalesce(av.rojas, 0),
      'ambares',        coalesce(av.ambares, 0),
      'silenciadas',    coalesce(av.silenciadas, 0),
      'modulos',        (select count(*) from public.cliente_modulos cm
                          where cm.cliente_id = c.id and cm.activo),
      'semaforo',
        case
          when c.estado <> 'activo'            then 'gris'
          when coalesce(av.rojas, 0) > 0       then 'rojo'
          when coalesce(av.ambares, 0) > 0     then 'ambar'
          when not public.fn_negocio_abierto(c.id) then 'gris'
          when coalesce(f.vivos, 0) = 0        then 'rojo'
          else 'verde'
        end,
      -- Para ordenar: primero lo que arde.
      'orden',
        case
          when c.estado <> 'activo'        then '3'
          when coalesce(av.rojas, 0) > 0   then '0'
          when coalesce(av.ambares, 0) > 0 then '1'
          else '2'
        end
    ) as fila
    from public.clientes c
    join public.giros g on g.clave = c.giro
    left join flota f on f.cliente_id = c.id
    left join alertas_vivas av on av.cliente_id = c.id
    where c.estado <> 'baja'
  ) t);
end;
$$;

-- ---------------------------------------------------------------------------
-- La ficha de un cliente
-- ---------------------------------------------------------------------------

create or replace function public.fn_cliente(p_clave text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_catalog
as $$
begin
  if not public.fn_es_operador() then
    raise exception 'Sin acceso al tablero' using errcode = '42501';
  end if;

  return (
  select jsonb_build_object(
    'cliente', to_jsonb(c) - 'token_latido',   -- el token no viaja al navegador
    'giro', to_jsonb(g),
    'abierto', public.fn_negocio_abierto(c.id),
    'deseado', public.fn_estado_deseado(c.id),

    'sucursales', coalesce((
      select jsonb_agg(to_jsonb(s) order by s.nombre)
      from public.sucursales s where s.cliente_id = c.id
    ), '[]'::jsonb),

    'dispositivos', coalesce((
      select jsonb_agg(
        to_jsonb(d) || jsonb_build_object(
          'vivo', d.visto_en > now() - (d.intervalo_seg * 3 || ' seconds')::interval,
          'sucursal', (select s.nombre from public.sucursales s where s.id = d.sucursal_id)
        ) order by d.tipo, d.clave)
      from public.dispositivos d
      where d.cliente_id = c.id and d.retirado_en is null
    ), '[]'::jsonb),

    'alertas', coalesce((
      select jsonb_agg(
        to_jsonb(a) || jsonb_build_object(
          'dispositivo', (select coalesce(d.nombre, d.clave) from public.dispositivos d
                          where d.id = a.dispositivo_id))
        order by a.severidad, a.abierta_en)
      from public.alertas a
      where a.cliente_id = c.id and a.cerrada_en is null
    ), '[]'::jsonb),

    'modulos', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'id', m.id, 'nombre', m.nombre, 'descripcion', m.descripcion,
          'categoria', m.categoria, 'obligatorio', m.obligatorio,
          'requiere', m.requiere, 'estado', m.estado,
          'precio_mensual', m.precio_mensual,
          'activo', coalesce(cm.activo, false),
          'version', coalesce(cm.version, m.version_actual),
          'ajustes', coalesce(cm.ajustes, '{}'::jsonb),
          'activado_en', cm.activado_en
        ) order by m.categoria, m.nombre)
      from public.modulos m
      left join public.cliente_modulos cm
        on cm.modulo_id = m.id and cm.cliente_id = c.id
      where m.estado <> 'archivado' or cm.activo
    ), '[]'::jsonb),

    'despliegues', coalesce((
      select jsonb_agg(to_jsonb(dp) order by dp.solicitado_en desc)
      from (select * from public.despliegues where cliente_id = c.id
            order by solicitado_en desc limit 20) dp
    ), '[]'::jsonb)
  )
  from public.clientes c
  join public.giros g on g.clave = c.giro
  where c.clave = p_clave);
end;
$$;

-- ---------------------------------------------------------------------------
-- Activar o apagar un modulo
--
-- Pasa por funcion y no por un UPDATE directo para que la validacion de
-- dependencias, la bitacora y el despliegue pendiente ocurran juntos o no
-- ocurran. Media activacion es peor que ninguna.
-- ---------------------------------------------------------------------------

create or replace function public.fn_activar_modulo(
  p_cliente text,
  p_modulo  text,
  p_activo  boolean,
  p_ajustes jsonb default null
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_catalog
as $$
declare
  v_cliente public.clientes%rowtype;
  v_modulo  public.modulos%rowtype;
begin
  if not public.fn_es_operador() then
    raise exception 'Solo un operador de Eleevate puede mover modulos' using errcode = '42501';
  end if;

  select * into v_cliente from public.clientes where clave = p_cliente;
  if not found then
    raise exception 'No existe el cliente %', p_cliente using errcode = 'no_data_found';
  end if;

  select * into v_modulo from public.modulos where id = p_modulo;
  if not found then
    raise exception 'No existe el modulo %', p_modulo using errcode = 'no_data_found';
  end if;

  if v_modulo.obligatorio and not p_activo then
    raise exception 'El modulo % es del nucleo y no se apaga', p_modulo using errcode = 'check_violation';
  end if;

  insert into public.cliente_modulos as cm
    (cliente_id, modulo_id, activo, version, ajustes, activado_por)
  values (v_cliente.id, p_modulo, p_activo, v_modulo.version_actual,
          coalesce(p_ajustes, '{}'::jsonb), auth.uid())
  on conflict (cliente_id, modulo_id) do update set
    activo         = excluded.activo,
    ajustes        = coalesce(p_ajustes, cm.ajustes),
    activado_en    = case when excluded.activo and not cm.activo then now() else cm.activado_en end,
    desactivado_en = case when not excluded.activo then now() else null end,
    activado_por   = auth.uid();

  -- El cambio no se aplica solo: se anota como pendiente y la instalacion lo
  -- recoge en su siguiente latido.
  if p_activo then
    insert into public.despliegues (cliente_id, componente, version_despues, solicitado_por)
    values (v_cliente.id, p_modulo, v_modulo.version_actual, auth.uid());
  end if;

  return public.fn_estado_deseado(v_cliente.id);
end;
$$;

-- ---------------------------------------------------------------------------
-- Dar de alta un cliente
--
-- Esto es el Creador, en su forma minima: un giro es un preset de modulos, no
-- un fork. Lo que hoy es clonar 140 migraciones y podar lo que no aplica, aqui
-- es elegir un renglon.
--
-- Lo que NO hace todavia (Fase 2): crear el proyecto Supabase, correr las
-- migraciones del nucleo y sembrar el catalogo. Por ahora deja el cliente
-- declarado, con su token y sus modulos, listo para que el provisionador lo
-- recoja.
-- ---------------------------------------------------------------------------

create or replace function public.fn_alta_cliente(
  p_clave  text,
  p_nombre text,
  p_giro   text,
  p_ciudad text default null,
  p_extras text[] default '{}'
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_catalog
as $$
declare
  v_id      uuid;
  v_giro    public.giros%rowtype;
  v_modulo  text;
begin
  if not public.fn_es_operador() then
    raise exception 'Solo un operador de Eleevate puede dar de alta clientes' using errcode = '42501';
  end if;

  select * into v_giro from public.giros where clave = p_giro;
  if not found then
    raise exception 'No existe el giro %', p_giro using errcode = 'no_data_found';
  end if;

  insert into public.clientes (clave, nombre, giro, ciudad, estado)
  values (p_clave, p_nombre, p_giro, p_ciudad, 'implementacion')
  returning id into v_id;

  -- Los modulos del giro, mas los que se pidan aparte. En orden de
  -- dependencia: el trigger de validacion rechaza un modulo cuyo requisito
  -- todavia no esta activo.
  -- En orden de dependencia: el trigger de validacion rechaza un modulo cuyo
  -- requisito todavia no esta activo.
  foreach v_modulo in array public.fn_modulos_en_orden(v_giro.modulos || coalesce(p_extras, '{}'))
  loop
    insert into public.cliente_modulos (cliente_id, modulo_id, version, activado_por)
    select v_id, v_modulo, m.version_actual, auth.uid()
    from public.modulos m where m.id = v_modulo
    on conflict do nothing;
  end loop;

  return jsonb_build_object(
    'clave', p_clave,
    'id', v_id,
    'token_latido', (select token_latido from public.clientes where id = v_id),
    'deseado', public.fn_estado_deseado(v_id)
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- Rotar el token de latido
-- ---------------------------------------------------------------------------

create or replace function public.fn_rotar_token_latido(p_clave text)
returns uuid
language plpgsql
security definer
set search_path = public, pg_catalog
as $$
declare
  v_nuevo uuid;
begin
  if not public.fn_es_dueno() then
    raise exception 'Solo el dueno rota tokens' using errcode = '42501';
  end if;

  update public.clientes set token_latido = gen_random_uuid()
  where clave = p_clave
  returning token_latido into v_nuevo;

  if v_nuevo is null then
    raise exception 'No existe el cliente %', p_clave using errcode = 'no_data_found';
  end if;

  return v_nuevo;
end;
$$;

-- ---------------------------------------------------------------------------
-- Permisos
--
-- Las funciones son SECURITY DEFINER, asi que hay que ser explicito: anon no
-- ejecuta nada, authenticated solo lo que el tablero necesita (y cada funcion
-- vuelve a checar fn_es_operador por dentro).
-- ---------------------------------------------------------------------------

revoke all on function public.fn_flota()                                     from public, anon;
revoke all on function public.fn_cliente(text)                               from public, anon;
revoke all on function public.fn_activar_modulo(text, text, boolean, jsonb)  from public, anon;
revoke all on function public.fn_alta_cliente(text, text, text, text, text[]) from public, anon;
revoke all on function public.fn_rotar_token_latido(text)                    from public, anon;
revoke all on function public.fn_estado_deseado(uuid)                        from public, anon, authenticated;
revoke all on function public.fn_evaluar_alertas()                           from public, anon, authenticated;
revoke all on function public.fn_purgar_historia()                           from public, anon, authenticated;

grant execute on function public.fn_flota()                                     to authenticated;
grant execute on function public.fn_cliente(text)                               to authenticated;
grant execute on function public.fn_activar_modulo(text, text, boolean, jsonb)  to authenticated;
grant execute on function public.fn_alta_cliente(text, text, text, text, text[]) to authenticated;
grant execute on function public.fn_rotar_token_latido(text)                    to authenticated;
