#!/usr/bin/env bash
# Render every Helm chart ArgoCD deploys from this repo, the way ArgoCD does:
# release name = directory name, namespace = the Application's destination.
#
#   hack/render.sh <out-dir> [repo-root]
#
# Writes <out-dir>/<apps|infra>/<name>.yaml, one file per chart. Exits non-zero
# on the first chart that fails to build or render. Used by CI to validate a PR
# and to diff its rendered output against main's.
set -euo pipefail

out=$(mkdir -p "$1" && cd "$1" && pwd)
root=$(cd "${2:-.}" && pwd)
cd "$root"

# Namespace per infra chart, read from clusters/home/infra/*.yaml (path + the
# last `namespace:` in the file, which is spec.destination's). Apps from the
# ApplicationSet always deploy into a namespace named after their directory.
namespace_for() {
  local f
  for f in clusters/home/infra/*.yaml; do
    if [[ $(awk '$1=="path:"{print $2}' "$f" | tail -1) == "$1" ]]; then
      awk '$1=="namespace:"{print $2}' "$f" | tail -1
      return
    fi
  done
  basename "$1"
}

# Register every https chart repo the charts depend on (oci:// and file://
# need no registration). `helm dependency build` refuses unknown repos.
grep -h 'repository:' apps/*/Chart.yaml infra/*/Chart.yaml \
  | awk '{gsub(/"/,"",$2); print $2}' | grep '^https://' | sort -u \
  | while read -r url; do
      helm repo add --force-update \
        "$(echo "$url" | sed -E 's#https://##; s#[^a-zA-Z0-9]+#-#g')" "$url" >/dev/null
    done
helm repo update >/dev/null

rc=0
for chart in apps/*/Chart.yaml infra/*/Chart.yaml; do
  dir=$(dirname "$chart")
  name=$(basename "$dir")
  namespace=$(namespace_for "$dir")
  mkdir -p "$out/$(dirname "$dir")"
  echo "==> $dir (namespace $namespace)" >&2
  if ! helm dependency build "$dir" >/dev/null \
     || ! helm template "$name" "$dir" --namespace "$namespace" --include-crds \
          > "$out/$dir.yaml"; then
    echo "::error file=$dir/Chart.yaml::failed to render $dir" >&2
    rc=1
  fi
done
exit $rc
