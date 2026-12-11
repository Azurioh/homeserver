# shellcheck shell=bash
# Fonctions partagées par la CLI homeserver.

HS_HOME="${HS_HOME:-/opt/homeserver}"
HS_CONF_DIR="${HS_CONF_DIR:-$HOME/.config/homeserver}"
HS_CACHE_DIR="${HS_CACHE_DIR:-$HOME/.cache/homeserver}"
CRED_FILE="$HS_CONF_DIR/credentials.env"
HOST_FILE="$HS_CONF_DIR/host.env"

# ---------- Affichage ----------
if [ -t 1 ]; then
  C_BLUE=$'\033[1;34m'; C_GREEN=$'\033[1;32m'; C_YELLOW=$'\033[1;33m'
  C_RED=$'\033[1;31m'; C_DIM=$'\033[2m'; C_RESET=$'\033[0m'
else
  C_BLUE=""; C_GREEN=""; C_YELLOW=""; C_RED=""; C_DIM=""; C_RESET=""
fi

step()  { printf '\n%s==>%s %s\n' "$C_BLUE" "$C_RESET" "$*"; }
info()  { printf '    %s\n' "$*"; }
ok()    { printf '    %s✓%s %s\n' "$C_GREEN" "$C_RESET" "$*"; }
warn()  { printf '    %s!%s %s\n' "$C_YELLOW" "$C_RESET" "$*"; }
fail()  { printf '    %s✗%s %s\n' "$C_RED" "$C_RESET" "$*"; }
die()   { printf '\n%sErreur :%s %s\n' "$C_RED" "$C_RESET" "$*" >&2; exit 1; }

# ---------- Questions (lisent toujours le clavier) ----------
# ask VAR "Question" [défaut]
ask() {
  local __var=$1 __q=$2 __def=${3:-} __ans
  if [ -n "$__def" ]; then
    printf '    %s %s[%s]%s : ' "$__q" "$C_DIM" "$__def" "$C_RESET" > /dev/tty
  else
    printf '    %s : ' "$__q" > /dev/tty
  fi
  IFS= read -r __ans < /dev/tty || true
  [ -z "$__ans" ] && __ans=$__def
  printf -v "$__var" '%s' "$__ans"
}

# ask_secret VAR "Question" — saisie masquée, obligatoire
ask_secret() {
  local __var=$1 __q=$2 __ans=""
  while [ -z "$__ans" ]; do
    printf '    %s : ' "$__q" > /dev/tty
    IFS= read -rs __ans < /dev/tty || true
    printf '\n' > /dev/tty
  done
  printf -v "$__var" '%s' "$__ans"
}

# confirm "Question" [o|n] — renvoie 0 pour oui
confirm() {
  local q=$1 def=${2:-o} ans hint="[O/n]"
  [ "$def" = "n" ] && hint="[o/N]"
  printf '    %s %s : ' "$q" "$hint" > /dev/tty
  IFS= read -r ans < /dev/tty || true
  ans=${ans:-$def}
  case "$ans" in [oOyY]*) return 0 ;; *) return 1 ;; esac
}

pause() {
  printf '    %sAppuie sur Entrée pour continuer…%s' "$C_DIM" "$C_RESET" > /dev/tty
  IFS= read -r _ < /dev/tty || true
}

# ---------- Fichiers de configuration ----------
# Format KEY=valeur (échappée avec printf %q), relu avec `source`.
load_env() { [ -f "$1" ] && { set -a; . "$1"; set +a; }; return 0; }

# save_env fichier VAR1 VAR2 …
save_env() {
  local file=$1; shift
  mkdir -p "$(dirname "$file")"
  chmod 700 "$(dirname "$file")"
  local tmp; tmp=$(mktemp "$file.XXXXXX")
  chmod 600 "$tmp"
  local v
  for v in "$@"; do printf '%s=%q\n' "$v" "${!v-}" >> "$tmp"; done
  mv "$tmp" "$file"
}

# ---------- Divers ----------
require_cmd() { command -v "$1" > /dev/null 2>&1 || die "commande introuvable : $1"; }

brew_prefix() { brew --prefix 2> /dev/null || echo /opt/homebrew; }

ensure_brew_env() {
  if ! command -v brew > /dev/null 2>&1; then
    local p
    for p in /opt/homebrew/bin/brew /usr/local/bin/brew; do
      [ -x "$p" ] && eval "$("$p" shellenv)" && return 0
    done
    die "Homebrew est introuvable. Relance l'installeur."
  fi
}

# Nom de machine valide pour DNS / Tailscale : minuscules, chiffres, tirets.
slugify() {
  printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9-]+/-/g; s/^-+//; s/-+$//' | cut -c1-63
}
