# Stage 04 · Secure remote access and PKI

Employees can now work from home without weakening the DMZ. Remote users connect over
**OpenVPN**, land in the DMZ, and can reach internal systems **only through a hardened jump
host**. What they can reach depends on their role. A private **certificate authority** issues
the VPN identities and the TLS certificates that move every website to **HTTPS**.

![Stage 04 topology](topology.webp)

## Two separate paths

| Path | Route | Controls |
|---|---|---|
| Public web | client → r1 → ids → waf (TLS terminates) → backend | IPS + WAF (stage 03) |
| Remote employee | client → r1 (DNAT udp/1194) → vpn → jump → internal zones | Certificate auth, jump host, per-role nftables |

Remote traffic deliberately **bypasses** the IPS and WAF. The tunnel is encrypted, so an
inline IPS would see only ciphertext, and the WAF only understands HTTP. Access control is
enforced **after decryption**, on the VPN host and the jump host.

## Role-based access (RBAC)

```
certificate (emp-vpn / admin-vpn)
  → fixed tunnel IP via client-config-dir       10.8.0.10 / 10.8.0.20
  → VPN host forward rule                        tunnel IP → jump:22 only
  → jump sshd "Match Address"                    10.8.0.10 → user emp, 10.8.0.20 → user admin
  → jump nftables output, "meta skuid"           emp: intranet + file server · admin: all of Infra
```

Routers only ever see the jump host as the source, so identity-based rules live on the VPN and
jump hosts. The routers open one aggregate path: jump → Infra. The real enforcer is the jump
host's `meta skuid` output rules, which match on the Linux user that owns each outbound
connection — so an employee session cannot open an admin flow even from the same host.

## What changed from stage 03

| Change | Where |
|---|---|
| New VM **vpn** (10.10.30.23): OpenVPN + Easy-RSA CA | [`vpn/`](vpn) |
| New VM **jump** (10.10.30.24): SSH bastion | [`jump-host/`](jump-host) |
| HTTPS on the intranet (TLS on-box, HTTP → HTTPS redirect) | [`web-https/intweb*.conf`](web-https) |
| HTTPS for public/shop, terminated at the WAF | [`web-https/corpweb-https.conf`](web-https/corpweb-https.conf) |
| DNS: public/shop → WAF; vpn/jump records | [`web-https/dns-changes.md`](web-https/dns-changes.md) |
| r1: OpenVPN DNAT, jump → Infra, Users → WAF | [`routers/r1-additions.nft`](routers/r1-additions.nft) |
| r2: jump → Infra, Users → WAF | [`routers/r2-additions.nft`](routers/r2-additions.nft) |

## PKI and HTTPS

[`vpn/pki-setup.sh`](vpn/pki-setup.sh) builds one CA that issues the VPN server and client
certificates, a `tls-crypt` key, and the web certificates. Web certificates **must carry a
SAN**, because browsers ignore the CN. The CA root is imported into each client's trusted root
store, so browsers show a clean padlock.

| Site | TLS terminates | Why |
|---|---|---|
| internal (intranet) | On the server (Apache :443) | Proxying it via the WAF would need a DMZ → internal hole |
| public, shop | At the WAF (Nginx :443) | Backends stay plain HTTP inside the DMZ |

## VPN and jump host hardening

- [`server.conf`](vpn/server.conf): UDP 1194, AES-256-GCM, SHA256, `tls-crypt`, drops to
  `nobody`, and pushes a route to the jump host **only**.
- [`vpn/nftables.conf`](vpn/nftables.conf): input allows only OpenVPN and management SSH;
  forward allows only tunnel IP → jump:22; SNAT gives a clean return path.
- [`99-hardening.conf`](jump-host/99-hardening.conf): no root login, no passwords, keys only,
  and users bound to their source tunnel addresses.
- [`jump-host/nftables.conf`](jump-host/nftables.conf): SSH in only from the VPN host and
  management; **egress filtered per Linux user**.

## Verification

Every business requirement and security test from the migration plan was executed and passed.
Full detail — procedure, expected result and outcome for each case — is in
[`../docs/security-tests.md`](../docs/security-tests.md) (cases T-40 to T-51). In summary:

| Area | What was proven | Result |
|---|---|---|
| VPN + certificate auth | Tunnel up with a 10.8.0.x lease; a client with no valid certificate is refused | Pass |
| Terminates in the DMZ | Only UDP 1194 and TCP 80/443 answer on the WAN; a direct remote→internal attempt is dropped at r2 | Pass |
| Role-based access | Employee reaches the web + jump; admin reaches jump/Infra; the cross-role flow is dropped and logged | Pass |
| Jump host is the only pivot | Direct remote→internal is denied; the jump path succeeds | Pass |
| HTTPS everywhere | HTTP returns 301 to HTTPS; the chain validates to the internal CA; only TLS 1.2+ ciphers are offered | Pass |
| Internal PKI | Certificates verify to the Root CA; a revoked certificate is refused; the CA root is trusted on clients | Pass |
| DMZ containment holds | External cannot reach a back-end or an internal host directly | Pass |
| Routing and names intact | OSPF neighbours stay Full; split DNS resolves the new vpn/jump and HTTPS records | Pass |

## Security demonstrations

Two attacks were run against the environment to show that the controls hold. These are
**outcome summaries** — what the control does, not an attack playbook. See
[`attack-demos.md`](attack-demos.md).

| Demonstration | Against the baseline | With the stage 04 control |
|---|---|---|
| On-path (MITM) capture of a login | Plaintext HTTP credentials are captured | HTTPS yields only ciphertext; a forged certificate is rejected because it does not chain to the internal CA |
| Name-resolution redirect | A victim hostname can be pointed at the attacker | The redirect fails certificate validation, so the browser warns instead of submitting credentials |
| Kerberos credential forgery | A forged ticket grants domain access on an unhardened AD | After a krbtgt key rotation the forged ticket no longer validates |

The takeaway: **HTTPS with certificate validation, and AD credential hygiene, neutralise
attacks that succeed against an unprotected baseline.**

## Problems solved

| Problem | Fix |
|---|---|
| `AllowUsers emp admin` locked out the Ansible node | Added `Match Address <mgmt> → AllowUsers ubuntu` |
| CA root "invalid" on Windows after copy-paste | Base64 paste corruption; copy the file through SMB or the mgmt relay instead |
| Users timed out to the WAF over HTTPS | WAF, r1 and r2 only allowed Users → the old backends; added Users → WAF rules |
| Intranet risked 403 after the HTTPS move | Kept `AllowOverride All` and the correct `DocumentRoot` in the :443 vhost |
| r2 WAF rule never matched | `oifname "$VAR"` is a literal in nftables; used the real interface name so the rule fires |
| jump → internal rule was dead | It sat below the DMZ→internal drop; moved it above so first-match accepts it |
| jump host cannot resolve internal names | Split-horizon DNS (the DMZ uses the public resolver); reach internal by IP or a jump `/etc/hosts` entry — a deliberate containment property |
