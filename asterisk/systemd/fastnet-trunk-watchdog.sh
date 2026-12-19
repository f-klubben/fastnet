#!/bin/sh
# Restarts Asterisk when the viptel trunk stays unregistered even though DNS
# works (res_pjsip caches the resolver list at startup, so a DNS outage at boot
# leaves registration retrying against a dead resolver forever). Run by
# fastnet-trunk-watchdog.timer.
STATE=/run/fastnet-trunk-watchdog.count
LOG=/var/log/fastnet-trunk-watchdog.log
MAX_FAILS=5

getent hosts registrar.viptel.dk >/dev/null 2>&1 || exit 0

reg=$(/usr/sbin/asterisk -rx 'pjsip show registrations' 2>/dev/null | grep 'viptel-trunk/')
case "$reg" in
*" Registered"*)
	if [ -f "$STATE" ]; then
		rm -f "$STATE"
		echo "$(date -Is) trunk registered igen" >> "$LOG"
	fi
	exit 0
	;;
esac

n=$(cat "$STATE" 2>/dev/null || echo 0)
n=$((n + 1))
echo "$n" > "$STATE"
echo "$(date -Is) trunk ikke registreret ($n/$MAX_FAILS): ${reg:-ingen registrering}" >> "$LOG"
if [ "$n" -ge "$MAX_FAILS" ]; then
	echo "$(date -Is) genstarter asterisk" >> "$LOG"
	systemctl restart asterisk
	rm -f "$STATE"
fi
