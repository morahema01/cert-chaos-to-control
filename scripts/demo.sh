#!/usr/bin/env bash
# demo.sh: scripted walkthrough for screen recording. Press Enter to advance.
#   ./demo.sh prep   -> reset demo state (run once, before recording)
#   ./demo.sh        -> run all 6 scenes
#   ./demo.sh 3      -> run only scene 3
B=/opt/cert-chaos-to-control; S=$B/scripts; C=$B/clients; R=$B/certs/lab-root.pem; D=$B/admin
EJ="docker exec ejbca /opt/keyfactor/bin/ejbca.sh"
A=$C/disburse-app
DB="host=dhdf-coredb.corp.local port=5433 dbname=disbursements user=disburse-app"
export PGCONNECT_TIMEOUT=5
Y='\e[1;33m'; G='\e[1;32m'; CY='\e[1;36m'; N='\e[0m'
LINE='━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━'

pause() { read -rsp $'\n\e[2m  [Enter]\e[0m' _; echo; }
scene() { clear; printf "${CY}${LINE}\n  %s\n${LINE}${N}\n\n" "$1"; }
run()   { printf "${Y}\$ %s${N}\n" "$1"; eval "$1"; echo; }
say()   { printf "${G}▸ %s${N}\n" "$1"; }

if [ "$1" = prep ]; then
  echo "Resetting demo state..."
  $EJ ra delendentity --username financier-c -force >/dev/null 2>&1
  $S/enroll-client.sh financier-c partner "Financier C" >/dev/null 2>&1 && echo "  financier-c re-issued (good)"
  $EJ ra delendentity --username financier-d -force >/dev/null 2>&1
  $S/enroll-client.sh financier-d partner "Financier D" >/dev/null 2>&1 && echo "  financier-d re-issued (1 day)"
  $EJ ca createcrl >/dev/null 2>&1 && echo "  CRLs refreshed"
  $S/cert-inventory.sh && echo "  inventory refreshed"
  echo "Done. Now run: ./demo.sh"
  exit 0
fi

s1() {
  scene "1/6  THE CHAOS: what the spreadsheet says vs. reality"
  say "IT's certificate spreadsheet:"
  run "column -t -s, $B/legacy/cert-inventory.csv"
  pause
  say "Scanning the network..."
  run "$S/discover.sh"
  pause
}

s2() {
  scene "2/6  ZERO TRUST: partner kill-switch (mTLS + OCSP)"
  say "Five financiers call the disbursement API with client certificates:"
  run "$S/mtls-demo.sh"
  pause
  say "Financier C's private key has leaked. Revoke it:"
  run "$S/revoke.sh financier-c 1 2>&1 | grep -o 'New status=50' ; echo '  -> REVOKED'"
  pause
  say "Same calls, seconds later:"
  run "$S/mtls-demo.sh"
  pause
}

s3() {
  scene "3/6  DATABASE: certificate-only login (no passwords)"
  say "Disbursement app with its certificate:"
  run "psql \"\$DB sslmode=verify-full sslrootcert=\$R sslcert=\$A/disburse-app.pem sslkey=\$A/disburse-app.key\" -c 'select current_user, ssl, version from pg_stat_ssl where pid=pg_backend_pid();'"
  say "No certificate:"
  run "psql \"\$DB sslmode=verify-full sslrootcert=\$R\" -c 'select 1' 2>&1 | tail -1"
  say "Unencrypted connection:"
  run "psql \"\$DB sslmode=disable\" -c 'select 1' 2>&1 | tail -1"
  pause
}

s4() {
  scene "4/6  SCALE: 40 e-service certificates, one inventory"
  say "E-service certificates (20 services x prod/uat), issued unattended in 7m39s:"
  run "ls $B/pile | head -6; echo '  ...'; echo \"  total: \$(ls $B/pile | wc -l)\""
  say "Certificates under management, with live OCSP status:"
  run "grep -c '^dhdf_cert_expiry_seconds' $B/monitoring/textfile/cert_inventory.prom"
  say "Revoked:"
  run "grep 'ocsp=\"revoked\"' $B/monitoring/textfile/cert_inventory.prom | grep -o 'cn=\"[^\"]*\"' | sort -u"
  pause
}

s5() {
  scene "5/6  POST-QUANTUM: ML-DSA-65 certificate (NIST FIPS 204)"
  run "openssl x509 -in $B/pqc/pqc-portal.pem -noout -text | grep -E 'Signature Algorithm|Public Key Algorithm' | sort -u"
  run "openssl verify -CAfile $B/pqc/pqc-root.pem $B/pqc/pqc-portal.pem"
  say "Size: RSA-2048 vs ML-DSA-65 certificate (bytes):"
  run "wc -c < $A/disburse-app.pem; wc -c < $B/pqc/pqc-portal.pem"
  [ -s $B/pqc/size-comparison.txt ] && { say "Full comparison:"; run "cat $B/pqc/size-comparison.txt"; }
  pause
}

s6() {
  scene "6/6  HARDENED PKI ADMIN + END-TO-END HEALTH CHECK"
  say "EJBCA admin console, no certificate:"
  run "curl -sk https://localhost:8443/ejbca/adminweb/ | grep -oiE 'authorization denied' | head -1"
  say "EJBCA admin console, SuperAdmin certificate:"
  run "curl -sk --cert $D/superadmin.pem --key $D/superadmin.key https://localhost:8443/ejbca/adminweb/ | grep -oiE 'welcome superadmin' | head -1"
  pause
  run "$S/lab-healthcheck.sh"
  printf "\n${CY}  Certificate Chaos → Certificate Control ✔${N}\n\n"
}

if [ -n "$1" ]; then "s$1"; else s1; s2; s3; s4; s5; s6; fi
