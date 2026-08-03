# Checklist — งานที่ต้องทำ

สถานะ ณ 2026-08-03 · เรียงตามลำดับที่ควรทำ · ข้อที่ทำได้ขนานกันจะระบุไว้

**Blocker หลักตอนนี้คือ VM** — ทุกอย่างใน Phase A ทำได้เลยโดยไม่ต้องรอ แต่ Phase C
เริ่มไม่ได้จนกว่า VM จะมี IP

---

## Phase A — ทำได้เลย ไม่ต้องรออะไร (~30 นาที)

### A1. Google Cloud Console ✅ เสร็จแล้ว (2026-08-03)

การมี `GOOGLE_ID` / `GOOGLE_SECRET` แล้ว **ไม่ได้แปลว่าเสร็จ** — key คือ "ใครเรียก"
ส่วน redirect URI คือ "อนุญาตให้เด้งกลับไปที่ไหนได้บ้าง" hostname ใหม่ยังไม่เคยอยู่ในรายการ
Google จะ reject ด้วย `redirect_uri_mismatch`

หน้าเดียวกันมี **สองส่วนที่รับค่าคนละแบบ** — ใส่ผิดช่องจะขึ้น error
`URIs must not contain a path`:

| ส่วน | รับอะไร |
|---|---|
| Authorized **JavaScript origins** | scheme + host เท่านั้น ห้ามมี path |
| Authorized **redirect URIs** | URL เต็มพร้อม path |

- [x] APIs & Services → Credentials → OAuth 2.0 Client ID ตัวที่ใช้อยู่
- [x] **JavaScript origins** — เพิ่ม 2 อัน:
  ```
  https://app.1721611.xyz
  https://app-staging.1721611.xyz
  ```
- [x] **Redirect URIs** — เพิ่ม 4 อัน (ห้ามมี trailing slash, ต้อง `https`, ตรงเป๊ะทุกตัวอักษร):
  ```
  https://app.1721611.xyz/api/auth/callback/google
  https://app.1721611.xyz/auth/spreadsheet/callback
  https://app-staging.1721611.xyz/api/auth/callback/google
  https://app-staging.1721611.xyz/auth/spreadsheet/callback
  ```
  - `/api/auth/callback/google` = NextAuth (login)
  - `/auth/spreadsheet/callback` = Google Sheets/Drive OAuth (`app/lib/spreadsheetUtil.ts`)
- [x] **ห้ามลบ `localhost:3000`** — ยังต้องใช้ตอน dev เครื่องตัวเอง
- [x] OAuth consent screen → Authorized domains
- [x] Save (propagate ~5 นาที บางทีถึง 1 ชม.)

`app.hongjs.me` เลิกใช้แล้ว ลบออกจาก JavaScript origins ได้ (ไม่รีบ ไม่กระทบอะไร)

**Auth flow ของ app นี้ (ตรวจจากโค้ดแล้ว):** login คือ NextAuth `GoogleProvider` ตัวเดียว
(`pages/api/auth/[...nextauth].ts`) ส่วน Firebase เป็น `firebase-admin` ฝั่ง server ล้วน —
Firestore ทำหน้าที่เป็น NextAuth adapter เก็บ user/session **ไม่มี Firebase client Auth**
จึง **ไม่ต้องไปตั้ง Firebase authorized domains** และ `horpak-auth.firebaseapp.com/__/auth/handler`
ในรายการเป็นของที่ Google ใส่ให้ตอนสร้าง Firebase project เฉยๆ ไม่ได้ถูกใช้

ผลที่ตามมา: `horpakjs_FIREBASE_SERVICE_ACCOUNT_KEY` ไม่ใช่แค่ของเสริม — **ถ้า key นี้ผิดรูป
login พังทั้งระบบ** เพราะ NextAuth เขียน session ลง Firestore ไม่ได้

### A2. App repo — merge + build image

