#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Configurações
NETWORK="${NETWORK:-public_net}"

log() {
  echo -e "[setup] $*"
}

load_envfile() {
  local envfile="${ENVFILE:-${SCRIPT_DIR}/.env}"
  if [ -f "$envfile" ]; then
    log "Carregando variáveis do envfile: $envfile"
    set -a
    # shellcheck disable=SC1090
    . "$envfile"
    set +a
  else
    log "Envfile não encontrado em '$envfile' (seguindo sem carregar)."
  fi
}

# Caminhos dos compose files
COMPOSE_POSTGRES="${COMPOSE_POSTGRES:-${SCRIPT_DIR}/docker-compose-postgres.yaml}"
COMPOSE_EVOLUTION="${COMPOSE_EVOLUTION:-${SCRIPT_DIR}/docker-compose-evolution.yaml}"
COMPOSE_N8N="${COMPOSE_N8N:-${SCRIPT_DIR}/docker-compose-n8n.yaml}"
COMPOSE_TRAEFIK="${COMPOSE_TRAEFIK:-${SCRIPT_DIR}/docker-compose-traefik.yaml}"
COMPOSE_REDIS="${COMPOSE_REDIS:-${SCRIPT_DIR}/docker-compose-redis.yaml}"

# Postgres (conforme docker-compose-postgres.yaml)
PGHOST="${PGHOST:-postgres_postgres}"
PGPORT="${PGPORT:-5432}"
PGUSER="${PGUSER:-postgres}"
PGDATABASE="${PGDATABASE:-postgres}"
export PGPASSWORD="${POSTGRES_PASSWORD}"
POSTGRES_IMAGE="${POSTGRES_IMAGE:-postgres:14}"

ensure_swarm_manager() {
  local node_state
  local is_manager
  node_state=$(docker info --format '{{.Swarm.LocalNodeState}}' 2>/dev/null || echo "inactive")
  is_manager=$(docker info --format '{{.Swarm.ControlAvailable}}' 2>/dev/null || echo "false")

  if [ "$node_state" != "active" ]; then
    log "Docker Swarm inativo. Inicializando..."
    if [ -n "${SWARM_ADVERTISE_ADDR:-}" ]; then
      docker swarm init --advertise-addr "$SWARM_ADVERTISE_ADDR"
    else
      docker swarm init
    fi
    return
  fi

  if [ "$is_manager" != "true" ]; then
    echo "This node is part of a Swarm but is not a manager. Run this script on a manager node or promote this node to manager." >&2
    exit 1
  fi
  log "Docker Swarm já ativo e este nó é manager."
}

create_network() {
  if docker network inspect "$NETWORK" >/dev/null 2>&1; then
    log "Network '$NETWORK' já existe."
  else
    log "Criando network '$NETWORK'..."
    docker network create --driver overlay --attachable "$NETWORK" >/dev/null
  fi
}

deploy_stack() {
  local compose_file="$1"
  local stack_name="$2"
  log "Fazendo deploy do stack '$stack_name'..."
  docker stack deploy --prune --resolve-image always -c "$compose_file" "$stack_name"
}

wait_for_postgres() {
  local retries="${1:-60}"
  local delay="${2:-2}"
  log "Aguardando Postgres ficar pronto (host=$PGHOST port=$PGPORT user=$PGUSER)..."
  for ((i=1; i<=retries; i++)); do
    if docker run --rm --network="$NETWORK" "$POSTGRES_IMAGE" \
      pg_isready -h "$PGHOST" -p "$PGPORT" -U "$PGUSER" -d "$PGDATABASE" >/dev/null 2>&1; then
      log "Postgres está pronto."
      return 0
    fi
    sleep "$delay"
  done
  echo "Postgres not ready after $((retries*delay))s" >&2
  return 1
}

create_db_if_not_exists() {
  local db="$1"
  log "Criando database '${db}' (ignora se já existir)..."
  if ! docker run --rm --network="$NETWORK" -e PGPASSWORD="$PGPASSWORD" "$POSTGRES_IMAGE" \
    psql -h "$PGHOST" -p "$PGPORT" -U "$PGUSER" -d "$PGDATABASE" -q -c \
    "CREATE DATABASE \"${db}\" OWNER ${PGUSER}"; then
    log "Database '${db}' já existia. Prosseguindo."
  fi
}

main() {
  load_envfile
  ensure_swarm_manager
  create_network

  # Deploys
  deploy_stack "$COMPOSE_POSTGRES" "postgres"
  deploy_stack "$COMPOSE_EVOLUTION" "evolution"
  deploy_stack "$COMPOSE_N8N" "n8n"
  deploy_stack "$COMPOSE_TRAEFIK" "traefik"
  deploy_stack "$COMPOSE_REDIS" "redis"

  # Criar DBs após os deploys
  wait_for_postgres 60 2
  create_db_if_not_exists "evolution"
  create_db_if_not_exists "n8n_fila"

  log "Concluído. Databases 'evolution' e 'n8n_fila' garantidos."
}

main "$@"