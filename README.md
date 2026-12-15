# homelab gitops

Everything that runs on my home k3s cluster, declared in one place.
Push to `main` and ArgoCD makes the cluster match.

```
Internet → Cloudflare (DNS + TLS) → Tunnel → cloudflared on the NAS
                                                     ↓  :30080
                              Ubuntu VM ── Traefik Gateway ── HTTPRoute → app
                                                     ↑  :30081
                                              Tailscale (admin only)
```

## What it does

- **Deploys apps from git.** Drop a folder in `apps/` and an ArgoCD
  ApplicationSet picks it up. No UI clicks, no Cloudflare or NAS changes.
- **Keeps secrets out of git.** Values live in Bitwarden Secrets Manager.
  External Secrets syncs them in and Reloader restarts the pods when they change.
- **Updates images automatically.** ArgoCD Image Updater commits new tags back
  to this repo.
- **Separates public from admin.** Public apps sit on `:30080`, which is the
  only port the tunnel reaches. Admin UIs (ArgoCD, Traefik) sit on `:30081` and
  `:30900`, which you can only reach over the LAN or Tailscale.
- **Holds no app data.** Databases are managed cloud services (MongoDB Atlas,
  Neon), so you can rebuild the cluster from this repo plus a Bitwarden token.

## Layout

| Path | What |
|---|---|
| `bootstrap/` | Turns a fresh Ubuntu VM into a running cluster |
| `clusters/home/` | ArgoCD Applications and the ApplicationSet for `apps/` |
| `infra/` | Platform: ArgoCD, Traefik, External Secrets, cert-manager, Reloader, Image Updater |
| `charts/web/` | Shared Helm chart for web apps |
| `apps/` | One folder per app (`horpakjs`, `litellm`) |
| `templates/web/` | Starter folder for a new web app |
| `synology/` | Things that run on the NAS instead (cloudflared, Tailscale) |

## Common tasks

```bash
# new web app
cp -r templates/web apps/myapp     # fill in the CHANGEME values
helm dependency update apps/myapp
git add apps/myapp && git commit -m "feat: myapp" && git push

# checks
make lint && make template
```

To change a secret, edit it in Bitwarden. The pods pick it up within about a minute.
