-- Only the server-side Edge Function can query account membership. Never grant
-- this RPC to anon/authenticated: the Edge Function verifies Google's token first.
create or replace function public.jm_google_account_state(google_subject text, google_email text)
returns jsonb
language sql stable security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'linked', exists (
      select 1 from auth.identities i
      join auth.users u on u.id = i.user_id
      where i.provider = 'google' and i.provider_id = google_subject
        and u.deleted_at is null
    ),
    'email_account', exists (
      select 1 from auth.users u
      where lower(u.email) = lower(google_email)
        and u.email_confirmed_at is not null and u.deleted_at is null
    )
  );
$$;
revoke all on function public.jm_google_account_state(text, text) from public, anon, authenticated;
grant execute on function public.jm_google_account_state(text, text) to service_role;
