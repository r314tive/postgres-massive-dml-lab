# Demonstration Workspace

This document describes how to use the repository as a test space for massive
`UPDATE` and `DELETE` demonstrations.

For a long-lived PostgreSQL instance that can keep running for separate utility
tests, see `docs/pg-utility-workbench.md`.

The demo goal is not to hide the operation behind tooling. The goal is to show
the production-safe workflow explicitly:

```text
load N rows
-> generate reviewable SQL batches
-> review the generated file
-> run with psql
-> write logs
-> monitor
-> stop/resume if needed
```

## Roadmap

### What Exists Now

- Configurable synthetic data generation through `sql/00_setup.sql`.
- UPDATE dataset: `dml_lab.transaction_log`.
- DELETE dataset: `dml_lab.audit_record`.
- Generated UPDATE SQL template: `sql/10_generated_update_batches_generator.sql`.
- Generated DELETE SQL template: `sql/11_generated_delete_batches_generator.sql`.
- Manual generated files in `generated/`.
- Logged execution through `scripts/run_sql_logged.sh`.
- Monitoring query pack in `sql/70_monitoring.sql`.
- Optional noisia workloads through `scripts/run_noisia.sh`.
- Docker workflow for repeatable local demos.
- Local PostgreSQL test workflow for automated verification.

### What Is Intentionally Manual

- Reviewing generated SQL with `less`, `head`, `tail`, or `rg`.
- Running the generated SQL file with normal `psql` wrappers.
- Stopping with `Ctrl+C` and regenerating from remaining rows.
- Choosing batch size, sleep, payload size, and noisia pressure.

This is intentional because the article recommends reviewable generated SQL as
the operational path.

### What Is Missing Or Future Work

- A metrics collector that samples `pg_stat_*` views into CSV during the run.
- Charts for batch duration, dead tuples, and lag over time.
- An app-like workload that directly reads/writes `dml_lab.*` tables.
- A scenario manifest format such as `demo/scenarios/*.env`.
- Grafana/Prometheus dashboards.
- A built-in safe resume helper that trims generated SQL after a known batch.

Those are useful next steps, but they are not required for the core manual
demonstration.

## Dataset Sizes

Default small setup:

```bash
make setup-docker
```

Large default demo:

```bash
make setup-large
```

Custom test space:

```bash
make setup-custom \
  TRANSACTION_ROWS=3000000 \
  AUDIT_ROWS=1500000 \
  OLD_AUDIT_ROWS=700000 \
  TRANSACTION_PAYLOAD_BYTES=200 \
  AUDIT_PAYLOAD_BYTES=200
```

Meaning:

- `TRANSACTION_ROWS` controls rows for UPDATE/backfill.
- `AUDIT_ROWS` controls rows for DELETE.
- `OLD_AUDIT_ROWS` controls rows eligible for DELETE.
- `TRANSACTION_PAYLOAD_BYTES` and `AUDIT_PAYLOAD_BYTES` make rows wider.

## Generate Reviewable SQL

Generate UPDATE and DELETE batches after loading data:

```bash
make demo-generate BATCH_SIZE=10000 SLEEP_SECONDS=0.1
```

Or generate files separately:

```bash
BATCH_SIZE=10000 SLEEP_SECONDS=0.1 \
./scripts/generate_update_batches.sh generated/transaction_log_backfill.sql

BATCH_SIZE=10000 SLEEP_SECONDS=0.1 \
./scripts/generate_delete_batches.sh generated/audit_record_delete.sql
```

Generated files:

```text
generated/transaction_log_backfill.sql
generated/audit_record_delete.sql
```

Check file size and batch count:

```bash
wc -l generated/transaction_log_backfill.sql generated/audit_record_delete.sql
rg -F -c "\\echo 'batch" generated/transaction_log_backfill.sql
rg -F -c "\\echo 'delete batch" generated/audit_record_delete.sql
```

Review:

```bash
less generated/transaction_log_backfill.sql
head -n 80 generated/transaction_log_backfill.sql
tail -n 80 generated/transaction_log_backfill.sql
```

Look for:

- `\set ON_ERROR_STOP on`;
- `\timing on`;
- visible `\echo` batch markers;
- explicit `BEGIN`;
- per-batch `SET LOCAL lock_timeout`;
- per-batch `SET LOCAL statement_timeout`;
- idempotent `WHERE`;
- explicit `COMMIT`;
- `SELECT pg_sleep(...)` after `COMMIT`.

