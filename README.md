# homeserver

Transforme un Mac (Linux bientôt) en serveur accessible et récupérable à distance, en une commande :

```bash
curl -fsSL https://raw.githubusercontent.com/Azurioh/homeserver/main/install.sh | bash
```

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
| Account · Account Settings | Read |
| Zone · DNS | Edit |
| Zone · Workers Routes | Edit |
| Zone · Zone | Read |

Ressources de zone : ton domaine uniquement.

**2. Stockage de l'état Terraform (R2)**
- R2 > *Create bucket* : `homeserver-tfstate`
- R2 > *Manage API tokens* > *Create API token* : **Object Read & Write**, limité à ce bucket.
  Note l'*Access Key ID* et le *Secret Access Key*.

**3. healthchecks.io** — Projet > Settings > API Access > clé **read-write**.

**4. Tailscale** (seulement si la machine n'est pas déjà connectée) — console > Settings > Keys > *Generate auth key*.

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
bin/homeserver        → CLI (assistant, Terraform, healthchecks, Ansible)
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

## Migrer une machine configurée à la main

Les ressources créées à la main portent des noms qui entrent en conflit avec celles de Terraform. Supprime-les **avant** le premier `homeserver setup` (reste connecté via Tailscale, qui n'est pas touché) :

**Cloudflare**
1. Zero Trust > Access controls > Applications : supprime les apps `ssh-…` et `trigger…`.
2. Zero Trust > Access controls > Policies : supprime `Alan only` et `Bypass machine`.
3. Networking > Tunnels : supprime le tunnel de la machine (le SSH via Cloudflare coupe jusqu'à la fin de l'installation).
4. DNS : supprime les enregistrements `ssh-…` et `trigger` s'ils restent.
5. Workers : supprime `homeserver-trigger` (et son domaine personnalisé), puis la KV `homeserver-trigger`.

**healthchecks.io** : renomme l'ancienne sonde avec le nom de la machine (elle sera réutilisée) ou supprime-la.

**Sur le Mac** : rien à faire. Les anciens services `fr.alancunin.*` sont retirés et cloudflared est réinstallé avec le nouveau tunnel automatiquement. `/etc/ssh/sshd_config.d/100-hardening.conf` peut rester (mêmes réglages) ou être supprimé.

---

## Feuille de route

- [x] macOS
- [ ] Linux (Debian/Ubuntu) : systemd, `nmcli`, déverrouillage LUKS via dropbear-initramfs
- [ ] URL courte d'installation (`setup.<domaine>`)
