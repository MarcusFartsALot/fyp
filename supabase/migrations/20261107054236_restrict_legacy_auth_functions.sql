-- Current clients use Supabase Auth and the verified Google account check.
-- These old RPCs reveal whether an arbitrary email is registered.
revoke execute on function public.check_if_email_exists(text),
  public.check_user_exists(text), public.handle_new_user()
  from public, anon, authenticated;

-- Keep the profile trigger and legacy functions available to their internal
-- callers. Their existing definitions qualify application relations.
alter function public.handle_new_user() set search_path = '';
alter function public.check_if_email_exists(text) set search_path = '';
alter function public.check_user_exists(text) set search_path = '';
alter function public.update_updated_at_column() set search_path = '';
alter function public.check_notebook_depth() set search_path = '';
alter function public.set_structured_note_version() set search_path = '';
alter function public.set_updated_at() set search_path = '';
