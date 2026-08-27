#!/bin/bash
# Einmalige Einrichtung des Juro Host Agent.
#
#   ./install.sh v1.0.0
#
# Danach laeuft der Agent stuendlich per Cron und haelt den Host auf dem Stand
# des angegebenen Releases. Ein Versionswechsel ist ein bewusster Schritt:
# entweder erneut mit neuem Tag aufrufen, oder AGENT_REF in
# /etc/juro-agent.conf aendern.
#
# Absichtlich ohne Abhaengigkeiten ausser bash, curl und tar — das hier laeuft
# auf einem Host, auf dem sonst noch nichts eingerichtet ist.

set -uo pipefail

REPO=${JURO_AGENT_REPO:-stefan-ffr/juro-host-agent}
REF=${1:-}
CONF=/etc/juro-agent.conf
BIN=/usr/local/bin/juro-agent

if [ -z "$REF" ]; then
    echo "Aufruf: $0 <version-tag>    z.B. $0 v1.0.0" >&2
    exit 1
fi

if [ "$(id -u)" -ne 0 ]; then
    echo "Muss als root laufen." >&2
    exit 1
fi

for cmd in curl tar; do
    command -v "$cmd" >/dev/null || { echo "${cmd} fehlt — bitte installieren." >&2; exit 1; }
done

WORK=$(mktemp -d /tmp/juro-agent-install.XXXXXX) || exit 1
trap 'rm -rf "$WORK"' EXIT

URL="https://github.com/${REPO}/archive/refs/tags/${REF}.tar.gz"
echo "Hole ${URL}"
curl -sfL --max-time 60 "$URL" -o "${WORK}/pkg.tar.gz" || {
    echo "Konnte das Release nicht laden. Existiert der Tag ${REF}?" >&2
    exit 1
}
tar -xzf "${WORK}/pkg.tar.gz" -C "$WORK" || { echo "Archiv beschaedigt." >&2; exit 1; }

ROOT=$(find "$WORK" -maxdepth 1 -type d -name 'juro-host-agent-*' | head -1)
[ -n "$ROOT" ] || { echo "Unerwarteter Archivaufbau." >&2; exit 1; }

install -m 755 "${ROOT}/bin/juro-agent" "$BIN"
echo "Installiert: ${BIN}"

# Eine bestehende Konfiguration nicht ueberschreiben — sie kann eine bewusst
# abweichende Version oder Modulauswahl enthalten (z.B. ein Canary-Host).
if [ -e "$CONF" ]; then
    echo "${CONF} existiert bereits — bleibt unveraendert."
    echo "  Fuer einen Versionswechsel dort AGENT_REF anpassen."
else
    cat > "$CONF" <<CONFEOF
# Konfiguration des Juro Host Agent.
#
# AGENT_REF      Release-Tag, den dieser Host faehrt. Einzelne Hosts koennen
#                bewusst vorauslaufen (Canary), bevor der Rest nachzieht.
# AGENT_MODULES  Leer = alle Module. Sonst Positivliste ohne Endung,
#                z.B. AGENT_MODULES="10-users"
AGENT_REPO=${REPO}
AGENT_REF=${REF}
AGENT_MODULES=
CONFEOF
    chmod 644 "$CONF"
    echo "Angelegt: ${CONF} (AGENT_REF=${REF})"
fi

# Stuendlich, aber nicht zur vollen Stunde: laufen alle Hosts gleichzeitig los,
# treffen sie GitHub im selben Moment und ein Fehler trifft alle zugleich.
# Der Versatz leitet sich vom Hostnamen ab und ist damit stabil.
MINUTE=$(( $(hostname | cksum | cut -d' ' -f1) % 60 ))
CRON="/etc/cron.d/juro-agent"
cat > "$CRON" <<CRONEOF
# Juro Host Agent — stuendlich, Versatz aus dem Hostnamen abgeleitet.
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
${MINUTE} * * * * root ${BIN}
CRONEOF
chmod 644 "$CRON"
echo "Eingeplant: ${CRON} (Minute ${MINUTE})"

echo
echo "Erster Lauf:"
"$BIN"
echo
echo "Fertig. Protokolle unter /var/log/juro-agent/"
