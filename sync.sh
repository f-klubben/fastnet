#!/bin/sh
# Symlinker repoets filer ind i Asterisks mapper.
# Kør på Pi'en:  cd ~/fastnet && sudo ./sync.sh
# Idempotent: findes der en almindelig fil i mål-mappen, gemmes den som <navn>.pre-fastnet.
set -eu

REPO=$(cd "$(dirname "$0")" && pwd)

# Asterisk-brugeren skal kunne læse filerne gennem hele stien
p=$REPO
while [ "$p" != "/" ]; do
	chmod o+rx "$p" 2>/dev/null || true
	p=$(dirname "$p")
done

link_dir() {
	src=$REPO/$1 dst=$2 mode=$3
	[ -d "$dst" ] || install -d -o asterisk -g asterisk -m 755 "$dst"
	for f in "$src"/*; do
		[ -f "$f" ] || continue
		chmod "$mode" "$f"
		t=$dst/$(basename "$f")
		if [ -e "$t" ] && [ ! -L "$t" ]; then
			b=$t.pre-fastnet
			[ -e "$b" ] || { cp -a "$t" "$b"; echo "gemt: $b"; }
			rm -f "$t"
		fi
		ln -sfn "$f" "$t"
		echo "$t -> $f"
	done
}

# Prompt-mapper linkes som hele mapper: /var/lib/asterisk/sounds/custom/<prompt>/ -> repo
link_tree() {
	src=$REPO/$1 dst=$2
	[ -d "$dst" ] || install -d -o asterisk -g asterisk -m 755 "$dst"
	for d in "$src"/*/; do
		d=${d%/}
		[ -d "$d" ] || continue
		chmod 755 "$d"
		find "$d" -type f -exec chmod 644 {} +
		t=$dst/$(basename "$d")
		if [ -e "$t" ] && [ ! -L "$t" ]; then
			b=$t.pre-fastnet
			if [ -e "$b" ]; then
				echo "springer over (findes): $t"
				continue
			fi
			mv "$t" "$b"
			echo "gemt: $b"
		fi
		ln -sfn "$d" "$t"
		echo "$t -> $d"
	done
}

# repo-mappe               mål-mappe                            fil-tilstand
link_dir asterisk/etc      /etc/asterisk                        644
link_dir asterisk/agi-bin  /usr/share/asterisk/agi-bin          755
link_tree asterisk/sounds/custom /var/lib/asterisk/sounds/custom

# Trunk-kontoen skal ikke kunne læses af alle
if [ -f "$REPO/asterisk/etc/viptel.conf" ]; then
	chmod 640 "$REPO/asterisk/etc/viptel.conf"
	chgrp asterisk "$REPO/asterisk/etc/viptel.conf"
fi

install -m 755 "$REPO/asterisk/systemd/fastnet-trunk-watchdog.sh" /usr/local/sbin/fastnet-trunk-watchdog.sh
install -m 644 "$REPO/asterisk/systemd/fastnet-trunk-watchdog.service" \
	"$REPO/asterisk/systemd/fastnet-trunk-watchdog.timer" /etc/systemd/system/
install -d /etc/systemd/system/asterisk.service.d
install -m 644 "$REPO/asterisk/systemd/asterisk-dns-wait.conf" /etc/systemd/system/asterisk.service.d/dns-wait.conf
if command -v systemctl >/dev/null 2>&1; then
	systemctl daemon-reload
	systemctl enable --now fastnet-trunk-watchdog.timer
fi

echo "Færdig. Se ./reload-dialplan.sh for genindlæsning."
