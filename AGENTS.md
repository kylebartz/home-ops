# AGENTS.md

Guidance for AI agents (Claude Code, Codex, and others) working in this repo.
`CLAUDE.md` is a symlink to this file. Keep one source of truth here.

## What this repo is

GitOps definition of a 3-node homelab Kubernetes cluster. Flux reconciles
`main` into the live cluster, so **a merged change is a deployed change**.

- Nodes: `augustus` (192.168.1.14), `nero` (.15), `titus` (.16). All are
  control-plane nodes; the API VIP is 192.168.1.100.
- OS: Talos Linux. Machine config is rendered from templates in
  `kubernetes/talos/` (see its README). Talos and Kubernetes versions live in
  `kubernetes/apps/system-upgrade/.env`. tuppr reads it too: merging a bump
  there upgrades the nodes one at a time, gated on Ceph `HEALTH_OK`.
- Storage: Rook-Ceph (`ceph-block`, 3 replicas) for replicated PVCs, OpenEBS
  (`local-hostpath`) for node-local volumes, VolSync + restic for backups to
  MinIO and Backblaze B2.
- Databases: CloudNativePG, one cluster per app (`components/cnpg`), backed up
  with the Barman Cloud plugin to MinIO. A cluster always restores from its
  backup on create, so a rebuild needs no edits; a new app is seeded once with
  `task cnpg:seed`.
- Secrets: External Secrets from 1Password (`ClusterSecretStore`
  `onepassword`). SOPS + age only for the Flux bootstrap secret.
- Ingress: ingress-nginx with classes `internal` and `external`, Cloudflare
  tunnel, external-dns.

## Repo tooling

The dev environment is the Nix flake + direnv + Taskfile. These stay; don't
propose mise, just, or similar replacements.

- `direnv allow` loads the flake dev shell and sets `KUBECONFIG` and
  `TALOSCONFIG` (both in the clone's `.git/home-ops/`, shared by every
  worktree) and `SOPS_AGE_KEY_FILE`.
- `task setup` (human-only) writes those two files from 1Password. If
  kubectl/talosctl fail with missing or expired credentials, ask the user to
  run it; see README "Workstation setup".
- 1Password auth is either the desktop-app integration (`op` prompts the user
  in the app) or a service account whose `OP_SERVICE_ACCOUNT_TOKEN` is exported
  in the user's shell profile, and then is in your environment too. Never run
  `op`, never print the environment (`env`, `printenv`, `set`, `/proc/*/environ`),
  and never echo, log or pass that variable anywhere.
- `task --list` shows every task. Taskfiles live in `.taskfiles/`.
- CLI versions come from the nixpkgs pin in `flake.lock`, except `flux`,
  `flate`, `kubectl` and `talosctl`, which are release builds pinned in
  `flake.nix`. Bump `talosctl` with every Talos step and keep `kubectl` within
  one minor of the cluster; keep `flux` matching the Flux distribution in the
  flux-instance values. Renovate doesn't update these.

## Layout

```
kubernetes/
  apps/<namespace>/<app>/ks.yaml        Flux Kustomization for one app
  apps/<namespace>/<app>/app/           HelmRelease + kustomization.yaml (+ extras)
  apps/<namespace>/kustomization.yaml   lists every ks.yaml in the namespace
  apps/flux-system/flux-operator/instance  Flux install; Flux syncs kubernetes/apps and sets
                                        defaults for every HelmRelease (values.yaml)
  components/common                     namespace boilerplate (every namespace)
  components/volsync                    PVC + VolSync backup/restore wiring
  components/cnpg                       per-app Postgres cluster + backups (pg18, pgvector)
  flux/meta/repositories/               HelmRepositories for charts not yet on OCI (cluster-meta)
  bootstrap/                            helmfile used only for a fresh cluster
  talos/                                Talos config templates (no secrets)
.taskfiles/                             Taskfile includes (talos, flux, volsync, ...)
.renovate/                              Renovate config fragments
```

## Rules

### The cluster is live

- Editing files never authorizes changing the cluster. Don't run
  `kubectl apply/delete/patch/edit/scale`, `flux reconcile/suspend/resume`,
  `talosctl apply-config/upgrade/reboot/reset`, `helm install/upgrade`, or any
  Ceph write command unless the user asks for that specific action.
