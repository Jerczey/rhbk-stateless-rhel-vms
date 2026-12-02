# CPU matrix results vs ~240 req/s baseline

Scenario: `AuthorizationCode` via HAProxy `https://auth.lan.local:8443/`, realm `test-realm`, user `user-0`.
Stack: Keycloak **26.8.2** `--features=stateless` on two RHEL 10.1 VMs (4 GiB); Postgres 16 primary+standby on Fedora host (SSH `-R` tunnels); HAProxy + Gatling on host.

Success bar: beat ~**240 req/s** and show monotonic rise 2 → 4 → 8 vCPU.

## Local NAT runs (both sites on Fedora)

| vCPU / node | Concurrent | Measurement | Mean RPS | Mean latency (ms) | OK / KO | Notes |
|-------------|------------|-------------|----------|-------------------|---------|-------|
| 2 | 20 | 30s | **130** | 140 | 4680 / 0 | Under-driven |
| 2 | 40 | 45s | **175** | 214 | 8919 / 24 | 0.27% KO |
| 2 | 60 | 45s | **178** | 311 | 9276 / 0 | |
| 2 | 80 | 45s | **204** | 362 | 10632 / 0 | Peak clean @ 2 vCPU |
| 2 | 100 | 60s | **244** | 385 | 16330 / 47 | Above 240; early 500s |
| 2 | 120 | 60s | **252** | 449 | 16857 / 9 | Peak probe @ 2 vCPU |
| 4 | 80 | 60s | **241** | 312 | 16089 / 37 | Early KO burst after resize |
| 4 | 120 | 60s | **338** | 339 | 22290 / 2 | Clear scale-up vs 2 vCPU |
| 8 | — | — | *not run here* | | | Site B on Windows 11 — see RUNBOOK |

Raw outputs: `benchmark-results/vcpu{N}-AuthorizationCode-c{C}-*/stats-summary.json`.

## Verdict (2 → 4)

| Comparison | 2 vCPU | 4 vCPU | Delta |
|------------|--------|--------|-------|
| Peak clean-ish (c80) | 204 RPS / 0 KO | 241 RPS / 37 KO | +18% RPS |
| Peak probe (c120) | 252 RPS / 9 KO | **338 RPS / 2 KO** | **+34% RPS** |

Both sizes beat the ~240 single-node baseline at c100+. More CPU ⇒ more RPS.

## 8 vCPU (Windows Site B)

Documented in [RUNBOOK.md](RUNBOOK.md) § Windows 11 Site B (Tailscale RTT gate, HAProxy `SITE_B_HOST` update). Execute on the home Windows 11 host when that guest is available; record under `benchmark-results/vcpu8-…` with sync/async label from the RTT gate.
