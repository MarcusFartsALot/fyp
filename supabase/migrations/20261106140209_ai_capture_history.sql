-- AI study-note history. Existing editor data is retained.
alter table public.capture_sessions alter column page_id set not null;
alter table public.image_captures alter column page_id set not null;
alter table public.image_captures alter column capture_session_id set not null;
alter table public.audio_captures alter column page_id set not null;
alter table public.audio_captures alter column capture_session_id set not null;
alter table public.structured_notes alter column page_id set not null;
alter table public.capture_sessions add constraint capture_session_page_unique unique (id, page_id);
alter table public.image_captures add column source_type text
  check (source_type in ('camera', 'gallery', 'glasses'));
alter table public.structured_notes add column capture_session_id uuid;
alter table public.image_captures add constraint image_capture_same_page
  foreign key (capture_session_id, page_id) references public.capture_sessions(id, page_id) on delete cascade;
alter table public.audio_captures add constraint audio_capture_same_page
  foreign key (capture_session_id, page_id) references public.capture_sessions(id, page_id) on delete cascade;
alter table public.structured_notes add constraint structured_note_same_page
  foreign key (capture_session_id, page_id) references public.capture_sessions(id, page_id) on delete cascade;
create index capture_sessions_page_idx on public.capture_sessions(page_id);
create index image_captures_session_idx on public.image_captures(capture_session_id, sequence_order);
create index image_captures_page_idx on public.image_captures(page_id);
create index audio_captures_session_idx on public.audio_captures(capture_session_id, sequence_order);
create index audio_captures_page_idx on public.audio_captures(page_id);
create unique index structured_notes_session_unique on public.structured_notes(capture_session_id)
  where capture_session_id is not null;
create unique index structured_notes_current_unique on public.structured_notes(page_id)
  where is_current and deleted_at is null;
create unique index structured_notes_version_unique on public.structured_notes(page_id, version_number);
create index folders_user_idx on public.folders(user_id);

-- Ownership follows the page, including all editor subtypes. A client cannot
-- attach its own page to another user's folder, or read another user's history.
alter table public.folders enable row level security;
create policy folders_owner on public.folders for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
alter table public.pages enable row level security;
create policy pages_owner on public.pages for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()) and (folder_id is null or exists
    (select 1 from public.folders f where f.id = folder_id and f.user_id = (select auth.uid()))));

do $policies$
declare t text;
begin
  foreach t in array array['notebooks','text_documents','quicknotes','capture_sessions','image_captures','audio_captures','structured_notes'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('create policy %I on public.%I for all to authenticated using
      (exists (select 1 from public.pages p where p.id = page_id and p.user_id = (select auth.uid())))
      with check (exists (select 1 from public.pages p where p.id = page_id and p.user_id = (select auth.uid())))',
      t || '_owner', t);
  end loop;
end $policies$;
alter table public.notebook_pages enable row level security;
create policy notebook_pages_owner on public.notebook_pages for all to authenticated
  using (exists (select 1 from public.pages p where p.id = notebook_id and p.user_id = (select auth.uid())))
  with check (exists (select 1 from public.pages p where p.id = notebook_id and p.user_id = (select auth.uid())));

revoke all on public.folders, public.pages, public.notebooks, public.notebook_pages,
  public.text_documents, public.quicknotes, public.capture_sessions, public.image_captures,
  public.audio_captures, public.structured_notes from anon;
revoke truncate, references, trigger on public.folders, public.pages, public.notebooks, public.notebook_pages,
  public.text_documents, public.quicknotes, public.capture_sessions, public.image_captures,
  public.audio_captures, public.structured_notes from authenticated;
grant select, insert, update, delete on public.folders, public.pages, public.notebooks, public.notebook_pages,
  public.text_documents, public.quicknotes, public.capture_sessions, public.image_captures,
  public.audio_captures, public.structured_notes to authenticated;
revoke truncate, references, trigger on public.profiles from anon, authenticated;

-- Existing private bucket policies already protect SELECT/INSERT/DELETE by
-- owner prefix. UPDATE is needed for retrying the same stable object key.
create policy capture_media_owner_update on storage.objects for update to authenticated
  using (bucket_id in ('image-captures', 'audio-captures') and (storage.foldername(name))[1] = (select auth.uid())::text)
  with check (bucket_id in ('image-captures', 'audio-captures') and (storage.foldername(name))[1] = (select auth.uid())::text);

-- The parent lock serializes version allocation. Repeating a completed upload
-- returns its existing note, without replacing it or allocating another version.
create function public.commit_capture_note(
  p_session_id uuid, p_page_id uuid, p_output text, p_content jsonb,
  p_model text default null, p_prompt text default null
) returns uuid language plpgsql security invoker set search_path = '' as $function$
declare existing public.structured_notes%rowtype; next_version integer;
begin
  if auth.uid() is null or p_output is null or length(trim(p_output)) = 0 or length(p_output) > 240000
    or p_content is null or jsonb_typeof(p_content) <> 'array' then
    raise exception 'Invalid AI note' using errcode = '22023';
  end if;
  perform 1 from public.pages where id = p_page_id and user_id = auth.uid() and deleted_at is null for update;
  if not found then raise exception 'Document unavailable' using errcode = '42501'; end if;
  perform 1 from public.capture_sessions where id = p_session_id and page_id = p_page_id;
  if not found then raise exception 'Capture session unavailable' using errcode = '42501'; end if;
  if not exists (select 1 from public.image_captures where capture_session_id = p_session_id and processing_status = 'completed')
    and not exists (select 1 from public.audio_captures where capture_session_id = p_session_id and processing_status = 'completed') then
    raise exception 'Capture sources unavailable' using errcode = '22023';
  end if;
  select * into existing from public.structured_notes where capture_session_id = p_session_id;
  if found then
    if existing.page_id <> p_page_id or existing.raw_ai_output <> p_output or existing.rich_text_content is distinct from p_content then
      raise exception 'Capture note already committed with different content' using errcode = '22023';
    end if;
    return existing.id;
  end if;
  select coalesce(max(version_number), 0) + 1 into next_version from public.structured_notes where page_id = p_page_id;
  update public.structured_notes set is_current = false where page_id = p_page_id and is_current;
  insert into public.structured_notes (id, page_id, capture_session_id, version_number, is_current,
    raw_ai_output, rich_text_content, model_used, prompt_version)
    values (p_session_id, p_page_id, p_session_id, next_version, true, p_output, p_content, p_model, p_prompt);
  return p_session_id;
end $function$;
revoke all on function public.commit_capture_note(uuid, uuid, text, jsonb, text, text) from public, anon;
grant execute on function public.commit_capture_note(uuid, uuid, text, jsonb, text, text) to authenticated;
