-- Eleevate Control — cerrar lo que no es API
--
-- El linter de Supabase marca como riesgo toda funcion SECURITY DEFINER
-- alcanzable por /rest/v1/rpc. En la mayoria es intencional —fn_flota,
-- fn_cliente, fn_activar_modulo y fn_alta_cliente verifican fn_es_operador()
-- por dentro justo porque se saltan RLS—, pero dos no tienen nada que hacer
-- en la API.

-- Son funciones de TRIGGER. Nadie las llama a mano, y expuestas dejarian
-- escribir en la bitacora o crear operadores desde fuera. Postgres verifica
-- el permiso de ejecucion al CREAR el trigger, no al dispararlo, asi que
-- revocarlo no rompe nada.
revoke all on function public.fn_anotar_bitacora()            from public, anon, authenticated;
revoke all on function public.fn_operador_desde_invitacion()  from public, anon, authenticated;

-- Estas dos si las necesita `authenticated`: las politicas de RLS las evaluan
-- con los permisos de quien consulta. A `anon` no le sirven —ninguna politica
-- apunta a anon— asi que se le cierran.
revoke all on function public.fn_es_operador() from public, anon;
revoke all on function public.fn_es_dueno()    from public, anon;
grant execute on function public.fn_es_operador() to authenticated;
grant execute on function public.fn_es_dueno()    to authenticated;

-- Auxiliares que tampoco son API.
revoke all on function public.fn_negocio_abierto(uuid, timestamptz) from public, anon;
revoke all on function public.fn_modulos_en_orden(text[])           from public, anon;
