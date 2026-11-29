#!/usr/bin/env bash
# enroll-client.sh <name> <partner|kiosk> [org]  : issue an mTLS client cert
set -euo pipefail
case ${1%%.*} in ejbca|superadmin|tlsadmin|cli) echo "Refusing reserved EJBCA username: ${1%%.*}"; exit 1;; esac
NAME=${1:?usage: enroll-client.sh <name> <partner|kiosk> [org]}; TYPE=${2:?type}; ORG=${3:-DHDF}
case $TYPE in
  partner) EEP=Partner-EEP; CP=Partner-Client; CA=DHDF-Partner-CA ;;
  kiosk)   EEP=Kiosk-EEP;   CP=Device-Kiosk;   CA=DHDF-Device-CA ;;
  service) EEP=Service-EEP; CP=DB-Client; CA=Lab-Issuing-CA ;;
  *) echo "type must be partner or kiosk"; exit 1 ;;
esac
CP=${4:-$CP}
DIR=/opt/cert-chaos-to-control/clients/$NAME; mkdir -p $DIR
EJ="docker exec -i ejbca /opt/keyfactor/bin/ejbca.sh"
PASS=$(openssl rand -hex 12); DN="CN=$NAME,O=$ORG,C=SA"

openssl req -new -newkey rsa:2048 -nodes -keyout $DIR/$NAME.key -out $DIR/$NAME.csr \
  -subj "/CN=$NAME/O=$ORG/C=SA" 2>/dev/null; chmod 600 $DIR/$NAME.key

OUT=$($EJ ra addendentity --username $NAME --password $PASS --dn "$DN" --caname $CA \
  --type 1 --token USERGENERATED --certprofile $CP --eeprofile $EEP 2>&1) || true
if echo "$OUT" | grep -qi "already exists"; then
  $EJ ra setendentitystatus --username $NAME -S 10 >/dev/null
  $EJ ra setclearpwd --username $NAME --password $PASS >/dev/null
elif ! echo "$OUT" | grep -qi "added"; then echo "$OUT"; exit 1; fi

docker cp $DIR/$NAME.csr ejbca:/tmp/$NAME.csr
$EJ createcert --username $NAME --password $PASS -c /tmp/$NAME.csr -f /tmp/$NAME.pem >/dev/null
docker cp ejbca:/tmp/$NAME.pem $DIR/$NAME.pem
openssl x509 -in $DIR/$NAME.pem -noout -subject -issuer -enddate
