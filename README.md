# Required Tools

- task: https://taskfile.dev/
- direnv: https://direnv.net/
- minijinja-cli: https://github.com/mitsuhiko/minijinja (renders Talos config templates)
- talosctl: https://www.talos.dev/v1.6/introduction/getting-started/#talosctl
- kubectl: https://kubernetes.io/docs/reference/kubectl/
- kustomize: https://github.com/kubernetes-sigs/kustomize
- helm: https://helm.sh/
- flux: https://fluxcd.io/flux/
- flate: https://github.com/home-operations/flate
- cloudflared: https://github.com/cloudflare/cloudflared
- sops: https://github.com/getsops/sops
- age: https://github.com/FiloSottile/age
- terraform: https://developer.hashicorp.com/terraform/install
- https://github.com/sachaos/viddy

# Workstation setup

The Nix dev shell (`direnv allow`) provides the tools above. All secrets come from the
`home-ops` vault in 1Password. Per-machine credentials (`talosconfig` and `kubeconfig`)
live in the clone's `.git/home-ops/`. Git never tracks anything under `.git/`, so they
can't be committed, and every worktree of the clone shares them. To keep them elsewhere,
set `HOME_OPS_CONFIG_DIR` before the dev shell loads.

Only a few tasks call `op`: `task setup`, `bootstrap:*`, and the `talos:*` tasks that
render machine config. `kubectl`, `talosctl`, `flux` and the `flux:*` checks use the files
above and never need 1Password.

1. **Authenticate the 1Password CLI.** Pick one:
   - **Desktop app integration (preferred on a workstation).** Install the 1Password app
     and its CLI from the system (on NixOS: `programs._1password.enable` and
     `programs._1password-gui` with `polkitPolicyOwners`), then turn on Settings →
     Developer → "Integrate with 1Password CLI". `op` asks for approval in the app, so no
     token is stored anywhere. The app only trusts the machine's own `op`, so the dev
     shell puts its pinned `op` last on `PATH` as a fallback.
   - **Service account (headless machines).** In 1Password, go to Developer → Service
     Accounts → New, name it after the machine (for example `home-ops devbox`), and grant
     it **read** access to the `home-ops` vault only. Export the token as
     `OP_SERVICE_ACCOUNT_TOKEN` in your shell profile. On Debian/Ubuntu, `~/.bashrc` stops
     early for non-interactive shells (`case $- in ... return`), so put the line **above**
     that guard. Keep that file private (`chmod 600 ~/.bashrc`) and out of any dotfiles
     repo. Every process you start, including AI agents, can read this variable.
2. **Clone and set up:**
   ```sh
   git clone https://github.com/kylebartz/home-ops && cd home-ops
   direnv allow
   task setup     # writes .git/home-ops/{talosconfig,kubeconfig} and checks both
   ```

Re-run `task setup` when the cluster certificates expire (about yearly) or after a cluster
rebuild. Without either option, `eval $(op signin)` works too, but the session expires
after 30 minutes idle.

To revoke a machine, remove `.git/home-ops/` from each clone on it, and delete its service
account in 1Password if it has one.

# Insipration

- https://github.com/JJGadgets/Biohazard/tree/main
- https://github.com/bjw-s/home-ops/tree/main
- https://github.com/onedr0p/home-ops/tree/main
- https://github.com/ishioni/homelab-ops
- https://github.com/Diaoul/home-ops
- https://github.com/deedee-ops/home-ops
- https://github.com/LilDrunkenSmurf/k3s-home-cluster
- https://github.com/mihirsamdarshi/pancakebatter/tree/main
