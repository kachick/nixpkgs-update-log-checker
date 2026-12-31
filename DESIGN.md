# Design Notes

## Why Parse Log Files Instead of Reading `state.db`

Reviewed in 2027-01 (see [issue #78](https://github.com/kachick/nixpkgs-update-log-checker/issues/78)).

This tool scrapes package log directories and parses plain-text log files instead of querying the supervisor SQLite database at `https://nixpkgs-update-logs.nixos.org/~supervisor/state.db`.

### What `state.db` Contains

The supervisor stores per-package run state in one table ([`supervisor.py`](https://github.com/NixOS/infra/blob/aa596e5fb3dac51e76ba066f3323a1212642d2f0/non-critical-infra/modules/nixpkgs-update/supervisor.py#L275-L280)):

```sql
CREATE TABLE `log` (
    `attr_path` `text` PRIMARY KEY,
    `started` `integer` NOT NULL,
    `finished` `integer`,
    `exit_code` `integer`
) STRICT, WITHOUT ROWID;
```

Only the latest run per `attr_path` is kept. There is no PR URL, no error category or reason, and no log filename.

### Why Exit Codes Do Not Replace Log Parsing

After [NixOS/nixpkgs-update#537](https://github.com/NixOS/nixpkgs-update/pull/537) landed in 2026-04, `nixpkgs-update` started returning non-zero exit codes. However, [`src/Update.hs`](https://github.com/NixOS/nixpkgs-update/blob/3cef00ed2dfd86ac019174eaaa0d6ff0e72bfdeb/src/Update.hs#L345-L349) maps every `Left` (`throwE`) path to `UpdatePackageFailure` (`exit_code = 1`), including normal no-op and skipped runs:

- `The diff was empty after rewrites.`
- `There might already be an open PR for this update:`
- `Package version did not change.`
- `Hashes equal; no update necessary`
- `An auto update branch exists with an equal or greater version`
- Pre-rewrite version mismatches and skiplist matches

`exit_code = 0` happens only when `publishPackage` finishes creating or updating a PR.

A snapshot of `state.db` taken in 2026-12 (35,995 rows total; 28,553 rows in the previous 30 days) showed this split:

| `exit_code`          |    Last 30 days |        All rows | Meaning                                        |
| -------------------- | --------------: | --------------: | ---------------------------------------------- |
| `1`                  | 91.37% (26,088) | 81.50% (29,336) | Mix of real failures, `AS-IS` runs, and skips  |
| `0` (after PR #537)  |   8.56% (2,445) |  10.39% (3,740) | PR created or updated (`[UPDATED]`)            |
| `0` (before PR #537) |               — |   8.04% (2,893) | Pre-2026-04 runs; includes real build failures |
| `124`                |       0.02% (5) |       0.01% (5) | 6-hour `timeout` in `worker.bash`              |
| `NULL`               |      0.05% (15) |      0.06% (21) | Currently running job or crashed worker        |

This causes four practical problems:

1. Over 91% of recent runs have `exit_code = 1`, so log text must still be downloaded and parsed to separate real failures from `AS-IS` and skipped runs.
2. The remaining ~8.6% with `exit_code = 0` still require fetching the log to report the PR URL and exact log URL (a run starting near UTC midnight can create its log file on the next UTC date).
3. Rows recorded before PR #537 (2026-04) still carry `exit_code = 0` even for clear build failures (for example, `defuddle-cli/2026-04-21.log`). Trusting `exit_code = 0` without a date cutoff hides those failures.
4. Failures before `alsoLogToAttrPath` (such as `Skiplist.packageName` or `Nix.lookupAttrPath`) write `exit_code = 1` to `state.db` without creating a log file for that date, leaving a 404 directory or only an older log file.

### Operational and Dependency Trade-offs

- Transfer size and latency: `state.db` is ~14.3 MB uncompressed (`application/octet-stream`, not gzipped by nginx). Downloading it on every run is slower and heavier than parallel HTTP requests for small package logs.
- Live SQLite file risk: [`supervisor.py`](https://github.com/NixOS/infra/blob/aa596e5fb3dac51e76ba066f3323a1212642d2f0/non-critical-infra/modules/nixpkgs-update/supervisor.py#L730) writes directly to `state.db` in `journal_mode = delete` every few seconds while nginx serves the live file with no snapshot ([`default.nix`](https://github.com/NixOS/infra/blob/aa596e5fb3dac51e76ba066f3323a1212642d2f0/non-critical-infra/modules/nixpkgs-update/default.nix#L228)). An HTTP download during a write can produce a broken SQLite file.
- Extra C dependency: Reading SQLite adds `rusqlite` and `sqlite` to an otherwise light Rust build.
- Upstream roadmap: [NixOS/nixpkgs-update#585](https://github.com/NixOS/nixpkgs-update/issues/585) (2026-10) focuses on testability and moving update logic into Nixpkgs, with no plan to give separate exit codes to no-op cases ([NixOS/nixpkgs-update#520](https://github.com/NixOS/nixpkgs-update/issues/520)).

### What `state.db` Can Detect That Logs Alone Cannot

Two edge cases (~0.03% of rows combined) are visible only in `state.db`:

1. Active runs (`exit_code IS NULL` with `started` within the last 6 hours): Avoids false `[FAILURE]` alerts on half-written logs while one of the 6 workers is still running.
2. 6-hour timeouts (`exit_code = 124` from [`worker.bash`](https://github.com/NixOS/infra/blob/aa596e5fb3dac51e76ba066f3323a1212642d2f0/non-critical-infra/modules/nixpkgs-update/worker.bash#L11-L20)): Clearly marks timeout kills. Text parsing already marks incomplete logs as `[FAILURE]`, so only the failure reason becomes clearer.

These two rare cases are not worth downloading a live 14.3 MB SQLite database and adding a SQLite dependency when over 91% of packages still need log parsing.

### When to Revisit

Reconsider using supervisor metadata if upstream changes both of these:

- Real failures are separated from `AS-IS` and skipped runs (through separate exit codes or a structured status field).
- The server publishes a safe static snapshot (or lightweight JSON summary) that includes PR URLs and log filenames.
