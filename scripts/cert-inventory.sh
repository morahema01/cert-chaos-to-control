#!/usr/bin/env bash
# cert-inventory.sh: inventory every EJBCA-issued cert + OCSP status -> Prometheus textfile
B=/opt/cert-chaos-to-control
OUT=$B/monitoring/textfile/cert_inventory.prom; TMP=$OUT.$$.tmp
OCSP=http://localhost:8080/ejbca/publicweb/status/ocsp
NOW=$(date +%s)
printf "# TYPE dhdf_cert_expiry_seconds gauge\n# TYPE dhdf_cert_revoked gauge\n" > $TMP
for f in $B/certs/*.pem $B/clients/*/*.pem $B/pile/*/*.pem; do
  case $f in *fullchain*|*issuing*|*-CA.pem|*lab-root*|*client-trust*) continue;; esac
  cn=$(openssl x509 -in $f -noout -subject -nameopt multiline | awk -F'= ' '/commonName/{print $2;exit}')
  ca=$(openssl x509 -in $f -noout -issuer  -nameopt multiline | awk -F'= ' '/commonName/{print $2;exit}')
  end=$(date -d "$(openssl x509 -in $f -noout -enddate | cut -d= -f2)" +%s)
  case "$ca" in
    "DHDF Partner CA") type=partner; iss=$B/certs/DHDF-Partner-CA.pem ;;
    "DHDF Device CA")  type=device;  iss=$B/certs/DHDF-Device-CA.pem ;;
    *) iss=$B/certs/issuing.pem
       openssl x509 -in $f -noout -ext extendedKeyUsage | grep -q Server && type=server || type=service ;;
  esac
  case $f in */pile/*) type=eservice ;; esac
  st=$(openssl ocsp -issuer $iss -cert $f -url $OCSP -noverify 2>/dev/null | awk -F': ' -v f="$f" '$1==f{print $2}')
  rev=0; [ "$st" = revoked ] && rev=1
  L="cn=\"$cn\",type=\"$type\",ca=\"$ca\",ocsp=\"${st:-unknown}\""
  echo "dhdf_cert_expiry_seconds{$L} $((end-NOW))" >> $TMP
  echo "dhdf_cert_revoked{$L} $rev" >> $TMP
done
chmod 644 $TMP; mv $TMP $OUT
