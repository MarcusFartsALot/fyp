-- Store the selected mode, rather than the current OS brightness. Existing
-- profile choices are preserved; new profiles follow the phone by default.
begin;
alter table public.profiles
  drop constraint if exists profiles_theme_mode_check;
alter table public.profiles
  add constraint profiles_theme_mode_check
  check (theme_mode in ('system', 'light', 'dark'));
alter table public.profiles
  alter column theme_mode set default 'system';
commit;
