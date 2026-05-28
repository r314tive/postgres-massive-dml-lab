SHELL := /usr/bin/env bash

COMPOSE ?= docker compose
ENV_FILE ?= $(if $(wildcard .env),.env,.env.example)
TRANSACTION_ROWS ?= 50000
AUDIT_ROWS ?= 30000
OLD_AUDIT_ROWS ?= 12000
TRANSACTION_PAYLOAD_BYTES ?= 100
AUDIT_PAYLOAD_BYTES ?= 120
BATCH_SIZE ?= 5000
SLEEP_SECONDS ?= 0.05
CUTOFF ?= 2026-04-07 00:00:00+00
MONITOR_INTERVAL ?= 2

.DEFAULT_GOAL := help

.PHONY: help
help:
	@printf '%s\n' 'Targets:'
	@printf '  %-34s %s\n' 'make test-local' 'Run full test suite on a temporary local PostgreSQL cluster'
	@printf '  %-34s %s\n' 'make docker-up' 'Start Docker PostgreSQL environment'
	@printf '  %-34s %s\n' 'make docker-down' 'Stop Docker PostgreSQL environment'
	@printf '  %-34s %s\n' 'make docker-reset' 'Recreate Docker PostgreSQL data and load lab schema'
	@printf '  %-34s %s\n' 'make setup-docker' 'Load schema/data into Docker PostgreSQL'
	@printf '  %-34s %s\n' 'make setup-custom' 'Load configurable demo data into Docker PostgreSQL'
	@printf '  %-34s %s\n' 'make setup-large' 'Load larger demo data into Docker PostgreSQL'
	@printf '  %-34s %s\n' 'make demo-generate' 'Generate UPDATE/DELETE files without reloading data'
	@printf '  %-34s %s\n' 'make demo-prepare' 'Load larger demo data and generate UPDATE/DELETE files'
	@printf '  %-34s %s\n' 'make pg-workbench-up' 'Start persistent PostgreSQL workbench for utility tests'
	@printf '  %-34s %s\n' 'make pg-workbench-reset' 'Load configurable data and generated SQL for utility tests'
	@printf '  %-34s %s\n' 'make pg-workbench-status' 'Show Docker and PostgreSQL workbench state'
	@printf '  %-34s %s\n' 'make pg-workbench-noise-start' 'Start detached long-running noisia workloads'
	@printf '  %-34s %s\n' 'make pg-workbench-noise-stop' 'Stop detached noisia workloads'
	@printf '  %-34s %s\n' 'make pg-workbench-noise-status' 'Show detached noisia workload containers'
	@printf '  %-34s %s\n' 'make pg-workbench-noise-logs' 'Show detached noisia workload logs'
	@printf '  %-34s %s\n' 'make pg-workbench-noise-cleanup' 'Stop noisia workloads and remove noisia tables'
	@printf '  %-34s %s\n' 'make test-docker' 'Run the same SQL scenarios against Docker PostgreSQL'
	@printf '  %-34s %s\n' 'make psql' 'Open psql against Docker PostgreSQL'
	@printf '  %-34s %s\n' 'make explain' 'Run representative EXPLAIN (ANALYZE, BUFFERS)'
	@printf '  %-34s %s\n' 'make monitor' 'Show active sessions, locks, table stats, and progress'
	@printf '  %-34s %s\n' 'make monitor-loop' 'Repeat monitor output every MONITOR_INTERVAL seconds'
	@printf '  %-34s %s\n' 'make generate-update' 'Generate reviewable committed UPDATE batches'
	@printf '  %-34s %s\n' 'make generate-delete' 'Generate reviewable committed DELETE batches'
	@printf '  %-34s %s\n' 'make run-generated' 'Execute generated UPDATE batches'
	@printf '  %-34s %s\n' 'make run-delete' 'Execute generated DELETE batches'
	@printf '  %-34s %s\n' 'make noisia-help' 'Show noisia help via Docker Compose'
	@printf '  %-34s %s\n' 'make noisia-wait' 'Run noisia waiting-transactions workload'
	@printf '  %-34s %s\n' 'make noisia-idle' 'Run noisia idle-transactions workload'
	@printf '  %-34s %s\n' 'make noisia-temp' 'Run noisia temp-files workload'
	@printf '  %-34s %s\n' 'make noisia-rollbacks' 'Run noisia rollback workload'
	@printf '  %-34s %s\n' 'make noisia-harsh' 'Run a heavier wait-transactions noisia preset'
	@printf '  %-34s %s\n' 'make noisia-cleanup' 'Remove noisia workload tables'

.PHONY: test-local
test-local:
	./tests/run_local_pg_tests.sh

.PHONY: docker-up
docker-up:
	$(COMPOSE) --env-file $(ENV_FILE) up -d
	./scripts/wait_for_pg.sh

.PHONY: docker-down
docker-down:
	$(COMPOSE) --env-file $(ENV_FILE) down

.PHONY: docker-reset
docker-reset:
	$(COMPOSE) --env-file $(ENV_FILE) down -v
	$(COMPOSE) --env-file $(ENV_FILE) up -d
	./scripts/wait_for_pg.sh
	./scripts/reset_lab.sh

.PHONY: setup-docker
setup-docker: docker-up
	./scripts/reset_lab.sh

