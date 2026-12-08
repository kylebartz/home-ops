---
name: renovate-review
description: Review a Renovate dependency-update PR for this repo. Reads upstream release notes, checks the rendered Flux diff, and flags breaking changes, CRD or API changes, and storage risk before merge. Use when asked to review or merge a Renovate PR.
---

# Review a Renovate PR

## 1. What changed

```sh
gh pr view <number> --json title,body,files,labels
gh pr diff <number>
```

Note the package, the old and new version, and the update type (patch, minor,
major, digest).

## 2. Read upstream notes

Renovate's PR body links the release notes. For every version between old and
new, look for:

- "breaking", "removed", "deprecated", or "migration"
- Helm values that were renamed or removed
- CRD changes. Flux doesn't upgrade CRDs for some charts, so check the chart's
  `crds` handling.
- Minimum Kubernetes or Talos version

## 3. Render the diff

```sh
gh pr checkout <number>
task flux:test
task flux:diff RES=helmrelease
```

CI posts the same diff as a PR comment. Check that the rendered change matches
what the release notes describe, with nothing unexpected.

## 4. Extra care

- Anything in `rook-ceph`, `volsync`, `openebs`, `snapshot-controller`, or
  `external-secrets`: these hold or protect data. A major bump needs a written
  upgrade plan, not just a merge.
- `cilium`, `coredns`, `flux`, `talos`, `kubernetes`: a bad version can cut
  the cluster off from its own fix. Check health first (`cluster-health`
  skill) and know the rollback.
- Majors of app images: check whether the app migrates its database on start
  and can't roll back. Make sure its last VolSync backup is fresh first.

## 5. Verdict

Report one of these, with the evidence:

- **Safe to merge**: no breaking notes, diff matches.
- **Merge with follow-up**: safe, but config should change later. Say what.
- **Needs changes**: say which values or manifests to update in the PR.
- **Hold**: risk to data or cluster access. Say what must happen first.

Don't merge unless the user asks.
