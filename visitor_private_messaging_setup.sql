-- نور الهداية: تفعيل الدردشة والرسائل الخاصة بين الأعضاء
-- شغّل هذا الملف مرة واحدة في Supabase SQL Editor بصلاحية مالك المشروع.
-- لا يحذف أي حساب أو منشور أو رسالة موجودة.

create table if not exists public.visitor_dm_conversations (
  id uuid primary key default gen_random_uuid(),
  user_a uuid not null references auth.users(id) on delete cascade,
  user_b uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  last_message_at timestamptz not null default now(),
  constraint visitor_dm_distinct_users check (user_a <> user_b),
  constraint visitor_dm_canonical_pair check (user_a < user_b),
  constraint visitor_dm_unique_pair unique (user_a, user_b)
);

create table if not exists public.visitor_dm_messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.visitor_dm_conversations(id) on delete cascade,
  sender_id uuid not null references auth.users(id) on delete cascade,
  content text not null check (char_length(trim(content)) between 1 and 2000),
  created_at timestamptz not null default now()
);

create index if not exists visitor_dm_conversations_user_a_idx
  on public.visitor_dm_conversations(user_a, last_message_at desc);
create index if not exists visitor_dm_conversations_user_b_idx
  on public.visitor_dm_conversations(user_b, last_message_at desc);
create index if not exists visitor_dm_messages_conversation_created_idx
  on public.visitor_dm_messages(conversation_id, created_at);

alter table public.visitor_dm_conversations enable row level security;
alter table public.visitor_dm_messages enable row level security;

drop policy if exists "DM participants read conversations" on public.visitor_dm_conversations;
create policy "DM participants read conversations"
on public.visitor_dm_conversations for select to authenticated
using (auth.uid() = user_a or auth.uid() = user_b);

drop policy if exists "DM members create own conversation" on public.visitor_dm_conversations;
create policy "DM members create own conversation"
on public.visitor_dm_conversations for insert to authenticated
with check (
  auth.uid() = user_a
  or auth.uid() = user_b
);

drop policy if exists "DM participants read messages" on public.visitor_dm_messages;
create policy "DM participants read messages"
on public.visitor_dm_messages for select to authenticated
using (
  exists (
    select 1 from public.visitor_dm_conversations c
    where c.id = conversation_id
      and (auth.uid() = c.user_a or auth.uid() = c.user_b)
  )
);

drop policy if exists "DM participants send as themselves" on public.visitor_dm_messages;
create policy "DM participants send as themselves"
on public.visitor_dm_messages for insert to authenticated
with check (
  sender_id = auth.uid()
  and char_length(trim(content)) between 1 and 2000
  and exists (
    select 1 from public.visitor_dm_conversations c
    where c.id = conversation_id
      and (auth.uid() = c.user_a or auth.uid() = c.user_b)
  )
);

grant select, insert on public.visitor_dm_conversations to authenticated;
grant select, insert on public.visitor_dm_messages to authenticated;

create or replace function public.visitor_dm_touch_conversation()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.visitor_dm_conversations
     set last_message_at = new.created_at
   where id = new.conversation_id;
  return new;
end;
$$;

drop trigger if exists visitor_dm_touch_conversation_trigger on public.visitor_dm_messages;
create trigger visitor_dm_touch_conversation_trigger
after insert on public.visitor_dm_messages
for each row execute function public.visitor_dm_touch_conversation();

-- تفعيل التحديث الفوري للدردشة إن كانت Supabase Realtime publication موجودة.
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    if not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime'
        and schemaname = 'public'
        and tablename = 'visitor_dm_messages'
    ) then
      alter publication supabase_realtime add table public.visitor_dm_messages;
    end if;
  end if;
end $$;

notify pgrst, 'reload schema';


-- نور الهداية: حالة اتصال الأعضاء للمراسلات الخاصة
-- شغّل مرة واحدة في Supabase SQL Editor.
create table if not exists public.visitor_member_presence (
  user_id uuid primary key references auth.users(id) on delete cascade,
  last_seen timestamptz not null default now()
);
alter table public.visitor_member_presence enable row level security;
drop policy if exists "members can read presence" on public.visitor_member_presence;
create policy "members can read presence" on public.visitor_member_presence for select to authenticated using (true);
drop policy if exists "members insert own presence" on public.visitor_member_presence;
create policy "members insert own presence" on public.visitor_member_presence for insert to authenticated with check (user_id = auth.uid());
drop policy if exists "members update own presence" on public.visitor_member_presence;
create policy "members update own presence" on public.visitor_member_presence for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
grant select, insert, update on public.visitor_member_presence to authenticated;
notify pgrst, 'reload schema';
