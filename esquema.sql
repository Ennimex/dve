-- DVE · PMV v1.0 · Esquema de la base (Supabase / PostgreSQL)
-- Pegar completo en: Supabase → SQL Editor → New query → Run.
-- Diseño: la página pública NUNCA lee tablas directamente. Todo pasa por
-- funciones (RPC) que validan código + PIN o la clave de la bina y devuelven
-- solo lo necesario. El teléfono del vendedor no sale al público: la función
-- "apartar" devuelve únicamente el enlace de WhatsApp de una oferta vigente.

create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;
set check_function_bodies = off;

-- 1) Vendedores participantes (alta manual por la bina). Privada.
create table if not exists public.vendedores (
  codigo      text primary key,                 -- V01..V05, DEMO1
  pin_hash    text not null,                    -- hash del PIN de 4 dígitos
  activo      boolean not null default true,
  alta_en     timestamptz not null default now(),
  nota        text                              -- sin datos personales
);

-- 2) Ofertas. Privada (solo vía funciones).
create table if not exists public.ofertas (
  id            bigint generated always as identity primary key,
  codigo        text not null references public.vendedores(codigo),
  producto      text not null check (char_length(producto) between 2 and 60),
  precio        numeric(6,2) not null check (precio > 0 and precio < 1000),
  lugar         text not null check (char_length(lugar) between 2 and 40),
  cierre        time not null,                  -- hora de cierre del mismo día
  whatsapp      text not null check (whatsapp ~ '^[0-9]{10}$'),
  fecha         date not null default (now() at time zone 'America/Mexico_City')::date,
  creada_en     timestamptz not null default now(),   -- la pone la base, no el vendedor
  estado        text not null default 'pendiente' check (estado in ('pendiente','publicado','retirado','rechazado')),
  aprobada_por  text,
  aprobada_en   timestamptz,
  minutos_ayuda integer not null default 0,
  nota_bina     text
);
create index if not exists ofertas_fecha_estado on public.ofertas (fecha, estado);

-- 2b) Toques de "Apartar" (lado del comprador). Sin identificar a nadie: solo oferta y hora.
create table if not exists public.toques (
  id        bigint generated always as identity primary key,
  oferta_id bigint not null references public.ofertas(id),
  en        timestamptz not null default now()
);
alter table public.toques enable row level security;
revoke all on public.toques from anon, authenticated;

-- 3) Configuración del equipo (clave de la pestaña Bina). Privada.
create table if not exists public.config (
  clave text primary key,
  valor text not null
);

-- Seguridad: activar RLS sin políticas = nadie externo lee ni escribe las tablas.
alter table public.vendedores enable row level security;
alter table public.ofertas    enable row level security;
alter table public.config     enable row level security;
revoke all on public.vendedores, public.ofertas, public.config from anon, authenticated;

-- ---------- utilidades internas ----------
create or replace function public._hora_mx() returns time language sql stable as
  $$ select (now() at time zone 'America/Mexico_City')::time $$;
create or replace function public._fecha_mx() returns date language sql stable as
  $$ select (now() at time zone 'America/Mexico_City')::date $$;

create or replace function public._vendedor_ok(p_codigo text, p_pin text) returns boolean
language plpgsql security definer set search_path = public, extensions as $$
declare v_hash text;
begin
  select pin_hash into v_hash from vendedores where codigo = upper(trim(p_codigo)) and activo;
  if v_hash is null then return false; end if;
  return v_hash = extensions.crypt(p_pin, v_hash);
end $$;

create or replace function public._bina_ok(p_clave text) returns boolean
language plpgsql security definer set search_path = public, extensions stable as $$
begin
  return exists (select 1 from config where clave = 'clave_bina' and valor = extensions.crypt(p_clave, valor));
end $$;

-- ---------- funciones públicas (las llama la página con la clave anon) ----------

-- Listado para compradores: solo publicadas, de hoy y no vencidas. Sin teléfono.
create or replace function public.listado_hoy()
returns table (id bigint, codigo text, producto text, precio numeric, lugar text, cierre text)
language sql security definer set search_path = public, extensions stable as $$
  select id, codigo, producto, precio, lugar, to_char(cierre, 'HH24:MI')
  from ofertas
  where estado = 'publicado' and fecha = _fecha_mx() and cierre >= _hora_mx()
  order by cierre, creada_en
