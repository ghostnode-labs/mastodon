<!-- SPDX-License-Identifier: AGPL-3.0-only -->
<!-- SPDX-FileCopyrightText: 2026 GhostNode Labs -->
# Upstream-Updates übernehmen (Runbook für die Claude-Routine)

Stand 2026-12-20. Gilt für den Fork `ghostnode-labs/mastodon`, Zweig `ghostnode`. Regeln: `ghostnode-labs/ghostsozials` (`CLAUDE.md`, `docs/PLAN.md` §5a/§12).

## 1. Was automatisch passiert

Der Workflow `.github/workflows/ghostnode-upstream.yml` läuft täglich (und von Hand über „Run workflow“, optional mit `tag`):

1. Er sucht bei `mastodon/mastodon` das nächste **stabile** Release (`vX.Y.Z`, nie rc/beta), das neuer ist als die Basis in `docs/upstream-base.txt`: zuerst das neueste Patch-Release derselben Reihe (bei Basis 5.0.4 also 5.0.x – Sicherheitskorrekturen kommen als Patch-Releases und warten so nie hinter einem großen Minor-Update), sonst das neueste Release überhaupt.
2. Gibt es eins und existiert der Zweig `auto/upstream-vX.Y.Z` noch nicht, entsteht dieser Zweig aus `ghostnode`, der Tag wird hineingemergt (`bin/ghostnode-upstream merge`), und es werden aktualisiert: `docs/upstream-base.txt`, `docs/upstream-manifest.txt`, die Basis-Angaben in `README.md`, `GHOSTNODE.md`, `REUSE.toml`, `docs/third-party.json` und ein datierter Abschnitt in `docs/upstream-patches.md`.
3. Der Test-Job (nur Lesezugriff) führt Provenance-Prüfung, `reuse lint`, `assets:precompile` und die **volle RSpec-Suite** (PostgreSQL + Redis) aus.
4. Der Bericht-Job legt ein **Issue** an (kein Pull Request): „Upstream vX.Y.Z bereit“, „… Konflikte“, „… Tests fehlgeschlagen“ oder „… Push abgelehnt“. Label `upstream`, bei Sicherheitshinweisen in den Release-Notes (security, CVE, GHSA) zusätzlich `security`, bei Handlungsbedarf `needs-work`.

Der Workflow fasst `ghostnode` und `main` nie an und braucht nur das automatische `GITHUB_TOKEN`.

**Grenzen, die man kennen muss**
- **Workflow-Dateien** (`.github/workflows/**`) übernimmt die Automatik nicht (ein `GITHUB_TOKEN` darf sie nicht pushen): sie bleiben im GhostNode-Stand, abweichende Dateien stehen mit Datum im Abschnitt „Upstream merge vX“ von `docs/upstream-patches.md`. Der Lead nimmt Upstream-Änderungen daran bei Bedarf selbst mit eigenen Zugangsdaten über (`bin/ghostnode-upstream merge vX --take-workflows` oder `git checkout vX -- .github/workflows`; dann die automatisch angelegten Zeilen entfernen und `bin/ghostnode-provenance` laufen lassen).
- **Konflikte:** der Zweig enthält nur einen Commit mit `docs/upstream-conflicts.md` (Pfadliste); gemergt wurde nichts.
- **Push abgelehnt:** der Zweig existiert nicht; der Lead führt Schritt 2 unten lokal aus.
- Der Zeitplan läuft nur, wenn die Datei auch auf dem **Standardzweig** (`main`) des Forks liegt.
- Mehrere neue Patch-Releases auf einmal: es wird nur das neueste der Reihe gemergt (es enthält die älteren). Ältere `auto/upstream-*`-Zweige und -Issues schließt/löscht der Lead nach dem Merge.
- **Minor-/Major-Releases** taggt Upstream auf `main`, die Patch-Releases auf `stable-X.Y`; der Tag enthält deshalb die Basis-Commits nicht (nur gemeinsame Geschichte). Das Werkzeug erlaubt das, rechne aber mit Konflikten (z. B. `CHANGELOG.md`, Versionsdateien) und einem größeren Review.
- **Kein doppeltes Issue:** gibt es zu einem Tag schon ein Issue (offen oder geschlossen, Label `upstream`), überspringt der tägliche Lauf ihn. Ein neuer Versuch (z. B. nach „Fehler“) nur von Hand über „Run workflow“.
- **Label `security` ist nur ein Hinweis** aus einer Textsuche in den Release-Notes (security/CVE/GHSA), kann falsch positiv oder (bei ungewöhnlicher Formulierung) falsch negativ sein; konnte der Workflow die Release-Notes nicht lesen, steht das im Issue. Die Automatik setzt **nie** `SECURITY: yes` – das tut nur der Lead (Abschnitt 3).

## 2. Ablauf für Lead und Helfer

Alle Schritte nur in eigenen Worktrees unter `.claude/worktrees/`; Helfer pushen nie.

