# Runbook — RHEL 10 Keycloak-stateless lab

Two RHEL 10.1 libvirt NAT VMs (`kc-site-a` / `kc-site-b`), Postgres primary+standby on the Fedora host, HAProxy + Gatling on the host.

## 0. Prep

```bash
cp config/lab.env.example config/lab.env
cp secrets/postgres.env.example secrets/postgres.env
cp secrets/keycloak-admin.env.example secrets/keycloak-admin.env
# Fill IPs/passwords; DB_HOST=127.0.0.1 and DB_VIA_TUNNEL=1 for this lab
```

```bash
./scripts/ensure-libvirt-default-net.sh
./scripts/download-keycloak.sh
./scripts/gen-tls.sh
./scripts/stage-guest-deps.sh   # portable JDK + optional postgres image tar
```

## 1. Create VMs (2 vCPU / 4 GiB, maxvcpus=8)

```bash
./scripts/create-rhel10-vms.sh
./scripts/wait-for-vms.sh
# Write IPs into config/lab.env + docs/HOSTS.md if DHCP differs
```

## 2. Bootstrap + sync

```bash
./scripts/sync-to-vms.sh
./scripts/bootstrap-vm.sh 192.168.122.10
./scripts/bootstrap-vm.sh 192.168.122.11
./scripts/ensure-db-tunnels.sh
```

## 3. Postgres (Fedora host)

```bash
./postgres/primary/start-primary.sh
# apply replication role SQL, then:
./postgres/standby/configure-standby.sh
./postgres/standby/start-standby.sh
./scripts/enable-sync-replication.sh   # optional; confirm sync_state
```

Guests use `DB_HOST=127.0.0.1` via `./scripts/ensure-db-tunnels.sh` (SSH `-R 5432`).

## 4. Keycloak + HAProxy

```bash
# On each VM (or via bring-up helper):
#   setsid bash -c 'cd /opt/rhbk-lab && exec bash keycloak/site-a/start-keycloak.sh' ...
./lb/start-haproxy.sh
./scripts/check-health.sh
./scripts/init-benchmark-realm.sh
```

## 5. CPU matrix (2 and 4 vCPU, both local)

```bash
./scripts/ensure-db-tunnels.sh
# Current size only:
CONCURRENT=80 MEASUREMENT=60 ./scripts/run-cpu-matrix.sh
# Or resize then run (destroy+start when live max cannot grow):
CONCURRENT=80 MEASUREMENT=60 ./scripts/run-cpu-matrix.sh 4
```

Results land in `benchmark-results/vcpu{N}-…` with `stats-summary.json`. See [RESULTS.md](RESULTS.md).

## 6. Failover drill

1. Stop Keycloak on Site A
2. HAProxy marks `site_a` DOWN; traffic continues on Site B
3. Restart Site A; both backends UP

## Teardown

```bash
./scripts/disable-sync-replication.sh   # if sync was enabled
podman rm -f kc-rhel-haproxy-lb kc-pg-primary kc-pg-standby
./scripts/destroy-lab-vms.sh
```

---

## Windows 11 Site B (8 vCPU run only)

Site A stays on this Fedora host at **8 vCPU / 4 GB**. Site B moves to a RHEL 10 guest on the **home Windows 11** host (Hyper-V or VMware), reached over **Tailscale**.

### Capacity / RTT gate (sync Postgres)

Sync commit wants RTT **&lt; 5 ms** (hard **&lt; 10 ms**). Before the 8-vCPU run:

```bash
# From Fedora (primary) toward Windows Site B Tailscale IP, or vice versa
ping -c 20 <SITE_B_TAILSCALE_IP>
# Optional DB-level:
# psql -h <reachable-primary> -c "SELECT 1"  and measure app-level latency
```

| Measured RTT | Standby mode for the run | Label results |
|--------------|--------------------------|---------------|
| &lt; 5 ms | Prefer **sync** (`./scripts/enable-sync-replication.sh`) | `sync` |
| 5–10 ms | Sync only if commit lag acceptable under load | note RTT |
| **&gt; 10 ms** | Keep **async** standby | `async` — DB latency may cap RPS |

### Steps

1. Create/import RHEL 10 guest on Windows: **8 vCPU / 4 GB**, same golden image or ISO.
2. Install Tailscale on the guest (or port-forward from Windows Tailscale IP into the guest).
3. Sync lab tree + TLS + Keycloak (`rsync` / copy) to `/opt/rhbk-lab` and `/opt/keycloak`; install portable JDK as on Fedora guests.
4. Point Site B Keycloak at the **same Postgres primary** (tunnel or Tailscale route to Fedora `5432`). Optionally run standby next to Site B; otherwise leave standby on Fedora.
5. On Fedora `config/lab.env`:
   - `SITE_B_HOST=<Site-B Tailscale IP>`
   - Keep `SITE_A_HOST=192.168.122.10`
6. Resize Site A: `VMS_OVERRIDE=kc-site-a ./scripts/resize-vcpus.sh 8` (domain destroy+start if live max &lt; 8).
7. Re-render LB: `./lb/start-haproxy.sh`
8. `./scripts/ensure-db-tunnels.sh` (Site A); open whatever tunnel/route Site B needs for DB.
9. Start Keycloak site-a (local) and site-b (Windows guest); `./scripts/check-health.sh`
10. Record RTT + sync/async in the result `meta.txt`, then:

```bash
CONCURRENT=80 MEASUREMENT=60 ./scripts/run-cpu-matrix.sh   # or ramp for peak
# Save under benchmark-results/vcpu8-AuthorizationCode-c*-…
```

### HAProxy backend note

HAProxy runs on Fedora with `--network=host`. Backends must be **reachable IPs** from the Fedora host (`SITE_A_HOST` NAT, `SITE_B_HOST` Tailscale). After changing `lab.env`, always restart `./lb/start-haproxy.sh`.
