#!/usr/bin/env bash
# homeserver — installeur en une commande
#
#   curl -fsSL https://homeserver.alancunin.fr | bash
#
# (redirection Cloudflare vers https://raw.githubusercontent.com/Azurioh/homeserver/main/install.sh)
#
# Télécharge le repo dans /opt/homeserver, installe la commande `homeserver`
# puis lance l'assistant de configuration.
#
# Tout le script est dans une fonction appelée à la dernière ligne :
# si le téléchargement est interrompu, rien n'est exécuté.

set -euo pipefail

main() {
  local repo_url="${HOMESERVER_REPO:-https://github.com/Azurioh/homeserver.git}"
  local branch="${HOMESERVER_BRANCH:-main}"
  local hs_home="${HS_HOME:-/opt/homeserver}"

  say() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
  die() { printf '\033[1;31mErreur :\033[0m %s\n' "$*" >&2; exit 1; }

  [ "$(uname -s)" = "Darwin" ] || die "seul macOS est pris en charge pour l'instant."
  [ "$(id -u)" -ne 0 ] || die "lance l'installeur avec ton compte admin, sans sudo."

  # Les questions doivent lire le clavier, même quand le script arrive par `curl | bash`.
  [ -r /dev/tty ] || die "aucun terminal interactif disponible."

  say "Vérification des droits administrateur (mot de passe de ta session)"
  sudo -v < /dev/tty

  if ! command -v brew > /dev/null 2>&1; then
    for p in /opt/homebrew/bin/brew /usr/local/bin/brew; do
      [ -x "$p" ] && eval "$("$p" shellenv)" && break
    done
  fi
  if ! command -v brew > /dev/null 2>&1; then
    say "Installation de Homebrew"
    NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)" < /dev/null
    eval "$(/opt/homebrew/bin/brew shellenv)"
  fi

  command -v git > /dev/null 2>&1 || brew install git

  if [ -d "$hs_home/.git" ]; then
    say "Mise à jour de $hs_home"
    git -C "$hs_home" pull --ff-only
  else
    say "Téléchargement de homeserver dans $hs_home"
    sudo mkdir -p "$hs_home"
    sudo chown "$(id -un)":staff "$hs_home"
    git clone --branch "$branch" "$repo_url" "$hs_home"
  fi

  sudo mkdir -p /usr/local/bin
  sudo ln -sf "$hs_home/bin/homeserver" /usr/local/bin/homeserver

  say "Lancement de l'assistant"
  exec "$hs_home/bin/homeserver" setup < /dev/tty
}

main "$@"
