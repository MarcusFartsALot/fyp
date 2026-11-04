from evaluate import score


def test_english_word_error_rate():
    result = score('Today we learn AI.', 'Today we study AI.')
    assert result['wer'] == .25


def test_chinese_character_error_rate():
    assert score('今天天气好', '今天天气差')['cer'] == .2


def test_empty_reference_is_not_division_by_zero():
    assert score('', 'hello') == {'wer': None, 'cer': None}