- [ ] Merge PR [#18](https://github.com/hongjs/horpak-nextjs/pull/18) (`chore/gitops-migration`)
      — ตอนนี้ `OPEN` / `MERGEABLE` / ไม่มี CI check เพราะ workflow ยิงเฉพาะตอน tag
- [ ] tag + push เพื่อ trigger build:
  ```bash
  git checkout main && git pull
  git tag v2.2.0 && git push origin v2.2.0
  ```
- [ ] ดู GitHub Actions → job `docker-build` ต้องเขียว
- [ ] ยืนยัน image ขึ้นแล้ว: https://github.com/hongjs/horpak-nextjs/pkgs/container/horpakjs
- [ ] **ตั้ง package เป็น Public** (Package settings → Change visibility)
      — จำเป็น เพราะ chart ตัด `imagePullSecrets` ทิ้งหมดแล้ว ถ้าเป็น private pod จะ `ImagePullBackOff`

> **หมายเหตุ:** เดิมวางแผนให้ mirror `hongjsx/horpakjs:v2.1.4` ขึ้น GHCR ด้วยมือ — **ไม่ต้องแล้ว**
> PR #18 ทำให้ CI push ขึ้น GHCR เองอยู่แล้ว ได้ 2 ต่อ: ไม่ต้อง mirror และได้ทดสอบ pipeline
> ใหม่ตั้งแต่ก่อนมี cluster (CI พังจะรู้ทันที ไม่ใช่ไปรู้ตอน Phase F)

### A3. Cloudflare (ทำได้เลย ยกเว้นข้อสุดท้าย)

- [ ] Zero Trust → Networks → Tunnels → สร้าง tunnel (ถ้ายังไม่มี) → เก็บ **tunnel UUID** + credentials JSON
- [ ] DNS → เพิ่ม record: `*` (wildcard) `1721611.xyz` → CNAME → `<tunnel-uuid>.cfargotunnel.com` → **Proxied (ส้ม)**
      — wildcard นี่คือเหตุผลที่เพิ่ม app ใหม่ไม่ต้องแตะ Cloudflare อีกเลย
- [ ] SSL/TLS → Overview → mode = **Full** (ไม่ใช่ Flexible)
- [ ] ⏸ ingress rule ชี้ `http://<vm-ip>:30080` — **รอ VM ก่อน** (ทำใน C5)

### A4. Bitwarden — ตรวจซ้ำ

- [ ] เปิด project `homelab` เช็คว่ามี 9 key นี้ครบ (**ไม่ใช่ 11** — `horpakjs_JWT_SECRET` /
      `horpakjs_JWT_EXPIRE` ไม่ต้องใช้ เพราะเป็น dead config ที่ถูกลบใน PR #18):
  ```
  horpakjs_MONGO_URI
  horpakjs_DB_NAME
  horpakjs_NEXTAUTH_SECRET
  horpakjs_GOOGLE_ID
  horpakjs_GOOGLE_SECRET
  horpakjs_FIREBASE_SERVICE_ACCOUNT_KEY
  horpakjs_TURNSTILE_SECRET
  platform_GIT_USERNAME
  platform_GIT_TOKEN
  ```
- [ ] `platform_GIT_TOKEN` = GitHub PAT ที่มีสิทธิ์ `contents: write` บน `hongjs/gitops`
      (Image Updater ใช้ commit tag bump กลับเข้า repo)
- [ ] `horpakjs_FIREBASE_SERVICE_ACCOUNT_KEY` ต้องเป็น JSON ทั้งก้อนบรรทัดเดียว
      (`app/config/prod.ts` เรียก `JSON.parse` ตอน load — พังทันทีถ้าผิดรูป)
- [ ] เช็คว่า machine account มีสิทธิ์ **read** บน project `homelab` และ access token ยังไม่หมดอายุ

---

## Phase B — สร้าง VM

- [ ] Synology VMM → สร้าง VM: **Ubuntu 24.04 LTS · 4 vCPU · 8 GB RAM · 100 GB disk**
- [ ] ตั้ง **static IP** (หรือ DHCP reservation) — cloudflared จะชี้ IP นี้ตายตัว ถ้าเปลี่ยนคือเว็บล่ม
- [ ] จด IP ไว้ ➜ `<vm-ip> = ____________`
- [ ] ติดตั้ง SSH key แล้ว ssh เข้าได้
- [ ] **อย่าเพิ่งปิด VM เก่า** — ทำขนานกันไว้ พังกลางทางจะได้ rollback ด้วยการชี้ cloudflared กลับ

---

## Phase C — ยก cluster ขึ้น

### C1. k3s

- [ ] (ถ้าอยากได้ etcd snapshot ไป R2) เตรียม R2 bucket + access key ก่อน:
  ```bash
  export K3S_S3_ENDPOINT=... K3S_S3_BUCKET=... K3S_S3_ACCESS_KEY=... K3S_S3_SECRET_KEY=...
  ```
  ข้ามได้ — DR หลักคือ rebuild จาก git ไม่ใช่ restore etcd
- [ ] `sudo ./bootstrap/install-k3s.sh`
- [ ] `kubectl get nodes` → `Ready`
- [ ] `systemctl list-timers k3s-cert-rotate.timer` → เห็น timer (นี่คือกันไม่ให้ cert หมดอายุคาที่แบบ k3d เดิม)

### C2. pin chart versions

- [ ] ```bash
      git clone https://github.com/hongjs/gitops.git && cd gitops
      make deps
      ```
- [ ] **review `Chart.lock` diff ก่อน commit** — ตอนนี้ dependency เป็น version *floor* (`>= 1.16.0`)
      ไม่ใช่ pin เพราะตอนเขียน repo resolve offline ไม่ได้ นี่คือจังหวะเดียวที่ของ upstream เปลี่ยน version
- [ ] `git commit -am "chore: pin chart versions" && git push`

### C3. bootstrap

- [ ] ```bash
      export BW_ACCESS_TOKEN='0.xxxx.xxxx:xxxx'
      sudo -E ./bootstrap/bootstrap.sh
      ```
      (script จะ refuse ถ้า domain หรือ Bitwarden UUID ยังเป็น placeholder)
- [ ] รอ ~5–10 นาที แล้วเช็ค:
  ```bash
  kubectl get applications -n argocd          # ทุกตัว Synced / Healthy
  kubectl get clustersecretstore bitwarden    # Valid   ← ถ้าไม่ Valid หยุดตรงนี้ อย่าไปต่อ
  kubectl get gateway,httproute -A
  ```

### C4. Tailscale (เข้า admin UI)

- [ ] Synology → Tailscale → เปิด **subnet router** โฆษณา subnet ของ VM
- [ ] Tailscale admin console → **approve route**
- [ ] เช็คจากเครื่องตัวเองบน tailnet:
  - [ ] ArgoCD: `curl -H 'Host: argocd.lan' http://<vm-ip>:30081`
  - [ ] Traefik dashboard: `http://<vm-ip>:30900/dashboard/`
- [ ] เอา ArgoCD initial password: `kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d`

### C5. cloudflared → VM

- [ ] แก้ `synology/cloudflared/config.yml` — แทน `CHANGEME-TUNNEL-UUID` (2 จุด) และ `CHANGEME-K3S-VM-IP`
- [ ] commit + push (ไฟล์นี้เป็น documentation ArgoCD ไม่แตะ)
- [ ] เอา config จริงไปวางบน Synology แล้ว restart cloudflared container
- [ ] เช็ค: `curl -I https://anything.1721611.xyz` → Traefik ตอบ (404 ก็ถือว่าผ่าน — แปลว่าทะลุถึงแล้ว)

---

## Phase D — deploy app ที่ staging

- [ ] แก้ `apps/horpakjs/values.yaml`:
  - `hostname: app` → `hostname: app-staging`
  - `tag: v2.1.4` → `tag: v2.2.0`
- [ ] `git commit && git push` → รอ ArgoCD sync (~3 นาที)
- [ ] ```bash
      kubectl get pods -n horpakjs
      kubectl get secret horpakjs-env -n horpakjs -o jsonpath='{.data}' | jq 'keys'   # ต้องได้ 7 key
      curl -f https://app-staging.1721611.xyz/api/health    # {"active":true}
      ```
- [ ] ทดสอบใน browser ให้ครบ:
  - [ ] Google login (NextAuth)
  - [ ] Turnstile
  - [ ] อ่าน/เขียน MongoDB
  - [ ] เชื่อม Google Spreadsheet (OAuth ตัวที่สอง — ทดสอบ redirect URI ที่เพิ่งเพิ่มใน A1)
  - [ ] print / report
  - [ ] รูปภาพแสดงผลถูก (image ใหม่เป็น standalone build — `sharp` ยัง pin `^0.31.3` ปี 2022 ยังไม่เคยถูกใช้งานจริงกับ Next 16)

---

## Phase E — cutover (downtime ~1–5 นาที)

- [ ] `hostname: app-staging` → `hostname: app` แล้ว push
- [ ] `curl -f https://app.1721611.xyz/api/health`
- [ ] เช็คว่า admin UI **ไม่หลุด public**: `curl -I https://argocd.1721611.xyz` → **ต้องไม่ถึง ArgoCD**
      (isolation อยู่ที่ระดับ port ไม่ใช่ hostname — public เข้าได้แค่ :30080 เท่านั้น)
- [ ] ชี้ DNS ของ production เดิมมาที่ tunnel ใหม่ / ปิดทางเข้าเดิม

---

## Phase F — พิสูจน์ว่าทุกข้อที่ตั้งใจไว้ทำได้จริง

- [ ] **"secret แก้ง่าย + auto sync"** — ห้ามแตะ terminal เลยตอนแก้:
      เปิด Bitwarden UI → แก้ค่า → save → `kubectl get pods -n horpakjs -w` → pod ใหม่ต้องขึ้นเองใน ~1–3 นาที
      **เกณฑ์ผ่าน: ไม่มี commit, ไม่มี `kubectl rollout restart`**
- [ ] **"deploy flow อัตโนมัติ"** — tag `v2.2.1` ที่ app repo → CI build → Image Updater เขียน
      `apps/horpakjs/values.yaml` เอง (commit ปกติ **ไม่มี force-push**) → ArgoCD sync
- [ ] **"เพิ่ม web ใหม่ง่าย"** — จับเวลาจริง:
      ```bash
      cp -r templates/web apps/testweb && $EDITOR apps/testweb/values.yaml
      git commit -am "feat: testweb" && git push
      kubectl get application testweb -n argocd    # โผล่เองใน ~3 นาที
      ```
      **เกณฑ์ผ่าน: <10 นาที และไม่แตะ Synology / Cloudflare / ArgoCD UI เลย** ถ้าเกิน = chart ยังไม่ดีพอ
- [ ] **"เพิ่ม app เช่น LiteLLM ง่าย"** — เขียน `apps/litellm/` (CNPG Postgres + backup ไป R2)
- [ ] **"NAS ระเบิดแล้วย้ายได้"** — DR drill:
      ```bash
      multipass launch 24.04 --name dr-test --cpus 4 --memory 8G --disk 60G
      # รัน install-k3s.sh + bootstrap.sh ข้างใน → app ตอบ 200
      multipass delete dr-test --purge
      ```
      **เกณฑ์ผ่าน: จาก VM เปล่าถึง app ตอบ 200 ภายใน 30 นาที โดยใช้แค่ git + Bitwarden**

---

## Phase G — เก็บกวาด

- [ ] External uptime check (UptimeRobot / Cloudflare Health Check) ยิง `https://app.1721611.xyz/api/health`
      → alert เข้ามือถือ **ต้องอยู่นอกคลัสเตอร์** (monitoring ที่ตายพร้อม node บอกอะไรไม่ได้)
- [ ] `k3s-cert-check 60` ใส่ cron แจ้งเตือนเมื่อ cert เหลือ <60 วัน
- [ ] ลบ repo secret ที่ไม่ใช้แล้วที่ `horpak-nextjs`: `DOCKERHUB_USERNAME`, `DOCKERHUB_TOKEN`, `GIT_TOKEN`, `SECRET`
- [ ] Archive repo `horpak-nextjs-manifest` บน GitHub (archive ไม่ลบ — เผื่ออ้างอิงค่าเก่า)
- [ ] ปิด VM เก่า
- [ ] ลบ `/Users/sompotererkrungruedee/Git/Hong/helm` (ArgoCD ไม่ได้ถูก install จากที่นั่นแล้ว)
- [ ] ลบโฟลเดอร์เปล่า `github/` ใน repo นี้

---

## Follow-up แยกทีหลัง (ไม่ block อะไร)

- [ ] bump `sharp` จาก `^0.31.3` (ปี 2022) ให้เข้ากับ Next 16.1.1 — PR แยก
      ตอนนี้มัน trace เข้า standalone และ container start ได้ แต่ remote image optimisation ยังไม่เคยถูกทดสอบ
- [ ] Bitwarden access token หมดอายุเมื่อไหร่ → ตั้งเตือนล่วงหน้า (token หมด = secret ไม่ sync
      แต่ของที่อยู่ใน cluster แล้วยังทำงานปกติ ไม่ล่มทันที)

---

## กับดักที่ต้องระวัง (เจ็บมาแล้วตอนเขียน repo นี้)

| กับดัก | อาการ |
|---|---|
| แก้ `charts/web` แล้วไม่ `make deps` | Helm render จาก tarball ที่ vendor ไว้ → **deploy ค่าเก่าเงียบๆ ไม่ error** |
| GHCR package เป็น private | `ImagePullBackOff` — chart ไม่มี `imagePullSecrets` แล้ว |
| `NEXTAUTH_URL` มี trailing slash | callback กลายเป็น `//api/auth/...` login พัง (chart ตั้ง `""` ไว้แล้ว อย่าไปเติม) |
| redirect URI ไม่ตรงเป๊ะ | `redirect_uri_mismatch` — Google เทียบแบบ exact string |
| Cloudflare SSL mode = Flexible | redirect loop |
| ใช้ subdomain ซ้อน (`*.h.1721611.xyz`) | Universal SSL คุมได้แค่ชั้นเดียว → cert ไม่ครอบ (นี่คือเหตุผลที่ใช้ `app.1721611.xyz`) |