$$;

-- Apartar: devuelve el enlace de WhatsApp de UNA oferta vigente y registra el toque. Nunca lista teléfonos.
create or replace function public.apartar(p_id bigint)
returns text language plpgsql security definer set search_path = public, extensions as $$
declare o record;
begin
  select whatsapp, producto into o from ofertas
   where id = p_id and estado = 'publicado' and fecha = _fecha_mx() and cierre >= _hora_mx();
  if o is null then return null; end if;
  insert into toques (oferta_id) values (p_id);
  return 'https://wa.me/52' || o.whatsapp || '?text=' ||
         replace(replace('Hola, vi tu oferta en el DVE: ' || o.producto || '. ¿Me apartas una?', ' ', '%20'), '¿', '%C2%BF');
end $$;

-- Publicar: valida código + PIN y guarda como pendiente. Devuelve id y hora de recepción.
create or replace function public.publicar_oferta(p_codigo text, p_pin text, p_producto text, p_precio numeric,
                                                  p_lugar text, p_cierre text, p_whatsapp text, p_acepto boolean)
returns json language plpgsql security definer set search_path = public, extensions as $$
declare v_id bigint; v_hora text;
begin
  if not _vendedor_ok(p_codigo, p_pin) then
    return json_build_object('ok', false, 'error', 'Código o PIN incorrectos.');
  end if;
  if not coalesce(p_acepto, false) then
    return json_build_object('ok', false, 'error', 'Falta aceptar la publicación.');
  end if;
  if p_cierre is null or p_cierre !~ '^[0-9]{2}:[0-9]{2}$' then
    return json_build_object('ok', false, 'error', 'Falta la hora de cierre.');
  end if;
  if p_cierre::time <= _hora_mx() then
    return json_build_object('ok', false, 'error', 'La hora de cierre ya pasó.');
  end if;
  insert into ofertas (codigo, producto, precio, lugar, cierre, whatsapp)
  values (upper(trim(p_codigo)), trim(p_producto), p_precio, trim(p_lugar), p_cierre::time, p_whatsapp)
  returning id, to_char(creada_en at time zone 'America/Mexico_City', 'HH24:MI') into v_id, v_hora;
  return json_build_object('ok', true, 'id', v_id, 'hora', v_hora);
exception when check_violation then
  return json_build_object('ok', false, 'error', 'Revisa producto, precio, lugar o WhatsApp (10 dígitos).');
end $$;

-- Mis ofertas de hoy (vendedor identificado).
create or replace function public.mis_ofertas(p_codigo text, p_pin text)
returns table (id bigint, producto text, precio numeric, lugar text, cierre text, estado text, hora text)
language plpgsql security definer set search_path = public, extensions stable as $$
begin
  if not _vendedor_ok(p_codigo, p_pin) then return; end if;
  return query select o.id, o.producto, o.precio, o.lugar, to_char(o.cierre,'HH24:MI'), o.estado,
                      to_char(o.creada_en at time zone 'America/Mexico_City','HH24:MI')
               from ofertas o where o.codigo = upper(trim(p_codigo)) and o.fecha = _fecha_mx()
               order by o.creada_en desc;
end $$;

-- "Ya se acabó": el vendedor retira su propia oferta.
create or replace function public.retirar_oferta(p_codigo text, p_pin text, p_id bigint)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  if not _vendedor_ok(p_codigo, p_pin) then return false; end if;
  update ofertas set estado = 'retirado' where id = p_id and codigo = upper(trim(p_codigo)) and estado in ('pendiente','publicado');
  return found;
end $$;

-- Bina: pendientes del día (con teléfono, porque la bina lo revisa).
create or replace function public.bina_pendientes(p_clave text)
returns table (id bigint, codigo text, producto text, precio numeric, lugar text, cierre text, whatsapp text, hora text, estado text, toques_apartar bigint)
language plpgsql security definer set search_path = public, extensions stable as $$
begin
  if not _bina_ok(p_clave) then return; end if;
  return query select o.id, o.codigo, o.producto, o.precio, o.lugar, to_char(o.cierre,'HH24:MI'), o.whatsapp,
                      to_char(o.creada_en at time zone 'America/Mexico_City','HH24:MI'), o.estado,
                      (select count(*) from toques t where t.oferta_id = o.id)
               from ofertas o where o.fecha = _fecha_mx() order by o.estado = 'pendiente' desc, o.creada_en;
