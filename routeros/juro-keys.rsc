# juro-keys - RouterOS-Fassung des juro-host-agent.
#
# Gleiche Quelle wie auf den Linux-Hosts: data/users.list aus dem Repo
# bestimmt, welche Benutzer es gibt, github.com/<konto>.keys liefert die
# Schluessel. Damit wird ein Zugang an einer einzigen Stelle gepflegt und
# gilt fuer Linux-Hosts und Router gleichermassen.
#
# Bewusst anders als die Linux-Fassung:
#
#   * Der Agent dort laedt bei jedem Lauf seinen eigenen Programmcode vom
#     festgelegten Tag. Hier wird nur die DATENDATEI geholt, nicht der
#     Code. Ein Router, der sich stuendlich fremden Code holt und als
#     "full" ausfuehrt, ist ein zu grosses Einfallstor. Eine neue Fassung
#     dieses Skripts wird bewusst eingespielt.
#   * RouterOS kennt keine authorized_keys mit Bereichsmarkierungen. Die
#     Schluessel eines Benutzers werden komplett ersetzt. Wer einen
#     Notzugang von Hand will, legt ihn bei einem ANDEREN Benutzer ab.
#   * sudo und Login-Shell aus der users.list gibt es hier nicht. "sudo=yes"
#     wird zur RouterOS-Gruppe "full", alles andere zu "read".

:local repo "stefan-ffr/juro-host-agent"
:local ref "v1.0.0"
:local liste "juro-users.txt"

:local basis ("https://raw.githubusercontent.com/" . $repo . "/" . $ref . "/data/users.list")

# --- Benutzerliste holen ---------------------------------------------
# check-certificate=yes ist der Kern der Sache: ohne Pruefung koennte
# jeder, der sich zwischen Router und GitHub schiebt, eigene Schluessel
# unterschieben - und haette Vollzugriff auf den Router. Dafuer muessen
# die Wurzelzertifikate importiert sein (/certificate print).
:do {
    /tool fetch url=$basis dst-path=$liste check-certificate=yes
} on-error={
    :log warning "juro-keys: Benutzerliste nicht erreichbar - nichts geaendert"
    :error "Abbruch"
}

:local rohliste ""
:do { :set rohliste [/file get [/file find name=$liste] contents] } on-error={
    :log warning "juro-keys: Benutzerliste nicht lesbar - nichts geaendert"
    :error "Abbruch"
}
:if ([:len $rohliste] < 10) do={
    :log warning "juro-keys: Benutzerliste leer - nichts geaendert"
    :error "Abbruch"
}

# --- Hilfsgroessen ----------------------------------------------------
:local gesamt 0
:local fehler 0

