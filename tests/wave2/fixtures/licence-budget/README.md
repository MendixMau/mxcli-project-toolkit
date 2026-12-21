# licence-budget fixtures

Captured 2026-12-21 from a real Mendix runtime 11.8.0 started with `mxcli run --local --db-type hsqldb`
on a throwaway fictional app (no customer data). Host paths and the admin password are not in them.

- `runtime-trial.log.txt` — VERBATIM runtime.log excerpt of a trial start (licence block + "successfully started").
- `runtime_statistics-idle.json` — VERBATIM admin-API `runtime_statistics` reply of an idle runtime. Real runtimes
  answer the seat counters as the STRING "NaN" while no one has ever logged in.
- `runtime_statistics-session.json` — VERBATIM reply after one unauthenticated session was opened
  (`user_sessions` has the entry; `named_users`, `named_user_sessions`, `anonymous_sessions` are integers 0).

NOT captured (no licence available): a licensed runtime's log. The test derives it from the trial capture by
flipping `has concurrent user restrictions: true` to `false` — an edit of a capture, not a capture — and says so.
Seat-held replies (seats in use > 0) are likewise synthesised by the test, in the same JSON shape.
