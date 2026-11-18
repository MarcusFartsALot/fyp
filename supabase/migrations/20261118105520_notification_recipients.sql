create table public.notification_recipients (
    notification_id uuid not null references public.notification(id) on delete cascade,
    profile_id uuid not null references public.profiles(id) on delete cascade,
    read_at timestamptz,
    primary key (notification_id, profile_id)
);

comment on table public.notification_recipients is
    'One inbox record for each profile and broadcast notification. A null read_at means unread.';

create index notification_recipients_profile_idx
    on public.notification_recipients (profile_id, notification_id);

alter table public.notification_recipients enable row level security;
revoke all on public.notification_recipients from public, anon, authenticated;
grant select on public.notification_recipients to authenticated;
grant update (read_at) on public.notification_recipients to authenticated;
grant select, insert, update, delete on public.notification_recipients to service_role;

create policy "Profiles can read their own notification receipts"
    on public.notification_recipients for select to authenticated
    using (
        profile_id = (select auth.uid())
        and not coalesce((select (auth.jwt()->>'is_anonymous')::boolean), false)
    );

create policy "Profiles can mark their own notifications read"
    on public.notification_recipients for update to authenticated
    using (
        profile_id = (select auth.uid())
        and not coalesce((select (auth.jwt()->>'is_anonymous')::boolean), false)
    )
    with check (
        profile_id = (select auth.uid())
        and not coalesce((select (auth.jwt()->>'is_anonymous')::boolean), false)
    );

create schema if not exists private;

-- These trigger-only functions must create receipts for other profiles when
-- trusted administrative publishing or profile creation occurs.
create function private.distribute_notification()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    -- Serialize broadcasts with concurrent profile provisioning.
    perform pg_catalog.pg_advisory_xact_lock(749083112347::bigint);
    insert into public.notification_recipients (notification_id, profile_id)
    select new.id, id from public.profiles
    on conflict do nothing;
    return new;
end;
$$;

create function private.provision_profile_notifications()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    perform pg_catalog.pg_advisory_xact_lock(749083112347::bigint);
    insert into public.notification_recipients (notification_id, profile_id)
    select id, new.id from public.notification
    on conflict do nothing;
    return new;
end;
$$;

revoke all on function private.distribute_notification() from public, anon, authenticated;
revoke all on function private.provision_profile_notifications() from public, anon, authenticated;

create trigger notification_distribute_after_insert
    after insert on public.notification
    for each row execute function private.distribute_notification();

create trigger profile_provision_notifications_after_insert
    after insert on public.profiles
    for each row execute function private.provision_profile_notifications();

insert into public.notification_recipients (notification_id, profile_id)
select notification.id, profiles.id
from public.notification cross join public.profiles
on conflict do nothing;

alter publication supabase_realtime add table public.notification_recipients;
