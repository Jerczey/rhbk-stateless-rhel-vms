# Keycloak multi-cluster v2 on RHEL VMs (`stateless`)

Sibling lab to [`rhbk_multi-cluster-v2`](../rhbk_multi-cluster-v2) (CRC / Operator).  
This project runs **Keycloak 26.8.2** with **`--features=stateless`** on bare **RHEL** VMs — no OpenShift, no Operator.

Official guides:

- [Multi-cluster deployments (v2)](https://www.keycloak.org/high-availability/multi-cluster-v2/introduction)
- [Deploying Keycloak for HA on bare-metal or VMs (v2)](https://www.keycloak.org/high-availability/multi-cluster-v2/deploy-keycloak-bare-metal)
- [Migrating multi-cluster v1 → v2](https://www.keycloak.org/high-availability/multi-cluster-v2/migrate-from-v1-to-v2)

---

## Version reality (2026-12-02)

| Product | Version | `stateless` / multi-cluster v2 |
|---------|---------|--------------------------------|
| **Upstream Keycloak** | **26.8.2** (this lab) | **Supported** since 26.8.0 |
| **RHBK** | 26.6.9 (latest product) | Still multi-cluster **v1** (external Data Grid). Wait for next even stream (~26.8) for product support |

This lab uses the **community** Keycloak distribution on RHEL so you can exercise supported `stateless` **now**. Swap to RHBK packages when Red Hat ships the matching stream.

---

## Topology

```
Clients
   │
   ▼
HAProxy  (auth.lan.local:8443, round-robin, /lb-check, no sticky)
   │
   ├── Site A RHEL VM  — Keycloak 26.8.2  (--cache-embedded-cluster-name=cluster-a)
   └── Site B RHEL VM  — Keycloak 26.8.2  (--cache-embedded-cluster-name=cluster-b)
               │
               ▼
        Postgres primary (Site A host or dedicated)
               └── sync standby (Site B)
```

Requirements from the HA guide:

- Sync-replicated database; commit RTT ideally **&lt; 5 ms**, required **&lt; 10 ms**
- NTP / chrony on all nodes (clock skew &gt; 10 s breaks cache invalidation)
- Intra-site TCP **7800** / **57800** for embedded cache (JGroups)
- One public hostname / issuer on every node

---

## Quick start

1. Copy env files and fill in IPs / passwords:

   ```bash
   cp config/lab.env.example config/lab.env
   cp secrets/postgres.env.example secrets/postgres.env
   cp secrets/keycloak-admin.env.example secrets/keycloak-admin.env
   ```

2. On a build host (or each VM): download Keycloak 26.8.2

   ```bash
   ./scripts/download-keycloak.sh
   ```

3. Provision Postgres (primary on Site A, standby on Site B) — see [`docs/RUNBOOK.md`](docs/RUNBOOK.md).

4. Generate lab TLS (or drop real certs into `secrets/`):

   ```bash
   ./scripts/gen-tls.sh
   ```

5. On each Keycloak VM, start with the site script (after unpacking Keycloak and copying secrets/config):

   ```bash
   # Site A
   ./keycloak/site-a/start-keycloak.sh
   # Site B
   ./keycloak/site-b/start-keycloak.sh
   ```

6. Start HAProxy (Lab host or dedicated LB VM):

   ```bash
   ./lb/start-haproxy.sh
   ```

7. Smoke checks:

   ```bash
   ./scripts/check-health.sh
   ```

Optional: install [`systemd/keycloak.service`](systemd/keycloak.service) on each RHEL VM for boot persistence.

---

## Layout

| Path | Purpose |
|------|---------|
| `config/lab.env` | Hostnames, IPs, cluster names, Keycloak version |
| `secrets/` | DB + admin credentials, TLS (gitignored) |
| `keycloak/site-{a,b}/` | Per-site start scripts |
| `lb/` | HAProxy cfg + Podman/RHEL start helper |
| `postgres/` | Primary / standby lab configs |
| `scripts/` | Download, TLS, health, sync replication helpers |
| `systemd/` | RHEL unit template |
| `docs/` | Architecture, hosts worksheet, runbook, [**RESULTS**](docs/RESULTS.md) (CPU RPS matrix) |

---

## Relation to the CRC PoC

| | `rhbk_multi-cluster-v2` | **this project** |
|--|-------------------------|------------------|
| Platform | CRC + Keycloak Operator | RHEL VMs, `kc.sh` |
| Keycloak | 26.7.0 (preview `stateless`) | **26.8.2** (supported) |
| Backends | OpenShift routes `:443` | Keycloak HTTPS `:8443` on each VM |
| Sticky sessions | Not needed | Not needed / not recommended |

Keep the two trees independent; copy OIDC SPA / realm ideas from the CRC PoC if useful, but do not share Operator CRs here.
