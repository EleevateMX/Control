-- Eleevate Control — el orden en que se instalan los modulos
--
-- Ordenar por "cuantas dependencias tiene" no alcanza: `catalogo-publicado`
-- y `costeo` tienen una cada uno, y alfabeticamente el primero va antes,
-- justo cuando depende del segundo. Hace falta la PROFUNDIDAD en el grafo,
-- no el grado. (Se descubrio dando de alta el primer cliente: el trigger de
-- validacion lo rechazo, que es exactamente para lo que esta.)

create or replace function public.fn_modulos_en_orden(p_ids text[])
returns text[]
language sql
stable
set search_path = public, pg_catalog
as $$
  with recursive profundidad as (
    select m.id, 0 as nivel
    from public.modulos m
    where cardinality(m.requiere) = 0

    union all

    select m.id, p.nivel + 1
    from public.modulos m
    join profundidad p on p.id = any (m.requiere)
    where p.nivel < 32          -- corta un ciclo en vez de colgarse
  )
  select coalesce(array_agg(id order by nivel, id), '{}')
  from (
    select id, max(nivel) as nivel
    from profundidad
    where id = any (p_ids)
    group by id
  ) t;
$$;

comment on function public.fn_modulos_en_orden(text[]) is
  'Los modulos pedidos, ordenados por profundidad de dependencia. Cada uno llega despues de todo lo que necesita.';
