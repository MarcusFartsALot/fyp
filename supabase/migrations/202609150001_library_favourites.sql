-- Use one bookmark flag for library stars. Existing row ownership/RLS remains in effect.
ALTER TABLE public.pages ADD COLUMN IF NOT EXISTS is_bookmarked boolean NOT NULL DEFAULT false;
ALTER TABLE public.folders ADD COLUMN IF NOT EXISTS is_bookmarked boolean NOT NULL DEFAULT false;
