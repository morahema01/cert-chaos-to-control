#!/usr/bin/env bash
# discover.sh [subnet] : find TLS endpoints and every certificate behind them, flag risks
#   Pass 1: nmap sweep of the subnet, plain TLS handshake per open port (the default certificate)
#   Pass 2: SNI pass, one handshake per DNS name pointing at that IP, to reveal virtual hosts
#           that share an IP:port (reverse proxies, load balancers, IIS SNI bindings)
SUBNET=${1:-192.168.100.0/24}
PORTS=443,636,8443,9443,9444
BASE=/opt/cert-chaos-to-control
OUT=$BASE/results/discovery-$(date +%F-%H%M).csv
INV=$BASE/legacy/cert-inventory.csv
NAMES=$BASE/legacy/dns-names.txt
NOW=$(date +%s)
echo "endpoint,subject_cn,issuer_cn,days_left,key_bits,sig_alg,managed_by,findings" > $OUT

grab() { echo | timeout 5 openssl s_client -connect $1 ${2:+-servername $2} 2>/dev/null | openssl x509 2>/dev/null; }
fp()   { echo "$1" | openssl x509 -noout -fingerprint -sha256 2>/dev/null; }

report() {  # report <endpoint> <pem>
  local ep=$1 pem=$2 txt cn icn end days bits sig mgr f min
  txt=$(echo "$pem" | openssl x509 -noout -text)
  cn=$(echo "$pem"  | openssl x509 -noout -subject -nameopt multiline | awk -F'= ' '/commonName/{print $2;exit}')
  icn=$(echo "$pem" | openssl x509 -noout -issuer  -nameopt multiline | awk -F'= ' '/commonName/{print $2;exit}')
  end=$(date -d "$(echo "$pem" | openssl x509 -noout -enddate | cut -d= -f2)" +%s)
  days=$(( (end - NOW) / 86400 ))
  bits=$(echo "$txt" | grep -oP 'Public-Key: \(\K[0-9]+')
  sig=$(echo "$txt" | grep -m1 'Signature Algorithm' | awk '{print $3}')
  if grep -qi "^$cn," $INV; then mgr=Spreadsheet
  elif [ "$icn" = "Lab Issuing CA" ]; then mgr=EJBCA
  else mgr=NONE; fi
  f=""
  if [ $end -lt $NOW ]; then f="$f EXPIRED"
  elif [ $days -lt 30 ] && [ "$mgr" != EJBCA ]; then f="$f EXPIRING"; fi
  min=2048; echo "$txt" | grep -q id-ecPublicKey && min=256
  [ "${bits:-0}" -lt $min ] && f="$f WEAK_KEY"
  echo "$sig" | grep -qi sha1 && f="$f WEAK_SIG"
  [ "$cn" = "$icn" ] && f="$f SELF_SIGNED"
  [ "$mgr" = NONE ] && f="$f UNTRACKED"
  echo "$ep,$cn,$icn,$days,$bits,$sig,$mgr,${f:- OK}" >> $OUT
}

nmap -sT -n -Pn -p $PORTS --open -oG - $SUBNET |
awk '/Ports:/{for(i=5;i<=NF;i++){split($i,a,"/"); if(a[2]=="open") print $2, a[1]}}' |
while read ip port; do
  ep="$ip:$port"; seen=""; found=0
  pem=$(grab $ep)
  if [ -n "$pem" ]; then report "$ep" "$pem"; seen="$(fp "$pem")"; found=1; fi
  for n in $(cat $NAMES); do
    [ "$(getent hosts $n | awk '{print $1}')" = "$ip" ] || continue
    p2=$(grab $ep $n); [ -z "$p2" ] && continue
    f2=$(fp "$p2"); case "$seen" in *"$f2"*) continue;; esac
    report "$n:$port(SNI)" "$p2"; seen="$seen $f2"; found=1
  done
  [ $found -eq 0 ] && echo "$ep,?,?,?,?,?,?,TLS_FAILED" >> $OUT
done

echo; column -t -s, $OUT; echo; echo "Saved: $OUT"
echo "Spreadsheet listed: $(($(wc -l < $INV)-1))  |  Discovery found: $(($(wc -l < $OUT)-1))"