.PHONY: setup-custom
setup-custom: docker-up
	TRANSACTION_ROWS="$(TRANSACTION_ROWS)" \
	AUDIT_ROWS="$(AUDIT_ROWS)" \
	OLD_AUDIT_ROWS="$(OLD_AUDIT_ROWS)" \
	TRANSACTION_PAYLOAD_BYTES="$(TRANSACTION_PAYLOAD_BYTES)" \
	AUDIT_PAYLOAD_BYTES="$(AUDIT_PAYLOAD_BYTES)" \
	./scripts/reset_lab.sh

.PHONY: setup-large
setup-large: docker-up
	TRANSACTION_ROWS=1000000 AUDIT_ROWS=500000 OLD_AUDIT_ROWS=250000 \
	TRANSACTION_PAYLOAD_BYTES=200 AUDIT_PAYLOAD_BYTES=200 \
	./scripts/reset_lab.sh

.PHONY: demo-generate
demo-generate: generate-update generate-delete

.PHONY: demo-prepare
demo-prepare: setup-large generate-update generate-delete

.PHONY: pg-workbench-up
pg-workbench-up: docker-up
	@printf '%s\n' 'PostgreSQL workbench is available at:'
	@printf '%s\n' '  host=127.0.0.1 port=55432 dbname=massive_dml_lab user=postgres password=postgres'
	@printf '%s\n' '  postgres://postgres:postgres@127.0.0.1:55432/massive_dml_lab?sslmode=disable'

.PHONY: pg-workbench-reset
pg-workbench-reset: setup-custom demo-generate
	@printf '%s\n' 'Workbench data and generated SQL files are ready.'

.PHONY: pg-workbench-status
pg-workbench-status: docker-up
	$(COMPOSE) --env-file $(ENV_FILE) ps
	./scripts/psql.sh -f sql/70_monitoring.sql

.PHONY: pg-workbench-noise-start
pg-workbench-noise-start:
	./scripts/noisia_background.sh start

.PHONY: pg-workbench-noise-stop
pg-workbench-noise-stop:
	./scripts/noisia_background.sh stop

.PHONY: pg-workbench-noise-status
pg-workbench-noise-status:
	./scripts/noisia_background.sh status

.PHONY: pg-workbench-noise-logs
pg-workbench-noise-logs:
	./scripts/noisia_background.sh logs

.PHONY: pg-workbench-noise-cleanup
pg-workbench-noise-cleanup:
	./scripts/noisia_background.sh cleanup

.PHONY: test-docker
test-docker: docker-up
	./tests/run_existing_pg_tests.sh

.PHONY: psql
psql: docker-up
	./scripts/psql.sh

.PHONY: explain
explain: setup-docker
	./scripts/psql.sh -f sql/50_explain_one_update_batch.sql

.PHONY: monitor
monitor: docker-up
	./scripts/psql.sh -f sql/70_monitoring.sql

.PHONY: monitor-loop
monitor-loop: docker-up
	while true; do \
		clear; \
		date -u '+%Y-%m-%dT%H:%M:%SZ'; \
		./scripts/psql.sh -f sql/70_monitoring.sql; \
		sleep "$(MONITOR_INTERVAL)"; \
	done

.PHONY: generate-update
generate-update: docker-up
	mkdir -p generated
	BATCH_SIZE="$(BATCH_SIZE)" SLEEP_SECONDS="$(SLEEP_SECONDS)" \
	./scripts/generate_update_batches.sh generated/transaction_log_backfill.sql
	@printf 'Generated: generated/transaction_log_backfill.sql\n'

.PHONY: generate-delete
generate-delete: docker-up
	mkdir -p generated
	BATCH_SIZE="$(BATCH_SIZE)" SLEEP_SECONDS="$(SLEEP_SECONDS)" CUTOFF="$(CUTOFF)" \
	./scripts/generate_delete_batches.sh generated/audit_record_delete.sql
	@printf 'Generated: generated/audit_record_delete.sql\n'

.PHONY: run-generated
run-generated:
	./scripts/run_generated_update.sh generated/transaction_log_backfill.sql

.PHONY: run-delete
run-delete:
	./scripts/run_generated_delete.sh generated/audit_record_delete.sql

.PHONY: noisia-help
noisia-help:
	./scripts/run_noisia.sh help

.PHONY: noisia-wait
noisia-wait:
	./scripts/run_noisia.sh wait-xacts

.PHONY: noisia-idle
noisia-idle:
	./scripts/run_noisia.sh idle-xacts

.PHONY: noisia-temp
noisia-temp:
	./scripts/run_noisia.sh temp-files

.PHONY: noisia-rollbacks
noisia-rollbacks:
	./scripts/run_noisia.sh rollbacks

.PHONY: noisia-harsh
noisia-harsh:
	NOISIA_DURATION="$${NOISIA_DURATION:-180}" \
	NOISIA_JOBS="$${NOISIA_JOBS:-6}" \
	NOISIA_WAIT_LOCKTIME_MIN="$${NOISIA_WAIT_LOCKTIME_MIN:-10}" \
	NOISIA_WAIT_LOCKTIME_MAX="$${NOISIA_WAIT_LOCKTIME_MAX:-45}" \
	./scripts/run_noisia.sh wait-xacts

.PHONY: noisia-cleanup
noisia-cleanup:
	./scripts/run_noisia.sh cleanup
