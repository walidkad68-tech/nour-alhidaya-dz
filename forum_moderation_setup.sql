-- Nour Alhidaya: secure forum moderators and post deletion
-- Run once in Supabase SQL Editor as project owner.

create table if not exists public.forum_staff (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null default 'moderator' check (role in ('moderator')),
  created_at timestamptz not null default now()
);
alter table public.forum_staff enable row level security;
drop policy if exists "forum staff can read own role or admin reads all" on public.forum_staff;
create policy "forum staff can read own role or admin reads all"
on public.forum_staff for select to authenticated
using (user_id = auth.uid() or (auth.jwt()->'app_metadata'->>'role') = 'admin');

-- Only a trusted account whose app_metadata.role is admin can appoint/remove moderators.
create or replace function public.set_forum_moderator(target_user_id uuid, enabled boolean)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if coalesce(auth.jwt()->'app_metadata'->>'role','') <> 'admin' then
    raise exception 'Only a forum administrator can manage moderators';
  end if;
  if target_user_id is null then
    raise exception 'A user id is required';
  end if;
  if enabled then
    insert into public.forum_staff(user_id, role)
    values (target_user_id, 'moderator')
    on conflict (user_id) do update set role = 'moderator';
  else
    delete from public.forum_staff where user_id = target_user_id;
  end if;
end;
$$;
revoke all on function public.set_forum_moderator(uuid, boolean) from public;
grant execute on function public.set_forum_moderator(uuid, boolean) to authenticated;
grant select on public.forum_staff to authenticated;

-- Authors can delete their own topics. Admins and appointed moderators can delete any topic.
drop policy if exists "authors delete own forum posts" on public.posts;
create policy "authors delete own forum posts"
on public.posts for delete to authenticated
using (auth.uid() = user_id);
drop policy if exists "forum staff delete posts" on public.posts;
create policy "forum staff delete posts"
on public.posts for delete to authenticated
using (
  (auth.jwt()->'app_metadata'->>'role') = 'admin'
  or exists (
    select 1 from public.forum_staff fs
    where fs.user_id = auth.uid() and fs.role = 'moderator'
  )
);

notify pgrst, 'reload schema';
