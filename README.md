# juro-host-agent

Hält Hosts auf Stand, die von aussen nicht erreichbar sind.

Die PVE-Nodes liegen auf `10.0.11.x` und `10.0.31.x`. Ein GitHub-Runner hat
dorthin keine Route — jeder Versuch, ihnen etwas zu schicken, endet in
`Connection timed out`. Statt einen Weg hinein zu bauen, holen sich die Hosts
ihren Stand selbst.

Dieses Repo ist deshalb **öffentlich**: die Hosts müssen es ohne Anmeldung
lesen können. Es enthält ausschliesslich Ablauflogik und die Liste der
Benutzernamen — keine Schlüssel, keine Adressen, keine Geheimnisse. Die
öffentlichen SSH-Schlüssel kommen von `github.com/<konto>.keys`, also von einer
ohnehin öffentlichen Quelle.

## Wie es läuft

```
Host (hinter NAT)
  │  stündlich per Cron
  ▼
github.com/stefan-ffr/juro-host-agent/archive/refs/tags/v1.0.0.tar.gz
  │  entpacken
  ▼
agent.sh  ──▶  modules/10-users.sh  ──▶  Benutzer + Schlüssel
```

Der Host zieht einen **festgelegten Tag**, nicht `main`. Ein Commit geht damit
nicht von selbst in Betrieb; erst ein Release macht ihn verfügbar, und erst
`AGENT_REF` auf dem Host holt ihn. Das ist der Unterschied zwischen einem
Rollout und einem Versehen.

## Einrichtung

Einmalig als root auf dem Host — zum Kopieren:

```bash
curl -sfL https://raw.githubusercontent.com/stefan-ffr/juro-host-agent/main/install.sh | bash -s -- v1.0.0
```

Danach übernimmt der Cron. Protokolle liegen unter `/var/log/juro-agent/`,
die letzten 30 Läufe werden behalten.

Wer das Skript vor dem Ausführen sehen will — es läuft als root, der Wunsch ist
berechtigt:

```bash
curl -sfL https://raw.githubusercontent.com/stefan-ffr/juro-host-agent/main/install.sh -o install.sh
less install.sh
bash install.sh v1.0.0
```

## MikroTik-Router

RouterOS lässt kein bash zu. Für Router liegt in `routeros/` eine eigene
Fassung, die dieselbe `data/users.list` liest:

```sh
./routeros/install.sh admin@192.168.88.1
```

Einzelheiten und die Unterschiede zur Linux-Fassung stehen in
[`routeros/README.md`](routeros/README.md) — insbesondere, dass ein frischer
MikroTik keine Wurzelzertifikate hat und der Abruf sonst ungeprüft liefe.

## Konfiguration

`/etc/juro-agent.conf` auf dem Host:

```sh
AGENT_REPO=stefan-ffr/juro-host-agent
AGENT_REF=v1.0.0        # welchen Release dieser Host fährt
AGENT_MODULES=          # leer = alle; sonst z.B. "10-users"
```

`install.sh` überschreibt eine bestehende Konfiguration nicht. Ein einzelner
Host kann so bewusst voraus laufen — neuen Tag dort eintragen, beobachten, und
erst dann den Rest nachziehen.

## Benutzer

`data/users.list`, ein Eintrag pro Zeile:

```
name:github-handle:sudo:shell
```

Ein Benutzer, der hier entfernt wird, wird **nicht gelöscht**. Zugänge werden
über GitHub entzogen: Schlüssel dort löschen, beim nächsten Lauf ist er weg.
So kann ein Tippfehler in dieser Datei niemanden aussperren.

In der `authorized_keys` wird nur der Bereich zwischen `# BEGIN
juro-host-agent` und `# END juro-host-agent` verwaltet. Von Hand eingetragene
Schlüssel ausserhalb bleiben unangetastet.

## Module

`modules/NN-name.sh`, ausgeführt in Dateinamen-Reihenfolge. Jedes Modul ist
eigenständig — fällt eines aus, laufen die übrigen weiter, damit ein defektes
Modul nicht die Schlüsselverteilung mitreisst.

Ein neues Modul braucht nichts weiter als eine Datei in `modules/`. `AGENT_ROOT`
zeigt auf das entpackte Paket, `data/` liegt daneben.

## Was schiefgehen kann

| Fall | Verhalten |
|---|---|
| GitHub nicht erreichbar | Host bleibt auf bisherigem Stand, kein Aussperren |
| Antwort ohne brauchbare Schlüssel | bestehende Schlüssel bleiben stehen |
| Abbruch beim Schreiben | `mv` ist atomar — entweder alt oder neu, nie halb |
| Fehlerhafte `sudoers` | wird per `visudo -c` geprüft und nur bei Erfolg übernommen |
| Ein Modul scheitert | die übrigen laufen weiter, Fehler steht im Protokoll |

## Der Preis

Wer dieses Repo beschreiben kann, führt Code als root auf jedem Host aus, der
den entsprechenden Tag zieht. Das ist der bewusste Tausch gegen die
Erreichbarkeit hinter NAT. Zwei Dinge halten ihn im Rahmen: Releases statt
`main`, und ein Repo, das ausser Ablauflogik nichts enthält.

Zwei-Faktor auf dem GitHub-Konto ist damit keine Hygiene mehr, sondern
Voraussetzung.
