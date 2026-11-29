# Certificate Chaos → Certificate Control
### A hands-on PKI & Certificate Lifecycle Management (CLM) lab

I've been following cryptography and the post-quantum shift for a while, and decided to stop reading and start building. This lab recreates how many organisations manage certificates today (a Microsoft CA, a spreadsheet and certificates nobody owns) and then rebuilds it the modern way: **discovery, inventory, automated renewal, mTLS / Zero Trust, revocation, monitoring and post-quantum certificates**, with measured results.

📄 **Full write-up (PDF):** [docs/Certificate-Chaos-to-Control.pdf](docs/Certificate-Chaos-to-Control.pdf)

> **Scenario:** *Diyar Housing Development Fund (DHDF)* is a **fictional** government-sector housing fund with 40+ citizen e-services, five partner financiers, branch kiosks and a disbursement database.
> Independent personal project. Not affiliated with or endorsed by Keyfactor or any vendor mentioned.

---

## Results

| | Legacy (AD CS + spreadsheet) | Modern (EJBCA + automation) |
|---|---|---|
| Certificates in the register | 15 entries | — |
| Live certificates found by scanning **one subnet** | — | **7**, and only **1** was in the register |
| Expired but still serving traffic | 2 (unnoticed) | Flagged red on the dashboard |
| Time per renewal (issue → deploy) | **8 min** (manual) | **27 s** (unattended) |
| 40 e-service certificates | ~5 h of manual work | **7 min 39 s** |
| Cutting off a compromised partner | Not possible quickly | **One command**, blocked on the next connection |
| Expired partner certificate → service restored | Hours (scenario) | **~10 s** re-issue |
| Certificates under management | — | **52** with live OCSP status |
| End-to-end health check | — | **29 / 29 passed** |

**At scale (1,000 certificates, 8 min per manual renewal):**

| Lifetime | Renewals / year | Manual effort | Automated |
|---|---|---|---|
| 200 days (today) | ~1,825 | ~243 h | 0 human hours |
| 100 days (Mar 2027) | ~3,650 | ~487 h | 0 human hours |
| 47 days (Mar 2029) | ~7,770 | **~1,036 h** (≈ half an engineer) | 0 human hours (~58 h machine time) |

---

## Architecture

```
VMware Workstation, NAT 192.168.100.0/24
│
├── legacy-win  .20   Windows Server 2022: "today's norm"
│   ├── AD DS + DNS (corp.local)
│   ├── AD CS Enterprise Root CA (Corp-Root-CA)
│   └── IIS: legacy portal, forgotten test API, expired CRM, vendor/LDAPS/RDP certs
│
└── pki-core    .10   Ubuntu, Docker, OpenSSL 3.5
    ├── EJBCA Community 9.6 + MariaDB      CA hierarchy, OCSP, CRL
    ├── nginx                              e-Services portal + partner gateway (mTLS)
    ├── PostgreSQL (dhdf-coredb)           certificate-only DB login
    ├── Prometheus + Blackbox + node-exporter + Grafana
    └── Bash automation + systemd timer
```

```
Lab-Root-CA (RSA 4096)
├── Lab-Issuing-CA     internal servers, services, DB client
├── DHDF-Partner-CA    financiers (cut partner trust without touching internal certs)
└── DHDF-Device-CA     branch kiosks
DHDF-PQC-Root-CA       ML-DSA-65 (NIST FIPS 204)
ManagementCA           admin client certificates
```

---

## The six problems

| # | Problem | What I built |
|---|---|---|
| 01 | Nobody knows how many certificates exist | `discover.sh`: IP sweep + DNS-name (SNI) pass, flags EXPIRED / SELF_SIGNED / WEAK / UNTRACKED |
| 02 | Expired certificates stay in production unnoticed | Prometheus/Grafana expiry tracking, plus an incident replay (200 → 400 → re-issue → 200) |
| 03 | Certificates are issued and renewed by hand | `enroll.sh` / `renew.sh` + systemd timer: 1-hour certs renewed with zero outages |
| 04 | A leaked key can't be shut off fast | Partner gateway with mTLS + OCSP, `revoke.sh` kill-switch |
| 05 | Private keys are exposed and unmanaged | Keys generated on the host, never moved, root-only, rotated at every renewal |
| 06 | Quantum computers will break today's crypto | ML-DSA-65 CA + certificate, verified with OpenSSL 3.5 (~6× the size of RSA) |

Also: **PKI admin hardening.** Admin access moved from anonymous to **certificate-only** login (SuperAdmin client cert from ManagementCA).

---

## Repository layout

```
compose/      EJBCA + MariaDB + nginx (docker-compose.yml, nginx.conf, .env.example)
monitoring/   Prometheus, Blackbox, node-exporter, Grafana datasource
scripts/      enroll, renew, enroll-client, revoke, bulk-enroll, discover, cert-inventory, mtls-demo, lab-healthcheck
systemd/      cert-renew.service + cert-renew.timer
legacy/       the certificate register (CSV) + DNS names for SNI discovery
pqc/          compare.sh + size comparison
docs/         write-up (PDF) + screenshots
```

Copy `compose/.env.example` to `.env` and set your own passwords before running. Private keys, keystores and passwords are **not** in this repo.

---

## Lessons learned

- **Reachable isn't valid.** Expired certificates still complete the TLS handshake, so monitor **expiry**, not uptime.
- **IP scans miss SNI-only sites**, so discover by DNS name too. And network scans never see certificates that only exist on disk.
- **An EJBCA end-entity profile must allow every field a request sends**, and an existing end entity keeps its profile: to change policy, change the entity.
- **Namespace machine identities.** My automation once overwrote EJBCA's built-in CLI account because of a name collision. The scripts now refuse reserved names.
- **Profile defaults leak into real certificates.** My TLS profile shipped EJBCA's sample CRL URL until I audited the issued certificates.
- **Container hairpin traffic can fail.** Use container names on a shared Docker network (`http://ejbca:8080` for OCSP).
- **Single-file bind mounts + `sed -i` = stale config.** Restart the container, and test the config in a throwaway container first.

## Honest gaps

HSM-protected keys (SoftHSM would be the lab equivalent), an offline root with a key ceremony, approval workflows, multi-team RBAC, owner metadata on every certificate, CA disaster recovery, SIEM integration, agent-based certificate-store discovery, and scale. These are where enterprise CLM platforms go beyond a lab.

## Market context

I used EJBCA because its Community edition is free and open source. The same problems are addressed by other CLM platforms, including Keyfactor Command, CyberArk Certificate Manager (formerly Venafi), DigiCert Trust Lifecycle Manager, Sectigo Certificate Manager and AppViewX.

## Next

- **Part 2:** code signing (SignServer + a key in SoftHSM)
- **Part 3:** Kubernetes workload certificates (k3s + cert-manager + EJBCA issuer)
