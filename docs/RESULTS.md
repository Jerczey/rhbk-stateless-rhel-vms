# Keycloak-stateless CPU RPS matrix — results

**Date:** 2026-12-02  
**Goal:** Beat the prior single-node ~**240 req/s** baseline and show that more vCPU yields more RPS on a two-site Keycloak **26.8.2** `--features=stateless` cluster.

## Lab under test

| Component | Detail |
|-----------|--------|
| Keycloak | 26.8.2, `--features=stateless`, JDK 17, heap `-Xms512m -Xmx1536m`, JDBC pool 50 |
| Sites | `kc-site-a` / `kc-site-b` — RHEL 10.1 libvirt NAT (`192.168.122.10` / `.11`), **4 GiB RAM** each |
| LB | HAProxy on Fedora host, `https://auth.lan.local:8443`, round-robin, `/lb-check` |
| Database | Postgres 16 (RHEL container) primary `:5432` + standby `:5433` on Fedora host; guests via SSH `-R` tunnel to `127.0.0.1:5432` |
| Driver | sibling `keycloak-benchmark` Gatling build |
| Scenario | `AuthorizationCode` → realm `test-realm`, client `client-0`, user `user-0` |

## Method

1. Bring stack healthy (`./scripts/check-health.sh`).
2. For each vCPU size (2, then 4): stop Keycloak → resize (`virsh` destroy+start when live max cannot grow) → restore DB tunnels → start Keycloak → health check.
3. Ramp `CONCURRENT` users; record mean RPS, mean latency, OK/KO from Gatling `stats-summary.json`.
4. Prefer **peak sustainable** (KO ≈ 0) for CPU comparisons; also note peak probe under light errors.

Baseline to beat: ~**240 req/s** (prior single-node image).

---

## Results summary

### Headline

| vCPU / node (both local NAT) | Best clean-ish RPS | Peak probe RPS | vs ~240 baseline |
|------------------------------|--------------------|----------------|------------------|
| **2** | **204** (c80, 0 KO) | **252** (c120, 9 KO) | Meets/beats at c100+ |
| **4** | **241** (c80)* | **338** (c120, 2 KO) | Clearly above |
| **8** | *pending* | *pending* | Windows 11 Site B — see [RUNBOOK](RUNBOOK.md) |

\*c80 @ 4 vCPU had an early 500 burst (37 KO) after resize; steady-state RPS still above the 2-vCPU clean peak.

**2 → 4 at c120:** 252 → **338** RPS (**+34%**). More CPU ⇒ more RPS.

### Full run table

| Run dir | vCPU | Concurrent | Meas. | Mean RPS | Mean lat (ms) | OK | KO | Error % |
|---------|------|------------|-------|----------|---------------|----|----|---------|
| `vcpu2-…-c20-20261202T160019Z` | 2 | 20 | 30s | 130.0 | 140 | 4680 | 0 | 0.00% |
| `vcpu2-…-c40-20261202T160107Z` | 2 | 40 | 45s | 175.4 | 214 | 8919 | 24 | 0.27% |
| `vcpu2-…-c60-20261202T160205Z` | 2 | 60 | 45s | 178.4 | 311 | 9276 | 0 | 0.00% |
| `vcpu2-…-c80-20261202T160305Z` | 2 | 80 | 45s | **204.5** | 362 | 10632 | 0 | 0.00% |
| `vcpu2-…-c100-20261202T160415Z` | 2 | 100 | 60s | **244.4** | 385 | 16330 | 47 | 0.29% |
| `vcpu2-…-c120-20261202T160524Z` | 2 | 120 | 60s | **251.7** | 449 | 16857 | 9 | 0.05% |
| `vcpu4-…-c80-20261202T160818Z` | 4 | 80 | 60s | **240.7** | 312 | 16089 | 37 | 0.23% |
| `vcpu4-…-c120-20261202T160927Z` | 4 | 120 | 60s | **337.8** | 339 | 22290 | 2 | 0.01% |

Raw artifacts (gitignored): `benchmark-results/<run-dir>/stats-summary.json` and Gatling report copy.

### Discarded / pre-tune run

| Run | Mean RPS | KO % | Why discarded |
|-----|----------|------|---------------|
| `vcpu2-…-c100-20261202T152451Z` | 71.5 | 23.7% | Pre-tune: pool=10, smaller heap, DB pressure / 500–503 storm |

After moving Postgres to the host and raising pool/heap, the same c100 load reached **244 RPS**.

---

## Scale comparison (apples-to-apples)

| Concurrent | 2 vCPU RPS (KO) | 4 vCPU RPS (KO) | Δ RPS |
|------------|-----------------|-----------------|-------|
| 80 | 204.5 (0) | 240.7 (37) | +18% |
| 120 | 251.7 (9) | **337.8 (2)** | **+34%** |

```
RPS (peak probe c120)
  2 vCPU ████████████████████████░░░░  ~252
  4 vCPU █████████████████████████████████  ~338
  baseline ──────────────── 240
```

---

## 8 vCPU (not run in this session)

Site A stays on Fedora at 8 vCPU; Site B is a RHEL 10 guest on **home Windows 11**, reached over Tailscale. HAProxy on Fedora lists both backends by reachable IP.

Before labeling sync standby:

| Tailscale RTT | Standby | Result label |
|---------------|---------|--------------|
| &lt; 5 ms | Prefer sync | `sync` |
| 5–10 ms | Sync only if commit lag OK | note RTT |
| **&gt; 10 ms** | Keep **async** | `async` (DB may cap RPS) |

Procedure: [RUNBOOK.md](RUNBOOK.md) § Windows 11 Site B. Append a row here when the run completes.

| vCPU | Concurrent | Meas. | Mean RPS | Mean lat | OK / KO | Standby | Notes |
|------|------------|-------|----------|----------|---------|---------|-------|
| 8 | | | | | | sync/async | *fill after Windows run* |

---

## Conclusions

1. Two-site **stateless** Keycloak on RHEL 10 already exceeds the ~240 req/s single-node baseline at 2 vCPU under moderate concurrency (c100+).
2. Doubling vCPU (2 → 4) raises peak probe RPS by ~**34%** (252 → 338) with fewer errors at c120.
3. DB co-location and tiny JDBC pools cap throughput hard (71 RPS / 24% errors); host Postgres + pool 50 unlocked the CPU curve.
4. 8 vCPU remains the open cell of the matrix (Windows Site B + RTT gate).
