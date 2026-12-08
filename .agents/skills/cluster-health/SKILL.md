---
name: cluster-health
description: Read-only health sweep of the home-ops cluster. Covers nodes, Flux, unhealthy pods, Ceph, VolSync backup freshness, and firing alerts. Use before any change that touches nodes or storage, or when asked "is the cluster healthy?"
---

# Cluster health sweep

Everything here is read-only. Run from the repo root with direnv loaded, so
`KUBECONFIG` and `TALOSCONFIG` are set.

## 1. Nodes and control plane

```sh
kubectl get nodes -o wide
talosctl -n 192.168.1.14,192.168.1.15,192.168.1.16 etcd status
talosctl -n 192.168.1.15 etcd members
```

Expect 3 `Ready` nodes and 3 etcd members on the same raft index with no
errors.

## 2. Flux

```sh
flux get ks -A --status-selector ready=false
flux get hr -A --status-selector ready=false
flux get sources all -A --status-selector ready=false
```

Empty output means everything is reconciled.

## 3. Pods that aren't healthy

```sh
kubectl get pods -A --no-headers | awk '$4!="Running" && $4!="Completed"'
```

Old `Error` pods from a node reboot or a retried Job are noise. Look at
restarts, `CrashLoopBackOff`, and `Pending`.

## 4. Ceph

```sh
kubectl -n rook-ceph exec deploy/rook-ceph-tools -c rook-ceph-tools -- ceph status
kubectl -n rook-ceph exec deploy/rook-ceph-tools -c rook-ceph-tools -- ceph osd tree
kubectl -n rook-ceph exec deploy/rook-ceph-tools -c rook-ceph-tools -- ceph osd perf
```

Anything other than `HEALTH_OK` blocks node maintenance. Pools are size 3,
min_size 2, so losing a second OSD stops I/O.

## 5. Backups

```sh
kubectl get replicationsource -A \
  -o custom-columns=NS:.metadata.namespace,NAME:.metadata.name,LAST:.status.lastSyncTime,RESULT:.status.latestMoverStatus.result
```

Every source should have synced within its schedule (most are daily). A stale
one usually means a stale restic lock. The mover log says
`repository is already locked`. Removing a lock is a write to the backup repo:
ask before running it (`task volsync:unlock`, or a one-off pod with the app's
`*-volsync-*` secret running `restic unlock`).

## 6. Alerts

```sh
kubectl -n observability exec alertmanager-kube-prometheus-stack-0 -c alertmanager -- \
  amtool --alertmanager.url=http://localhost:9093 alert query
```

## Report

Summarize as: what's healthy, what isn't (with the evidence line), and what
you would do about each, flagging anything that needs a write. Don't fix
anything as part of the sweep.
