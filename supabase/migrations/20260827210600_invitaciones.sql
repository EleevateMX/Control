-- Eleevate Control — como entra alguien de Eleevate al tablero
--
-- El tablero usa magic link: escribes tu correo, te llega un enlace, entras.
-- Sin contrasenas que rotar ni compartir.
--
-- El problema de un magic link solo es que cualquiera puede pedirlo y quedar
-- autenticado. Por eso autenticado no es lo mismo que operador: entrar solo
-- te da una sesion; VER algo exige una fila en `operadores`, y esa fila la
-- crea este trigger unicamente si tu correo estaba invitado de antemano.
--
-- Quien no fue invitado entra a una pantalla que le dice que no tiene acceso,
-- y no puede leer una sola fila de nada.

create table public.invitaciones (
  correo      text primary key check (correo = lower(correo)),
  nombre      text not null,
  rol         text not null default 'operador'
                check (rol in ('dueno', 'operador', 'lectura')),
  invitado_en timestamptz not null default now(),
  usado_en    timestamptz
);

comment on table public.invitaciones is
  'Lista blanca de correos. Autenticarse no da acceso: hace falta estar aqui para que el trigger cree el operador.';

alter table public.invitaciones enable row level security;

create policy "el dueno lee las invitaciones"
  on public.invitaciones for select to authenticated using (public.fn_es_dueno());
create policy "el dueno invita"
  on public.invitaciones for all to authenticated
  using (public.fn_es_dueno()) with check (public.fn_es_dueno());

create or replace function public.fn_operador_desde_invitacion()
returns trigger
language plpgsql
security definer
set search_path = public, pg_catalog
as $$
declare
  v_inv public.invitaciones%rowtype;
begin
  select * into v_inv from public.invitaciones where correo = lower(new.email);
  if not found then
    -- No es un error: la persona queda autenticada pero sin acceso a nada.
    return new;
  end if;

  insert into public.operadores (id, correo, nombre, rol)
  values (new.id, lower(new.email), v_inv.nombre, v_inv.rol)
  on conflict (id) do nothing;

  update public.invitaciones set usado_en = now() where correo = v_inv.correo;
  return new;
end;
$$;

create trigger tg_operador_desde_invitacion
  after insert on auth.users
  for each row execute function public.fn_operador_desde_invitacion();

-- La primera invitacion. Sin ella nadie puede entrar al tablero, ni siquiera
-- quien lo construyo.
insert into public.invitaciones (correo, nombre, rol)
values ('edykiira@gmail.com', 'Eddy', 'dueno');
