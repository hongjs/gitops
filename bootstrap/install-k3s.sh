#!/usr/bin/env bash
# Install k3s on a fresh Ubuntu host, configured for this repo.
#
# Run as root on the k3s VM. Idempotent: safe to re-run.
#
# Optional off-site etcd snapshots to S3-compatible storage (Cloudflare R2).
# Export these before running to enable them:
#   K3S_S3_ENDPOINT   e.g. <account-id>.r2.cloudflarestorage.com
#   K3S_S3_BUCKET
#   K3S_S3_ACCESS_KEY
#   K3S_S3_SECRET_KEY
set -euo pipefail

K3S_CHANNEL="${K3S_CHANNEL:-stable}"
CONFIG=/etc/rancher/k3s/config.yaml

[[ $EUID -eq 0 ]] || { echo "run as root" >&2; exit 1; }

mkdir -p /etc/rancher/k3s

# ---------------------------------------------------------------------------
# k3s config
#
# --cluster-init switches the datastore from sqlite to embedded etcd. On a
# single node that buys two things: `k3s etcd-snapshot` works at all, and
# growing to three servers later needs no rebuild.
#
# traefik is disabled because we install our own through ArgoCD — the bundled
# copy is driven by a HelmChart CR in kube-system and would sit outside git.
# The helm-controller goes with it, so nothing can install a chart behind
# ArgoCD's back.
# ---------------------------------------------------------------------------
umask 077
cat > "$CONFIG" <<EOF
# Managed by bootstrap/install-k3s.sh — DO NOT COMMIT (may hold S3 credentials)
cluster-init: true
write-kubeconfig-mode: "0600"
disable:
  - traefik
disable-helm-controller: true
EOF

if [[ -n "${K3S_S3_ENDPOINT:-}" ]]; then
  : "${K3S_S3_BUCKET:?K3S_S3_BUCKET required when K3S_S3_ENDPOINT is set}"
  : "${K3S_S3_ACCESS_KEY:?K3S_S3_ACCESS_KEY required}"
  : "${K3S_S3_SECRET_KEY:?K3S_S3_SECRET_KEY required}"
  cat >> "$CONFIG" <<EOF
etcd-snapshot-schedule-cron: "0 3 * * *"
etcd-snapshot-retention: 14
etcd-s3: true
etcd-s3-endpoint: "${K3S_S3_ENDPOINT}"
etcd-s3-bucket: "${K3S_S3_BUCKET}"
etcd-s3-access-key: "${K3S_S3_ACCESS_KEY}"
etcd-s3-secret-key: "${K3S_S3_SECRET_KEY}"
EOF
  echo "==> off-site etcd snapshots enabled -> ${K3S_S3_BUCKET}"
else
  cat >> "$CONFIG" <<EOF
etcd-snapshot-schedule-cron: "0 3 * * *"
etcd-snapshot-retention: 14
EOF
  echo "==> WARNING: etcd snapshots are LOCAL ONLY."
  echo "    Set K3S_S3_* to ship them off the NAS. Without it a dead NAS takes"
  echo "    the snapshots with it — though a rebuild from git is the primary"
  echo "    recovery path anyway."
fi
umask 022

if ! command -v k3s >/dev/null 2>&1; then
  echo "==> installing k3s (${K3S_CHANNEL})"
  curl -sfL https://get.k3s.io | INSTALL_K3S_CHANNEL="${K3S_CHANNEL}" sh -
else
  echo "==> k3s already installed; restarting to pick up config"
  systemctl restart k3s
fi

# ---------------------------------------------------------------------------
# Certificate rotation.
#
# k3s certificates are valid for 12 months and rotate automatically on restart
# once they are within 90 days of expiry. A node that simply never restarts
# therefore expires in place and locks you out — which is exactly how the
# previous k3d cluster was lost. A monthly restart makes that impossible.
# ---------------------------------------------------------------------------
cat > /etc/systemd/system/k3s-cert-rotate.service <<'EOF'
[Unit]
Description=Restart k3s so expiring certificates rotate
After=k3s.service

[Service]
Type=oneshot
ExecStart=/usr/bin/systemctl restart k3s
EOF

cat > /etc/systemd/system/k3s-cert-rotate.timer <<'EOF'
[Unit]
Description=Monthly k3s restart for certificate rotation

[Timer]
OnCalendar=monthly
RandomizedDelaySec=1h
Persistent=true

[Install]
WantedBy=timers.target
EOF

# Independent of the rotation: shout if a cert is close to expiry anyway, so a
# broken timer surfaces before it becomes an outage.
cat > /usr/local/bin/k3s-cert-check <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
THRESHOLD_DAYS="${1:-60}"

# Informational only — k3s prints an expiry line for every cert, so its output
# cannot be grepped for a yes/no answer. openssl -checkend below is the check.
k3s certificate check 2>&1 || true

soon=0
for crt in /var/lib/rancher/k3s/server/tls/*.crt; do
  if ! openssl x509 -checkend $((THRESHOLD_DAYS * 86400)) -noout -in "$crt" >/dev/null 2>&1; then
    echo "WARNING: $crt expires within ${THRESHOLD_DAYS} days"
    soon=1
  fi
done
[[ $soon -eq 0 ]] && echo "OK: no k3s certificate expires within ${THRESHOLD_DAYS} days"
exit 0
EOF
chmod +x /usr/local/bin/k3s-cert-check

systemctl daemon-reload
systemctl enable --now k3s-cert-rotate.timer

echo "==> waiting for node to become Ready"
for _ in $(seq 1 60); do
  if k3s kubectl get nodes 2>/dev/null | grep -q ' Ready '; then break; fi
  sleep 5
done
k3s kubectl get nodes

cat <<EOF

k3s is up.

  kubeconfig     /etc/rancher/k3s/k3s.yaml
  cert check     k3s-cert-check
  rotation timer systemctl list-timers k3s-cert-rotate.timer

Next: bootstrap/bootstrap.sh
EOF
