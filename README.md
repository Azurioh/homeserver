# homeserver

Transforme un Mac (Linux bientôt) en serveur accessible et récupérable à distance, en une commande :

```bash
curl -fsSL https://homeserver.alancunin.fr | bash
```

<sub>`homeserver.alancunin.fr` redirige vers `https://raw.githubusercontent.com/Azurioh/homeserver/main/install.sh` (règle de redirection Cloudflare, voir plus bas). Le `-L` de `-fsSL` est nécessaire pour suivre la redirection.</sub>

Ce que la machine obtient :

| Brique | Rôle |
|---|---|
| **Anti-veille** | `pmset` + réapplication à chaque démarrage (capot fermé OK) |
| **SSH par clé uniquement** | mots de passe refusés, `AllowUsers` limité à ton compte |
| **Tailscale** | en service système : démarre au boot, sans session ouverte |
| **Cloudflare Tunnel** | `ssh-<machine>.<domaine>`, protégé par Cloudflare Access (OTP sur ton email) |
| **Watchdog** | toutes les 5 min : relance Wi-Fi / Tailscale / cloudflared, signal de vie healthchecks.io |
| **Trigger de secours** | page `trigger.<domaine>` pour relancer un service ou redémarrer une machine depuis ton téléphone |

Relancer la commande sur une machine déjà configurée ne change que ce qui diffère : c'est la même procédure pour installer, réparer et mettre à jour.

**Rien n'est modifié sans ton accord.** Chaque étape affiche d'abord ce qui va changer, puis attend ta confirmation :

| Étape | Aperçu affiché |
|---|---|
| Bucket R2 | création si absent |
| Cloudflare (commun, puis machine) | ressources existantes reprises et écrasées (⚠), diff Terraform complet, résumé `+ créé / ~ modifié / ± remplacé / - supprimé` |
| healthchecks.io | création, ou réglages avant → après d'une sonde existante |
| Mac | simulation Ansible (`--check --diff`) : fichiers avant → après, commandes prévues (→), éléments écrasés (⚠) |

---

## Avant la première installation