- Read-only inspection (`kubectl get/describe/logs`, `flux get`,
  `talosctl get/dmesg/read`, `ceph status` via the toolbox) is fine.
- Before rebooting or draining a node, check Ceph health, etcd membership,
  where the VIP lives, and which pods use node-local volumes there. Never take
  down a second node while Ceph is degraded.

### Data loss needs explicit confirmation

Ask first, and say what gets deleted, for any change that touches:

- PVCs, StorageClasses, or anything under `kubernetes/apps/rook-ceph/`
- VolSync settings (`components/volsync`, `VOLSYNC_*` substitutions)
- Removing an app or a `ks.yaml`. `flux-system` and app Kustomizations use
  `prune: true`, so removal deletes the app's PVCs.
- Renaming an app, namespace, or Flux Kustomization (also a delete + create)

### Secrets

- Never commit credentials, kubeconfig, talosconfig, rendered Talos configs,
  or age keys. The repo holds only `op://` references; values come from the
  `home-ops` vault in 1Password.
- App secrets: an `ExternalSecret` against the `onepassword`
  `ClusterSecretStore`, with the 1Password item named after the app.
- Never print secret values in output, PR descriptions, or commit messages.

### Conventions

- One app = `kubernetes/apps/<ns>/<app>/ks.yaml` + `app/`. Add the `ks.yaml`
  to `kubernetes/apps/<ns>/kustomization.yaml`.
- `ks.yaml` stays minimal, keys sorted: `targetNamespace`, `dependsOn` for
  what it needs, `postBuild.substitute` for `APP` and `VOLSYNC_CAPACITY`, and
  `interval: 1h`. Its namespace comes from the namespace `kustomization.yaml`.
  Set `wait`/`timeout` only when something depends on its health.
- Stateful apps add `components: [../../../../components/volsync]`. The PVC is
  named `${APP}` and is filled from the `${APP}-bootstrap` ReplicationDestination's
  snapshot. That restore runs once, when the destination is first created, so a
  new app gets its latest backup but a PVC recreated later gets that old
  snapshot. Before recreating a PVC, run `task volsync:rebootstrap` (it also
  flattens the RBD clone chain); to roll an existing PVC back, use
  `task volsync:restore`. `task volsync:snapshot APP=<app>` takes a backup now.
- Each HelmRelease pulls its chart from its own `ocirepository.yaml` in the
  same directory: `chartRef: {kind: OCIRepository, name: <release>}`. Apps use
  bjw-s `app-template` from `oci://ghcr.io/bjw-s-labs/helm/app-template`.
- Containers run as non-root (568:568) with a read-only root filesystem and
  all capabilities dropped unless the app needs otherwise.
- Pin image tags. Keep a digest where one is already used; Renovate maintains
  both.
- Commit messages follow Conventional Commits, e.g.
  `feat(home): add actual`, `fix(network): ...`.

### Validate before calling a change done

```sh
task flux:test    # flate: render + validate every Kustomization and HelmRelease
task flux:diff    # flate: diff the rendered output against origin/main
nix fmt           # treefmt: oxfmt (YAML/JSON/Markdown), alejandra, shfmt
```

CI runs the flate checks on every PR that touches `kubernetes/`, and the
format check on every PR. The dev shell installs a pre-commit hook that runs
`nix fmt` on staged files. Never format `*.sops.*` files: it breaks their MAC.
Report which checks you ran and which you couldn't.

### Upgrades

- Step Talos and Kubernetes one minor version at a time. Check Talos's support
  matrix for each Talos/Kubernetes pairing first.
- For Renovate PRs, read the upstream release notes for anything breaking and
  check the rendered diff. See `.agents/skills/renovate-review/`.

## Skills

Task workflows live in `.agents/skills/<name>/SKILL.md`:

- `cluster-health`: read-only health sweep (Flux, pods, Ceph, backups, alerts)
- `add-app`: scaffold a new app the way this repo expects
- `remove-app`: remove an app, keep its backups 30 days, then delete them
- `renovate-review`: review a Renovate PR

## Current state

The cluster is mid-modernization. Run the `cluster-health` skill before any
change that touches nodes or storage, and stop if Ceph isn't `HEALTH_OK`.
