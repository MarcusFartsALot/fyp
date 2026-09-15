-- Notebook / QuickNote PDFs and images. Paths: <auth user id>/<document id>/...
-- Keep documents private. These rules also allow upsert and authenticated download.
INSERT INTO storage.buckets (id, name, public)
VALUES ('notebook-files', 'notebook-files', false)
ON CONFLICT (id) DO NOTHING;

DROP POLICY IF EXISTS "notebook_files_read_own" ON storage.objects;
CREATE POLICY "notebook_files_read_own" ON storage.objects
FOR SELECT TO authenticated
USING (bucket_id = 'notebook-files' AND (storage.foldername(name))[1] = (SELECT auth.uid())::text);

DROP POLICY IF EXISTS "notebook_files_insert_own" ON storage.objects;
CREATE POLICY "notebook_files_insert_own" ON storage.objects
FOR INSERT TO authenticated
WITH CHECK (bucket_id = 'notebook-files' AND (storage.foldername(name))[1] = (SELECT auth.uid())::text);

DROP POLICY IF EXISTS "notebook_files_update_own" ON storage.objects;
CREATE POLICY "notebook_files_update_own" ON storage.objects
FOR UPDATE TO authenticated
USING (bucket_id = 'notebook-files' AND (storage.foldername(name))[1] = (SELECT auth.uid())::text)
WITH CHECK (bucket_id = 'notebook-files' AND (storage.foldername(name))[1] = (SELECT auth.uid())::text);

DROP POLICY IF EXISTS "notebook_files_delete_own" ON storage.objects;
CREATE POLICY "notebook_files_delete_own" ON storage.objects
FOR DELETE TO authenticated
USING (bucket_id = 'notebook-files' AND (storage.foldername(name))[1] = (SELECT auth.uid())::text);
