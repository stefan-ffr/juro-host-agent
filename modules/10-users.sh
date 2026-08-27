#!/bin/bash
# Legt die Benutzer aus data/users.list an und haelt ihre SSH-Schluessel aktuell.
#
# Bewusst ohne Fremdabhaengigkeiten: das laeuft auf einem frisch aufgesetzten
# Host, auf dem ausser bash, curl und den Coreutils nichts vorausgesetzt werden
# darf. Deshalb ein zeilenbasiertes Format statt YAML.
#
# In der authorized_keys wird nur der markierte Bereich verwaltet. Von Hand
# eingetragene Schluessel ausserhalb bleiben stehen — dieselbe Regel wie im
# ssh-deploy-Repo, damit sich beide Werkzeuge nicht gegenseitig ueberschreiben.

set -uo pipefail

AGENT_ROOT="${AGENT_ROOT:?AGENT_ROOT fehlt}"
USER_LIST="${AGENT_ROOT}/data/users.list"
MARKER="juro-host-agent"

[ -r "$USER_LIST" ] || { echo "keine Benutzerliste unter ${USER_LIST}"; exit 1; }

# Login-Shell je nach System — nicht ueberall gibt es bash.
default_shell() {
    [ -x /bin/bash ] && { echo /bin/bash; return; }
    echo /bin/sh
}

# Schreibt die von GitHub geholten Schluessel in den markierten Bereich.
# Schreibt nur, wenn die Antwort auch wirklich nach Schluesseln aussieht —
# sonst bliebe bei einer Stoerung ein leerer Bereich zurueck und der Zugang
# waere weg.
sync_keys() {
    local user=$1 handle=$2 home ssh_dir file tmp keys valid

    home=$(getent passwd "$user" | cut -d: -f6)
    [ -n "$home" ] && [ -d "$home" ] || { echo "  ${user}: kein Home — uebersprungen"; return 1; }

    if ! keys=$(curl -sf --max-time 15 "https://github.com/${handle}.keys"); then
        echo "  ${user}: GitHub nicht erreichbar — bestehende Schluessel bleiben"
        return 0
    fi

    valid=$(printf '%s\n' "$keys" | grep -cE '^(ssh-(rsa|ed25519|dss)|ecdsa-sha2-|sk-)')
    if [ "$valid" -lt 1 ]; then
        echo "  ${user}: GitHub lieferte keinen brauchbaren Schluessel — bestehende bleiben"
        return 0
    fi

    ssh_dir="${home}/.ssh"
    file="${ssh_dir}/authorized_keys"
    mkdir -p "$ssh_dir"
    [ -e "$file" ] || : > "$file"

    tmp=$(mktemp "${ssh_dir}/.authorized_keys.XXXXXX")
    # Alles ausserhalb des markierten Bereichs unveraendert uebernehmen.
    awk -v m="$MARKER" '
        $0 == "# BEGIN " m { skip = 1; next }
        $0 == "# END " m   { skip = 0; next }
        !skip
    ' "$file" > "$tmp"

    {
        echo "# BEGIN ${MARKER}"
        printf '%s\n' "$keys" | grep -E '^(ssh-|ecdsa-sha2-|sk-)' | sed "s|\$| ${MARKER}|"
        echo "# END ${MARKER}"
    } >> "$tmp"

    chmod 600 "$tmp"
    # Atomar ersetzen, damit ein Abbruch keine halbe Datei hinterlaesst.
    mv -f "$tmp" "$file"
    chmod 700 "$ssh_dir"
    chown -R "${user}:${user}" "$ssh_dir" 2>/dev/null || chown -R "$user" "$ssh_dir"

    echo "  ${user}: ${valid} Schluessel von ${handle}"
}

rc=0
while IFS=: read -r name handle sudo_flag shell; do
    case "${name:-}" in ''|\#*) continue ;; esac

    shell=${shell:-$(default_shell)}
    [ -x "$shell" ] || shell=$(default_shell)

    if id -u "$name" >/dev/null 2>&1; then
        current=$(getent passwd "$name" | cut -d: -f7)
        [ "$current" = "$shell" ] || { usermod -s "$shell" "$name" && echo "  ${name}: Shell -> ${shell}"; }
    else
        useradd -m -s "$shell" -c "Verwaltet von ${MARKER}" "$name" && echo "  ${name}: angelegt"
    fi

    if [ "${sudo_flag:-no}" = "yes" ]; then
        f="/etc/sudoers.d/90-${name}"
        printf '%s ALL=(ALL) NOPASSWD:ALL\n' "$name" > "${f}.tmp"
        chmod 440 "${f}.tmp"
        # Eine fehlerhafte sudoers-Datei legt saemtliche sudo-Nutzung lahm,
        # deshalb erst pruefen und dann erst an ihren Platz schieben.
        if visudo -cf "${f}.tmp" >/dev/null 2>&1; then
            mv -f "${f}.tmp" "$f"
        else
            rm -f "${f}.tmp"
            echo "  ${name}: sudoers-Eintrag ungueltig — nicht uebernommen"
            rc=1
        fi
    fi

    [ -n "${handle:-}" ] && { sync_keys "$name" "$handle" || rc=1; }
done < "$USER_LIST"

exit $rc
