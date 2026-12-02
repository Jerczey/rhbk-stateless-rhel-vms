# Architecture — multi-cluster v2 on RHEL VMs

## Why this lab

Upstream Keycloak **26.8** promoted multi-cluster **v2** (`--features=stateless`) from preview to **supported**, and published a **bare-metal / VM** blueprint. RHBK **26.6** still documents multi-cluster **v1** (external Data Grid). This tree lets you try the supported path on RHEL before RHBK catches up.

## What `stateless` means here

- No external Infinispan / Data Grid for cross-site session replication
- Authentication sessions / action tokens (and related volatile state) live in the **shared DB**
- Each site keeps a **local** embedded cache with a **unique** cluster name (`cluster-a` / `cluster-b`)
- Cross-site invalidation uses a **database outbox** pattern
- Load balancer: round-robin + `/lb-check` — **no sticky sessions**

## Building blocks

1. **Two (or more) Keycloak nodes** on RHEL, same public `--hostname`
2. **Sync-replicated Postgres** across sites (commit RTT ideally &lt; 5 ms)
3. **External LB** probing `/lb-check` (and optionally `/health/ready` on management port 9000)
4. **NTP/chrony** everywhere

## Failure expectations

- Site down → LB marks backend DOWN after check interval × fall threshold (~15 s with defaults in `lb/haproxy.cfg.template`)
- Mid-login / codes in flight may need retry after failover (see upstream migrate / concepts docs)
- DB sync lag or async-only mode can lose writes on primary failure — keep sync on for realistic drills

## References

- https://www.keycloak.org/high-availability/multi-cluster-v2/introduction
- https://www.keycloak.org/high-availability/multi-cluster-v2/deploy-keycloak-bare-metal
- Sibling CRC Operator PoC: `../rhbk_multi-cluster-v2`
