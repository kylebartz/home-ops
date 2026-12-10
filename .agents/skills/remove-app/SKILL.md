---
name: remove-app
description: Remove an app from kubernetes/apps safely. Takes a final backup, opens the removal PR with a backup record, confirms Flux pruned everything, and schedules deletion of the app's restic repos after a 30-day grace period. Use when asked to remove, retire, or delete an app, or to clean up a removed app's backups.
---

# Remove an app

Flux prunes everything an app created, including its PVC, as soon as the
removal merges. After that the restic repos in B2 and MinIO are the only copy
of its data. So backups are deleted later, on a schedule, never in the same
step.

## 1. Before the PR: final backup

Find the app's ReplicationSources (one per destination, e.g. `<app>` for B2
and `<app>-minio` for MinIO):

```sh
kubectl get replicationsource -A | grep <app>
```

Trigger a final backup for each one and wait for it:

```sh
task volsync:snapshot NS=<ns> APP=<replicationsource-name>
```

Then confirm every source shows a fresh `lastSyncTime` and `Successful`. If one
is stale or locked (`repository is already locked`), stop and ask: fixing it
is a write to the backup repo. Don't open the PR until every destination
has a good final backup, unless the user explicitly accepts a stale one.

Record the final snapshot IDs:

```sh
task volsync:list-repo APP=<app> DEST=b2
task volsync:list-repo APP=<app> DEST=minio
```

(`list-repo` works while the app still exists too; it only reads.)

## 2. The removal PR

- Delete `kubernetes/apps/<ns>/<app>/` and its line in
  `kubernetes/apps/<ns>/kustomization.yaml`.
- Check nothing else references it: `grep -rn <app> kubernetes/` (other apps'
  `dependsOn`, ingress links, Gatus/homepage entries, network policies).
- `task flux:test` and `task flux:diff RES=kustomization`. The diff should
  only remove the app.
- The PR body must contain a **Backups** section:

  ```
  ## Backups
  | Destination | Repo | Final snapshot | Time (UTC) |
  | b2    | <app> | <id> | <time> |
  | minio | <app> | <id> | <time> |
  Delete after: <merge date + 30 days>
  ```

- Say plainly in the PR that merging deletes the PVC. Don't merge unless the
  user asks.

## 3. After merge

```sh
flux reconcile source git flux-system -n flux-system
flux reconcile ks cluster-apps -n flux-system
kubectl get all,pvc,externalsecret,replicationsource -n <ns> | grep <app>
kubectl get volumesnapshot -A | grep <app>
```

Expect nothing left once the volsync mover pods finish terminating. Then open
the cleanup issue:

```sh
gh issue create --label backup-cleanup \
  --title "Delete <app> backup repos after <date>" \
  --body "<link to PR>, final snapshots, and the commands from step 4"
```

## 4. After the grace period (30 days)

Only when the user asks, and the issue's date has passed:

```sh
task volsync:list-repo APP=<app> DEST=b2      # check it's the right repo
```

The user runs the delete themselves (it's denied for agents in
`.claude/settings.json`):

```sh
task volsync:delete-repo APP=<app> DEST=b2 CONFIRM=<app>
task volsync:delete-repo APP=<app> DEST=minio CONFIRM=<app>
```

The task refuses if the app still exists in the repo or has a
ReplicationSource in the cluster, and only deletes a path ending in `/<app>`.
Close the issue with the task output.

## Restoring during the grace period

The app's restic password and repo URL come from the shared 1Password items
(`volsync-main-b2-template`, `volsync-main-minio-template`), so a restore
just means adding the app back: the volsync component restores the PVC from
the latest snapshot on first creation.
