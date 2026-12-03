# TeamWork repair 503 — Nemo independent handoff

Scope: existing pilot only. No DB migration, grants, live records, main Index, live Telegram webhook, or Admin PIN changed. No secret printed.

## Live evidence (Vietnam UTC+7, Dec 3 2026)
- 23:39:51–53 GAS probe: UNKNOWN_IDENTITY 503, WRONG_ORIGIN 403, MISSING_SESSION 401, INVALID_SESSION 503, INVALID_ENROLLMENT 503. Cloudflare timestamp 23:39:52.200 login, 23:39:52.753 tasks, 23:39:52.865 enroll; all logged TW_PIN_RPC_TRANSPORT. No RPC status received.
- 23:47:12 direct GAS RPC using existing key: sameOrigin=true, keyPresent=true, HTTP 403 SQLSTATE 42501 (synthetic invalid session). This confirms pinned origin and expected database denial, not a credential failure.
- Change: redirect:error -> redirect:manual; explicitly block any 3xx without following Location; enum-only exception category. No key change. Cause isolated to Worker transport with old redirect mode; exact internal runtime failure not proven. See Cloudflare Request docs https://developers.cloudflare.com/workers/runtime-apis/request/.
- 23:50:51–55 and 23:52:04–07 GAS probe 5/5: unknown identity 401, wrong origin 403, missing session 401, invalid session 403, invalid enrollment 403. Expected=actual. Cloudflare 23:52:06.309 TW_PIN_RPC_STATUS 403 on /api/tasks; no transport errors in captured post-fix sample.
- Active deployment `a4134d8a`, 100% traffic. Pilot URL https://teamwork-cloud-pin-candidate.taothao1155.workers.dev/.
- Gateway SHA256 76fcf5cb647bb07143dd0451af185fd9be8e4e19735591038c8bbaeb5a95a6ef; reproducible dashboard SHA256 291fc13bbd4fbe11b04e3694f78722530df23dcf67562d2e49a28efb4bfd7c47; editor clipboard equals this checksum after final LF. Commits fdae9a8c6452da52b75abd916ad4fd69c4ba23e7, 9efba8c8961abd4967563db70ea40e297ba2b4c9, a494defcd354c547b3f0ab9e67b8aecc82930aab.
- Independent agent /root/review reproduced 4/4 tests, checked 300/301/302/303/304/305/307/308/399 exactly one pinned-host fetch, generic 503 on redirect, no Location/secret logged; error enum sanitized. No material delta defect. Not Nemo approval.

## Isolated replay (not live E2E)
Run `TW_GAS_FIXTURE_SOURCE=/path/to/recovered/Code-V7.gs node --test two-way-fixture.test.mjs`. Recovered source SHA256 c3c6f4579f599acbedb8123f89b76b72747d177ee0f9e6c11e68910bcc52f354; harness SHA256 419d622034d88bcb1a702d155ebebb05661c5dc704e11782cae1798ba3bb9ab1. Commit 926b6cedce72d1f0d27dc21d501324a81837fdec. No live network; one synthetic row, mocked SQL and Telegram; GAS recovered V7 callback helper, not deployed V7.2 HTTP/auth or browser UI.
- Index action PENDING -> IN_PROGRESS: PASS simulated; Index -> Telegram: FAIL_MISSING_OUTBOUND_ROUTE (0 Telegram calls).
- Telegram callback COMPLETE -> WAITING_REVIEW via same row: PASS_SIMULATED; gateway list shows one row same UUID. Duplicate same update ID: PASS_SIMULATED, 0 extra writes/sends; total 2 writes (Index + Telegram).
- Independent /root/review reran harness and confirmed scopes; no live E2E, no live SQL, no browser UI, no real message send, no production changes.

## Gate
REPAIR_TRANSPORT_PASS; RELEASE_BLOCKED. Need explicitly designated private test Telegram chat/account, segregated synthetic user/task in existing DB with verified fixture-only teardown, and reviewed outbound candidate integration with idempotent event key, no public grants and no changes to live webhook configuration. No Admin PIN enrollment. Validate same task UUID from pilot Index send to Telegram to callback to Index refresh; verify replay writes and notifications count, owner isolation, baseline row counts, teardown. Nemo can reproduce and independently accept/reject. No official release.
