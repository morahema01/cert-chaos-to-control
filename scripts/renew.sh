#!/usr/bin/env bash
# renew.sh: renew any cert expiring within THRESHOLD seconds
DIR=/opt/cert-chaos-to-control/certs
THRESHOLD=${THRESHOLD:-1800}
LOG=/var/log/cert-renew.log
for crt in $DIR/*.pem; do
  case $crt in *fullchain*|*issuing*) continue;; esac
  cn=$(openssl x509 -in "$crt" -noout -subject -nameopt multiline | awk -F'= ' '/commonName/{print $2}')
  if openssl x509 -in "$crt" -noout -checkend $THRESHOLD >/dev/null; then
    echo "$(date -Is) OK     $cn" >> $LOG
  else
    echo "$(date -Is) RENEW  $cn" | tee -a $LOG
    /opt/cert-chaos-to-control/scripts/enroll.sh "$cn" >> $LOG 2>&1
  fi
done
/opt/cert-chaos-to-control/scripts/cert-inventory.sh
