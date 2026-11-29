-- ============================================================================
-- Noellyne AI chat — per-user storage with hard RLS isolation.
--
-- Every table is scoped to auth.uid(): a logged-in account can only ever see,
-- insert, update or delete its OWN chats, messages and memory. There is no
-- client-readable owner/global row, and the Edge Function (`ai-chat`) is the
-- only writer of prompts (the prompt itself is never stored).
--
-- Run with:  supabase db push
-- ============================================================================

create extension if not exists "pgcrypto";

-- ---------------------------------------------------------------- tables ----
create table if not exists public.ai_chats (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  title text not null default 'New chat',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.ai_messages (
  id uuid primary key default gen_random_uuid(),
  chat_id uuid not null references public.ai_chats (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  role text not null check (role in ('user', 'assistant')),
  content text not null,
  created_at timestamptz not null default now()
);

create table if not exists public.ai_memory (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  key text not null,
  value text not null,
  updated_at timestamptz not null default now(),
  unique (user_id, key)
);

create index if not exists ai_chats_user_idx on public.ai_chats (user_id, updated_at desc);
create index if not exists ai_messages_chat_idx on public.ai_messages (chat_id, created_at);
create index if not exists ai_messages_user_idx on public.ai_messages (user_id, created_at desc);
create index if not exists ai_memory_user_idx on public.ai_memory (user_id);

-- ------------------------------------------------------------------- RLS ----
alter table public.ai_chats enable row level security;
alter table public.ai_messages enable row level security;
alter table public.ai_memory enable row level security;

-- Chats -------------------------------------------------------------------
drop policy if exists "ai_chats select own" on public.ai_chats;
create policy "ai_chats select own" on public.ai_chats
  for select to authenticated
  using (user_id = auth.uid());

drop policy if exists "ai_chats insert own" on public.ai_chats;
create policy "ai_chats insert own" on public.ai_chats
  for insert to authenticated
  with check (user_id = auth.uid());

drop policy if exists "ai_chats update own" on public.ai_chats;
create policy "ai_chats update own" on public.ai_chats
  for update to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

drop policy if exists "ai_chats delete own" on public.ai_chats;
create policy "ai_chats delete own" on public.ai_chats
  for delete to authenticated
  using (user_id = auth.uid());

-- Messages ----------------------------------------------------------------
-- The parent chat must also belong to the caller, so a crafted chat_id from
-- another account cannot receive rows even before the FK runs.
drop policy if exists "ai_messages select own" on public.ai_messages;
create policy "ai_messages select own" on public.ai_messages
  for select to authenticated
  using (
    user_id = auth.uid()
    and exists (
      select 1 from public.ai_chats c
      where c.id = ai_messages.chat_id and c.user_id = auth.uid()
    )
  );

drop policy if exists "ai_messages insert own" on public.ai_messages;
create policy "ai_messages insert own" on public.ai_messages
  for insert to authenticated
  with check (
    user_id = auth.uid()
    and exists (
      select 1 from public.ai_chats c
      where c.id = ai_messages.chat_id and c.user_id = auth.uid()
    )
  );

drop policy if exists "ai_messages update own" on public.ai_messages;
create policy "ai_messages update own" on public.ai_messages
  for update to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

drop policy if exists "ai_messages delete own" on public.ai_messages;
create policy "ai_messages delete own" on public.ai_messages
  for delete to authenticated
  using (user_id = auth.uid());

-- Memory ------------------------------------------------------------------
drop policy if exists "ai_memory select own" on public.ai_memory;
create policy "ai_memory select own" on public.ai_memory
  for select to authenticated
  using (user_id = auth.uid());

drop policy if exists "ai_memory insert own" on public.ai_memory;
create policy "ai_memory insert own" on public.ai_memory
  for insert to authenticated
  with check (user_id = auth.uid());

drop policy if exists "ai_memory update own" on public.ai_memory;
create policy "ai_memory update own" on public.ai_memory
  for update to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

drop policy if exists "ai_memory delete own" on public.ai_memory;
create policy "ai_memory delete own" on public.ai_memory
  for delete to authenticated
  using (user_id = auth.uid());

-- Only signed-in accounts may touch these tables at all: `anon` gets nothing.
revoke all on public.ai_chats from anon;
revoke all on public.ai_messages from anon;
revoke all on public.ai_memory from anon;
grant select, insert, update, delete on public.ai_chats to authenticated;
grant select, insert, update, delete on public.ai_messages to authenticated;
grant select, insert, update, delete on public.ai_memory to authenticated;

-- Keep updated_at honest without trusting the client.
create or replace function public.ai_chats_touch()
returns trigger
language plpgsql
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists ai_chats_touch on public.ai_chats;
create trigger ai_chats_touch
  before update on public.ai_chats
  for each row execute function public.ai_chats_touch();

-- Never let a caller re-point a chat or message at another account.
create or replace function public.ai_guard_owner()
returns trigger
language plpgsql
as $$
begin
  if tg_op = 'UPDATE' and new.user_id <> old.user_id then
    raise exception 'user_id is immutable';
  end if;
  return new;
end;
$$;

drop trigger if exists ai_chats_owner_guard on public.ai_chats;
create trigger ai_chats_owner_guard
  before update on public.ai_chats
  for each row execute function public.ai_guard_owner();

drop trigger if exists ai_messages_owner_guard on public.ai_messages;
create trigger ai_messages_owner_guard
  before update on public.ai_messages
  for each row execute function public.ai_guard_owner();
