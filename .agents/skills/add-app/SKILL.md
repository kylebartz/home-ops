---
name: add-app
description: Scaffold a new app in kubernetes/apps the way this repo expects, with the Flux Kustomization, an app-template HelmRelease, optional VolSync backups, and an optional 1Password ExternalSecret. Use when asked to add or deploy a new app.
---

# Add an app

Use `kubernetes/apps/home/actual/` as the reference. It is a small stateful
app with a backed-up PVC and an internal ingress.

## Ask first if it isn't clear

- Namespace (an existing one under `kubernetes/apps/`, or a new one)
- Does it keep state? If so, how big is the volume? That sets `VOLSYNC_CAPACITY`.
- Internal only (`internal` ingress class) or public (`external`)? What
  hostname?
- Does it need secrets? They go in a 1Password item named after the app.

## Files

```
kubernetes/apps/<ns>/<app>/
  ks.yaml
  app/
    kustomization.yaml
    ocirepository.yaml
    helmrelease.yaml
    externalsecret.yaml   # only if it needs secrets
```

Then add `- ./<app>/ks.yaml` to `kubernetes/apps/<ns>/kustomization.yaml`.

### ks.yaml

Copy `kubernetes/apps/home/actual/ks.yaml` and change:

- `metadata.name: &app <app>` and `namespace: &namespace <ns>`
- `path: ./kubernetes/apps/<ns>/<app>/app`
- `postBuild.substitute.VOLSYNC_CAPACITY` to the volume size
- `dependsOn`: stateful apps keep `onepassword` (namespace
  `external-secrets`, since the VolSync component's restic credentials are
  ExternalSecrets) and `rook-ceph-cluster` (namespace `rook-ceph`). Stateless
  apps only need `onepassword` if they have their own ExternalSecret.

Stateless apps drop the `components:` block, `rook-ceph-cluster`, and
`VOLSYNC_CAPACITY`.

### ocirepository.yaml

Copy `kubernetes/apps/home/actual/app/ocirepository.yaml` and set
`metadata.name` to the app. List it in `app/kustomization.yaml` before
`helmrelease.yaml`.

### helmrelease.yaml

- `chartRef: {kind: OCIRepository, name: <app>}`
- Pin the image `tag` to a release, not `latest`.
- Keep the security defaults from `actual`: `runAsNonRoot`, 568:568,
  `readOnlyRootFilesystem: true`, drop all capabilities. Mount an `emptyDir`
  at `/tmp` if the app needs scratch space.
- Set resource requests and a memory limit.
- With VolSync, mount the PVC by `existingClaim: <app>`. The component creates
  a PVC named after the app.
- Ingress: `className: internal` or `external`, and a host under the domain
  the other apps use.

### externalsecret.yaml

`ClusterSecretStore` `onepassword`, `dataFrom.extract.key: <app>`, and a
`target.template` that maps 1Password fields to the env vars the app expects.

## Validate

```sh
task flux:test
task flux:diff RES=kustomization
task flux:diff RES=helmrelease
```

The diff should show only the new app. Open a PR; Flux deploys it after merge.
