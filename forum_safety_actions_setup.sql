-- نور الهداية: إعداد الحظر والبلاغات وحذف المواضيع بأمان
-- شغّل هذا الملف مرة واحدة في Supabase SQL Editor بصلاحية مالك المشروع.

create table if not exists public.blocks (
  id uuid primary key default gen_random_uuid(),
  blocker_id uuid not null references auth.users(id) on delete cascade,
  blocked_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  constraint blocks_not_self check (blocker_id <> blocked_id),
  constraint blocks_pair_unique unique (blocker_id, blocked_id)
);

create table if not exists public.reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references auth.users(id) on delete cascade,
  target_user_id uuid not null references auth.users(id) on delete cascade,
  reason text not null check (char_length(trim(reason)) between 3 and 1500),
  created_at timestamptz not null default now(),
  constraint reports_not_self check (reporter_id <> target_user_id)
);

-- توافق مع الجداول القديمة إن كانت موجودة مسبقاً.
alter table public.blocks add column if not exists blocker_id uuid references auth.users(id) on delete cascade;
alter table public.blocks add column if not exists blocked_id uuid references auth.users(id) on delete cascade;
alter table public.blocks add column if not exists created_at timestamptz not null default now();
alter table public.reports add column if not exists reporter_id uuid references auth.users(id) on delete cascade;
alter table public.reports add column if not exists target_user_id uuid references auth.users(id) on delete cascade;
alter table public.reports add column if not exists reason text;
alter table public.reports add column if not exists created_at timestamptz not null default now();

create unique index if not exists blocks_pair_unique_idx on public.blocks(blocker_id, blocked_id);
create index if not exists reports_created_at_idx on public.reports(created_at desc);

alter table public.blocks enable row level security;
alter table public.reports enable row level security;

drop policy if exists "members read their own blocks" on public.blocks;
create policy "members read their own blocks" on public.blocks for select to authenticated
using (auth.uid() = blocker_id or auth.uid() = blocked_id);

drop policy if exists "members create own blocks" on public.blocks;
create policy "members create own blocks" on public.blocks for insert to authenticated
with check (auth.uid() = blocker_id and blocker_id <> blocked_id);

drop policy if exists "members remove own blocks" on public.blocks;
create policy "members remove own blocks" on public.blocks for delete to authenticated
using (auth.uid() = blocker_id);

drop policy if exists "members submit own reports" on public.reports;
create policy "members submit own reports" on public.reports for insert to authenticated
with check (auth.uid() = reporter_id and reporter_id <> target_user_id and char_length(trim(reason)) between 3 and 1500);

drop policy if exists "admins read community reports" on public.reports;
create policy "admins read community reports" on public.reports for select to authenticated
using ((auth.jwt()->'app_metadata'->>'role') = 'admin');

-- صاحب الموضوع يحذف موضوعه، والمدير والمشرف المعتمد يحذفان عند الحاجة.
alter table public.posts enable row level security;
drop policy if exists "authors delete own forum posts" on public.posts;
create policy "authors delete own forum posts" on public.posts for delete to authenticated
using (auth.uid() = user_id);
drop policy if exists "forum staff delete posts" on public.posts;
create policy "forum staff delete posts" on public.posts for delete to authenticated
using (
  (auth.jwt()->'app_metadata'->>'role') = 'admin'
  or exists (select 1 from public.forum_staff fs where fs.user_id = auth.uid() and fs.role = 'moderator')
);

grant select, insert, delete on public.blocks to authenticated;
grant insert, select on public.reports to authenticated;
grant delete on public.posts to authenticated;
notify pgrst, 'reload schema';
