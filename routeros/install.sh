#!/bin/sh
# Spielt juro-keys auf einen MikroTik ein.
#
#   ./routeros/install.sh admin@192.168.88.1
#
# Danach holt der Router stuendlich data/users.list aus diesem Repo und die
# Schluessel von github.com/<konto>.keys — wie die Linux-Hosts, nur in der
# Sprache, die RouterOS spricht.
#
# Voraussetzungen auf dem Router:
#   * SSH-Zugang mit einem Konto der Gruppe "full"
#   * Wurzelzertifikate, sonst schlaegt der Abruf mit
#     "ssl: no trusted CA certificate found" fehl. Siehe README.

set -eu

ZIEL=${1:-}
[ -n "$ZIEL" ] || { echo "Aufruf: $0 <benutzer@router>" >&2; exit 1; }

HIER=$(cd "$(dirname "$0")" && pwd)
QUELLE="${HIER}/juro-keys.rsc"
[ -f "$QUELLE" ] || { echo "Fehlt: ${QUELLE}" >&2; exit 1; }

TMP=$(mktemp -d) || exit 1
trap 'rm -rf "$TMP"' EXIT
PAKET="${TMP}/juro-keys-install.rsc"

# RouterOS liest ueber "/file get ... contents" nur Dateien bis rund 4 KB —
# ein groesseres Skript kaeme als leere Zeichenkette an und wuerde still
# nichts tun. Der Umweg ueber /import kennt diese Grenze nicht: die Datei
# wird Zeile fuer Zeile ausgefuehrt und traegt das Skript als source-Block
# ein.
{
    echo "# Erzeugt von routeros/install.sh — nicht von Hand pflegen."
    echo "/system script remove [/system script find name=juro-keys]"
    echo "/system script add name=juro-keys policy=read,write,policy,test \\"
    echo "    comment=\"Benutzer und SSH-Schluessel aus GitHub - siehe juro-host-agent\" \\"
    echo "    source={"
    cat "$QUELLE"
    echo "}"
} > "$PAKET"

echo "Uebertrage nach ${ZIEL}"
# -O: RouterOS spricht kein SFTP, neuere OpenSSH-Fassungen brauchen den
# alten scp-Weg ausdruecklich.
scp -O "$PAKET" "${ZIEL}:juro-keys-install.rsc"

echo "Trage Skript ein"
ssh "$ZIEL" '/import file-name=juro-keys-install.rsc'

echo "Erster Lauf"
ssh "$ZIEL" '/system script run juro-keys'

# Den Zeitplan nur anlegen, wenn er fehlt — ein zweiter Aufruf soll den
# bestehenden nicht verdoppeln.
echo "Zeitplan sicherstellen"
ssh "$ZIEL" ':if ([:len [/system scheduler find name="juro-keys"]] = 0) do={
    /system scheduler add name=juro-keys interval=1h policy=read,write,policy,test \
        on-event="/system script run juro-keys" \
        comment="Holt Benutzer und SSH-Schluessel stuendlich aus GitHub"
    :put "Zeitplan angelegt"
} else={ :put "Zeitplan bestand bereits" }'

echo
echo "Ergebnis:"
ssh "$ZIEL" '/log print where topics~"script"' | tail -5