end $$;

-- Bina: publicar o rechazar, con minutos de ayuda e inicial de quien revisa.
create or replace function public.bina_resolver(p_clave text, p_id bigint, p_estado text, p_quien text, p_minutos integer, p_nota text)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  if not _bina_ok(p_clave) then return false; end if;
  if p_estado not in ('publicado','rechazado','retirado') then return false; end if;
  update ofertas set estado = p_estado, aprobada_por = left(coalesce(p_quien,''), 3), aprobada_en = now(),
                     minutos_ayuda = coalesce(p_minutos, 0), nota_bina = left(coalesce(p_nota,''), 120)
   where id = p_id;
  return found;
end $$;

-- Bina: exportación completa para la bitácora (sin teléfono), con toques de apartar por oferta.
create or replace function public.bina_exportar(p_clave text)
returns table (id bigint, fecha date, codigo text, producto text, precio numeric, lugar text, cierre text, hora_envio text,
               estado text, aprobada_por text, hora_aprobacion text, minutos_ayuda integer, toques_apartar bigint, nota_bina text)
language plpgsql security definer set search_path = public, extensions stable as $$
begin
  if not _bina_ok(p_clave) then return; end if;
  return query select o.id, o.fecha, o.codigo, o.producto, o.precio, o.lugar, to_char(o.cierre,'HH24:MI'),
                      to_char(o.creada_en at time zone 'America/Mexico_City','HH24:MI'), o.estado, o.aprobada_por,
                      to_char(o.aprobada_en at time zone 'America/Mexico_City','HH24:MI'), o.minutos_ayuda,
                      (select count(*) from toques t where t.oferta_id = o.id), o.nota_bina
               from ofertas o order by o.fecha, o.creada_en;
end $$;

-- Alta de vendedor (la ejecuta Javier desde el SQL Editor, nunca desde la página):
--   select public.alta_vendedor('V01', '4821');
create or replace function public.alta_vendedor(p_codigo text, p_pin text)
returns text language plpgsql security definer set search_path = public, extensions as $$
begin
  insert into vendedores (codigo, pin_hash) values (upper(trim(p_codigo)), extensions.crypt(p_pin, extensions.gen_salt('bf')))
  on conflict (codigo) do update set pin_hash = excluded.pin_hash, activo = true;
  return 'Vendedor ' || upper(trim(p_codigo)) || ' listo.';
end $$;
revoke execute on function public.alta_vendedor(text, text) from public, anon, authenticated;

-- Clave de la pestaña Bina (cámbienla por una propia):
--   select public.fijar_clave_bina('cambiar-esta-clave');
create or replace function public.fijar_clave_bina(p_clave text)
returns text language plpgsql security definer set search_path = public, extensions as $$
begin
  insert into config (clave, valor) values ('clave_bina', extensions.crypt(p_clave, extensions.gen_salt('bf')))
  on conflict (clave) do update set valor = excluded.valor;
  return 'Clave de la bina guardada.';
end $$;
revoke execute on function public.fijar_clave_bina(text) from public, anon, authenticated;

-- Las utilidades internas tampoco se llaman desde fuera.
revoke execute on function public._vendedor_ok(text, text), public._bina_ok(text), public._hora_mx(), public._fecha_mx() from public, anon, authenticated;

-- Permisos: la página (anon) solo puede llamar estas funciones.
grant execute on function public.listado_hoy(), public.apartar(bigint),
  public.publicar_oferta(text,text,text,numeric,text,text,text,boolean),
  public.mis_ofertas(text,text), public.retirar_oferta(text,text,bigint),
  public.bina_pendientes(text), public.bina_resolver(text,bigint,text,text,integer,text), public.bina_exportar(text)
  to anon;

-- Datos de demostración (etiquetados DEMO; se excluyen del cálculo):
select public.alta_vendedor('DEMO1', '0000');
select public.fijar_clave_bina('cambiar-esta-clave');
