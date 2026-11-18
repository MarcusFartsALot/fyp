-- Version updates are published by the Supabase operator, outside app profiles.
-- Dropping this column also removes its foreign key and supporting index.
alter table public.notification drop column publisher_profile_id;

comment on table public.notification is
    'App-wide updates published through trusted Supabase administrative access. Profiles are recipients only, linked through notification_recipients.';
