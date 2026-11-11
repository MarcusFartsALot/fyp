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
    assert stream.transcript == 'Guest'


def test_overlap_is_not_concatenated_and_provisional_can_change():
    stream = RollingTranscript(Settings(), 'en')
    stream.append(audio(4))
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
    stream = RollingTranscript(Settings(), 'en')
    stream.append(audio(4))
    stream.apply(Prediction([Word(' very', 2, 2.4), Word(' very', 2.45, 3)], 'en'))
    stream.append(audio(1.5))
    stream.apply(Prediction([Word(' very', 1.5, 1.9), Word(' very', 1.95, 2.5)], 'en'), final=True)
    assert stream.transcript == 'very very'


@pytest.mark.parametrize('suffix_start,expected', [
    (1.8, 'datasets. Neural'),
    (1.95, 'datasets. sets. Neural'),
])
def test_compound_suffix_is_removed_only_when_overlapping(suffix_start, expected):
    stream = RollingTranscript(Settings(), 'en')
    stream.append(audio(4))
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


@pytest.mark.parametrize('kwargs', [{'window': 1, 'overlap': 1.5}, {'interval': 0}, {'window': 30}])
def test_invalid_configuration(kwargs):
    with pytest.raises(ValueError):
        Settings(**kwargs)
