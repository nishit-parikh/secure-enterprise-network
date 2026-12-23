# Security demonstrations — stage 04

Two controlled attacks were run in the isolated lab to validate the stage 04 controls. The
goal is defensive: show that a control which does nothing on a plaintext baseline is exactly
what defeats the attack once it is in place. These are **outcome write-ups**, not attack
instructions — they record what was observed and which control was responsible.

All testing was performed inside a self-contained virtual lab with no connection to any
production network, against systems built for the exercise.

## 1. On-path (man-in-the-middle) capture

**Setup.** An attacker host on the same layer-2 segment as a victim positions itself on the
path between the victim and a web server (ARP cache poisoning). The same position is used
across all three sub-cases below, so the only variable is the control on the target site.

**Baseline — HTTP.** When the victim logs in to a plain **HTTP** site, the attacker reads the
submitted credentials in clear text. No decryption is involved; the data was never encrypted.

**With HTTPS.** When the victim logs in to a **migrated HTTPS** site from the same on-path
position, the attacker sees only the TLS handshake and ciphertext. Attempting to intercept the
session forces a **forged certificate**, which the browser rejects
(`NET::ERR_CERT_AUTHORITY_INVALID`) because it does not chain to the internal CA.

**Downgrade attempt.** An SSL-strip downgrade is defeated by the vhost's `301 → HTTPS`
redirect (and browser HSTS): the victim still lands on HTTPS.

**Control responsible:** TLS everywhere, with certificate validation anchored to the private
CA. The on-path position is unchanged between cases; HTTPS is the difference between full
credential capture and ciphertext.

## 2. Name-resolution redirect

**Setup.** From the same on-path position, the attacker injects forged DNS answers so a
legitimate hostname resolves to the attacker instead of the real server.

**Result.** Name resolution is poisoned — the victim does resolve the hostname to the attacker.
But because the legitimate service is **HTTPS-only**, the attacker host fails internal-CA
certificate validation, so the browser warns rather than submitting credentials. The redirect
succeeds at the name layer and still fails at the trust layer.

**Control responsible:** endpoint certificate validation. Owning name resolution is not enough
when the client insists on a certificate that chains to the internal CA.

## 3. Kerberos credential forgery

**Setup.** In the lab's Active Directory domain (where the testers legitimately control the
domain controller), a forged Kerberos ticket is created for a non-existent identity to
demonstrate the impact of a stolen key.

**Baseline.** On an unhardened domain the forged ticket grants domain access.

**Mitigation.** Rotating the `krbtgt` key (a double reset) removes the key the ticket was
signed with from the KDC's active set, so the forged ticket no longer validates. Paired with
tiered administration and monitoring, the attack is defeated.

**Control responsible:** AD credential hygiene — key rotation plus tiered admin.

---

### Why these are in a defensive side

Each demonstration pairs a baseline (the attack works) with the deployed control (the attack
fails). That contrast is the evidence that the encryption, PKI and AD-hardening work in this
stage were worth doing — it is the same reasoning a blue team uses to justify a control.
