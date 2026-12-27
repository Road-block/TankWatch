# TankWatch

Zeigt alle Tanks deiner Gruppe als schlanke Leiste: Label (MT1, MT2 …), Name in
Klassenfarbe, Lebensbalken mit Zahlen, Ressourcenbalken, Raid-Marker, Status
(TOT / GEIST / OFFLINE), darunter Debuffs und Buffs. Links daneben große
Verteidigungs-Cooldowns, rechts das Ziel des Tanks.

Für **World of Warcraft: Forever** (Interface 16001).

## Installation

1. Den Ordner `TankWatch` nach
   `World of Warcraft\_forever_\Interface\AddOns\` kopieren.
   Der Pfad muss am Ende so aussehen:
   `...\_forever_\Interface\AddOns\TankWatch\TankWatch.toc`
2. Spiel starten (oder `/reload`), in der Addon-Liste **TankWatch** aktivieren.
3. Ingame prüfen: `/dump select(4, GetBuildInfo())`. Steht dort nicht `16001`,
   die Zahl in `TankWatch.toc` in der Zeile `## Interface:` anpassen.

## Bedienung

**Einstellungen öffnen:** `/tw` eingeben oder am Menübalken auf `Menü` klicken.
Escape schließt das Fenster.

| Reiter | Inhalt |
| --- | --- |
| Allgemein | Gesamtgröße, Breite, Menübalken fixieren, Tank außer Reichweite abdunkeln, Zurücksetzen |
| Leben | Lebenstext (Prozent, Aktuell / Max, beides, Defizit), Zahlen kürzen, Balkenfarbe (Grün, Klassenfarbe, nach Leben) |
| Auren | Debuff-Größe und -Anzahl, Buff-Größe und -Anzahl, Buffs ein/aus, nur bannbare Debuffs, nur eigene Buffs |
| Tanks | Quellen an/aus, manuelle Liste mit Entfernen-Knopf, Ziel hinzufügen |
| Extras | Ressourcenbalken (Wut / Mana), Ziel des Tanks mit Breite, große Verteidigungs-Cooldowns mit Icon-Größe |

**Menübalken über der Leiste** (sichtbar, solange nicht fixiert):

| Aktion | So geht es |
| --- | --- |
| Verschieben | Balken mit der linken Maustaste ziehen |
| Kleiner / größer | `-` und `+`, oder Mausrad auf dem Balken |
| Einstellungen | `Menü` |
| Fixieren | `Fix` (zurückholen mit `/tw unlock`) |

**Befehle:** `/tw` (Einstellungen), `/tw unlock`, `/tw lock`, `/tw +`, `/tw -`,
`/tw scale 1.2`, `/tw add`, `/tw remove [Name]`, `/tw clear`, `/tw mt`,
`/tw role`, `/tw reset`, `/tw help`.

Linksklick auf eine Leiste visiert den Tank an, Rechtsklick öffnet das
Einheitenmenü. Mouseover-Makros und Click-Casting-Addons funktionieren.

Verschieben, Skalieren und Layout-Änderungen (Breite, Icon-Größen) sind im
Kampf gesperrt (Vorgabe des Spiels) und werden nach dem Kampf übernommen.
Textformat, Farbe und Reichweite wirken sofort.

## Wer als Tank gilt

1. Raid-Zuweisung „Main Tank"
2. Gruppenrolle TANK
3. Manuell hinzugefügte Spieler (`/tw add`)

Niemand erscheint doppelt. Solo testen: sich selbst anvisieren und `/tw add`.

## Test-Checkliste

Mit BugSack + BugGrabber prüfen, dass jeweils kein Lua-Fehler entsteht:

- [ ] Solo: sich selbst anvisieren, `/tw add` → eigenes Frame erscheint mit Buffs
- [ ] Menübalken: ziehen, `-` / `+`, `Fix`, `/tw unlock`; nach `/reload` gleiche Position und Größe
- [ ] `/tw` öffnet die Einstellungen; jeden Regler und jedes Häkchen in allen fünf Reitern einmal bedienen
- [ ] Lebenstext: alle vier Formate, auch im Kampf im Dungeon
- [ ] Debuff-Größe ändern → Icons werden sofort größer, Abstand zum nächsten Tank passt sich an
- [ ] Party mit Tankrolle → Tank erscheint als MT1
- [ ] Raid mit Main-Tank-Zuweisung → Tanks erscheinen, Reihenfolge MT1, MT2 …
- [ ] Debuff auf dem Tank → Icon mit farbigem Rahmen, Restzeit, Stapelzahl; Tooltip beim Überfahren
- [ ] Tankwechsel / Zuweisung ändern im Kampf → Frames folgen sofort
- [ ] Tank stirbt, wird Geist, geht offline → TOT / GEIST / OFFLINE, Balken grau
- [ ] Kampf im Dungeon oder Raid (Secret Values) → Balken und Prozent laufen weiter
- [ ] Tank läuft außer Reichweite → Leiste wird halbtransparent
- [ ] Ressourcenbalken: Krieger rot (Wut), Druide wechselt die Farbe mit der Gestalt
- [ ] Tank visiert einen Gegner an → Ziel-Frame rechts zeigt Name, Leben und Marker; ohne Ziel verschwindet es
- [ ] Tank zündet einen großen Verteidigungs-Cooldown → großes Icon links mit Restzeit (falls nie eines erscheint: siehe Hinweis im Reiter Extras)
- [ ] `/tw +` oder Breite im Kampf ändern → Hinweis im Chat, Änderung kommt nach dem Kampf
