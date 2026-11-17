import pytest
from server.config import Settings
from server.engine import Prediction, Word
from server.streaming import BYTES_PER_SECOND, RollingTranscript


def audio(seconds):
    return b'\0\0' * int(16000 * seconds)


def test_short_recording_is_flushed_without_waiting_for_first_window():
    stream = RollingTranscript(Settings(), 'en')
    stream.append(audio(.6))
    assert not stream.ready()
    events = stream.apply(Prediction([Word(' Hello.', .1, .5)], 'en'), final=True)
    assert stream.transcript == 'Hello.'
    assert events[0]['type'] == 'segment_final'
    assert stream.duration == .6


def test_early_preview_is_correctable_with_more_context():
    stream = RollingTranscript(Settings(), 'auto')
    stream.append(audio(2))
    assert stream.ready()
    events = stream.apply(Prediction([Word(' Guess', 0, .4)], 'en'))
    assert events[0]['type'] == 'partial' and events[0]['text'].strip() == 'Guess'
    assert stream.transcript == '' and stream.language == 'auto'
    stream.append(audio(2))
    assert stream.ready()
    stream.apply(Prediction([Word(' Guest', 0, .4)], 'en'))
    assert stream.transcript == ''
    stream.append(audio(1))
    stream.apply(Prediction([Word(' Guest', 0, .4)], 'en'))
    assert stream.transcript == 'Guest'


def test_one_second_preview_refreshes_before_commit_threshold():
    stream = RollingTranscript(Settings(), 'auto')
    stream.append(audio(1))
    assert stream.ready()
    first = stream.apply(Prediction([Word(' Guess', 0, .4)], 'en'))
    assert first[0]['text'] == ' Guess'
    stream.append(audio(1))
    assert stream.ready()
    second = stream.apply(Prediction([Word(' Guest', 0, .4)], 'en'))
    assert second[0]['text'] == ' Guest'
    assert stream.transcript == ''  # Early previews can still be corrected.


def test_old_but_changed_word_waits_for_confirmation():
    stream = RollingTranscript(Settings(), 'en')
    stream.append(audio(4))
    stream.apply(Prediction([Word(' neural', 2, 2.3)], 'en'))
    assert stream.transcript == ''
    stream.append(audio(1))
    events = stream.apply(Prediction([Word(' normal', 2, 2.3)], 'en'))
    assert stream.transcript == ''
    assert events[0]['text'] == ' normal'
    stream.append(audio(1))
    offset = stream.offset_samples / 16000
    stream.apply(Prediction([Word(' normal', 2 - offset, 2.3 - offset)], 'en'))
    assert stream.transcript == 'normal'


def test_stop_corrects_unconfirmed_text_without_a_second_upload():
    stream = RollingTranscript(Settings(), 'en')
    stream.append(audio(4))
    stream.apply(Prediction([Word(' wrong', 2, 2.3)], 'en'))
    events = stream.apply(Prediction([Word(' correct', 2, 2.3)], 'en'), final=True)
    assert stream.transcript == 'correct'
    assert events[-2]['type'] == 'partial' and events[-2]['text'] == ''


def test_unstable_words_are_flushed_before_audio_retention_expires():
    stream = RollingTranscript(Settings(), 'en')
    stream.append(audio(3))
    for second in range(4, 8):
        stream.append(audio(1))
        offset = stream.offset_samples / 16000
        events = stream.apply(Prediction([Word(f' guess{second}', 2 - offset, 2.3 - offset)], 'en'))
        if second < 7:
            assert stream.transcript == ''
    assert stream.transcript == 'guess7'
    assert events[-1]['boundary_committed_words'] == 1
    assert len(stream.buffer) <= 5 * BYTES_PER_SECOND


def test_confirmed_speech_survives_many_window_shifts_without_duplicates():
    stream = RollingTranscript(Settings(), 'en')
    for second in range(1, 61):
        stream.append(audio(1))
        offset = stream.offset_samples / 16000
        words = [Word(f' word{i}', i + .2 - offset, i + .7 - offset)
                 for i in range(second) if i + .2 >= offset]
        stream.apply(Prediction(words, 'en'), final=second == 60)
        assert len(stream.buffer) <= 5 * BYTES_PER_SECOND
    assert stream.transcript.split() == [f'word{i}' for i in range(60)]


