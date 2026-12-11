# Talos

Machine config for the three control-plane nodes (augustus, nero, titus),
rendered from templates on demand. Rendered configs contain secrets, so
they're never written to the repo: tasks pipe them straight to `talosctl`.

| Path                    | Purpose                                                                          |
| ----------------------- | -------------------------------------------------------------------------------- |
| `machineconfig.yaml.j2` | Config shared by every node                                                      |
| `nodes/<node>.yaml.j2`  | Per-node patch (hostname). The `# ip:` comment is the address tasks use          |
| `schematic.yaml.j2`     | [Image Factory](https://factory.talos.dev) schematic: kernel args and extensions |
| `secrets.op.yaml`       | Secrets bundle layout with `op://` references, resolved by `op inject`           |

Versions come from `kubernetes/apps/system-upgrade/.env` (`TALOS_VERSION`,
`KUBERNETES_VERSION`), the same file the system-upgrade-controller plans
read. Renovate updates it.

## How rendering works

```
op inject -i secrets.op.yaml                         # secrets bundle from 1Password
  | minijinja-cli machineconfig.yaml.j2 -            # + schematic ID and versions
  | talosctl machineconfig patch /dev/stdin -p @nodes/<node>.yaml.j2
```

The bundle has the layout `talosctl gen secrets` writes, stored as fields of
the `talos` item in the `home-ops` 1Password vault.

## Tasks

```sh
task talos:validate                  # render every node with a throwaway bundle and validate (no 1Password needed)
task talos:diff-node NODE=nero       # dry-run apply: what would change on the node
task talos:apply-node NODE=nero      # apply (asks first)
task talos:upgrade-node NODE=nero    # upgrade Talos to TALOS_VERSION (normally the upgrade controller does this)
task talos:upgrade-k8s               # upgrade Kubernetes to KUBERNETES_VERSION
task talos:gen-talosconfig           # rebuild talosconfig from the bundle (`task setup` runs this and talos:kubeconfig)
task talos:render-config NODE=nero   # print the full config (contains secrets)
```

After changing a template, run `task talos:validate`, then
`task talos:diff-node` on each node before applying.

## Adding a node

Copy a file in `nodes/`, change the hostname and `# ip:`. A worker would also
need `machine.type: worker` and no control-plane sections; that layout
doesn't exist yet because every node is a control plane.
