#!/usr/bin/env bash
# Bring a fresh k3s node up to a fully GitOps-managed cluster.
#
# Run on the k3s VM after install-k3s.sh, from a checkout of this repo.
# Idempotent: safe to re-run.
#
# The ONLY secret this needs is a Bitwarden Secrets Manager machine-account
# access token. Everything else in the cluster is either in git or fetched from
# Bitwarden using that token. Recovering the cluster therefore needs exactly two
# things: this repo, and a Bitwarden login.
#
#   export BW_ACCESS_TOKEN='0.xxxxx.xxxxx:xxxxx'
#   sudo -E ./bootstrap/bootstrap.sh
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export KUBECONFIG="${KUBECONFIG:-/etc/rancher/k3s/k3s.yaml}"

: "${BW_ACCESS_TOKEN:?Set BW_ACCESS_TOKEN to the Bitwarden machine-account access token}"

for bin in kubectl helm; do
  command -v "$bin" >/dev/null || { echo "$bin not found in PATH" >&2; exit 1; }
done
kubectl cluster-info >/dev/null || { echo "cannot reach the cluster (KUBECONFIG=$KUBECONFIG)" >&2; exit 1; }

# ---------------------------------------------------------------------------
# Guard against bootstrapping a cluster that would come up unreachable.
# ---------------------------------------------------------------------------
if grep -q '^domain: example.com' "$REPO_ROOT/charts/web/values.yaml"; then
  echo "ERROR: charts/web/values.yaml still has the placeholder domain." >&2
  echo "       Set it to the domain whose wildcard DNS points at the tunnel." >&2
  exit 1
fi
if grep -q 'CHANGEME' "$REPO_ROOT/infra/external-secrets/values.yaml"; then
  echo "ERROR: infra/external-secrets/values.yaml still has CHANGEME placeholders." >&2
  echo "       Set bitwarden.organizationID and bitwarden.projectID (Phase 0)." >&2
  exit 1
fi

echo "==> namespaces"
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
kubectl create namespace external-secrets --dry-run=client -o yaml | kubectl apply -f -

# The one hand-created secret in the cluster. ESO reads it to authenticate to
# Bitwarden; every other secret then flows from there.
echo "==> Bitwarden access token"
kubectl -n external-secrets create secret generic bitwarden-access-token \
  --from-literal=token="$BW_ACCESS_TOKEN" \
  --dry-run=client -o yaml | kubectl apply -f -

# ---------------------------------------------------------------------------
# Gateway API CRDs — chicken and egg.
#
# infra/argocd ships its own HTTPRoute, so installing that chart needs the CRDs
# already present. The CRDs are owned by the gateway-api-crds Application at
# sync-wave -3, which cannot run until ArgoCD is up. Installing them here first
# breaks the cycle; ArgoCD then adopts them on its first sync and finds them
# already matching.
#
# Keep this version equal to targetRevision in
# clusters/home/infra/00-gateway-api-crds.yaml. If the two drift, ArgoCD will
# quietly rewrite the CRDs on adoption and the mismatch is invisible until a
# route stops matching.
# ---------------------------------------------------------------------------
GATEWAY_API_VERSION=v1.5.1
echo "==> Gateway API CRDs (${GATEWAY_API_VERSION})"
kubectl apply --server-side --force-conflicts -f \
  "https://github.com/kubernetes-sigs/gateway-api/releases/download/${GATEWAY_API_VERSION}/standard-install.yaml"
kubectl wait --for=condition=Established --timeout=60s \
  crd/httproutes.gateway.networking.k8s.io crd/gateways.gateway.networking.k8s.io

# ---------------------------------------------------------------------------
# ArgoCD, installed once by hand so it can then manage itself.
#
# Same chart and same values as infra/argocd, so when the Application in wave 1
# adopts these resources it finds them already matching and reports Synced
# rather than rewriting everything.
# ---------------------------------------------------------------------------
echo "==> ArgoCD"
# `helm dependency build` pins versions from Chart.lock but still resolves the
# download URL through the caller's local repo list, which is empty on a fresh
# machine. Without this the very first bootstrap on a new host dies with
# "no repository definition for https://argoproj.github.io/argo-helm" — the one
# thing the DR drill must never hit, since it runs on exactly such a host.
# ArgoCD itself needs no equivalent: its repo-server resolves each chart's
# dependencies from the repository URLs declared in Chart.yaml.
helm repo add argo https://argoproj.github.io/argo-helm --force-update >/dev/null
helm repo update argo >/dev/null
helm dependency build "$REPO_ROOT/infra/argocd"
helm upgrade --install argocd "$REPO_ROOT/infra/argocd" \
  --namespace argocd \
  --wait --timeout 10m

echo "==> waiting for the ArgoCD API to answer"
kubectl -n argocd rollout status deploy/argocd-server --timeout=5m

# ---------------------------------------------------------------------------
# Hand over. Everything else — Traefik, ESO, cert-manager, Reloader, CNPG, the
# apps, and ArgoCD's own upgrades from here on — descends from this one object.
# ---------------------------------------------------------------------------
echo "==> app-of-apps"
kubectl apply -f "$REPO_ROOT/clusters/home/root-app.yaml"

NODE_IP="$(kubectl get node -o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}' 2>/dev/null || true)"
[[ -n "$NODE_IP" ]] || NODE_IP="$(hostname -I | awk '{print $1}')"

cat <<EOF

Bootstrap complete. ArgoCD is now syncing the rest of the cluster.

  watch:  kubectl get applications -n argocd -w

Admin password (change it, then delete the secret):
  kubectl -n argocd get secret argocd-initial-admin-secret \\
    -o jsonpath='{.data.password}' | base64 -d; echo

Reach the admin UIs over the tailnet only — these ports are NOT tunnelled:
  ArgoCD             http://${NODE_IP}:30081   (Host: argocd.lan)
  Traefik dashboard  http://${NODE_IP}:30900/dashboard/

Point cloudflared on the Synology at the PUBLIC port:
  http://${NODE_IP}:30080
  (see synology/cloudflared/config.yml)
EOF
