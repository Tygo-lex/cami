# Cami

Native camera-app voor iPhone (iOS 17 en hoger), gebouwd met SwiftUI, AVFoundation, Core Image en Metal.

- Handbediening voor belichtingscorrectie, ISO, sluitertijd, scherpte en witbalans
- Kleurstijlen als echte 3D-LUT's, live in de zoeker en op volle resolutie in de foto
- Eigen `.cube`-bestanden importeren (3D, bedoeld voor sRGB-beeld)
- Editor: stijl en sterkte, licht en kleur, korrel, vignet, uitsnijden en rechtzetten. Bewaart altijd een kopie.
- Opslaan als HEIC, optioneel met RAW (DNG) erbij. De RAW blijft onbewerkt.
- Tastbare bediening: duimwiel met uitloop, ontspanknop met slag, trillingen en klikken
- Nachtmodus die in het donker vanzelf aangaat: meerdere korte opnames, uitgelijnd en samengevoegd
- Lange belichting van 2, 4 of 8 seconden uit de hand: water vervaagt, de rest blijft scherp
- Lichte en donkere behuizing, volgt de weergave van je iPhone
- Foto's maken met de volumeknoppen of Camera Control (iOS 18 en hoger)
- Ruw: eigen ontwikkeling van de sensordata, zonder ruisonderdrukking of verscherping
- Flits, timer, raster, lenskeuze en tikken om scherp te stellen

## Lokaal bouwen

```sh
brew install xcodegen
xcodegen generate
open Cami.xcodeproj
```

Kies in Xcode bij Signing & Capabilities je team om op een iPhone te draaien. De simulator heeft geen camera en toont een testbeeld.

## GitHub Actions

De workflow `iOS` test de app in de simulator en levert twee artifacts op: `Cami-unsigned` (IPA) en `schermafbeeldingen`.
De IPA is niet ondertekend en moet nog ondertekend worden voordat een iPhone hem installeert.

## Kleurstijlen

De meegeleverde LUT's in `Cami/Luts` komen uit `Tools/make_luts.py`. Pas daar een stijl aan en draai het script opnieuw.

Linnen, Zomer, Lente, Neon, Dia en Krant komen van GlassMeter (CC BY 4.0). Zie `THIRD_PARTY.md`.
