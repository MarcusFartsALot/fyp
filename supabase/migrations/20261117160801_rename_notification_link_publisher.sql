alter table public.app_announcements rename to notification;

alter table public.notification
    rename constraint app_announcements_pkey to notification_pkey;

alter index public.app_announcements_published_idx rename to notification_published_idx;

alter table public.notification
    add column publisher_profile_id uuid
        references public.profiles(id) on delete set null;

create index notification_publisher_profile_idx
    on public.notification (publisher_profile_id)
    where publisher_profile_id is not null;

comment on column public.notification.publisher_profile_id is
    'Profile that published the notification. Optional for system and historical posts. This does not restrict the broadcast audience.';
