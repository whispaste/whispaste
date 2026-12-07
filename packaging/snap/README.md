# Snap — Snap Store / Ubuntu App Center

## Stand 2026-11-29

Name `whispaste`, Publisher `silvioli`, Snap-ID `L8btngjUpqlBSGW6hhUn6U9zL5SWq3SY`.
Im Store liegt Revision 2 (1.5.2, amd64, hochgeladen 18.11.), privat und ohne
veröffentlichten Kanal. Die Store-Prüfung verlangt für `uinput` eine
`allow-installation`-Deklaration; strict Confinement umgeht sie nicht.
[Freigabeanfrage](https://forum.snapcraft.io/t/54267): uinput-Installation und
Auto-Verbindung sowie audio-record-Auto-Verbindung. Stand 01.12.: manuelle
Verbindung (`allow-installation`, keine Auto-Verbindung) freigegeben; die App
prüft `audio-record` und `uinput` per `snapctl is-connected` und führt durch
die Verbindungsbefehle (#3055).

Das Manifest verwendet 1.5.5 und **core26** (Bibliotheken im Linux-Release
benötigen GLIBC_2.43, core24 mit glibc 2.39 reicht nicht). Launchpad-Build
[#3367024](https://launchpad.net/~silvioli/silvioli-craft-remote-build/+snap/snapcraft-whispaste-188ad67e51be2f2960f586fe7e3541bd/+build/3367024):
`whispaste_1.5.5_amd64.snap`, 168902656 Bytes, SHA-256
`783662076a15636d363538821a552f3cd0d888c1415aec1927c95f8fb21b4657`.
Noch nicht hochgeladen (Snapcraft-Anmeldung auf dem Mac fehlt).

**Nicht für `stable`:** 1.5.5 enthält die Laufzeit-Korrekturen unten noch nicht
(Portal unter Snap, Halten unter GNOME Wayland, Datenschlüssel ohne Keyring,
Desktop-Kürzel nach Update). Sie kommen mit dem nächsten Release-Bundle; erst
dessen Snap ist ein Kandidat für `stable`.

Ältere Stände: Revision 1 (1.5.1, 17.11.) wurde aus der Warteschlange genommen.
Der erste 1.5.2-Build (#3351905) fehlte `libopusfile.so.0`; `libopusfile0` ist
seitdem explizit enthalten. Die Linter-Warnung für `libdartjni.so` / `libjvm.so`
betrifft Sentrys Android-Anbindung: `sentry_flutter` wählt unter Linux
`SentryNative` (C), die Java-Laufzeit wird nicht installiert.

## Build

Das fertige Linux-x86_64-Release-Bundle wird über eine versionierte URL mit
SHA-256-Prüfung geladen. Kein Flutter-Neubau. `gnome` ergänzt die Desktop-Laufzeit.
Snap-Name: `whispaste`, App-ID: `de.whispaste.app`.

Desktop-Datei, Metainfo und Icon sind **Snap-lokale Kopien**; verwaltete Builds
können Nachbarverzeichnisse nicht lesen. Desktop/Metainfo mit `packaging/flatpak/`
und Icon mit `assets/icons/app_icon.png` synchron halten.

```bash
cd packaging/snap
snapcraft expand-extensions
# Linux amd64 mit snapd und Build-Provider:
snapcraft pack
```

macOS unterstützt Snapcraft-Manifestprüfung, Store-Verwaltung und Launchpad-
Remote-Builds. Die Snap-Ausführung benötigt Linux. Remote-Builds laden den
Projektinhalt öffentlich hoch: nur die vier Paketdateien separat bereitstellen:

```bash
# Vom Repository-Root:
build_dir=$(mktemp -d /tmp/whispaste-snap.XXXXXX)
cp packaging/snap/snapcraft.yaml packaging/snap/de.whispaste.app.* "$build_dir/"
cd "$build_dir"
git init -b main
git add .
git commit -m "build: prepare snap package"
snapcraft remote-build --build-for=amd64 --launchpad-accept-public-upload
# Unterbrochenen Lauf abrufen:
snapcraft remote-build --recover --launchpad-accept-public-upload
```

Snapcraft 9.2.1 kann beim Wiederaufnehmen ein automatisch angelegtes Launchpad-
Projekt übersehen (`Could not find repository at path ~silvioli/+git/…`). Dann
den bestehenden Build auf Launchpad öffnen und dessen Artefakt herunterladen;
keinen zweiten Build für denselben Stand starten. Korrigierter Build 1.5.2 mit
Opus-Laufzeit: [Launchpad #3351915](https://launchpad.net/~silvioli/silvioli-craft-remote-build/+snap/snapcraft-whispaste-bba6db7aeca782dbea7ea5ff110e41ef/+build/3351915).

Das aktuelle Lenovo-Testlab `ubu` verwendet Ubuntu 26.04.1 LTS in einem
unprivilegierten LXC-Container. Am 18.11. scheiterte der erste Snap-Test noch mit
`cannot mount squashfs image ... failed to setup loop device`. Die separate
Lab-Wartung hat die FUSE-Einbindung und Basis inzwischen korrigiert;
`hello-world` läuft nach dem Neustart mit snapd 2.78. Das korrigierte WhisPaste-
Paket wurde anschließend ohne `devmode` installiert. `--diagnose` beendet sich
mit Exit 0 / `ok: true`; Whisper, FFI-Guard und Smart-Mode-Bibliothek samt
CPU-Backends laden erfolgreich. Auch der normale Start zeigt das Onboarding.

Die Standard-Schnittstellen und GNOME-/Mesa-Inhalte wurden automatisch verbunden;
`audio-record` und `uinput` ließen sich manuell verbinden.

### Laufzeitabnahme im LXC-Lab (24.11.2026, #1843)

Seit 24.11. ist `/dev/uinput` (root:input, 0660) in den Container eingebunden,
`tester` ist in der Gruppe `input`, und ein SNI-Tray-Host
(`gtk-sni-tray-standalone`) läuft auf dem virtuellen X11-Desktop (Xvfb + Openbox).
Geprüft unter strict Confinement, ohne `devmode`:

| Prüfung | Ergebnis |
|---|---|
| Modell-Download (whisper-small) in `$SNAP_USER_DATA` | ok |
| Hotkey Strg+Umschalt+D (X11, Push-to-talk), Aufnahme über `lab_mic`, lokale Transkription | ok |
| Aufnahme über das Tray-Menü starten/stoppen, Menü zeigt Status und Verlauf | ok |
| Import über den Dateidialog (Portal): WAV | ok |
| Import M4A/AAC | mit Revision 2 **Fehler** („GStreamer-AAC-Decoder fehlt“), mit korrigiertem Manifest ok |
| Autostart-Schalter schreibt/entfernt `$SNAP_USER_DATA/.config/autostart/…`; `snap userd --autostart` startet still in den Tray | ok |
| Einstellungen und Verlauf über Neustart und Revisionswechsel (x1 → x2) | ok |
| Auto-Paste: Fähigkeitsprüfung `ready`, uinput-Gerät angelegt, Tastendruck gesendet | ok |
| Auto-Paste: Text kommt im Zielfenster an | im Lab nicht prüfbar, siehe unten |
| Rückfall: Text bleibt in der Zwischenablage, manuelles Strg+V fügt ihn ein | ok |

M4A-Fehler in Revision 2: Das Manifest setzte `GST_PLUGIN_SYSTEM_PATH_1_0` auf
`$SNAP/usr/…/gstreamer-1.0`. Dort liegt nach der Deduplizierung gegen
gnome-platform nur `libgstlibav.so`; GStreamer bevorzugt die `_1_0`-Variante und
fand weder `typefind` noch `isomp4`/`playback`. Das Manifest setzt jetzt nur noch
`GST_REGISTRY_1_0`; Plugin-Pfade und Scanner kommen aus der GNOME-Erweiterung
(`GST_PLUGIN_SYSTEM_PATH` = gnome-platform, `GST_PLUGIN_PATH` = `$SNAP/usr/…`).
Geprüft mit einem lokal umgepackten Snap (nur `meta/snap.yaml` geändert).

Grenze des Labs: Xvfb liest keine Kernel-Eingabegeräte. Das virtuelle
uinput-Keyboard landet im Host-Kernel, nicht im X-Server; die App meldet
korrekt „Einfügen nicht bestätigt“ und lässt den Text in der Zwischenablage.
Dass der Tastendruck in einem echten Fenster ankommt, lässt sich erst auf einem
Desktop mit libinput-Sitzung (echte Hardware oder VM) belegen. Unter Wayland
(verschachteltes Weston) startet die App; ohne GlobalShortcuts-Portal meldet sie
korrekt den Rückfall auf ein Desktop-Kürzel. Der Wayland-Hotkey selbst ist dort
nicht prüfbar.

### Laufzeitabnahme auf GNOME Wayland (29.11.2026, #1843)

`ubu` ist inzwischen eine Ubuntu-26.04.1-VM mit echter GNOME-50-Wayland-Sitzung
(gdm). Eingaben per `ydotool` (Kernel-uinput, landen wie echte Tasten bei
Mutter), Sprache per `lab-say` ins virtuelle Mikrofon. Geprüft wurde der
Launchpad-Snap 1.5.5 (x1) und ein lokal umgepackter Snap mit Runner und
`libapp.so` dieses Branches (x2/x3, nur zur Abnahme, nie hochladen):

| Prüfung | 1.5.5 | mit Korrekturen |
|---|---|---|
| Installation strict auf core26, Start, Tray, Mikrofon | ok | ok |
| GlobalShortcuts-Portal (Halten, Wayland-weit) | **Fehler** `noAppId` | ok: Dialog „Add Keyboard Shortcuts“, danach `wayland=bound`, nach Neustart ohne Dialog |
| Halten Strg+Umschalt+D → Aufnahme → Transkription | **Fehler**: Aufnahme beim Loslassen verworfen | ok (347 ms für 5,3 s Audio) |
| Auto-Paste per uinput in ein natives Wayland-Fenster (GTK) | – | ok, Text kommt an |
| Datenschlüssel ohne Secret Service | **Fehler**: als „gesperrt“ gewertet, kein Schlüssel | ok: Datei-Rückfall mit Hinweis, `history.db` beim nächsten Start verschlüsselt |
| Modell-Download (Parakeet), Fortsetzen nach Abbruch und Revisionswechsel | ok | ok |
| Import M4A/AAC über den Portal-Dateidialog | – | ok |
| Tray-Menü vollständig, „Beenden“ beendet | ok | ok |
| Autostart „Minimiert“ → `snap userd --autostart` startet still in den Tray, Hotkey und Einfügen danach ok | – | ok |

Befunde und Korrekturen:

- **Portal unter Snap:** `org.freedesktop.host.portal.Registry.Register` ist
  nur für unsandboxed Apps; AppArmor verweigert den Aufruf, die App las das als
  „keine App-ID“. Ein Snap überspringt Register, das Portal erkennt ihn am
  AppArmor-Label (`keyboard_monitor_host.cc`).
- **Portal-Zeitstempel:** GNOME sendet `Activated`/`Deactivated` in
  Millisekunden (2 s Halten: 13034557 → 13036572) und wiederholt `Activated`
  etwa alle 30 ms. Der Host las Mikrosekunden und startete die Messung bei jeder
  Wiederholung neu; jedes Halten wirkte wie ein Tipp von wenigen ms und wurde
  verworfen. Betrifft **alle** Linux-Pakete auf GNOME Wayland, nicht nur den
  Snap (`autorepeat_filter.h`, `PortalPressTracker`; dieselbe Korrektur kam
  parallel über #2268 nach `dev`).
- **Secret Service:** ohne `password-manager-service`-Plug blockiert AppArmor
  den Dienst; die Probe meldete „gesperrt“ statt „nicht erreichbar“. Die Probe
  fragt jetzt zusätzlich eine Eigenschaft ab (`linux_keyring_lock_probe.dart`).
  Folge im Snap: API-Schlüssel für Cloud-Dienste werden nicht gespeichert.
- **Desktop-Kürzel:** zeigte auf `/snap/whispaste/<revision>/…` und brach nach
  jedem Update; jetzt `/snap/bin/whispaste` (`linux_desktop_shortcut.dart`).

Lab-Artefakt: `lab-session gnome-wayland` setzt `GDK_BACKEND=wayland`. Dann
greift der X11-Hotkey nicht („already grabbed“) und die Portal-Bindung bleibt
aus. Eine echte Anmeldung setzt die Variable nicht; App im Lab mit
`env -u GDK_BACKEND` starten.

Lab-Hinweis: Wird `tester` erst nachträglich in `input` aufgenommen, fehlt die
Gruppe allen Prozessen des schon laufenden `systemd --user`. Dann meldet die App
„no write access to /dev/uinput“. App aus einer neuen Anmeldung starten oder den
User-Manager neu starten.

### Hotfix 1.5.6 (30.11.2026, #2423)

Stand `main` 1.5.5 plus Halten-Fix (#2268) und die Snap-Korrekturen oben.
`snapcraft.yaml` bleibt bis zum Release auf dem verifizierten 1.5.5-Tarball:
Den 1.5.6-Tarball und seinen Hash gibt es erst nach dem Release-Lauf, Build,
Hash und Upload sind #2424. Abnahme auf `ubu` (GNOME 50 Wayland) mit
`scripts/release/linux-build.sh 1.5.6` und einem daraus lokal per
`snapcraft pack --destructive-mode` gebauten Snap (Quelle: der lokale Tarball,
nur zur Abnahme, nie hochladen): AppImage, Tarball und Snap halten,
transkribieren und fügen ein; im Snap `wayland=bound`, Einfügen per uinput in
ein fremdes GTK-Fenster.

## Berechtigungen und Abnahme

| Funktion | Schnittstelle |
|---|---|
| Fenster und Zwischenablage | wayland, x11, desktop, desktop-legacy |
| Hotkey / Desktop-Integration | unity7, Desktop-Portale |
| Mikrofon / Wiedergabe | audio-record, audio-playback |
| Downloads / optionale Cloud | network |
| Virtuelle Tastatureingabe | uinput |

Ohne Store-Auto-Verbindungsfreigabe bei Bedarf manuell verbinden:

```bash
sudo snap connect whispaste:audio-record
sudo snap connect whispaste:uinput
snap connections whispaste
```

Die uinput-Verbindung hebt Unix-Dateirechte auf `/dev/uinput` **nicht** auf.
Host-Berechtigungen bzw. ein geeigneter Portal-Weg müssen separat funktionieren
(sobald `snapctl is-connected uinput` verbunden meldet und `/dev/uinput` weiter
nicht beschreibbar ist, zeigt die App den Host-udev-Befehl statt erneut
`snap connect`).
Ohne automatische Eingabe bleibt manuelles Einfügen aus der Zwischenablage.
Eine hostweite udev-Regel wird nicht automatisch durch den Snap installiert.

Vor `stable` auf einem frischen Linux-Desktop prüfen:

- Start ohne fehlende Bibliotheken oder AppArmor-Abbrüche;
- Mikrofonaufnahme, Modell-Download und lokale Transkription;
- Hotkey, Zwischenablage und Einfügen unter Wayland/X11;
- Audiodatei-Import, Tray, Autostart und gespeicherte Einstellungen.

Der Snap-Inhalt ist read-only. Veränderliche Daten und heruntergeladene
Komponenten gehören in die Snap-Benutzerverzeichnisse. Schreibpfade und Ausführung
dieser Komponenten sind Teil der Laufzeitabnahme, keine Zusicherung des Manifests.

```bash
sudo snap install --dangerous ./whispaste_1.5.5_amd64.snap
snap run whispaste
# Diagnose benötigt ein Display, headless gegebenenfalls:
xvfb-run -a snap run whispaste --diagnose
```

## Store und Versionspflege

1. `version`, Release-URL und `source-checksum` gemeinsam aktualisieren. Hash
   gegen das heruntergeladene Asset prüfen.
2. Release-Notiz in beiden Metainfo-Kopien ergänzen.
3. Erweiterungen prüfen, bauen und Artefakt kontrollieren.
4. `snapcraft upload ./whispaste_<version>_amd64.snap` lädt ohne Kanal-Freigabe
   hoch. Review-Status im Dashboard prüfen.
5. Erst nach Store-Freigabe und Laufzeitabnahme mit
   `snapcraft release whispaste <revision> stable` veröffentlichen, Listing
   öffentlich schalten und Installation über den Store prüfen.

Keine erneute Namensregistrierung nötig. Zugangsdaten verbleiben in der lokalen
Snapcraft-Konfiguration und gehören niemals ins Build-Verzeichnis.
