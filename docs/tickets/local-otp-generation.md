# AND-11 — Generate phone and email OTPs for local sign-in

Status: Ready for review

## Summary

The backend defaults to a fixed code and hides the debug log at normal
verbosity. The owner requested fresh codes in the local backend terminal
without sending messages. Keep the API response empty, including on resend,
and avoid returning submitted codes in validation errors.

## Files to touch

- `backend/app/core/config.py`, `backend/app/features/auth/service.py` — use the existing generator and log only after commit in development.
- `backend/app/core/exceptions.py` — keep malformed OTP inputs out of verification responses.
- `backend/tests/test_config_production_guard.py` and `backend/tests/features/auth/test_local_otp.py` — exercise both channels, resend, replay and log isolation.
- `app/tool/live_auth_smoke.dart` and `app/lib/core/l10n/app_strings.dart` — prompt for the generated code and avoid promising message delivery.
- `README.md`, `backend/README.md`, `seed/README.md`, `docs/CODEBASE_MAP.md`, Android backlog, archived AND-10 ticket.

## Out of scope

SMS and email delivery, schema or deployment changes, and changes to expiry,
attempt limits, sessions or guest access. The explicit automated test fixture
remains deterministic.

## Verify command

```sh
cd backend
LOCALLENS_DATABASE_URL=sqlite+aiosqlite:///:memory: .venv/bin/pytest -q tests/features/auth tests/test_auth_identity.py tests/test_config_production_guard.py
.venv/bin/ruff check app/core/config.py app/core/exceptions.py app/features/auth/service.py tests/test_config_production_guard.py tests/features/auth/test_local_otp.py
.venv/bin/mypy app/core/config.py app/core/exceptions.py app/features/auth/service.py
cd ../app
flutter test --no-pub test/features/auth
flutter analyze --no-pub --no-fatal-infos tool/live_auth_smoke.dart lib/core/l10n/app_strings.dart
```

## Notes

Check ordinary INFO-level output and DEBUG-level silence outside development.
Verify OTP request and confirmation with an isolated local backend. Leave
the developer database untouched.

## Results

Eight regression checks failed before the fix. Both channels now use the
existing random generator even when a legacy development override is set.
Only the development terminal logs the code, without the recipient. Invalid
verification payloads return a generic 422 response on all three routes.

59 backend tests and 12 Flutter auth tests passed. Ruff and mypy passed.
Targeted Flutter analysis reported one existing material import deprecation.
A loopback Uvicorn run with in-memory SQLite and a legacy override confirmed
guest login, the live Dart phone flow, and email resend and verification
using actual generated terminal codes. The test backend was shut down.
No physical device was used.
