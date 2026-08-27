begin;

-- Preserve existing user intent before narrowing the allowed values.
update public.profiles
set
  ui_text_scale = 'large',
  updated_at = timezone('utc'::text, now())
where ui_text_scale = 'x-large';

alter table public.profiles
  drop constraint if exists profiles_ui_text_scale_check;

alter table public.profiles
  add constraint profiles_ui_text_scale_check
  check (ui_text_scale in ('small', 'medium', 'large'));

commit;