# --- Zeile fuer Zeile durch die Benutzerliste -------------------------
:local rest $rohliste
:while ([:len $rest] > 0) do={
    :local p [:find $rest "\n"]
    :local zeile ""
    :if ([:typeof $p] = "nil") do={
        :set zeile $rest
        :set rest ""
    } else={
        :set zeile [:pick $rest 0 $p]
        :set rest [:pick $rest ($p + 1) [:len $rest]]
    }

    # Kommentare und Leerzeilen ueberspringen
    :if (([:len $zeile] > 3) and ([:pick $zeile 0 1] != "#")) do={

        # Format: name:github-handle:sudo:shell
        :local f1 [:find $zeile ":"]
        :if ([:typeof $f1] != "nil") do={
            :local benutzer [:pick $zeile 0 $f1]
            :local rest2 [:pick $zeile ($f1 + 1) [:len $zeile]]
            :local f2 [:find $rest2 ":"]
            :local konto $rest2
            :local sudo "no"
            :if ([:typeof $f2] != "nil") do={
                :set konto [:pick $rest2 0 $f2]
                :local rest3 [:pick $rest2 ($f2 + 1) [:len $rest2]]
                :local f3 [:find $rest3 ":"]
                :if ([:typeof $f3] != "nil") do={
                    :set sudo [:pick $rest3 0 $f3]
                } else={
                    :set sudo $rest3
                }
            }

            :local gruppe "read"
            :if ($sudo = "yes") do={ :set gruppe "full" }

            # --- Benutzer anlegen, falls er fehlt ---------------------
            # Passwort lang und zufaellig, wird nirgends ausgegeben:
            # angemeldet wird sich mit Schluessel. RouterOS verweigert
            # einem Benutzer mit hinterlegten Schluesseln ohnehin die
            # Passwort-Anmeldung per SSH; das Zufallspasswort schliesst
            # zusaetzlich Winbox und die Weboberflaeche.
            :if ([:len [/user find name=$benutzer]] = 0) do={
                :local pw ""
                :local zeichen "abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789"
                :for i from=1 to=40 do={
                    :set pw ($pw . [:pick $zeichen [:rndnum from=0 to=([:len $zeichen] - 1)]])
                }
                :do {
                    /user add name=$benutzer group=$gruppe password=$pw \
                        comment="juro-keys: Schluessel kommen aus GitHub"
                    :log info ("juro-keys: Benutzer " . $benutzer . " angelegt (" . $gruppe . ")")
                } on-error={
                    :log warning ("juro-keys: Benutzer " . $benutzer . " konnte nicht angelegt werden")
                }
            }

            # Ohne GitHub-Konto werden keine Schluessel verwaltet -
            # gleiche Regel wie in der Linux-Fassung.
            :if ([:len $konto] > 0) do={
                :local kdatei ("juro-keys-" . $benutzer . ".txt")
                :local geholt true
                :do {
                    /tool fetch url=("https://github.com/" . $konto . ".keys") \
                        dst-path=$kdatei check-certificate=yes
                } on-error={ :set geholt false }

                :local inhalt ""
                :if ($geholt) do={
                    :do { :set inhalt [/file get [/file find name=$kdatei] contents] } on-error={ :set inhalt "" }
                }

                # Nie mit leerem Ergebnis weitermachen: GitHub gestoert oder
                # Konto umbenannt wuerde sonst alle Schluessel loeschen und
                # den Zugang entziehen. Lieber den alten Stand behalten.
                :if ([:len $inhalt] < 50) do={
                    :log warning ("juro-keys: keine Schluessel fuer " . $benutzer . " erhalten - alter Stand bleibt")
                    :set fehler ($fehler + 1)
                } else={
                    # In Einzeldateien zerlegen: RouterOS importiert je
                    # Aufruf genau eine Datei.
                    :local krest $inhalt
                    :local n 0
                    :while ([:len $krest] > 0) do={
                        :local kp [:find $krest "\n"]
                        :local kzeile ""
                        :if ([:typeof $kp] = "nil") do={
                            :set kzeile $krest
                            :set krest ""
                        } else={
                            :set kzeile [:pick $krest 0 $kp]
                            :set krest [:pick $krest ($kp + 1) [:len $krest]]
                        }
                        :if ([:len $kzeile] > 20) do={
                            :local kf ("juro-k-" . $n . ".pub")
                            :do { /file remove [/file find name=$kf] } on-error={}
                            /file add name=$kf contents=$kzeile
                            :set n ($n + 1)
                        }
                    }

                    :if ($n > 0) do={
                        :do { /user ssh-keys remove [/user ssh-keys find user=$benutzer] } on-error={}
                        :local ok 0
                        :for i from=0 to=($n - 1) do={
                            :do {
                                /user ssh-keys import public-key-file=("juro-k-" . $i . ".pub") user=$benutzer
                                :set ok ($ok + 1)
                            } on-error={
                                :log warning ("juro-keys: Schluessel " . $i . " fuer " . $benutzer . " abgelehnt")
                            }
                        }
                        :for i from=0 to=($n - 1) do={
                            :do { /file remove [/file find name=("juro-k-" . $i . ".pub")] } on-error={}
                        }
                        :log info ("juro-keys: " . $ok . " von " . $n . " Schluesseln fuer " . $benutzer)
                        :set gesamt ($gesamt + $ok)
                    }
                }
                :do { /file remove [/file find name=$kdatei] } on-error={}
            }
        }
    }
}

:do { /file remove [/file find name=$liste] } on-error={}
:log info ("juro-keys: Lauf beendet - " . $gesamt . " Schluessel eingetragen, " . $fehler . " Benutzer uebersprungen")
