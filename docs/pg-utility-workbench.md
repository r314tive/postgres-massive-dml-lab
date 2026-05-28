# PostgreSQL Utility Workbench

This repository can run as a long-lived local PostgreSQL workspace for testing
PostgreSQL utilities, inspection scripts, monitoring queries, and massive DML
demo flows.

The workbench gives you:

- persistent Docker PostgreSQL on `127.0.0.1:55432`;
- configurable synthetic tables for UPDATE and DELETE tests;
- generated SQL batch files to inspect and execute manually;
- optional detached noisia workloads that keep the database noisy;
- logs and monitoring queries.

## Connection

```text
host=127.0.0.1
port=55432
dbname=massive_dml_lab
user=postgres
password=postgres
```

URL form:

```text
postgres://postgres:postgres@127.0.0.1:55432/massive_dml_lab?sslmode=disable
```

Start the persistent database:

```bash
make pg-workbench-up
```

This does not reset data. It starts the Docker Compose PostgreSQL service and
leaves the volume in place.

## Load Data For Your Tests

Small/default:

```bash
make pg-workbench-reset
```

Custom size:

```bash
make pg-workbench-reset \
  TRANSACTION_ROWS=3000000 \
  AUDIT_ROWS=1500000 \
  OLD_AUDIT_ROWS=700000 \
  TRANSACTION_PAYLOAD_BYTES=200 \
  AUDIT_PAYLOAD_BYTES=200 \
  BATCH_SIZE=10000 \
  SLEEP_SECONDS=0.1
```

This reloads the lab schema, creates synthetic data, and generates:

```text
generated/transaction_log_backfill.sql
generated/audit_record_delete.sql
```

Use `pg-workbench-up` instead of `pg-workbench-reset` when you want to keep the
current database state.

## Keep It Noisy

Start detached long-running noisia workloads:

```bash
make pg-workbench-noise-start
```

Default duration is 24 hours:

```text
NOISIA_BACKGROUND_DURATION=86400
```

Override it:

```bash
NOISIA_BACKGROUND_DURATION=28800 \
NOISIA_BACKGROUND_WAIT_JOBS=6 \
NOISIA_BACKGROUND_IDLE_JOBS=3 \
NOISIA_BACKGROUND_TEMP_JOBS=2 \
NOISIA_BACKGROUND_ROLLBACK_JOBS=3 \
make pg-workbench-noise-start
```

Check status:

```bash
make pg-workbench-noise-status
```

Show logs:

```bash
make pg-workbench-noise-logs
```

Stop only the detached noisia workload containers:

```bash
make pg-workbench-noise-stop
```

Stop noisia and remove noisia workload tables:

```bash
make pg-workbench-noise-cleanup
```

The noisia background containers use this prefix by default:

```text
massive-dml-noisia
```

They are separate from the PostgreSQL container and can be stopped without
dropping the database.

## Monitor

One-shot status:

```bash
make pg-workbench-status
```

Looping status:

```bash
make monitor-loop MONITOR_INTERVAL=2
```

The monitoring query pack shows:

- active sessions;
- locks on lab tables;
- relation locks in the current database;
- table stats;
- remaining UPDATE/DELETE work.

## Manual Generated SQL Flow

Regenerate SQL without reloading data:

```bash
make demo-generate BATCH_SIZE=10000 SLEEP_SECONDS=0.1
```

Review:

```bash
less generated/transaction_log_backfill.sql
less generated/audit_record_delete.sql
```

Run UPDATE batches with logs:

```bash
./scripts/run_generated_update.sh generated/transaction_log_backfill.sql
```

Run DELETE batches with logs:

```bash
./scripts/run_generated_delete.sh generated/audit_record_delete.sql
```

Logs go to:

```text
logs/
```

## Stop The Workbench

Stop noise only:

```bash
make pg-workbench-noise-stop
```

Stop PostgreSQL but keep the volume:

```bash
make docker-down
```

Drop the PostgreSQL volume and all data:

```bash
make docker-reset
```

Use `docker-reset` only when you intentionally want to recreate the database.
