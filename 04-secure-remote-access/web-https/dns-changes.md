# DNS changes for HTTPS through the WAF

`public` and `shop` now resolve to the WAF, so TLS is terminated there:

```dns
; db.corp.local (private and public views)
public  IN A 10.10.30.20   ; was 10.10.30.10
shop    IN A 10.10.30.20   ; was 10.10.30.11
vpn     IN A 10.10.30.23   ; new
jump    IN A 10.10.30.24   ; new
```

Procedure for every change:

```bash
sudo nano /etc/bind/zones/db.corp.local          # edit, then bump the SOA serial
sudo named-checkzone corp.local /etc/bind/zones/db.corp.local
sudo rndc reload corp.local
# clients: ipconfig /flushdns (Windows) or resolvectl flush-caches (Linux)
```
