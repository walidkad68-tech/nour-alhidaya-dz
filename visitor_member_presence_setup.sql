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
