# Synology-side setup

Everything here runs on the NAS host, **outside** the cluster and outside
ArgoCD. That is deliberate, not an oversight: cloudflared and Tailscale are how
you reach the machine when k3s is broken. Running them as pods would put the
lifeline inside the thing that fails.

The cost is that these two are the only pieces of the platform git does not
apply. This directory is the compensation — it records exactly what is
configured, so a NAS rebuild is a copy-paste rather than an archaeology
project.

---

## 1. Cloudflare Tunnel (public ingress)

**DNS.** One wildcard record, created once:

```
*.1721611.xyz   CNAME   <tunnel-uuid>.cfargotunnel.com   (proxied)
```

That wildcard is what makes "add a web app" a git-only operation — a new
hostname resolves without anyone touching Cloudflare.

**Tunnel.** One catch-all ingress rule, also created once, pointing at
Traefik's public NodePort:

```
http://<k3s-vm-ip>:30080
```

See `cloudflared/config.yml` and `cloudflared/docker-compose.yml`.

> Because DNS is a wildcard, **every** hostname under `1721611.xyz` is publicly
> resolvable. This is why admin UIs are not merely on obscure hostnames: they
> are served on a *different Traefik entrypoint* (`:30081`), which this tunnel
> never forwards to. Do not add a second ingress rule pointing at 30081 or
> 30900 — that would undo the isolation.

**Verify:**

```bash
curl -I https://app.1721611.xyz/api/health     # 200 through the tunnel
curl -I https://argocd.1721611.xyz                # must NOT reach ArgoCD
```

---

## 2. Tailscale (admin access)

Installed as a Synology package. Enable **subnet routing** so the tailnet can
reach the k3s VM directly:

```bash
tailscale up --advertise-routes=<vm-subnet>/24 --accept-dns=false
```

Then approve the route in the Tailscale admin console.

This replaces the tailscale-operator that a cluster-internal design would have
needed: nothing extra runs in k3s, and access survives the cluster being down.

**Admin endpoints, reachable only over the tailnet:**

| What | URL |
|---|---|
| ArgoCD UI | `http://<vm-ip>:30081` with `Host: argocd.internal` |
| Traefik dashboard | `http://<vm-ip>:30900/dashboard/` |
| Kubernetes API | `https://<vm-ip>:6443` |

For a real hostname instead of a Host header, add to `/etc/hosts` on your
laptop (or Tailscale split DNS):

```
<vm-ip>   argocd.internal
```

**Verify:**

```bash
tailscale status | grep <vm-ip>
curl -s -H 'Host: argocd.internal' http://<vm-ip>:30081 | head -5
```

---

## 3. If the NAS dies

Neither of these holds unique state:

- The tunnel token can be regenerated in the Cloudflare dashboard at any time.
- Tailscale just needs the node to re-authenticate.

So recovery is: new host → install both → point the tunnel at the new VM IP.
The cluster itself comes back from git via `bootstrap/bootstrap.sh`.
