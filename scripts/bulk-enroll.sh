#!/usr/bin/env bash
# bulk-enroll.sh: issue the DHDF e-services "pile" (20 services x prod/uat = 40 certs)
B=/opt/cert-chaos-to-control; EJ="docker exec -i ejbca /opt/keyfactor/bin/ejbca.sh"
SVCS="eligibility subsidy-calc loan-statement deduction financing-request developer-portal contractor-reg land-loan self-build offplan beneficiary-profile notifications complaints appointments docs-upload e-sign payment-status refinance-sync reports admin-console"
i=0
for env in prod uat; do for s in $SVCS; do
  i=$((i+1)); FQDN=$s.$env.eservices.corp.local; NAME=es-$s-$env; D=$B/pile/$NAME; mkdir -p $D
  [ $((i%2)) -eq 0 ] && CP=TLS-47d || CP=TLS-200d
  P=$(openssl rand -hex 8)
  openssl req -new -newkey rsa:2048 -nodes -keyout $D/$NAME.key -out $D/$NAME.csr \
    -subj "/CN=$FQDN" -addext "subjectAltName=DNS:$FQDN" 2>/dev/null
  $EJ ra addendentity --username $NAME --password $P --dn "CN=$FQDN" --altname "dNSName=$FQDN" \
    --caname Lab-Issuing-CA --type 1 --token USERGENERATED --certprofile $CP --eeprofile TLS-Server-EEP >/dev/null 2>&1
  docker cp $D/$NAME.csr ejbca:/tmp/$NAME.csr >/dev/null 2>&1
  $EJ createcert --username $NAME --password $P -c /tmp/$NAME.csr -f /tmp/$NAME.pem >/dev/null 2>&1
  if docker cp ejbca:/tmp/$NAME.pem $D/$NAME.pem >/dev/null 2>&1; then
    printf "[%02d/40] %-48s %s\n" $i $FQDN $CP
  else printf "[%02d/40] %-48s FAILED\n" $i $FQDN; fi
done; done
