#!/usr/bin/env bash
C=/opt/cert-chaos-to-control/clients; R=/opt/cert-chaos-to-control/certs/lab-root.pem
U=https://partner-gw.corp.local
call() { # label, path, cert-name(optional)
  if [ -n "$3" ]; then a="--cert $C/$3/$3.pem --key $C/$3/$3.key"; else a=""; fi
  code=$(curl -s -m 10 -o /tmp/body -w '%{http_code}' --cacert $R $a $U$2)
  printf "%-38s %-10s -> %s  %s\n" "$1" "$2" "$code" "$(head -c 90 /tmp/body | tr -d '\r\n')"
}
call "No certificate"              /disburse
call "Financier A (Partner CA)"    /disburse financier-a
call "Financier C (Partner CA)"    /disburse financier-c
call "Kiosk 0007 -> disbursement"  /disburse KIOSK-RUH-0007
call "Kiosk 0007 -> kiosk API"     /kiosk    KIOSK-RUH-0007
