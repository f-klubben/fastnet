#!/bin/sh
# Provisionerer ATA190-modemmet (port 1). Kør på Pi'en: sudo ./provision-ata190.sh [ata-ip]
# TFTP-serveren kører permanent (fastnet-tftp.service) og leverer ata190/ ved hver opstart af modemmet.
set -e

REPO=$(cd "$(dirname "$0")" && pwd)
ATA=${1:-192.168.2.67}
TFTP_IP=192.168.2.1
TFTP_LOG=/var/log/fastnet-tftp.log
LOGIN=498836900e3cb4d343b96f3f1c578f4a
PROFILE=$(basename "$(ls "$REPO"/ata190/ATA*.cnf.xml)")
DIALPLAN=$(sed -n 's:.*<dialTemplate>\(.*\)</dialTemplate>.*:\1:p' "$REPO/ata190/$PROFILE")
JAR=$(mktemp)
trap 'rm -f "$JAR"' EXIT

systemctl is-active --quiet fastnet-tftp || {
	echo "fastnet-tftp kører ikke - start den med: systemctl enable --now fastnet-tftp" >&2
	exit 1
}

# login.cgi sætter en session-cookie; uden den afvises admin-kaldene
login() {
	curl -s -m3 -c "$JAR" -b "$JAR" -o /dev/null \
		-d "submit_button=login&keep_name=1&enc=1&user=admin&pwd=$LOGIN" "http://$ATA/login.cgi"
}

admin() {
	curl -s -m3 -c "$JAR" -b "$JAR" -u admin:admin "$@"
}

registered() {
	# ATAens egen statusside viser tom "Registration State" i CUCM-tilstand, så spørg Asterisk
	asterisk -rx "pjsip show contacts" | grep -q "190/sip"
}

served() {
	tail -n "+$((LINES_BEFORE + 1))" "$TFTP_LOG" 2>/dev/null | grep -q "RRQ $1 ok"
}

if ! ping -c1 -W2 "$ATA" >/dev/null 2>&1; then
	echo "ATA190 svarer ikke på $ATA - er den tændt og tilsluttet?" >&2
	exit 1
fi

LINES_BEFORE=$(wc -l < "$TFTP_LOG" 2>/dev/null || echo 0)

login || true
# Kun en ændret værdi får modemmet til at genstarte og hente profilen; /admin/reboot gør intet
admin -o /dev/null -d "23279=0.0.0.0" "http://$ATA/admin/voice/acisco.spa" || true
admin -o /dev/null -d "23279=$TFTP_IP" "http://$ATA/admin/voice/acisco.spa" || true

# Modemmet skal gå ned, ellers blev genstarten afvist og intet nyt hentes
i=0
while [ "$i" -lt 30 ] && admin -m2 -o /dev/null "http://$ATA/"; do
	i=$((i + 1))
	sleep 1
done
if [ "$i" -ge 30 ]; then
	echo "ATA190 genstartede ikke (login/reboot afvist)" >&2
	exit 1
fi

# Ved opstart henter den profil og dialplan over TFTP
i=0
while [ "$i" -lt 120 ]; do
	if served "$PROFILE" && served "$DIALPLAN"; then
		break
	fi
	i=$((i + 1))
	sleep 1
done
if [ "$i" -ge 120 ]; then
	echo "ATA190 hentede ikke profil + dialplan over TFTP:" >&2
	tail -n "+$((LINES_BEFORE + 1))" "$TFTP_LOG" >&2
	exit 1
fi

i=0
while [ "$i" -lt 60 ]; do
	if registered; then
		echo "ATA190 registreret som 190"
		exit 0
	fi
	i=$((i + 1))
	sleep 3
done

echo "ATA190 registrerede ikke" >&2
exit 1
