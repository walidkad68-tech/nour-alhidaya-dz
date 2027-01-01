-- نور الهداية: دردشة الأعضاء والاتصال الخاص بالإدارة
-- شغّل هذا الملف مرة واحدة في Supabase SQL Editor بصلاحية مالك المشروع.
-- لا يحذف أي بيانات موجودة.
create table if not exists public.visitor_public_chat (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references auth.users(id) on delete cascade,
 display_name text not null default 'عضو',
 content text not null check (char_length(trim(content)) between 1 and 1000),
 created_at timestamptz not null default now()
);
create index if not exists visitor_public_chat_created_idx on public.visitor_public_chat(created_at desc);
alter table public.visitor_public_chat enable row level security;
drop policy if exists "members read public chat" on public.visitor_public_chat;
create policy "members read public chat" on public.visitor_public_chat for select to authenticated using (true);
drop policy if exists "members send public chat as themselves" on public.visitor_public_chat;
create policy "members send public chat as themselves" on public.visitor_public_chat for insert to authenticated with check (user_id=auth.uid() and char_length(trim(content)) between 1 and 1000);
grant select, insert on public.visitor_public_chat to authenticated;

create table if not exists public.visitor_admin_contact (
 id uuid primary key default gen_random_uuid(),
 sender_id uuid not null references auth.users(id) on delete cascade,
 content text not null check (char_length(trim(content)) between 2 and 2000),
 admin_reply text,
 admin_replied_at timestamptz,
 created_at timestamptz not null default now()
);
create index if not exists visitor_admin_contact_sender_idx on public.visitor_admin_contact(sender_id,created_at desc);
alter table public.visitor_admin_contact enable row level security;
drop policy if exists "members read own admin contact messages" on public.visitor_admin_contact;
create policy "members read own admin contact messages" on public.visitor_admin_contact for select to authenticated using (sender_id=auth.uid() or coalesce(auth.jwt()->'app_metadata'->>'role','')='admin');
drop policy if exists "members send admin contact messages" on public.visitor_admin_contact;
create policy "members send admin contact messages" on public.visitor_admin_contact for insert to authenticated with check (sender_id=auth.uid() and char_length(trim(content)) between 2 and 2000);
drop policy if exists "admins reply to contact messages" on public.visitor_admin_contact;
create policy "admins reply to contact messages" on public.visitor_admin_contact for update to authenticated using (coalesce(auth.jwt()->'app_metadata'->>'role','')='admin') with check (coalesce(auth.jwt()->'app_metadata'->>'role','')='admin');
grant select, insert on public.visitor_admin_contact to authenticated;
grant update (admin_reply,admin_replied_at) on public.visitor_admin_contact to authenticated;

do $$ begin
 if exists(select 1 from pg_publication where pubname='supabase_realtime') then
  if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='visitor_public_chat') then alter publication supabase_realtime add table public.visitor_public_chat; end if;
 end if;
end $$;
notify pgrst,'reload schema';
