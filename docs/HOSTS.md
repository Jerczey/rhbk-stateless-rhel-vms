# Hosts worksheet

Values match `config/lab.env` for the local NAT lab.

| Role | Hostname | IP | Notes |
|------|----------|-----|-------|
| Site A Keycloak | kc-site-a | 192.168.122.10 | RHEL 10.1 libvirt NAT; OpenJDK 17 portable; ports 8443, 9000 |
| Site B Keycloak | kc-site-b | 192.168.122.11 | Same; `--cache-embedded-cluster-name=cluster-b` |
| Postgres primary | Fedora host | 127.0.0.1:5432 | Podman `kc-pg-primary`; guests reach it via SSH `-R` tunnel |
| Postgres standby | Fedora host | 127.0.0.1:5433 | Podman `kc-pg-standby`; streaming from primary |
| HAProxy / LB | Fedora host | 127.0.0.1 / auth.lan.local | Podman `--network=host` on :8443 |
| Gatling driver | Fedora host | — | sibling `keycloak-benchmark` build |

## DNS / `/etc/hosts`

On the Fedora host (and any client):

```
127.0.0.1  auth.lan.local
```

Guests already map `auth.lan.local` → `127.0.0.1` for admin CLI; HAProxy fronts public HTTPS.

## DB tunnel (required)

Guests cannot reach `192.168.122.1:5432` (pasta/Netbird). Keep tunnels up:

```bash
./scripts/ensure-db-tunnels.sh
```

## Firewall (on Keycloak VMs)

```bash
firewall-cmd --permanent --add-port=8443/tcp
firewall-cmd --permanent --add-port=9000/tcp
firewall-cmd --permanent --add-port=7800/tcp
firewall-cmd --permanent --add-port=57800/tcp
firewall-cmd --reload
```

## Clock sync

```bash
systemctl enable --now chronyd
chronyc tracking
```

Clock skew **> 10 s** between sites can break cache invalidation.

## Windows 11 Site B (8 vCPU run only)

| Role | Where | Notes |
|------|-------|-------|
| Site A | This Fedora host | Resize to 8 vCPU / 4 GB (`./scripts/resize-vcpus.sh 8`) |
| Site B | Home Windows 11 Hyper-V/VMware RHEL 10 guest | 8 vCPU / 4 GB; Tailscale on guest (or Windows → guest forward) |
| HAProxy | Fedora host | Set `SITE_B_HOST=<Site-B Tailscale IP>` in `config/lab.env`, re-run `./lb/start-haproxy.sh` |
| Postgres standby | Prefer keep standby on Fedora **or** move standby next to Site B | If standby stays on Fedora, Site B Keycloak still tunnels/points at primary on Fedora |

See [RUNBOOK.md](RUNBOOK.md) § Windows 11 Site B for RTT gate and steps.
