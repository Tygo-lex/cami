# Cami

Native camera-app voor iPhone (iOS 17 en hoger), gebouwd met SwiftUI, AVFoundation, Core Image en Metal.

- Handbediening voor belichtingscorrectie, ISO, sluitertijd, scherpte en witbalans
- Kleurstijlen als echte 3D-LUT's, live in de zoeker en op volle resolutie in de foto
- Eigen `.cube`-bestanden importeren (3D, bedoeld voor sRGB-beeld)
- Editor: stijl en sterkte, licht en kleur, korrel, vignet, uitsnijden en rechtzetten. Bewaart altijd een kopie.
- Opslaan als HEIC, optioneel met RAW (DNG) erbij. De RAW blijft onbewerkt.
- Eén draairing voor alles: stijlen, ISO, sluitertijd, licht, scherpte en witbalans, met klikken, uitloop en aanslag
- Zoomen door te knijpen of met 0,5×, 1×, 2× en de telelens
- Filmen in HD of 4K met 24 of 30 beelden per seconde. Stijl en filmkorrel staan in de film zelf, wisselen kan tijdens het opnemen
- Eigen standaardkorrel voor foto, Ruw en film. Cami onthoudt ook je laatste stijl, raster, waterpas en filminstelling
- Doorschieten: verwerken en bewaren gebeurt op de achtergrond
- Nachtmodus die in het donker vanzelf aangaat: meerdere korte opnames, uitgelijnd en samengevoegd
- Lange belichting van 2, 4 of 8 seconden uit de hand: water vervaagt, de rest blijft scherp
- Foto's maken met de volumeknoppen of Camera Control (iOS 18 en hoger)
- Ruw: eigen ontwikkeling van de sensordata zonder ruisonderdrukking of verscherping, met filmkorrel erbovenop
- Flits, timer, raster, waterpas, tikken om scherp te stellen en daarna vegen voor lichter of donkerder

## Lokaal bouwen

```sh
brew install xcodegen
xcodegen generate
open Cami.xcodeproj
```

Kies in Xcode bij Signing & Capabilities je team om op een iPhone te draaien. De simulator heeft geen camera en toont een testbeeld.

## GitHub Actions

De workflow `iOS` test de app in de simulator, bedient hem met een UI-test en levert drie artifacts op: `Cami-unsigned` (IPA), `schermafbeeldingen` en `bediening` (een filmpje van die UI-test).
De IPA is niet ondertekend en moet nog ondertekend worden voordat een iPhone hem installeert.

## TestFlight

De workflow `TestFlight` start je met de hand (Actions, TestFlight, Run workflow). Hij ondertekent de app en uploadt hem, alleen voor interne testers.
Nodig: een betaald Apple Developer-account, een app in App Store Connect met bundle ID `nl.websignaal.cami`, een API-sleutel met de rol Admin
en de repository secrets `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` (inhoud van het `.p8`-bestand) en `APPLE_TEAM_ID`.

## Kleurstijlen

Alle meegeleverde LUT's komen van GitHub: van GlassMeter en slay (CC BY 4.0) en uit de Creative LUT Gallery (MIT).
Zie `THIRD_PARTY.md` voor de bronbestanden en de verplichte naamsvermelding.
