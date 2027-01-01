-- نور الهداية: إضافات المنتدى المتقدمة
-- إضافة آمنة فوق الجداول الحالية. لا تحذف أي بيانات.

-- الردود المتداخلة على التعليقات القديمة والجديدة
alter table public.community_post_comments
  add column if not exists parent_comment_id uuid references public.community_post_comments(id) on delete cascade;
create index if not exists community_post_comments_parent_idx
  on public.community_post_comments(parent_comment_id,created_at);

-- 1) المفضلة
create table if not exists public.community_post_bookmarks (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.posts(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  unique(post_id,user_id)
);
create index if not exists community_post_bookmarks_user_idx
  on public.community_post_bookmarks(user_id,created_at desc);
alter table public.community_post_bookmarks enable row level security;
drop policy if exists "members read own bookmarks" on public.community_post_bookmarks;
create policy "members read own bookmarks" on public.community_post_bookmarks
  for select to authenticated using ((select auth.uid())=user_id);
drop policy if exists "members add own bookmarks" on public.community_post_bookmarks;
create policy "members add own bookmarks" on public.community_post_bookmarks
  for insert to authenticated with check ((select auth.uid())=user_id);
drop policy if exists "members remove own bookmarks" on public.community_post_bookmarks;
create policy "members remove own bookmarks" on public.community_post_bookmarks
  for delete to authenticated using ((select auth.uid())=user_id);
grant select,insert,delete on public.community_post_bookmarks to authenticated;

-- 2) تثبيت المواضيع: التثبيت والتعديل الإداري للمدير فقط
alter table public.posts add column if not exists is_pinned boolean not null default false;
drop policy if exists "admins can pin forum posts" on public.posts;
create policy "admins can pin forum posts" on public.posts
  for update to authenticated
  using ((select auth.jwt()->'app_metadata'->>'role')='admin')
  with check ((select auth.jwt()->'app_metadata'->>'role')='admin');

-- 3) النقاط والإحصائيات
create table if not exists public.forum_member_points (
  user_id uuid primary key references auth.users(id) on delete cascade,
  points integer not null default 0 check(points>=0),
  posts_count integer not null default 0 check(posts_count>=0),
  comments_count integer not null default 0 check(comments_count>=0),
  likes_received integer not null default 0 check(likes_received>=0),
  updated_at timestamptz not null default now()
);
alter table public.forum_member_points enable row level security;
drop policy if exists "members can read forum points" on public.forum_member_points;
create policy "members can read forum points" on public.forum_member_points
  for select to authenticated using (true);
grant select on public.forum_member_points to authenticated;

-- إشعارات مستقلة لتفاعلات posts الحالية، حتى لا نخلطها مع forum_notifications القديمة المرتبطة بـ forum_topics.
create table if not exists public.community_notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  actor_id uuid references auth.users(id) on delete set null,
  post_id uuid references public.posts(id) on delete cascade,
  comment_id uuid references public.community_post_comments(id) on delete cascade,
  kind text not null check(kind in ('like','comment','reply','system')),
  message text not null check(char_length(message) between 1 and 500),
  is_read boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists community_notifications_user_idx
  on public.community_notifications(user_id,created_at desc);
alter table public.community_notifications enable row level security;
drop policy if exists "members read own community notifications" on public.community_notifications;
create policy "members read own community notifications" on public.community_notifications
  for select to authenticated using((select auth.uid())=user_id);
drop policy if exists "members mark own community notifications" on public.community_notifications;
create policy "members mark own community notifications" on public.community_notifications
  for update to authenticated using((select auth.uid())=user_id)
  with check((select auth.uid())=user_id);
revoke update on public.community_notifications from authenticated;
grant select on public.community_notifications to authenticated;
grant update(is_read) on public.community_notifications to authenticated;

-- دوال داخل schema غير مكشوف للـ Data API، ولا تمنح صلاحية تنفيذ للعموم.
create schema if not exists nh_private;
revoke all on schema nh_private from public, anon, authenticated;

create or replace function nh_private.bump_forum_points(
  p_user uuid, p_points integer, p_post integer default 0,
  p_comment integer default 0, p_like integer default 0
) returns void
language plpgsql security definer
set search_path = pg_catalog, public
as $$
begin
  if p_user is null then return; end if;
  insert into public.forum_member_points(user_id,points,posts_count,comments_count,likes_received,updated_at)
  values(p_user,greatest(p_points,0),greatest(p_post,0),greatest(p_comment,0),greatest(p_like,0),now())
  on conflict(user_id) do update set
    points=greatest(0,public.forum_member_points.points+p_points),
    posts_count=greatest(0,public.forum_member_points.posts_count+p_post),
    comments_count=greatest(0,public.forum_member_points.comments_count+p_comment),
    likes_received=greatest(0,public.forum_member_points.likes_received+p_like),
    updated_at=now();
