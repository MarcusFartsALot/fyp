-- Run this entire file in the Supabase SQL Editor for this app's project.
-- Preserve existing document/folder stars while switching to is_favourite.
-- Safe to rerun; works whether the earlier bookmark migration ran or not.
BEGIN;

DO $migration$
DECLARE
  target_table text;
  has_bookmark boolean;
  has_favourite boolean;
BEGIN
  FOREACH target_table IN ARRAY ARRAY['pages', 'folders'] LOOP
    SELECT EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = target_table
        AND column_name = 'is_bookmarked'
    ) INTO has_bookmark;
    SELECT EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = target_table
        AND column_name = 'is_favourite'
    ) INTO has_favourite;

    IF has_bookmark AND NOT has_favourite THEN
      EXECUTE format('ALTER TABLE public.%I RENAME COLUMN is_bookmarked TO is_favourite', target_table);
    ELSIF NOT has_favourite THEN
      EXECUTE format('ALTER TABLE public.%I ADD COLUMN is_favourite boolean NOT NULL DEFAULT false', target_table);
    ELSIF has_bookmark THEN
      -- If both names already exist, keep every starred item before retiring
      -- the obsolete field. No CASCADE: dependent views are not removed.
      EXECUTE format('UPDATE public.%I SET is_favourite = COALESCE(is_favourite, false) OR COALESCE(is_bookmarked, false)', target_table);
      EXECUTE format('ALTER TABLE public.%I DROP COLUMN is_bookmarked', target_table);
    END IF;

    EXECUTE format('UPDATE public.%I SET is_favourite = false WHERE is_favourite IS NULL', target_table);
    EXECUTE format('ALTER TABLE public.%I ALTER COLUMN is_favourite SET DEFAULT false', target_table);
    EXECUTE format('ALTER TABLE public.%I ALTER COLUMN is_favourite SET NOT NULL', target_table);
  END LOOP;
END;
$migration$;

-- Existing ownership/RLS policies remain unchanged.
NOTIFY pgrst, 'reload schema';
COMMIT;

-- Both rows should report boolean, NO, and false.
SELECT table_name, column_name, data_type, is_nullable, column_default
FROM information_schema.columns
WHERE table_schema = 'public'
  AND table_name IN ('pages', 'folders')
  AND column_name = 'is_favourite'
ORDER BY table_name;
