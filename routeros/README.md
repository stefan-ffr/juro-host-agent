# juro-keys — die RouterOS-Fassung

MikroTik-Router laufen nicht mit bash. Der Agent aus `agent.sh` kann dort
also nicht laufen — die Aufgabe bleibt aber dieselbe: Benutzer und SSH-
Schlüssel kommen aus GitHub, gepflegt an einer einzigen Stelle.

`juro-keys.rsc` liest `data/users.list` aus diesem Repo und holt die
Schlüssel von `github.com/<konto>.keys`. Fehlende Benutzer legt es an.

## Einspielen

```sh
./routeros/install.sh admin@192.168.88.1
```

Danach läuft es stündlich per Scheduler. Kontrolle:

```sh
ssh admin@router '/log print where topics~"script"'
ssh admin@router '/user ssh-keys print'
```

## Wurzelzertifikate — zuerst

Ein frisch aufgesetzter MikroTik hat **keinen Zertifikatsspeicher**.
`/tool fetch` lädt dann zwar, prüft aber nichts. Für eine Quelle, die
Vollzugriff auf den Router vergibt, ist das die falsche Voreinstellung:
wer sich zwischen Router und GitHub schiebt, hinterlegt seinen eigenen
Schlüssel.

Das Skript besteht deshalb auf `check-certificate=yes` und bricht ohne
Zertifikate ab:

```
failure: ssl connection error: ssl: no trusted CA certificate found (6)
```

Die Wurzelzertifikate **nicht** auf dem Router selbst herunterladen — das
wäre derselbe ungeprüfte Weg, nur eine Ebene tiefer. Stattdessen von einer
Maschine holen, die TLS ordentlich prüft, und hinüberkopieren:

```sh
# Fünf Wurzeln aus dem Speicher der eigenen Maschine genügen für github.com
openssl s_client -connect github.com:443 -CAfile /etc/ssl/cert.pem </dev/null | grep "Verify return"
# → Verify return code: 0 (ok)

scp -O ca.pem admin@router:ca.pem
ssh admin@router '/certificate import file-name=ca.pem passphrase=""'
```

## Unterschiede zur Linux-Fassung

| | Linux (`agent.sh`) | RouterOS (`juro-keys.rsc`) |
| --- | --- | --- |
| Code | holt sich den eigenen Code vom festgelegten Tag | wird bewusst eingespielt |
| Schlüssel | markierter Block in `authorized_keys` | alle Schlüssel des Benutzers werden ersetzt |
| Rechte | `sudo=yes` → passwortloses sudo | `sudo=yes` → Gruppe `full`, sonst `read` |
| Shell | aus der `users.list` | gibt es nicht |

Der Code wird auf dem Router **absichtlich nicht** automatisch
nachgeladen: ein Gerät, das sich stündlich fremden Code holt und mit
vollen Rechten ausführt, ist ein zu grosses Einfallstor. Geholt wird nur
die Datenliste.

Weil RouterOS keine Bereichsmarkierungen kennt, werden die Schlüssel eines
Benutzers **komplett** ersetzt. Ein Notzugang von Hand gehört deshalb zu
einem *anderen* Benutzer — `admin` bleibt ja bestehen.

## Passwörter

Neu angelegte Benutzer bekommen 40 Zeichen Zufall als Passwort, das
nirgends ausgegeben wird. Angemeldet wird sich mit Schlüssel. RouterOS
verweigert einem Benutzer mit hinterlegten Schlüsseln ohnehin die
Passwort-Anmeldung per SSH, solange
`/ip ssh always-allow-password-login=no` gilt; das Zufallspasswort
schliesst zusätzlich Winbox und die Weboberfläche.

## Wenn GitHub nicht erreichbar ist

Dann passiert nichts. Das Skript bricht ab und lässt den bestehenden Stand
stehen — eine leere Antwort darf niemanden aussperren. Im Protokoll steht
dann `Benutzerliste nicht erreichbar` oder `keine Schluessel für <name>
erhalten - alter Stand bleibt`.
