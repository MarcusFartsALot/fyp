import time
import jwt


class TicketVerifier:
    """Admit a backend-issued ticket once; keep no user session credentials."""

    def __init__(self, secret):
        self.secret = secret
        self.used = {}

    def authorize(self, headers):
        if len(self.secret) < 32:
            return False
        bearer = headers.get('authorization', '')
        if not bearer.startswith('Bearer ') or len(bearer) > 4096:
            return False
        try:
            claims = jwt.decode(bearer[7:], self.secret, algorithms=['HS256'],
                                issuer='jm-transcription-session', audience='jm-whisper',
                                options={'require': ['exp', 'iat', 'sub', 'jti', 'scope']})
            if (claims['scope'] != 'transcribe' or not claims['sub'] or
                    not isinstance(claims['jti'], str) or not claims['jti'] or
                    claims['exp'] - claims['iat'] > 60):
                return False
            now = time.time()
            self.used = {key: expiry for key, expiry in self.used.items() if expiry > now}
            if claims['jti'] in self.used or len(self.used) >= 4096:
                return False
            self.used[claims['jti']] = claims['exp']
            return True
        except (jwt.InvalidTokenError, TypeError, ValueError, KeyError):
            return False
