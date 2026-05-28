#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

usage() {
  cat <<'USAGE'
Usage:
  scripts/noisia_background.sh start
  scripts/noisia_background.sh stop
  scripts/noisia_background.sh status
  scripts/noisia_background.sh logs
  scripts/noisia_background.sh cleanup

Environment:
  NOISIA_BACKGROUND_PREFIX=massive-dml-noisia
  NOISIA_BACKGROUND_DURATION=86400
  NOISIA_BACKGROUND_WAIT_JOBS=4
  NOISIA_BACKGROUND_IDLE_JOBS=2
  NOISIA_BACKGROUND_TEMP_JOBS=1
  NOISIA_BACKGROUND_ROLLBACK_JOBS=2
  TAIL=80

The start action runs several detached noisia containers in the Docker Compose
network. Use stop to remove only those background noisia containers.
USAGE
}

ENV_FILE="${ENV_FILE:-.env}"
if [[ "$ENV_FILE" = /* ]]; then
  ENV_PATH="$ENV_FILE"
else
  ENV_PATH="$REPO_DIR/$ENV_FILE"
fi

if [[ -f "$ENV_PATH" ]]; then
  set -a
  # shellcheck disable=SC1090
  source "$ENV_PATH"
  set +a
fi

read -r -a COMPOSE_CMD <<< "${COMPOSE:-docker compose}"
COMPOSE_ARGS=()
if [[ -f "$ENV_PATH" ]]; then
  COMPOSE_ARGS+=(--env-file "$ENV_PATH")
fi

POSTGRES_DB="${POSTGRES_DB:-massive_dml_lab}"
POSTGRES_USER="${POSTGRES_USER:-postgres}"
POSTGRES_PASSWORD="${POSTGRES_PASSWORD:-postgres}"
NOISIA_CONNINFO="${NOISIA_CONNINFO:-host=postgres port=5432 dbname=$POSTGRES_DB user=$POSTGRES_USER password=$POSTGRES_PASSWORD sslmode=disable}"
NOISIA_BACKGROUND_PREFIX="${NOISIA_BACKGROUND_PREFIX:-massive-dml-noisia}"
NOISIA_BACKGROUND_DURATION="${NOISIA_BACKGROUND_DURATION:-86400}"
TAIL="${TAIL:-80}"

container_name() {
  printf '%s-%s\n' "$NOISIA_BACKGROUND_PREFIX" "$1"
}

container_names() {
  docker ps -a --format '{{.Names}}' | while IFS= read -r name; do
    case "$name" in
      "$NOISIA_BACKGROUND_PREFIX"-*) printf '%s\n' "$name" ;;
    esac
  done
}

compose_up() {
  "${COMPOSE_CMD[@]}" "${COMPOSE_ARGS[@]}" up -d postgres
  "$REPO_DIR/scripts/wait_for_pg.sh"
}

run_detached() {
  local label="$1"
  local container_id
  local name
  shift
  name="$(container_name "$label")"

  docker rm -f "$name" >/dev/null 2>&1 || true

  container_id="$("${COMPOSE_CMD[@]}" "${COMPOSE_ARGS[@]}" run -d --name "$name" noisia "$@")"
  printf 'started %s (%s)\n' "$name" "$container_id"
}

start_workloads() {
  compose_up

  run_detached wait \
    --conninfo "$NOISIA_CONNINFO" \
    --duration "$NOISIA_BACKGROUND_DURATION" \
    --jobs "${NOISIA_BACKGROUND_WAIT_JOBS:-4}" \
    --wait-xacts \
    --wait-xacts.locktime-min="${NOISIA_WAIT_LOCKTIME_MIN:-10}" \
    --wait-xacts.locktime-max="${NOISIA_WAIT_LOCKTIME_MAX:-45}"

  run_detached idle \
    --conninfo "$NOISIA_CONNINFO" \
    --duration "$NOISIA_BACKGROUND_DURATION" \
    --jobs "${NOISIA_BACKGROUND_IDLE_JOBS:-2}" \
    --idle-xacts \
    --idle-xacts.naptime-min="${NOISIA_IDLE_NAPTIME_MIN:-10}" \
    --idle-xacts.naptime-max="${NOISIA_IDLE_NAPTIME_MAX:-60}"

  run_detached temp \
    --conninfo "$NOISIA_CONNINFO" \
    --duration "$NOISIA_BACKGROUND_DURATION" \
    --jobs "${NOISIA_BACKGROUND_TEMP_JOBS:-1}" \
    --temp-files \
    --temp-files.rate="${NOISIA_TEMP_FILES_RATE:-2}" \
    --temp-files.scale-factor="${NOISIA_TEMP_FILES_SCALE_FACTOR:-10}"

  run_detached rollbacks \
    --conninfo "$NOISIA_CONNINFO" \
    --duration "$NOISIA_BACKGROUND_DURATION" \
    --jobs "${NOISIA_BACKGROUND_ROLLBACK_JOBS:-2}" \
    --rollbacks \
    --rollbacks.min-rate="${NOISIA_ROLLBACKS_MIN_RATE:-5}" \
    --rollbacks.max-rate="${NOISIA_ROLLBACKS_MAX_RATE:-20}"
}

stop_workloads() {
  local found=0
  for name in $(container_names); do
    found=1
    docker rm -f "$name" >/dev/null
    printf 'removed %s\n' "$name"
  done

  if [[ "$found" = "0" ]]; then
    printf 'no background noisia containers found with prefix %s\n' "$NOISIA_BACKGROUND_PREFIX"
  fi
}

status_workloads() {
  local names
  names="$(container_names)"
  if [[ -z "$names" ]]; then
    printf 'no background noisia containers found with prefix %s\n' "$NOISIA_BACKGROUND_PREFIX"
    return 0
  fi

  docker ps -a \
    --filter "name=$NOISIA_BACKGROUND_PREFIX-" \
    --format 'table {{.Names}}\t{{.Status}}\t{{.Image}}\t{{.Command}}'
}

logs_workloads() {
  local found=0
  for name in $(container_names); do
    found=1
    printf '== %s ==\n' "$name"
    docker logs --tail "$TAIL" "$name" || true
  done

  if [[ "$found" = "0" ]]; then
    printf 'no background noisia containers found with prefix %s\n' "$NOISIA_BACKGROUND_PREFIX"
  fi
}

ACTION="${1:-}"
case "$ACTION" in
  start) start_workloads ;;
  stop) stop_workloads ;;
  status) status_workloads ;;
  logs) logs_workloads ;;
  cleanup)
    stop_workloads
    "$REPO_DIR/scripts/run_noisia.sh" cleanup
    ;;
  help|-h|--help|'')
    usage
    ;;
  *)
    usage >&2
    echo "Unknown action: $ACTION" >&2
    exit 2
    ;;
esac
