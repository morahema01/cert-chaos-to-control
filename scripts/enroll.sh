#!/usr/bin/env bash
# enroll.sh <fqdn> : issue a TLS cert from Lab-Issuing-CA and deploy it to nginx
set -euo pipefail
case ${1%%.*} in ejbca|superadmin|tlsadmin|cli) echo "Refusing reserved EJBCA username: ${1%%.*}"; exit 1;; esac
FQDN=${1:?usage: enroll.sh <fqdn>}
NAME=${FQDN%%.*}
DIR=/opt/cert-chaos-to-control/certs
EJ="docker exec -i ejbca /opt/keyfactor/bin/ejbca.sh"
PASS=$(openssl rand -hex 12)

echo "[1/5] Key + CSR (private key never leaves this host)"
openssl req -new -newkey rsa:2048 -nodes -keyout $DIR/$NAME.key -out $DIR/$NAME.csr \
  -subj "/CN=$FQDN" -addext "subjectAltName=DNS:$FQDN" 2>/dev/null
chmod 600 $DIR/$NAME.key

echo "[2/5] Register end entity (or reset it for renewal)"
OUT=$($EJ ra addendentity --username $NAME --password $PASS --dn "CN=$FQDN" \
  --altname "dNSName=$FQDN" --caname Lab-Issuing-CA --type 1 --token USERGENERATED \
  --certprofile TLS-Short --eeprofile TLS-Server-EEP 2>&1) || true
if echo "$OUT" | grep -qi "already exists"; then
  $EJ ra setendentitystatus --username $NAME -S 10 >/dev/null
  $EJ ra setclearpwd --username $NAME --password $PASS >/dev/null
elif ! echo "$OUT" | grep -qi "added"; then
  echo "$OUT"; exit 1
fi

echo "[3/5] Submit CSR to EJBCA"
docker cp $DIR/$NAME.csr ejbca:/tmp/$NAME.csr
$EJ createcert --username $NAME --password $PASS -c /tmp/$NAME.csr -f /tmp/$NAME.pem >/dev/null
docker cp ejbca:/tmp/$NAME.pem $DIR/$NAME.pem

echo "[4/5] Build full chain"
$EJ ca getcacert --caname Lab-Issuing-CA -f /tmp/issuing.pem >/dev/null
docker cp ejbca:/tmp/issuing.pem $DIR/issuing.pem
cat $DIR/$NAME.pem $DIR/issuing.pem > $DIR/$NAME.fullchain.pem

echo "[5/5] Reload nginx (if running)"
docker exec nginx nginx -s reload 2>/dev/null || echo "  nginx not running yet"
if [ "$NAME" = dhdf-coredb ]; then D=/opt/cert-chaos-to-control/db-certs; cp $DIR/$NAME.fullchain.pem $D/server.pem; cp $DIR/$NAME.key $D/server.key; chown 999:999 $D/*; chmod 600 $D/server.key; docker exec dhdf-coredb psql -U postgres -tc "select pg_reload_conf()" >/dev/null 2>/dev/null || true; fi

openssl x509 -in $DIR/$NAME.pem -noout -subject -issuer -enddate
