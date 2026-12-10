#!/usr/bin/env bash
# =============================================================================
# deploy.sh - Deploy com healthcheck e rollback (Plataforma Terabits Deploy)
#
# Roda na VM. Baixa a imagem do GHCR, troca o container, testa a rota de
# saúde e, se a versão nova não responder, volta sozinho para a anterior.
# Guarda o histórico de cada app para permitir rollback manual.
# =============================================================================
set -euo pipefail

ESTADO_DIR="${ESTADO_DIR:-$HOME/.terabits-deploy}"   # onde fica o histórico
TENTATIVAS="${TENTATIVAS:-30}"                       # 30 tentativas...
INTERVALO="${INTERVALO:-2}"                          # ...a cada 2s = até 60s

uso() {
  cat <<EOF
Uso:
  $0 deploy    <app> <imagem:tag> <porta> [porta-do-container] [rota-de-saude]
  $0 rollback  <app> [imagem:tag]
  $0 status    <app>
  $0 historico <app>

Exemplos:
  $0 deploy biblioteca ghcr.io/terabits-devops/sistema-biblioteca:<commit> 8000 8000 /health
  $0 rollback biblioteca            # volta para a última versão estável
  $0 historico biblioteca
EOF
  exit 1
}

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*"; }

validar_app() {
  if [[ ! "$1" =~ ^[a-z0-9-]+$ ]]; then
    log "Nome de app inválido: '$1' (use só letras minúsculas, números e -)"
    exit 1
  fi
}

registrar() { # <app> <imagem> <status>
  echo "$(date '+%Y-%m-%d %H:%M:%S') $2 $3" >> "$ESTADO_DIR/$1/historico"
}

healthcheck() { # <porta> <rota>
  local i
  for ((i = 1; i <= TENTATIVAS; i++)); do
    if curl -fs "http://localhost:$1$2" > /dev/null; then
      return 0
    fi
    sleep "$INTERVALO"
  done
  return 1
}

subir_container() { # <app> <imagem> <porta> <porta-do-container>
  docker run -d \
    --name "$1" \
    --restart unless-stopped \
    -p "$3:$4" \
    --memory 512m --cpus 0.5 \
    --label "terabits.app=$1" \
    "$2" > /dev/null
}

deploy() {
  local app="${1:-}" imagem="${2:-}" porta="${3:-}"
  local porta_ct="${4:-8000}" rota="${5:-/health}"
  [ -z "$app" ] || [ -z "$imagem" ] || [ -z "$porta" ] && uso
  validar_app "$app"

  mkdir -p "$ESTADO_DIR/$app"
  printf 'PORTA=%s\nPORTA_CT=%s\nROTA=%s\n' "$porta" "$porta_ct" "$rota" > "$ESTADO_DIR/$app/config"

  log "Baixando a imagem $imagem"
  docker pull "$imagem"

  # Guarda a versão que está no ar, para poder voltar
  local anterior=""
  if docker container inspect "$app" > /dev/null 2>&1; then
    anterior="$(docker container inspect -f '{{.Config.Image}}' "$app")"
    log "Versão atual no ar: $anterior"
    docker rm -f "$app-anterior" > /dev/null 2>&1 || true
    docker stop "$app" > /dev/null
    docker rename "$app" "$app-anterior"
  fi

  log "Subindo a nova versão na porta $porta"
  if subir_container "$app" "$imagem" "$porta" "$porta_ct" && healthcheck "$porta" "$rota"; then
    docker rm -f "$app-anterior" > /dev/null 2>&1 || true
    echo "$imagem" > "$ESTADO_DIR/$app/atual"
    registrar "$app" "$imagem" OK
    log "DEPLOY CONCLUÍDO: $app está no ar com $imagem"
    return 0
  fi

  # A versão nova não respondeu
  log "FALHA: a nova versão não respondeu em http://localhost:$porta$rota"
  log "Últimas linhas do log do container:"
  docker logs --tail 30 "$app" 2>&1 || true
  docker rm -f "$app" > /dev/null 2>&1 || true
  registrar "$app" "$imagem" FALHOU

  if [ -n "$anterior" ]; then
    log "ROLLBACK AUTOMÁTICO: voltando para $anterior"
    docker rename "$app-anterior" "$app"
    docker start "$app" > /dev/null
    if healthcheck "$porta" "$rota"; then
      echo "$anterior" > "$ESTADO_DIR/$app/atual"
      registrar "$app" "$anterior" ROLLBACK
      log "Rollback concluído: $app voltou para $anterior"
    else
      log "ATENÇÃO: a versão anterior também não respondeu. Verifique a VM."
    fi
  else
    log "Não havia versão anterior no ar para voltar."
  fi
  return 1
}

rollback() {
  local app="${1:-}" alvo="${2:-}"
  [ -z "$app" ] && uso
  validar_app "$app"

  local dir="$ESTADO_DIR/$app"
  if [ ! -f "$dir/config" ] || [ ! -f "$dir/historico" ]; then
    log "Não encontrei histórico de deploy para '$app'."
    exit 1
  fi

  local PORTA PORTA_CT ROTA
  PORTA="$(grep '^PORTA=' "$dir/config" | cut -d= -f2)"
  PORTA_CT="$(grep '^PORTA_CT=' "$dir/config" | cut -d= -f2)"
  ROTA="$(grep '^ROTA=' "$dir/config" | cut -d= -f2)"

  local atual=""
  [ -f "$dir/atual" ] && atual="$(cat "$dir/atual")"

  # Sem versão informada: pega a última versão estável diferente da atual
  if [ -z "$alvo" ]; then
    alvo="$(awk '$4 == "OK" || $4 == "ROLLBACK" { print $3 }' "$dir/historico" \
      | grep -vxF "$atual" | tail -n 1 || true)"
  fi

  if [ -z "$alvo" ]; then
    log "Não há versão estável anterior para '$app'."
    exit 1
  fi

  log "ROLLBACK MANUAL de $app para $alvo"
  deploy "$app" "$alvo" "$PORTA" "$PORTA_CT" "$ROTA"
}

status() {
  local app="${1:-}"
  [ -z "$app" ] && uso
  validar_app "$app"
  echo "Versão registrada: $(cat "$ESTADO_DIR/$app/atual" 2>/dev/null || echo 'nenhuma')"
  docker ps -a --filter "label=terabits.app=$app" \
    --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}'
}

historico() {
  local app="${1:-}"
  [ -z "$app" ] && uso
  validar_app "$app"
  cat "$ESTADO_DIR/$app/historico" 2>/dev/null || echo "Sem histórico para '$app'."
}

case "${1:-}" in
  deploy)    shift; deploy "$@" ;;
  rollback)  shift; rollback "$@" ;;
  status)    shift; status "$@" ;;
  historico) shift; historico "$@" ;;
  *)         uso ;;
esac