## Terminal Layout

Use three terminals or tmux panes.

Terminal 1: monitoring:

```bash
make monitor-loop MONITOR_INTERVAL=2
```

Terminal 2: noisy workload:

```bash
make noisia-harsh
```

Terminal 3: generated SQL execution:

```bash
./scripts/run_generated_update.sh generated/transaction_log_backfill.sql
```

Run DELETE similarly:

```bash
./scripts/run_generated_delete.sh generated/audit_record_delete.sql
```

## Harsh Noisia Workload

Noisia is optional. It creates pressure; it is not the lab data generator.

Default heavier preset:

```bash
make noisia-harsh
```

Custom heavier wait workload:

```bash
NOISIA_DURATION=300 \
NOISIA_JOBS=8 \
NOISIA_WAIT_LOCKTIME_MIN=10 \
NOISIA_WAIT_LOCKTIME_MAX=60 \
make noisia-harsh
```

Add temporary-file pressure in another terminal:

```bash
NOISIA_DURATION=180 \
NOISIA_JOBS=2 \
NOISIA_TEMP_FILES_RATE=4 \
NOISIA_TEMP_FILES_SCALE_FACTOR=30 \
make noisia-temp
```

Add rollback noise:

```bash
NOISIA_DURATION=180 \
NOISIA_JOBS=4 \
make noisia-rollbacks
```

Cleanup:

```bash
make noisia-cleanup
```

This repository does not expose noisia targets for terminating sessions or
exhausting connections. Those modes are too disruptive for the normal demo.

## Execute With Logs

The generated runners use `scripts/run_sql_logged.sh`.

UPDATE:

```bash
./scripts/run_generated_update.sh generated/transaction_log_backfill.sql
```

DELETE:

```bash
./scripts/run_generated_delete.sh generated/audit_record_delete.sql
```

Generic form:

```bash
./scripts/run_sql_logged.sh generated/transaction_log_backfill.sql
```

Logs are written to `logs/`:

```bash
ls -ltr logs/
tail -n 80 logs/*.log
```

## Stop And Resume

Stop:

```text
Ctrl+C
```

Expected behavior:

- current open transaction rolls back;
- already committed batches stay committed;
- log shows the last visible batch marker;
- remaining work is determined from database state.

Check remaining UPDATE rows:

```bash
./scripts/psql.sh -c "SELECT * FROM dml_lab.transaction_log_backfill_stats;"
```

Check remaining DELETE rows:

```bash
./scripts/psql.sh -c "SELECT * FROM dml_lab.audit_record_delete_stats;"
```

Regenerate from current state:

```bash
BATCH_SIZE=5000 SLEEP_SECONDS=0.2 \
./scripts/generate_update_batches.sh generated/transaction_log_backfill_resume.sql

BATCH_SIZE=5000 SLEEP_SECONDS=0.2 \
./scripts/generate_delete_batches.sh generated/audit_record_delete_resume.sql
```

Run resumed files:

```bash
./scripts/run_sql_logged.sh generated/transaction_log_backfill_resume.sql
./scripts/run_sql_logged.sh generated/audit_record_delete_resume.sql
```

## Suggested Demo Script

Fast run:

```bash
make setup-custom TRANSACTION_ROWS=200000 AUDIT_ROWS=100000 OLD_AUDIT_ROWS=50000
make demo-generate BATCH_SIZE=5000 SLEEP_SECONDS=0.05
make monitor
make run-generated
make run-delete
```

Full run:

```bash
make setup-custom \
  TRANSACTION_ROWS=3000000 \
  AUDIT_ROWS=1500000 \
  OLD_AUDIT_ROWS=700000 \
  TRANSACTION_PAYLOAD_BYTES=200 \
  AUDIT_PAYLOAD_BYTES=200

make demo-generate BATCH_SIZE=10000 SLEEP_SECONDS=0.1
make monitor-loop MONITOR_INTERVAL=2
make noisia-harsh
./scripts/run_generated_update.sh generated/transaction_log_backfill.sql
./scripts/run_generated_delete.sh generated/audit_record_delete.sql
```

The article point to emphasize:

```text
The operational unit is the committed batch. The generated SQL file is the
artifact you review, run, log, stop, and resume.
```
