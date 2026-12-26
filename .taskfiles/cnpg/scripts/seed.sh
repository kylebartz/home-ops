#!/usr/bin/env bash
# Seed a new app's Postgres backup prefix. See `task --summary cnpg:seed`.
# Ported from bjw-s-labs/home-ops (kubernetes/mod.just, seed-cnpg).
set -euo pipefail

ks="$1"
ns="$2"

manifest="$(flate build ks "${ks}" --namespace "${ns}")"

cluster="$(yq -r 'select(.kind == "Cluster") | .metadata.name' <<<"${manifest}")"
if [[ -z "${cluster}" ]]; then
  echo "No CloudNativePG Cluster rendered for ${ns}/${ks}" >&2
  exit 1
fi
if kubectl -n "${ns}" get cluster "${cluster}" &>/dev/null; then
  echo "Cluster ${ns}/${cluster} already exists, refusing to seed" >&2
  exit 1
fi

seed="${cluster}-seed"
backup="${seed}-$(date +%s)"
trap 'kubectl -n "${ns}" delete cluster "${seed}" --ignore-not-found --wait=true' EXIT

echo "Applying the object store and its credentials"
# Same field manager as Flux, so Flux takes these over when the app merges.
ES="${cluster}-objectstore" yq -y '
	select(.kind == "ObjectStore"
	  or (.kind == "ExternalSecret" and .metadata.name == $ENV.ES))
' <<<"${manifest}" |
  kubectl -n "${ns}" apply --server-side --force-conflicts --field-manager=kustomize-controller -f -
kubectl -n "${ns}" wait externalsecret "${cluster}-objectstore" --for=condition=Ready --timeout=2m

# The Cluster Flux will apply, with the restore swapped for an empty database.
# Only the name changes: serverName stays as rendered, so the seed's backup
# lands in the prefix the real cluster restores from. Don't derive serverName
# from the cluster name: it carries a -pgNN suffix.
echo "Creating the temporary seed cluster ${seed}"
SEED="${seed}" yq -y '
	select(.kind == "Cluster")
	| .spec.bootstrap.recovery as $r
	| .metadata.name = $ENV.SEED
	| .spec.instances = 1
	| .spec.bootstrap = {"initdb": {"database": $r.database, "owner": $r.owner}}
	| del(.spec.externalClusters)
' <<<"${manifest}" |
  kubectl -n "${ns}" apply --server-side -f -
kubectl -n "${ns}" wait cluster "${seed}" --for=condition=Ready --timeout=10m

echo "Taking the first base backup ${backup}"
kubectl -n "${ns}" apply --server-side -f - <<YAML
apiVersion: postgresql.cnpg.io/v1
kind: Backup
metadata:
  name: ${backup}
spec:
  cluster:
    name: ${seed}
  method: plugin
  pluginConfiguration:
    name: barman-cloud.cloudnative-pg.io
YAML

while true; do
  phase="$(kubectl -n "${ns}" get backup "${backup}" -o jsonpath='{.status.phase}')"
  case "${phase}" in
  completed) break ;;
  failed)
    echo "Backup ${backup} failed" >&2
    exit 1
    ;;
  *)
    echo "Waiting for the backup (${phase:-pending})"
    sleep 10
    ;;
  esac
done

kubectl -n "${ns}" delete backup "${backup}" --ignore-not-found
echo "Seeded. Merge the app: Flux creates ${cluster}, which restores from this backup."
