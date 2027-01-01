-- Nour Alhidaya forum editor compatibility and image storage
-- Idempotent: safe to run again on the configured project.
alter table public.posts
  add column if not exists category text not null default 'العقيدة',
  add column if not exists title text not null default '';
create index if not exists posts_created_at_idx on public.posts (created_at desc);

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('forum-post-images', 'forum-post-images', true, 5242880,
        array['image/jpeg','image/png','image/webp','image/gif'])
on conflict (id) do update set
  public = true,
  file_size_limit = 5242880,
  allowed_mime_types = array['image/jpeg','image/png','image/webp','image/gif'];

drop policy if exists "Forum post images are public" on storage.objects;
create policy "Forum post images are public"
on storage.objects for select to public
using (bucket_id = 'forum-post-images');

drop policy if exists "Members upload forum post images" on storage.objects;
create policy "Members upload forum post images"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'forum-post-images'
  and (storage.foldername(name))[1] = (select auth.uid())::text
);

notify pgrst, 'reload schema';

-- Allow authors to edit their own topics; forum admins/moderators can edit all.
drop policy if exists "authors update own forum posts" on public.posts;
create policy "authors update own forum posts"
on public.posts for update to authenticated
using (auth.uid() = user_id)
with check (auth.uid() = user_id);

drop policy if exists "forum staff update posts" on public.posts;
create policy "forum staff update posts"
on public.posts for update to authenticated
using (
  (auth.jwt()->'app_metadata'->>'role') = 'admin'
  or exists (
    select 1 from public.forum_staff fs
    where fs.user_id = auth.uid() and fs.role = 'moderator'
  )
)
with check (
  (auth.jwt()->'app_metadata'->>'role') = 'admin'
  or exists (
    select 1 from public.forum_staff fs
    where fs.user_id = auth.uid() and fs.role = 'moderator'
  )
);

grant update (title, content) on public.posts to authenticated;
notify pgrst, 'reload schema';