1. **Issue lesen** (Lead): Status, Sicherheitshinweis, Konfliktliste. Vor jedem Merge auf den Server: `ghostnode backup` ist Sache der Serverrolle (siehe 4), nicht des Helfers.
2. **Zweig holen:** `git fetch origin auto/upstream-vX.Y.Z` und `git worktree add .claude/worktrees/up-vX.Y.Z -b work/up-vX.Y.Z origin/auto/upstream-vX.Y.Z`.
   - *Kein Zweig / Push abgelehnt:* `git worktree add .claude/worktrees/up-vX.Y.Z -b work/up-vX.Y.Z ghostnode`, dann `ruby bin/ghostnode-upstream merge vX.Y.Z --take-workflows` (nur der Lead, weil Workflows mit eigenen Zugangsdaten gepusht werden).
   - *Konflikte:* `git reset --hard HEAD~1` (nur im eigenen Worktree, Sicherheitszweig `backup/<datum>-upstream` vorher), dann `git merge --no-ff vX.Y.Z` von Hand (Tag mit `git fetch upstream tag vX.Y.Z`).
3. **Sonnet (Aufwand medium)** löst Konflikte und passt die GHOSTNODE-Patches an (Liste: `docs/upstream-patches.md`, Tabellen „Modified upstream files“): Konflikte nach der Regel „Upstream gewinnt, unser Patch wird neu aufgesetzt“; neue Upstream-Dateien brauchen nichts; Änderungen an einer Patch-Datei bekommen weiter ihren Eintrag. Danach `bin/ghostnode-upstream`-Buchführung prüfen (Basis, Manifest, Abschnitt in `upstream-patches.md`; bei Handmerge `ruby bin/ghostnode-provenance --manifest` nach Anpassen von `docs/upstream-base.txt`) und `ruby bin/ghostnode-provenance --verify-manifest` sowie `reuse lint`.
4. **Opus (Aufwand high)** prüft **vor dem Merge**: Föderation/Signaturen/Sichtbarkeit, Änderungen an Auth/SSO (`GhostnodeSso`), Tore/18+, SSRF, Medien, Migrationen (additiv?), Versions-/Update-Prüfung (US-CDN muss aus bleiben, `docs/us-integrations.md`), Lizenz-/Quellenlage neuer Dateien, und bei Sicherheitsreleases ob die Korrektur in unserem Stand wirklich ankommt (nicht von einem Patch überdeckt).
5. **Lead** (Tests laufen nur beim Lead, Helferergebnisse ersetzen sie nicht): `bash tools/test-env.sh <Worktree> rspec` (**volle Suite**, `ghostsozials/docs/TESTS.md`), `ruby bin/ghostnode-provenance --verify-manifest`, `reuse lint`, bei Frontend-Änderungen zusätzlich `yarn test` und `yarn lint:js`/`yarn typecheck` laut Upstream-Workflows.
6. **Mergen:** `git switch ghostnode && git merge --ff-only work/up-vX.Y.Z` (oder `--no-ff`, wenn der Zweig Nacharbeit-Commits trägt), `git push origin ghostnode`. Nie force-push, nie `main`.
7. **Taggen** (annotiert, siehe Abschnitt 3) und `git push origin ghostsozial-v<semver>`.
8. **Aufräumen:** Worktree entfernen, `git push origin --delete auto/upstream-vX.Y.Z` (und ältere), Issue mit Verweis auf Tag schließen. `GHOSTNODE.md` („Update history“) ist durch die Automatik schon ergänzt; bei Handmerge von Hand.

## 3. Tag und Sicherheitsmarker (Vertrag mit der Serverrolle R8)

Tag-Name: `ghostsozial-v<MAJOR>.<MINOR>.<PATCH>` (Semver unserer eigenen Version, unabhängig von der Mastodon-Nummer).

Versionssprung:
- Upstream-**Patch**-Release (5.0.4 → 5.0.5): unser **Patch** +1 (1.2.3 → 1.2.4).
- Upstream-**Minor**-Release (5.0.x → 5.1.0): unser **Minor** +1, Patch auf 0 (1.2.3 → 1.3.0).
- Upstream-Major oder eigene Funktionsetappe: nach Entscheidung des Lead (Major bzw. Minor).
- Den ersten Tag setzt der Lead einmalig (Vorschlag: `ghostsozial-v0.1.0` vor dem Umstieg, `v1.0.0` zum Umstieg).

Der Tag ist **annotiert** (nicht leichtgewichtig); seine Nachricht hat diese Zeilen, jede am Zeilenanfang, genau so geschrieben:

```
GhostSocials 1.2.4 (Upstream Mastodon v5.0.5)

UPSTREAM: v5.0.5
SECURITY: yes
```

