-- ============================================================================
-- Archivo: supabase/schema.sql
-- Proyecto: VigilKey — Autenticador 2FA Zero-Knowledge Multiplataforma
-- Propósito:
--   Define el esquema relacional en Supabase (PostgreSQL) para:
--     1) public.profiles       : Perfil mínimo del usuario autenticado.
--     2) public.vault_items    : Registros TOTP cifrados localmente (AES-256-GCM).
--     3) public.subscriptions  : Estado de suscripción anual sin anuncios (solo lectura).
--
-- Principios de seguridad aplicados:
--   - Zero-Knowledge: Nunca se almacenan semillas TOTP en texto plano ni la
--     Contraseña Maestra del usuario. `vault_items` solo guarda blobs cifrados
--     (`encrypted_blob`), su vector de inicialización (`iv`) y etiqueta (`auth_tag`).
--   - Row Level Security (RLS) habilitado en todas las tablas del esquema `public`.
--   - Políticas explícitas con `TO authenticated` y `(select auth.uid())` para
--     máxima seguridad y rendimiento de consulta en Postgres.
--   - Privilegios mínimos (principio de menor privilegio): `anon` no tiene acceso
--     a ninguna tabla y `authenticated` solo puede leer `subscriptions`.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. EXTENSIONES Y ESQUEMA PRIVADO PARA FUNCIONES INTERNAS
-- ----------------------------------------------------------------------------
-- Asegura la disponibilidad de `gen_random_uuid()` para claves primarias UUID.
create extension if not exists pgcrypto with schema extensions;

-- Esquema interno no expuesto a la Data API de PostgREST para funciones
-- privilegiadas (por ejemplo, trigger de creación de perfil al registrarse).
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

-- ----------------------------------------------------------------------------
-- 2. FUNCIÓN SEGURA PARA ACTUALIZAR `updated_at` AUTOMÁTICAMENTE
-- ----------------------------------------------------------------------------
-- Utiliza SECURITY INVOKER y `search_path = ''` para evitar escalación de
-- privilegios y mantener compatibilidad con los asesores de seguridad Supabase.
create or replace function public.handle_updated_at()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  -- Actualiza la marca temporal en UTC en cada modificación de fila.
  new.updated_at = now();
  return new;
end;
$$;

-- ----------------------------------------------------------------------------
-- 3. TABLA: public.profiles
-- ----------------------------------------------------------------------------
-- Almacena los datos básicos del perfil enlazados 1:1 con `auth.users`.
-- Incluye opcionalmente metadatos públicos de KDF (`kdf_salt`) para derivar
-- la misma clave maestra en múltiples dispositivos sin exponer la contraseña.
create table if not exists public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  email text not null,
  full_name text not null default '',
  -- Metadatos opcionales Zero-Knowledge (nunca contienen la clave ni la contraseña)
  kdf_salt text,
  kdf_algorithm text not null default 'argon2id'
    check (kdf_algorithm in ('argon2id', 'pbkdf2-sha256')),
  -- Verificador cifrado opaco (AES-256-GCM en JSON) para validar la Contraseña
  -- Maestra en dispositivos secundarios sin exponer la clave al servidor.
  key_verifier_json text,
  created_at timestamptz not null default now()
);

comment on table public.profiles is
  'Perfil público mínimo de cada usuario de VigilKey vinculado a auth.users.';
comment on column public.profiles.kdf_salt is
  'Sal aleatoria en Base64 usada localmente para derivar la llave AES-256 (sin secretos).';
comment on column public.profiles.key_verifier_json is
  'Bloque verificador cifrado con AES-256-GCM para comprobar la Contraseña Maestra entre dispositivos.';

-- Habilita Row Level Security en `profiles`.
alter table public.profiles enable row level security;

-- Revoca cualquier acceso anónimo y concede únicamente lo necesario a autenticados.
revoke all on table public.profiles from anon;
grant select, insert, update on table public.profiles to authenticated;

-- Política SELECT: Cada usuario autenticado solo puede leer su propio perfil.
drop policy if exists "profiles_select_own" on public.profiles;
create policy "profiles_select_own"
  on public.profiles
  for select
  to authenticated
  using ((select auth.uid()) = id);

-- Política INSERT: Un usuario solo puede insertar su propia fila de perfil.
drop policy if exists "profiles_insert_own" on public.profiles;
create policy "profiles_insert_own"
  on public.profiles
  for insert
  to authenticated
  with check ((select auth.uid()) = id);

-- Política UPDATE: Un usuario solo puede actualizar su propio perfil sin cambiar `id`.
drop policy if exists "profiles_update_own" on public.profiles;
create policy "profiles_update_own"
  on public.profiles
  for update
  to authenticated
  using ((select auth.uid()) = id)
  with check ((select auth.uid()) = id);

