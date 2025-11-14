#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Caminhos dos compose files
COMPOSE_POSTGRES="${COMPOSE_POSTGRES:-${SCRIPT_DIR}/docker-compose-postgres.yaml}"
COMPOSE_EVOLUTION="${COMPOSE_EVOLUTION:-${SCRIPT_DIR}/docker-compose-evolution.yaml}"
COMPOSE_N8N="${COMPOSE_N8N:-${SCRIPT_DIR}/docker-compose-n8n.yaml}"
COMPOSE_TRAEFIK="${COMPOSE_TRAEFIK:-${SCRIPT_DIR}/docker-compose-traefik.yaml}"
COMPOSE_REDIS="${COMPOSE_REDIS:-${SCRIPT_DIR}/docker-compose-redis.yaml}"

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

log() { echo -e "[restart] $*"; }

ensure_swarm_manager() {
  local node_state
  local is_manager
  node_state=$(docker info --format '{{.Swarm.LocalNodeState}}' 2>/dev/null || echo "inactive")
  is_manager=$(docker info --format '{{.Swarm.ControlAvailable}}' 2>/dev/null || echo "false")

  if [ "$node_state" != "active" ]; then
    echo "Docker Swarm is not active on this node. Run 'docker swarm init' or join a swarm and try again." >&2
    exit 1
  fi
  if [ "$is_manager" != "true" ]; then
    echo "This node is part of a Swarm but is not a manager. Run this on a manager node." >&2
    exit 1
  fi
}

usage() {
  cat <<USAGE
Uso: $(basename "$0") <alvo> [--redeploy|--force]

Alvos disponíveis:
  postgres   Reinicia o serviço do stack postgres
  evolution  Reinicia o serviço do stack evolution
  n8n        Reinicia os serviços do stack n8n (editor, webhook, worker)
  traefik    Reinicia o serviço do stack traefik
  redis      Reinicia o serviço do stack redis
  all        Reinicia todos os serviços acima

Modo (opcional, default: --redeploy):
  --redeploy  Reaplica o stack via docker stack deploy (aplica mudanças de env do compose)
  --force     Força atualização do(s) serviço(s) existentes sem reprocessar compose

Exemplos:
  $(basename "$0") evolution --redeploy
  $(basename "$0") n8n --force
  $(basename "$0") all
USAGE
}

get_services_for_target() {
  case "$1" in
    postgres)
      echo "postgres_postgres"
      ;;
    evolution)
      echo "evolution_evolution_v2"
      ;;
    n8n)
      echo "n8n_n8n_editor n8n_n8n_webhook n8n_n8n_worker"
      ;;
    traefik)
      echo "traefik_traefik"
      ;;
    redis)
      echo "redis_redis"
      ;;
    all)
      echo "postgres_postgres evolution_evolution_v2 n8n_n8n_editor n8n_n8n_webhook n8n_n8n_worker traefik_traefik redis_redis typebot_typebot-builder typebot_typebot-viewer"
      ;;
    *)
      return 1
      ;;
  esac
}

get_stacks_for_target() {
  case "$1" in
    postgres)
      echo "postgres"
      ;;
    evolution)
      echo "evolution"
      ;;
    n8n)
      echo "n8n"
      ;;
    traefik)
      echo "traefik"
      ;;
    redis)
      echo "redis"
      ;;
    all)
      echo "postgres evolution n8n traefik redis"
      ;;
    *)
      return 1
      ;;
  esac
}

redeploy_stack() {
  local stack="$1"
  local compose_file
  case "$stack" in
    postgres) compose_file="$COMPOSE_POSTGRES" ;;
    evolution) compose_file="$COMPOSE_EVOLUTION" ;;
    n8n) compose_file="$COMPOSE_N8N" ;;
    traefik) compose_file="$COMPOSE_TRAEFIK" ;;
    redis) compose_file="$COMPOSE_REDIS" ;;
    *) echo "Stack desconhecido: $stack" >&2; return 1 ;;
  esac
  log "Redeploy do stack '$stack'..."
  docker stack deploy --prune --resolve-image always -c "$compose_file" "$stack"
}

restart_service() {
  local svc="$1"
  if ! docker service inspect "$svc" >/dev/null 2>&1; then
    log "Serviço não encontrado: $svc (pulando)"
    return 0
  fi
  log "Reiniciando serviço: $svc"
  docker service update --force "$svc" 1>/dev/null
}

main() {
  local target="${1:-}"
  local mode="${2:---redeploy}"
  if [ -z "$target" ] || [ "$target" = "-h" ] || [ "$target" = "--help" ]; then
    usage
    exit 1
  fi

  ensure_swarm_manager
  load_envfile

  case "$mode" in
    --redeploy)
      local stacks
      if ! stacks=$(get_stacks_for_target "$target"); then
        echo "Alvo inválido: $target" >&2; usage; exit 1
      fi
      for st in $stacks; do
        redeploy_stack "$st"
      done
      ;;
    --force)
      local services
      if ! services=$(get_services_for_target "$target"); then
        echo "Alvo inválido: $target" >&2; usage; exit 1
      fi
      for svc in $services; do
        restart_service "$svc"
      done
      ;;
    *)
      echo "Modo inválido: $mode" >&2; usage; exit 1
      ;;
  esac

  log "Concluído."
}

main "$@"