- `SECURITY: yes` = Sicherheitsrelease. Fehlt die Zeile oder steht `SECURITY: no`, ist es ein normales Release. Großschreibung und Leerzeichen genau wie oben; sonst gilt es als „nein“ (nie als „ja“ raten).
- Der Lead setzt `SECURITY: yes`, wenn das Issue das Label `security` trägt **und** der Opus-Review bestätigt hat, dass wirklich eine Sicherheitskorrektur enthalten ist, oder wenn eine eigene Korrektur (z. B. Patch einer Schwachstelle in unserem Code) ausgeliefert wird.
- `UPSTREAM:` ist reine Information (neueste eingearbeitete Mastodon-Version).
- Befehl: `git tag -a ghostsozial-v1.2.4 -F tagmsg.txt` (oder `-m` mit Zeilenumbrüchen). Optional signiert (`-s`), wenn ein Schlüssel vorhanden ist; die Serverrolle prüft die Signatur, falls ein öffentlicher Schlüssel hinterlegt ist (Entscheidung R8).
- Lesen auf dem Server: `git tag -l --format='%(contents)' ghostsozial-v1.2.4 | grep -qx 'SECURITY: yes'` (Exit 0 = Sicherheitsrelease). Neuester Tag: `git tag -l 'ghostsozial-v*' --sort=-version:refname | head -1`.

## 4. Was der Server damit macht (Beschluss der Besitzerin, Umsetzung R8)

- Sicherheitsrelease (`SECURITY: yes`): Installation in der **nächsten Nacht**.
- Normales Release: Installation in der **Nacht zum Freitag**.
- Vor jeder Installation `ghostnode backup`, danach Gesundheitsprüfung; bei Fehlern Rückfall auf den vorherigen Tag.
- Die Serverrolle installiert nur Tags `ghostsozial-v*`, nie `auto/*`-Zweige oder `ghostnode` direkt.

## 5. Einschalten (einmalig, nur der Lead, mit eigenen Zugangsdaten)

1. **Workflow auf `main` legen:** Zeitpläne laufen nur aus dem Standardzweig. `.github/workflows/ghostnode-upstream.yml` als eigenen kleinen Commit auf `main` des Forks bringen (gleicher Inhalt wie auf `ghostnode`; bei jeder Änderung beide Stände angleichen – maßgeblich für den Zeitplan ist `main`, für „Run workflow“ der gewählte Zweig). Skript, Basisdatei und Manifest liest der Workflow immer aus `ghostnode`.
2. **Actions im Fork einschalten** (Forks starten mit ausgeschalteten Workflows). Vorher prüfen, welche Upstream-Workflows auf `main` liegen (z. B. `build-nightly`, `crowdin-*`, `codeql` mit Zeitplänen/Secrets): nicht benötigte unter „Actions → Workflow → Disable workflow“ abschalten, sonst laufen sie mit und schlagen fehl. GitHub pausiert Zeitpläne nach 60 Tagen ohne Aktivität im Repository – dann wieder einschalten.
3. **Issues im Fork einschalten** (bei Forks standardmäßig aus); sonst scheitert der Bericht-Job. Die Issues sind öffentlich wie der Fork – sie enthalten nur Tag, Zweig, Pfade und den Lauf, keine Geheimnisse.
4. **Einstellungen → Actions → General:** „Workflow permissions“ auf **Read** (die Jobs fordern ihre Rechte selbst an), „Allow GitHub Actions to create and approve pull requests“ **aus**.
5. **Rulesets (wichtig):** der Merge-Job hat `contents: write`; ohne Regeln könnte dieser Token jeden Zweig und jeden Tag schreiben. Deshalb:
   - Tag-Ruleset für `ghostsozial-v*`: Anlegen, Ändern, Löschen nur für die Besitzerin/den Lead (Bypass-Liste), **nicht** für GitHub Actions. So kann keine Automatik ein installierbares Release (oder `SECURITY: yes`) erzeugen.
   - Branch-Ruleset für `ghostnode` und `main`: kein Force-Push, kein Löschen, Änderungen nur durch die Besitzerin/den Lead (GitHub Actions nicht in der Bypass-Liste).
   - Empfehlung für R8: Tags signieren (`git tag -s`) und die Serverrolle die Signatur prüfen lassen.
6. **Push-Grenze kennen:** GitHub lehnt Pushes mit `GITHUB_TOKEN` ab, wenn **ein Commit im Push** eine Datei unter `.github/workflows/` ändert – das gilt wahrscheinlich auch für die übernommenen Upstream-Commits, nicht nur für den Endstand. Dann meldet das Issue „Push abgelehnt“ und der Lead merged lokal (Abschnitt 2, Schritt 2). Ein Token mit Workflow-Recht (PAT/GitHub-App) wird bewusst **nicht** hinterlegt.
7. Erster Test: „Run workflow“ mit `tag` leer auf `main` starten; erwartet „No newer stable upstream release“, solange es kein neueres Release gibt.

## 6. Selbsttest der Automatik

`bin/ghostnode-upstream-dryrun` (nach dem Committen) baut lokal ein Fake-Upstream mit neuem Release, rc-Tag, Workflow-Änderung, einem Konflikt und einem Minor-Release ohne die Basis-Commits und prüft die ganze Merge-Logik ohne Netzwerk. Bei Änderungen an `bin/ghostnode-upstream` immer laufen lassen.
