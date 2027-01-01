-- إصلاح عرض رتب وألوان أسماء الأعضاء للجميع
-- شغّل هذا الملف مرة واحدة في Supabase SQL Editor.
alter table public.forum_staff enable row level security;
drop policy if exists "forum_staff_read_all_members" on public.forum_staff;
create policy "forum_staff_read_all_members"
on public.forum_staff for select
to authenticated
using (true);

notify pgrst, 'reload schema';
