create table public.app_announcements (
    id uuid primary key default gen_random_uuid(),
    title text not null check (char_length(btrim(title)) between 1 and 120),
    body text not null check (char_length(btrim(body)) between 1 and 4000),
    published_at timestamptz not null default now()
);

comment on table public.app_announcements is
    'Developer announcements published to all signed-in J&M Notes accounts. Insert using the Supabase dashboard.';

create index app_announcements_published_idx
    on public.app_announcements (published_at desc, id desc);

alter table public.app_announcements enable row level security;
revoke all on public.app_announcements from public, anon, authenticated;
grant select on public.app_announcements to authenticated;
grant select, insert, update, delete on public.app_announcements to service_role;

create policy "Signed-in users can read announcements"
    on public.app_announcements for select to authenticated
    using (
        (select auth.uid()) is not null
        and not coalesce((select (auth.jwt()->>'is_anonymous')::boolean), false)
    );

alter publication supabase_realtime add table public.app_announcements;
