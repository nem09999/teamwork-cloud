# Live secret verification — 2026-12-03

- Cloudflare active version `9ec9e890`, 100% traffic, secret `SUPABASE_SERVER_KEY` present as Secret; `SITE_ORIGIN` and `LOGIN_LIMITER` present.
- GAS live probe: wrong origin 403 PASS, missing session 401 PASS; unknown identity, invalid token, invalid enrollment all 503 FAIL.
- GAS direct Supabase RPC `tw_pin_tasks` using existing backend key and synthetic invalid token: 403 / SQLSTATE 42501, expected denial. This isolates failure to candidate Worker path/config/runtime, not evidence of a database access grant failure.
- No real account PIN or data changed during these probes. No grants opened. Main site and Telegram webhook unchanged.
- Next gate: sanitized runtime diagnostics; live negative tests must pass before owner PIN enrollment and positive E2E. No official release.