def test_overlap_is_not_concatenated_and_provisional_can_change():
    stream = RollingTranscript(Settings(interval=1.5), 'en')
    stream.append(audio(3))
    stream.apply(Prediction([Word(' Today', 0, 1), Word(' we', 1, 2)], 'en'))
    stream.append(audio(1))
    first = stream.apply(Prediction([Word(' Today', 0, 1), Word(' we', 1, 2), Word(' learn', 2, 3.5)], 'en'))
    assert first[0]['text'] == ' Today we'
    assert first[1]['text'] == ' learn'
    stream.append(audio(1.5))
    next_events = stream.apply(Prediction([Word(' Today', 0, 1), Word(' we', 1, 2.1),
        Word(' study', 2.1, 3.4), Word(' AI.', 3.5, 5)], 'en'), final=True)
    assert stream.transcript == 'Today we study AI.'
    assert next_events[0]['segment_id'] == 2


def test_repeated_words_and_chinese_are_preserved():
    stream = RollingTranscript(Settings(), 'auto')
    stream.append(audio(3))
    stream.apply(Prediction([Word('很', 0, 1), Word('很', 1, 2), Word('好', 2, 3)], 'zh'), final=True)
    assert stream.transcript == '很很好'


def test_genuine_repeated_word_across_commit_boundary_is_not_removed():
    stream = RollingTranscript(Settings(interval=1.5), 'en')
    stream.append(audio(3))
    stream.apply(Prediction([Word(' very', 2, 2.4), Word(' very', 2.45, 3)], 'en'))
    stream.append(audio(1))
    stream.apply(Prediction([Word(' very', 2, 2.4), Word(' very', 2.45, 3)], 'en'))
    stream.append(audio(1.5))
    stream.apply(Prediction([Word(' very', 1.5, 1.9), Word(' very', 1.95, 2.5)], 'en'), final=True)
    assert stream.transcript == 'very very'


@pytest.mark.parametrize('suffix_start,expected', [
    (1.8, 'datasets. Neural'),
    (1.95, 'datasets. sets. Neural'),
])
def test_compound_suffix_is_removed_only_when_overlapping(suffix_start, expected):
    stream = RollingTranscript(Settings(interval=1.5), 'en')
    stream.append(audio(3))
    stream.apply(Prediction([Word(' datasets.', 2, 2.4)], 'en'))
    stream.append(audio(1))
    stream.apply(Prediction([Word(' datasets.', 2, 2.4)], 'en'))
    stream.append(audio(1.5))
    stream.apply(Prediction([Word(' data', 1.5, 1.8),
        Word(' sets.', suffix_start, 2.08), Word(' Neural', 2.8, 3.3)], 'en'), final=True)
    assert stream.transcript == expected


def test_long_recording_audio_memory_stays_bounded():
    stream = RollingTranscript(Settings(), 'auto')
    for _ in range(7200):
        stream.append(audio(.5))
        if stream.ready():
            stream.apply(Prediction([], 'en'))
        assert len(stream.buffer) <= 7 * BYTES_PER_SECOND
    assert stream.duration == 3600
    assert stream.offset_samples > 0
    assert not stream.parts


def test_pcm_validation_and_normalization():
    stream = RollingTranscript(Settings(), 'en')
    with pytest.raises(ValueError):
        stream.append(b'\0')
    stream.append(b'\0\x80\xff\x7f')
    assert stream.audio().tolist() == [-1.0, 32767 / 32768]


@pytest.mark.parametrize('kwargs', [{'window': 1, 'overlap': 1.5}, {'interval': 0}, {'window': 30},
                                  {'first_preview': 0}, {'beam_size': 0}, {'final_beam_size': 6}])
def test_invalid_configuration(kwargs):
    with pytest.raises(ValueError):
        Settings(**kwargs)
