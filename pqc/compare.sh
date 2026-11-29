#!/usr/bin/env bash
printf "%-12s %-10s %-10s %-10s\n" ALGORITHM PUBKEY_B SIG_B CERT_B
for a in RSA:2048 EC:P-256 ML-DSA-44 ML-DSA-65 ML-DSA-87; do
  case $a in RSA:*) o="-algorithm RSA -pkeyopt rsa_keygen_bits:2048";; EC:*) o="-algorithm EC -pkeyopt ec_paramgen_curve:P-256";; *) o="-algorithm $a";; esac
  openssl genpkey $o -out k.pem 2>/dev/null
  openssl req -new -x509 -key k.pem -subj "/CN=$a" -days 1 -outform DER -out c.der 2>/dev/null
  pub=$(openssl pkey -in k.pem -pubout -outform DER | wc -c)
  echo data > m; openssl pkeyutl -sign -inkey k.pem -in m -out s 2>/dev/null || openssl dgst -sha256 -sign k.pem -out s m
  printf "%-12s %-10s %-10s %-10s\n" ${a%%:*}${a#*:} $pub $(wc -c < s) $(wc -c < c.der)
done; rm -f k.pem c.der m s