end $$;
revoke all on function nh_private.bump_forum_points(uuid,integer,integer,integer,integer) from public, anon, authenticated;

create or replace function nh_private.on_forum_post_created()
returns trigger language plpgsql security definer
set search_path = pg_catalog, public
as $$ begin
  perform nh_private.bump_forum_points(new.user_id,10,1,0,0);
  return new;
end $$;
revoke all on function nh_private.on_forum_post_created() from public, anon, authenticated;
drop trigger if exists nh_forum_post_points on public.posts;
create trigger nh_forum_post_points after insert on public.posts
for each row execute function nh_private.on_forum_post_created();

create or replace function nh_private.on_forum_comment_created()
returns trigger language plpgsql security definer
set search_path = pg_catalog, public
as $$ begin
  perform nh_private.bump_forum_points(new.user_id,2,0,1,0);
  insert into public.community_notifications(user_id,actor_id,post_id,comment_id,kind,message)
  select p.user_id,new.user_id,new.post_id,new.id,case when new.parent_comment_id is null then 'comment' else 'reply' end,case when new.parent_comment_id is null then 'تعليق جديد على موضوعك' else 'رد جديد على تعليق في موضوعك' end
  from public.posts p where p.id=new.post_id and p.user_id<>new.user_id;
  return new;
end $$;
revoke all on function nh_private.on_forum_comment_created() from public, anon, authenticated;
drop trigger if exists nh_forum_comment_points_notify on public.community_post_comments;
create trigger nh_forum_comment_points_notify after insert on public.community_post_comments
for each row execute function nh_private.on_forum_comment_created();

create or replace function nh_private.on_forum_like_created()
returns trigger language plpgsql security definer
set search_path = pg_catalog, public
as $$ begin
  update public.forum_member_points s set likes_received=s.likes_received+1,points=s.points+1,updated_at=now()
  from public.posts p where p.id=new.post_id and p.user_id=s.user_id and p.user_id<>new.user_id;
  insert into public.forum_member_points(user_id,points,likes_received)
  select p.user_id,1,1 from public.posts p where p.id=new.post_id and p.user_id<>new.user_id
  on conflict(user_id) do nothing;
  insert into public.community_notifications(user_id,actor_id,post_id,kind,message)
  select p.user_id,new.user_id,new.post_id,'like','إعجاب جديد بموضوعك'
  from public.posts p where p.id=new.post_id and p.user_id<>new.user_id;
  return new;
end $$;
revoke all on function nh_private.on_forum_like_created() from public, anon, authenticated;
drop trigger if exists nh_forum_like_points_notify on public.community_post_likes;
create trigger nh_forum_like_points_notify after insert on public.community_post_likes
for each row execute function nh_private.on_forum_like_created();

create or replace function nh_private.on_forum_like_deleted()
returns trigger language plpgsql security definer
set search_path = pg_catalog, public
as $$ begin
  update public.forum_member_points s set likes_received=greatest(0,s.likes_received-1),points=greatest(0,s.points-1),updated_at=now()
  from public.posts p where p.id=old.post_id and p.user_id=s.user_id and p.user_id<>old.user_id;
  return old;
end $$;
revoke all on function nh_private.on_forum_like_deleted() from public, anon, authenticated;
drop trigger if exists nh_forum_like_points_delete on public.community_post_likes;
create trigger nh_forum_like_points_delete after delete on public.community_post_likes
for each row execute function nh_private.on_forum_like_deleted();


-- Backfill points for existing members without overwriting any existing totals.
insert into public.forum_member_points(user_id,points,posts_count,comments_count,likes_received,updated_at)
select u.user_id,
       coalesce(pc.posts_count,0)*10 + coalesce(cc.comments_count,0)*2 + coalesce(lc.likes_received,0),
       coalesce(pc.posts_count,0),coalesce(cc.comments_count,0),coalesce(lc.likes_received,0),now()
