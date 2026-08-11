-- Rename the global UI scaling preference. Document and notebook font sizes
-- remain stored in their own content payloads.
alter table public.profiles
  rename column font_size to ui_text_scale;

alter table public.profiles
  drop constraint if exists profiles_font_size_check;

alter table public.profiles
  add constraint profiles_ui_text_scale_check
  check (ui_text_scale in ('small', 'medium', 'large', 'x-large'));

-- Theme is a synchronized profile preference. There is intentionally no
-- "system" value; existing and new profiles start in light mode.
alter table public.profiles
  add column theme_mode text not null default 'light';

alter table public.profiles
  add constraint profiles_theme_mode_check
  check (theme_mode in ('light', 'dark'));
