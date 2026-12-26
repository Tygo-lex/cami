# Cami

Native camera-app voor iPhone (iOS 17 en hoger), gebouwd met SwiftUI, AVFoundation, Core Image en Metal.

- Handbediening voor belichtingscorrectie, ISO, sluitertijd, scherpte en witbalans
- Zes kleurstijlen, live in de zoeker en op volle resolutie in de foto
- Opslaan als HEIC, optioneel met RAW (DNG) erbij. De RAW blijft onbewerkt.
- Tastbare bediening: duimwiel met uitloop, toetsen met slag, trillingen en klikken
- Flits, timer, raster, lenskeuze en tikken om scherp te stellen

## Lokaal bouwen

```sh
brew install xcodegen
xcodegen generate
open Cami.xcodeproj
```

Kies in Xcode bij Signing & Capabilities je team om op een iPhone te draaien. De simulator heeft geen camera en toont een testbeeld.

## GitHub Actions

De workflow `iOS` test de app in de simulator en levert twee artifacts op: `Cami-unsigned` (IPA) en `schermafbeelding`.
De IPA is niet ondertekend en moet nog ondertekend worden voordat een iPhone hem installeert.