from (select id as user_id from auth.users) u
left join (select user_id,count(*)::integer posts_count from public.posts group by user_id) pc on pc.user_id=u.user_id
left join (select user_id,count(*)::integer comments_count from public.community_post_comments group by user_id) cc on cc.user_id=u.user_id
left join (select p.user_id,count(*)::integer likes_received from public.community_post_likes l join public.posts p on p.id=l.post_id group by p.user_id) lc on lc.user_id=u.user_id
on conflict(user_id) do nothing;

-- 4) الإشعارات الاجتماعية محفوظة في community_notifications؛ جدول forum_notifications القديم لم يتغير.

-- 5) استطلاعات الرأي
create table if not exists public.forum_polls (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null unique references public.posts(id) on delete cascade,
  creator_id uuid not null references auth.users(id) on delete cascade,
  question text not null check(char_length(trim(question)) between 3 and 400),
  is_active boolean not null default true,
  ends_at timestamptz,
  created_at timestamptz not null default now()
);
create table if not exists public.forum_poll_options (
  id uuid primary key default gen_random_uuid(),
  poll_id uuid not null references public.forum_polls(id) on delete cascade,
  option_text text not null check(char_length(trim(option_text)) between 1 and 200),
  created_at timestamptz not null default now(),
  unique(poll_id,id)
);
create table if not exists public.forum_poll_votes (
  id uuid primary key default gen_random_uuid(),
  poll_id uuid not null references public.forum_polls(id) on delete cascade,
  option_id uuid not null,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  unique(poll_id,user_id),
  foreign key(poll_id,option_id) references public.forum_poll_options(poll_id,id) on delete cascade
);
create index if not exists forum_poll_votes_poll_idx on public.forum_poll_votes(poll_id);

alter table public.forum_polls enable row level security;
alter table public.forum_poll_options enable row level security;
alter table public.forum_poll_votes enable row level security;
drop policy if exists "polls public read" on public.forum_polls;
create policy "polls public read" on public.forum_polls for select to anon,authenticated using(true);
drop policy if exists "poll creator creates poll" on public.forum_polls;
create policy "poll creator creates poll" on public.forum_polls for insert to authenticated with check((select auth.uid())=creator_id);
drop policy if exists "poll creator deletes poll" on public.forum_polls;
create policy "poll creator deletes poll" on public.forum_polls for delete to authenticated
using((select auth.uid())=creator_id or (select auth.jwt()->'app_metadata'->>'role')='admin');
drop policy if exists "poll creator manages poll" on public.forum_polls;
create policy "poll creator manages poll" on public.forum_polls for update to authenticated
using((select auth.uid())=creator_id or (select auth.jwt()->'app_metadata'->>'role')='admin')
with check((select auth.uid())=creator_id or (select auth.jwt()->'app_metadata'->>'role')='admin');
drop policy if exists "poll options public read" on public.forum_poll_options;
create policy "poll options public read" on public.forum_poll_options for select to anon,authenticated using(true);
drop policy if exists "poll creator adds options" on public.forum_poll_options;
create policy "poll creator adds options" on public.forum_poll_options for insert to authenticated
with check(exists(select 1 from public.forum_polls p where p.id=poll_id and p.creator_id=(select auth.uid())));
drop policy if exists "votes public read" on public.forum_poll_votes;
create policy "votes readable by signed in members" on public.forum_poll_votes for select to authenticated using(true);
drop policy if exists "members vote once" on public.forum_poll_votes;
create policy "members vote once" on public.forum_poll_votes for insert to authenticated
with check((select auth.uid())=user_id and exists(
  select 1 from public.forum_polls p join public.forum_poll_options o on o.poll_id=p.id
  where p.id=forum_poll_votes.poll_id and o.id=forum_poll_votes.option_id and p.is_active=true
  and (p.ends_at is null or p.ends_at>now())
));
grant select on public.forum_polls,public.forum_poll_options,public.forum_poll_votes to anon,authenticated;
grant insert,update,delete on public.forum_polls to authenticated;
grant insert,delete on public.forum_poll_options to authenticated;
grant insert on public.forum_poll_votes to authenticated;

-- 6) البحث يعتمد على title/content/category الموجودة، لا يحتاج جدولاً جديداً.
-- 7) تفعيل realtime للجداول الإضافية إن لم تكن منشورة مسبقاً.
do $$ begin
  if exists(select 1 from pg_publication where pubname='supabase_realtime') then
    if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='community_notifications') then
      alter publication supabase_realtime add table public.community_notifications;
    end if;
  end if;
exception when duplicate_object then null;
end $$;

notify pgrst,'reload schema';
