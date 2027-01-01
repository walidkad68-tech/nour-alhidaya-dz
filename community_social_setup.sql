-- Nour Alhidaya social feed extension
-- Run in Supabase SQL Editor AFTER confirming public.posts exists and posts.id is UUID.
create table if not exists public.community_post_likes (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.posts(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  unique(post_id,user_id)
);
create table if not exists public.community_post_comments (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.posts(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  content text not null check (char_length(content) between 1 and 700),
  created_at timestamptz not null default now()
);
alter table public.community_post_likes enable row level security;
alter table public.community_post_comments enable row level security;
drop policy if exists "likes readable by authenticated" on public.community_post_likes;
create policy "likes readable by authenticated" on public.community_post_likes for select to authenticated using (true);
drop policy if exists "users add own likes" on public.community_post_likes;
create policy "users add own likes" on public.community_post_likes for insert to authenticated with check (auth.uid()=user_id);
drop policy if exists "users remove own likes" on public.community_post_likes;
create policy "users remove own likes" on public.community_post_likes for delete to authenticated using (auth.uid()=user_id);
drop policy if exists "comments readable by authenticated" on public.community_post_comments;
create policy "comments readable by authenticated" on public.community_post_comments for select to authenticated using (true);
drop policy if exists "users add own comments" on public.community_post_comments;
create policy "users add own comments" on public.community_post_comments for insert to authenticated with check (auth.uid()=user_id);
drop policy if exists "users delete own comments or admin" on public.community_post_comments;
create policy "users delete own comments or admin" on public.community_post_comments for delete to authenticated using (auth.uid()=user_id or (auth.jwt()->'app_metadata'->>'role')='admin');
-- Permit only a trusted server-assigned app_metadata role to delete posts from the admin panel.
drop policy if exists "admins delete community posts" on public.posts;
create policy "admins delete community posts" on public.posts for delete to authenticated using ((auth.jwt()->'app_metadata'->>'role')='admin');
-- Client privileges for the new tables (RLS above still limits rows).
grant select, insert, delete on public.community_post_likes to authenticated;
grant select, insert, delete on public.community_post_comments to authenticated;
-- Admin-only review access to the existing reports table.
drop policy if exists "admins read community reports" on public.reports;
create policy "admins read community reports" on public.reports
for select to authenticated
using ((auth.jwt()->'app_metadata'->>'role')='admin');

-- Forum categories: every new post is saved under a named religious section.
alter table public.posts
  add column if not exists category text not null default 'العقيدة';

-- Keep category values within the forum's supported sections.
do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'posts_forum_category_check'
      and conrelid = 'public.posts'::regclass
  ) then
    alter table public.posts
      add constraint posts_forum_category_check check (
        category in (
          'العقيدة','التوحيد','أركان الإيمان','أركان الإسلام','القرآن وعلومه',
          'الحديث والسنة','السيرة النبوية','الفقه والعبادات','الصلاة',
          'الصيام والزكاة','الأخلاق والآداب','الدعوة والحوار','قصص وعبر','أسئلة ومناقشات'
        )
      );
  end if;
end $$;
