#!/bin/bash
# Juro Host Agent — Modul-Ausfuehrung.
#
# Laeuft aus dem entpackten Release heraus, gestartet von bin/juro-agent.
# Module liegen in modules/ und werden in Dateinamen-Reihenfolge ausgefuehrt.
# Jedes Modul ist eigenstaendig: faellt eines aus, laufen die uebrigen weiter,
# damit ein kaputtes Modul nicht die Schluesselverteilung mitreisst.

set -uo pipefail

AGENT_ROOT="${AGENT_ROOT:?AGENT_ROOT fehlt — bin/juro-agent setzt das}"
export AGENT_ROOT

MOD_DIR="${AGENT_ROOT}/modules"
[ -d "$MOD_DIR" ] || { echo "kein modules/ im Paket"; exit 1; }

# Ohne Einschraenkung laufen alle Module. AGENT_MODULES erlaubt eine
# Positivliste ohne Dateiendung, z.B. AGENT_MODULES="10-users".
selected="${AGENT_MODULES:-}"

failed=0
ran=0

for mod in $(find "$MOD_DIR" -maxdepth 1 -name '*.sh' -type f | sort); do
    name=$(basename "$mod" .sh)

    if [ -n "$selected" ]; then
        case " $selected " in
            *" $name "*) ;;
            *) continue ;;
        esac
    fi

    echo "--- ${name}"
    ran=$((ran + 1))
    if bash "$mod"; then
        echo "--- ${name}: ok"
    else
        echo "--- ${name}: FEHLER (exit $?)"
        failed=$((failed + 1))
    fi
done

echo "${ran} Modul(e) gelaufen, ${failed} mit Fehler"
[ "$failed" -eq 0 ]