-- ----------------------------------------------------------------------------
-- 4. TABLA: public.vault_items
-- ----------------------------------------------------------------------------
-- Almacena las entradas de la bóveda 2FA cifradas localmente con AES-256-GCM.
-- El secreto TOTP y sus parámetros críticos viajan exclusivamente dentro de
-- `encrypted_blob`, protegidos por `iv` (nonce único de 96 bits) y `auth_tag` (128 bits).
-- Nota de diseño: `service_name` y `account_label` actúan como etiquetas visibles
-- para agrupación/búsqueda; ningún secreto criptográfico sale jamás de `encrypted_blob`.
create table if not exists public.vault_items (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  service_name text not null check (char_length(trim(service_name)) > 0),
  account_label text not null default '',
  encrypted_blob text not null check (char_length(encrypted_blob) > 0),
  iv text not null check (char_length(iv) > 0),
  auth_tag text not null check (char_length(auth_tag) > 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table public.vault_items is
  'Elementos de la bóveda 2FA cifrados de extremo a extremo con AES-256-GCM (Zero-Knowledge).';
comment on column public.vault_items.encrypted_blob is
  'Payload cifrado en Base64 que contiene la semilla TOTP y metadatos sensibles.';
comment on column public.vault_items.iv is
  'Vector de inicialización (nonce) aleatorio de 96 bits en Base64, único por operación.';
comment on column public.vault_items.auth_tag is
  'Etiqueta de autenticación GCM (MAC de 128 bits) en Base64 para detectar alteraciones.';

-- Índice crítico para consultas filtradas por RLS (`user_id`) y orden cronológico.
create index if not exists idx_vault_items_user_id_updated_at
  on public.vault_items (user_id, updated_at desc);

-- Trigger para mantener `updated_at` siempre sincronizado en cada UPDATE.
drop trigger if exists trg_vault_items_updated_at on public.vault_items;
create trigger trg_vault_items_updated_at
  before update on public.vault_items
  for each row
  execute function public.handle_updated_at();

-- Habilita Row Level Security en `vault_items`.
alter table public.vault_items enable row level security;

-- Control estricto de privilegios por rol.
revoke all on table public.vault_items from anon;
grant select, insert, update, delete on table public.vault_items to authenticated;

-- Política SELECT: Cada usuario solo puede ver sus propios registros cifrados.
drop policy if exists "vault_items_select_own" on public.vault_items;
create policy "vault_items_select_own"
  on public.vault_items
  for select
  to authenticated
  using ((select auth.uid()) = user_id);

-- Política INSERT: Solo permite crear registros asignados al propio `auth.uid()`.
drop policy if exists "vault_items_insert_own" on public.vault_items;
create policy "vault_items_insert_own"
  on public.vault_items
  for insert
  to authenticated
  with check ((select auth.uid()) = user_id);

-- Política UPDATE: Permite editar únicamente filas propias e impide reasignar `user_id`.
drop policy if exists "vault_items_update_own" on public.vault_items;
create policy "vault_items_update_own"
  on public.vault_items
  for update
  to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

-- Política DELETE: Permite eliminar únicamente registros propios.
drop policy if exists "vault_items_delete_own" on public.vault_items;
create policy "vault_items_delete_own"
  on public.vault_items
  for delete
  to authenticated
  using ((select auth.uid()) = user_id);

-- ----------------------------------------------------------------------------
-- 5. TABLA: public.subscriptions
-- ----------------------------------------------------------------------------
-- Registra el estado de la suscripción anual "Sin anuncios · $1.50/año".
-- REGLA DE SEGURIDAD CRÍTICA:
--   El usuario autenticado tiene permiso de SOLO LECTURA (`SELECT`).
--   Cualquier inserción, renovación o revocación debe ejecutarse únicamente
--   desde una Edge Function o Webhook verificado utilizando `service_role`.
create table if not exists public.subscriptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references auth.users (id) on delete cascade,
  is_ad_free boolean not null default false,
  expires_at timestamptz,
  provider_receipt_id text,
  updated_at timestamptz not null default now()
);

comment on table public.subscriptions is
  'Estado de suscripción anual sin anuncios. Solo lectura para clientes; escritura exclusiva vía Webhook/Edge Function.';
comment on column public.subscriptions.provider_receipt_id is
  'Identificador de recibo o transacción emitido por Google Play, Apple IAP o Stripe.';

-- Trigger para actualizar `updated_at` cuando el Webhook/Edge Function modifique el estado.
drop trigger if exists trg_subscriptions_updated_at on public.subscriptions;
create trigger trg_subscriptions_updated_at
  before update on public.subscriptions
  for each row
  execute function public.handle_updated_at();

-- Habilita Row Level Security en `subscriptions`.
alter table public.subscriptions enable row level security;

-- Bloquea toda escritura desde el cliente (`anon` y `authenticated`).
revoke all on table public.subscriptions from anon, authenticated;
-- Concede exclusivamente lectura (`SELECT`) al usuario autenticado.
grant select on table public.subscriptions to authenticated;

-- Política SELECT: El usuario solo puede consultar su propio estado de suscripción.
-- No existen políticas INSERT, UPDATE ni DELETE para `authenticated`, por lo que
-- Postgres rechaza cualquier intento de auto-otorgarse acceso premium desde la app.
drop policy if exists "subscriptions_select_own" on public.subscriptions;
create policy "subscriptions_select_own"
  on public.subscriptions
  for select
  to authenticated
  using ((select auth.uid()) = user_id);

-- ----------------------------------------------------------------------------
-- 6. TRIGGER DE ALTA AUTOMÁTICA DE PERFIL Y SUSCRIPCIÓN GRATUITA
-- ----------------------------------------------------------------------------
-- Vive en el esquema privado (`private`) para que ningún rol público pueda
-- invocarla directamente vía PostgREST. Al registrarse un usuario en `auth.users`,
-- crea su fila en `public.profiles` y su registro base inactivo en `public.subscriptions`.
create or replace function private.handle_new_auth_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- Crea el perfil tomando `email` y el nombre enviado en el registro.
  insert into public.profiles (id, email, full_name)
  values (
    new.id,
    coalesce(new.email, ''),
    coalesce(new.raw_user_meta_data ->> 'full_name', '')
  )
  on conflict (id) do nothing;

  -- Inicializa el registro de suscripción en plan gratuito (sin privilegios de escritura en cliente).
  insert into public.subscriptions (user_id, is_ad_free)
  values (new.id, false)
  on conflict (user_id) do nothing;

  return new;
end;
$$;

revoke all on function private.handle_new_auth_user() from public, anon, authenticated;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row
  execute function private.handle_new_auth_user();
