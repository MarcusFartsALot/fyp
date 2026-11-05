import time
import jwt
import pytest
from server.auth import TicketVerifier

SECRET = 'test-only-signing-secret-with-at-least-32-characters'


def token(**changes):
    now = int(time.time())
    claims = dict(sub='account-a', iss='jm-transcription-session', aud='jm-whisper',
                  iat=now, exp=now + 60, jti='unique-ticket', scope='transcribe')
    claims.update(changes)
    return {'authorization': 'Bearer ' + jwt.encode(claims, SECRET, algorithm='HS256')}


def test_ticket_can_only_be_used_once():
    verifier = TicketVerifier(SECRET)
    headers = token()
    assert verifier.authorize(headers)
    assert not verifier.authorize(headers)


@pytest.mark.parametrize('changes', [
    {'exp': 1}, {'aud': 'other-service'}, {'iss': 'other-issuer'},
    {'scope': 'admin'}, {'sub': ''}, {'jti': ''}, {'jti': []},
    {'iat': int(time.time()) + 600}, {'exp': int(time.time()) + 600},
    {'exp': 'invalid'},
])
def test_invalid_claims_are_rejected(changes):
    assert not TicketVerifier(SECRET).authorize(token(**changes))


def test_invalid_signature_and_missing_configuration_fail_closed():
    assert not TicketVerifier('another-secret-with-32-or-more-characters').authorize(token())
    assert not TicketVerifier('').authorize(token())
    assert not TicketVerifier(SECRET).authorize({})
    assert not TicketVerifier(SECRET).authorize({'authorization': 'Bearer malformed'})
