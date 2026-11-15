-- Audio playback and notebook transcripts use the recording manifest.
alter table public.audio_captures
  drop column if exists transcript_text,
  drop column if exists whisper_model;
