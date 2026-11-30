#!/bin/bash
# check_web.sh - comprueba codigo HTTP y time_total de una lista de URLs
# Sale con codigo 1 si alguna URL no devuelve 2xx/3xx.
URLS=("$@")
[ ${#URLS[@]} -eq 0 ] && URLS=(
  "http://web-apache.asir.lan/salud"
  "http://web-nginx.asir.lan/salud"
  "https://web1.asir.lan/"
  "https://intranet.asir.lan/"
  "https://www.asir.lan/salud"
)
fallos=0
for u in "${URLS[@]}"; do
  r=$(curl -s -o /dev/null --max-time 5 --cacert /etc/ssl/asir/ca.crt -w '%{http_code} %{time_total}' "$u")
  code=${r%% *}; t=${r##* }
  if [[ "$code" =~ ^[23] ]]; then estado=OK; else estado=FALLO; fallos=$((fallos+1)); fi
  printf '%s %-34s %s %ss %s\n' "$(date '+%F %T')" "$u" "$code" "$t" "$estado"
done
exit $(( fallos > 0 ? 1 : 0 ))
