#!/usr/bin/env bash
# lab-healthcheck.sh: end-to-end status of the Cert Chaos -> Control lab (DHDF)
B=/opt/cert-chaos-to-control; C=$B/clients; R=$B/certs/lab-root.pem
OCSP=http://localhost:8080/ejbca/publicweb/status/ocsp
PCA=$B/certs/DHDF-Partner-CA.pem
CRL='http://localhost:8080/ejbca/publicweb/webdist/certdist?cmd=crl&issuer=CN%3DLab%20Issuing%20CA%2CO%3DCertLab%2CC%3DSA'
A=$C/disburse-app; export PGCONNECT_TIMEOUT=5
DB="host=dhdf-coredb.corp.local port=5433 dbname=disbursements user=disburse-app"
P=0; F=0

chk() {
  local d=$1; shift
  if eval "$*" >/dev/null 2>&1; then
    printf "  \e[32mPASS\e[0m  %s\n" "$d"; P=$((P+1))
  else
    printf "  \e[31mFAIL\e[0m  %s\n" "$d"; F=$((F+1))
  fi
}
code()  { curl -s -m 10 -o /dev/null -w '%{http_code}' --cacert "$R" ${2:+--cert $C/$2/$2.pem --key $C/$2/$2.key} "https://partner-gw.corp.local$1"; }
age()   { echo $(( $(date +%s) - $(stat -c %Y "$1") )); }
tlsok() { echo | openssl s_client -connect "$1:443" -servername "$1" 2>/dev/null | openssl x509 -noout -checkend 0; }
ocsp()  { openssl ocsp -issuer "$PCA" -cert "$C/$1/$1.pem" -url "$OCSP" -noverify 2>/dev/null | grep -q ": $2"; }
ncas()  { docker exec ejbca /opt/keyfactor/bin/ejbca.sh ca listcas 2>&1 | grep -c 'CA Name'; }
dbtls() { psql "$DB sslmode=verify-full sslrootcert=$R sslcert=$A/disburse-app.pem sslkey=$A/disburse-app.key" -tAc 'select ssl from pg_stat_ssl where pid=pg_backend_pid()' | grep -q t; }
dbplain() { psql "$DB sslmode=disable" -c 'select 1'; }
promok() { curl -s localhost:9090/api/v1/query --data-urlencode 'query=count(up==0) or vector(0)' | grep -q '"0"\]'; }

echo "== Containers"
for c in ejbca ejbca-db nginx dhdf-coredb blackbox prometheus grafana node-exporter; do
  chk "$c running" "docker inspect -f '{{.State.Running}}' $c | grep -q true"
done

echo "== PKI core"
chk "EJBCA healthcheck = ALLOK"        'curl -sk -m 10 https://localhost:8443/ejbca/publicweb/healthcheck/ejbcahealth | grep -q ALLOK'
chk "6 CAs online"                     '[ "$(ncas)" -ge 6 ]'
chk "OCSP: financier-a = good"         'ocsp financier-a good'
chk "OCSP: financier-c = revoked"      'ocsp financier-c revoked'
chk "CRL published (Lab Issuing CA)"   'curl -s -m 10 "$CRL" | openssl crl -inform DER -noout'

echo "== Automation"
chk "Renewal timer active"             'systemctl is-active -q cert-renew.timer'
chk "Portal cert valid (auto-renewed)" 'tlsok app.corp.local'
chk "Gateway cert valid (auto-renewed)" 'tlsok partner-gw.corp.local'
chk "Inventory refreshed < 10 min ago" '[ "$(age $B/monitoring/textfile/cert_inventory.prom)" -lt 600 ]'

echo "== Zero Trust (mTLS)"
chk "Gateway: no cert -> 400"              '[ "$(code /disburse)" = 400 ]'
chk "Gateway: financier-a -> 200"          '[ "$(code /disburse financier-a)" = 200 ]'
chk "Gateway: revoked financier-c -> 400"  '[ "$(code /disburse financier-c)" = 400 ]'
chk "Gateway: kiosk -> disburse = 403"     '[ "$(code /disburse KIOSK-RUH-0007)" = 403 ]'
chk "Gateway: kiosk -> kiosk API = 200"    '[ "$(code /kiosk KIOSK-RUH-0007)" = 200 ]'
chk "DB: disburse-app over mTLS"           'dbtls'
chk "DB: plain TCP refused"                '! dbplain'

echo "== Monitoring"
chk "Prometheus: all targets up"       'promok'
chk "Grafana healthy"                  'curl -s localhost:3000/api/health | grep -q ok'

echo "== Legacy (Windows) + PQC"
chk "DNS: corp.local resolves via DC"  'getent hosts legacy-app.corp.local'
chk "Legacy IIS portal TLS (SNI)"      'tlsok legacy-app.corp.local'
chk "PQC: ML-DSA cert verifies"        'openssl verify -CAfile $B/pqc/pqc-root.pem $B/pqc/pqc-portal.pem'

echo
echo "Result: $P passed, $F failed"
