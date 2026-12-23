#!/usr/bin/env bash
# Private certificate authority on the VPN host (Easy-RSA).
# One trust anchor issues BOTH the OpenVPN certificates and the web TLS certificates.
set -euo pipefail

sudo apt update && sudo apt install -y openvpn easy-rsa
make-cadir ~/easy-rsa && cd ~/easy-rsa

./easyrsa init-pki
./easyrsa build-ca nopass
./easyrsa gen-dh

# OpenVPN identities
./easyrsa build-server-full vpn nopass          # VPN server
./easyrsa build-client-full emp-vpn nopass      # employee role
./easyrsa build-client-full admin-vpn nopass    # administrator role
openvpn --genkey secret ~/easy-rsa/ta.key       # tls-crypt key

# Web server certificates. --san is REQUIRED: browsers ignore the CN alone.
./easyrsa --san=DNS:internal.corp.local build-server-full internal.corp.local nopass
./easyrsa --san=DNS:public.corp.local   build-server-full public.corp.local   nopass
./easyrsa --san=DNS:shop.corp.local     build-server-full shop.corp.local     nopass

# Install the server material
sudo mkdir -p /etc/openvpn/server /etc/openvpn/ccd
sudo cp pki/ca.crt pki/issued/vpn.crt pki/private/vpn.key pki/dh.pem ta.key /etc/openvpn/server/