### Sur la machine
1. macOS à jour (Tahoe 26.5+ pour le déverrouillage FileVault en SSH), compte **administrateur**.
2. **FileVault** activé (l'installeur propose de le faire).
3. **Session à distance** activée : Réglages > Général > Partage (l'installeur t'y emmène si besoin).
4. Mac branché sur secteur, Wi-Fi « Adresse privée » réglée sur **Fixe**.

### Identifiants (une seule fois, réutilisés pour toutes les machines)

Garde-les dans un endroit sûr (app Mots de passe d'Apple, par exemple) : chaque nouvelle machine te les redemandera.

**1. Token API Cloudflare** — Mon profil > API Tokens > Create Token > *Create Custom Token*

| Portée | Permission |
|---|---|
| Account · Cloudflare Tunnel | Edit |
| Account · Access: Apps and Policies | Edit |
| Account · Workers Scripts | Edit |
| Account · Workers KV Storage | Edit |
| Account · Workers R2 Storage | Edit |
| Account · Account Settings | Read |
| Zone · DNS | Edit |
| Zone · Workers Routes | Edit |
| Zone · Zone | Read |

Ressources de zone : ton domaine uniquement.

**R2** doit être activé une fois sur le compte (onglet R2 du dashboard). Le bucket `homeserver-tfstate` qui stocke l'état Terraform est créé par le script, et ses clés d'accès sont dérivées du token ci-dessus : rien d'autre à préparer.

**2. healthchecks.io** — Projet > Settings > API Access > clé **read-write**.

**3. Tailscale** — deux options, l'assistant te demande laquelle :

- **Client OAuth (recommandé)** : le script génère lui-même une clé à usage unique pour chaque nouvelle machine et lui donne le tag `tag:homeserver`. Les machines taguées n'ont pas d'expiration de clé : plus rien à faire dans la console. À préparer une fois :
  1. *Access controls* : déclarer le tag dans la politique :
     ```json
     "tagOwners": { "tag:homeserver": ["autogroup:admin"] }
     ```
     Si ta politique n'autorise pas déjà tout le monde vers tout le monde, ajoute une règle qui laisse tes appareils joindre `tag:homeserver`.
  2. *Settings > Trust credentials (OAuth clients) > Generate* : scope **Keys > Auth Keys : Write**, tag **`tag:homeserver`**. Note le *Client ID* et le *Client secret*.
- **Auth key manuelle** : console > Settings > Keys > *Generate auth key* (usage unique, non éphémère), demandée seulement quand une machine n'est pas encore connectée. Pense ensuite à désactiver l'expiration de la clé de la machine.

Une machine déjà connectée n'est pas modifiée : elle garde son propriétaire actuel (pas de tag). `homeserver setup --reconfigure` permet de passer en OAuth plus tard.

---

## Commandes

```bash
homeserver setup            # assistant complet (première installation, --reconfigure pour tout redemander)
homeserver update           # récupère la dernière version du repo et réapplique
homeserver apply            # réapplique sans mettre à jour le repo
homeserver status           # services, Tailscale, derniers incidents
homeserver doctor           # FileVault, veille, SSH, versions…
homeserver trigger-secret   # secret de la page de secours
```

`--yes` évite la confirmation avant les changements Cloudflare.

Les mises à jour ne sont **jamais** automatiques : une erreur poussée sur le repo pourrait sinon couper l'accès à toutes les machines en même temps. Teste sur une machine, puis les autres.

---

## Se connecter

**Via Tailscale** (au quotidien) : `ssh <user>@<machine>`

**Via Cloudflare** (secours, indépendant de Tailscale) — sur ton poste :

```bash
brew install cloudflared
```

`~/.ssh/config` :
```
Host ssh-*.exemple.fr
  ProxyCommand /opt/homebrew/bin/cloudflared access ssh --hostname %h
```

puis `ssh <user>@ssh-<machine>.exemple.fr` (le navigateur s'ouvre pour l'OTP).

**Page de secours** : `https://trigger.exemple.fr` → OTP, puis le secret (`homeserver trigger-secret`).
⚠️ « Redémarrer » laisse la machine bloquée sur l'écran FileVault si personne ne peut la déverrouiller (sur place, ou en SSH depuis le réseau local).

---

## Fonctionnement

```
install.sh            → installe Homebrew/git, clone dans /opt/homeserver, lance l'assistant
bin/homeserver        → CLI (assistant, aperçus, Terraform, healthchecks, Ansible)
terraform/shared      → Worker de secours + KV, policies Access, page trigger   (état R2 : shared.tfstate)
terraform/host        → tunnel, route SSH, DNS, app Access, token du trigger    (état R2 : hosts/<nom>.tfstate)
ansible/              → configuration de la machine (rôles base, ssh, tailscale, cloudflared, watchdog, trigger)
worker/trigger.js     → code du Worker (multi-machines)
```

Fichiers locaux, lisibles par toi seul :
- `~/.config/homeserver/credentials.env` — identifiants
- `~/.config/homeserver/host.env` — réglages de la machine
- `~/.config/homeserver/authorized_keys` — clés SSH autorisées

Sur la machine : scripts dans `/usr/local/sbin/homeserver-*.sh` (root, 700), services `com.homeserver.*`, logs `/var/log/homeserver-*.log` (incidents uniquement).

---

## Machine ou compte déjà configurés à la main

Pas besoin de nettoyer avant. Le script détecte ce qui existe déjà et te le liste avant d'y toucher :

```
⚠ Ces ressources existent déjà sur Cloudflare (créées hors de homeserver).
⚠ Elles vont être reprises et leurs réglages écrasés :
   ⚠  Tunnel « home-macbook-m4 » (2a1c7def-…)
   ⚠  DNS « ssh-m4.exemple.fr » (aujourd'hui : CNAME → 2a1c…cfargotunnel.com)
   ⚠  App Access « ssh-m4 » sur ssh-m4.exemple.fr (policies remplacées par : ton email)
```

Elles sont importées dans Terraform (pas de doublon, pas de suppression) puis mises en conformité ; le diff qui suit montre exactement ce qui change. Sont détectés : tunnel du même nom, enregistrement DNS SSH, apps Access du sous-domaine SSH et de la page de secours, Worker, KV et domaine de la page de secours, sonde healthchecks du même nom.

Sur le Mac, la simulation signale de la même façon les anciens services `fr.alancunin.*` (retirés), le service cloudflared lié à un autre tunnel (remplacé) et les scripts existants (diff avant → après).

Ce qui n'est pas repris reste en place et inutilisé, par exemple d'anciennes policies Access : tu peux les supprimer à la main quand tu veux.

---

## URL d'installation

`homeserver.alancunin.fr` est une simple redirection Cloudflare, configurée une fois à la main :
1. DNS : `AAAA homeserver → 100::`, **Proxied**
2. Rules > Redirect Rule : *Hostname equals* `homeserver.alancunin.fr` → **302** vers
   `https://raw.githubusercontent.com/Azurioh/homeserver/main/install.sh` (sans conserver la query string)

---

## Feuille de route

- [x] macOS
- [ ] Linux (Debian/Ubuntu) : systemd, `nmcli`, déverrouillage LUKS via dropbear-initramfs
- [x] URL courte d'installation (`homeserver.alancunin.fr`)
