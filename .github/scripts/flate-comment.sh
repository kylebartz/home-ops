#!/usr/bin/env bash
# Build the PR comment for a flate diff: a summary a reviewer can act on, with
# the full rendered diff collapsed underneath.
#
# Usage: flate-comment.sh <diff.json> <diff.md>
#   diff.json  output of `flate diff -o json`
#   diff.md    output of `flate diff -o github`
set -euo pipefail

json=$1
full=$2
# GitHub rejects comments over 65536 characters; leave room for the summary.
max_full=50000

jq -r '
  def ref: "\(.kind) \(if .namespace != "" then "\(.namespace)/" else "" end)\(.name)";
  def parent: "\(.parent.kind) \(.parent.namespace)/\(.parent.name)";
  def chart: if . == null or . == "" then null else sub("_[0-9a-f]+$"; "") end;
  def images: [.. | objects | .image? | strings] | unique;
  def repo: sub("@sha256:[0-9a-f]+$"; "") | sub(":[^:/]+$"; "");
  # Tag without the digest; a bare digest shows as its first 12 characters.
  def tag: (capture("^[^@]*:(?<t>[^:/@]+)(@|$)").t // (capture("@sha256:(?<d>.{12})").d | "@\(.)")) | "`\(.)`";
  # Kinds whose removal or change can lose data or take an app down.
  def risky: .kind | IN("PersistentVolumeClaim", "PersistentVolume", "StorageClass",
    "Namespace", "ReplicationSource", "ReplicationDestination", "Cluster",
    "Kustomization", "CephCluster", "CephBlockPool", "CephFilesystem");

  .changes as $c
  | ($c | map(select(.status == "added")) | length) as $added
  | ($c | map(select(.status == "removed")) | length) as $removed
  | ($c | length - $added - $removed) as $changed

  | "### Flux diff",
    "",
    "**\($c | length) resources:** \($added) added · \($changed) changed · \($removed) removed",
    "",

    # Anything that can delete data or an app goes first.
    ([$c[] | select(risky and .status != "added")] as $r
      | if ($r | length) > 0 then
          "#### ⚠️ Needs a look",
          "",
          ($r[] | "- **\(.status)** `\(ref)` (from \(parent))"),
          ""
        else empty end),

    "#### By source",
    "",
    "| Source | Chart | Added | Changed | Removed |",
    "|---|---|---:|---:|---:|",
    ($c | group_by(parent)[]
      | (map(.oldChart | chart) | map(select(. != null)) | first) as $old
      | (map(.newChart | chart) | map(select(. != null)) | first) as $new
      | "| `\(.[0] | parent)` | \(
          if $old == null and $new == null then ""
          elif $old == $new then $new
          elif $old == null then "\($new) (new)"
          elif $new == null then "\($old) (removed)"
          else "\($old) → \($new)" end
        ) | \(map(select(.status == "added")) | length) | \(map(select(.status != "added" and .status != "removed")) | length) | \(map(select(.status == "removed")) | length) |"),
    "",

    # Image references that differ between the old and new renders.
    ([$c[] | .old | select(. != null) | images[]] | unique) as $oi
    | ([$c[] | .new | select(. != null) | images[]] | unique) as $ni
    | ($ni - $oi) as $in
    | ($oi - $ni) as $out
    | if ($in | length) + ($out | length) > 0 then
        "#### Images",
        "",
        "| Image | Before | After |",
        "|---|---|---|",
        ([($in + $out)[] | repo] | unique[] as $r
          | ([$out[] | select(repo == $r) | tag] | join(", ")) as $b
          | ([$in[] | select(repo == $r) | tag] | join(", ")) as $a
          | "| `\($r)` | \(if $b == "" then "—" else $b end) | \(if $a == "" then "—" elif $a == $b then "\($a) (new digest)" else $a end) |"),
        ""
      else empty end
' "$json"

size=$(wc -c <"$full")
echo "<details><summary>Full rendered diff ($size bytes)</summary>"
echo
# A tilde fence, so backticks inside the diff can't close it early.
echo "~~~~diff"
if ((size > max_full)); then
  head -c "$max_full" "$full"
  echo
  echo "~~~~"
  echo
  echo "_Truncated. The complete diff is in this run's job summary._"
else
  cat "$full"
  echo "~~~~"
fi
echo
echo "</details>"
