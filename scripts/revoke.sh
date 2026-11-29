#!/usr/bin/env bash
# revoke.sh <username> [reason: 1=keyCompromise 4=superseded 5=cessation]
docker exec ejbca /opt/keyfactor/bin/ejbca.sh ra revokeendentity --username ${1:?user} -r ${2:-1}
/opt/cert-chaos-to-control/scripts/cert-inventory.sh
