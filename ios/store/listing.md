# Gontex on the App Store

What goes into App Store Connect for Gontex (Apple ID 6846569854, bundle `com.gonto.gex`).
The fields are below as they are pasted; the limits are Apple's, and
`python3 ios/scripts/store-listing.py` checks each field against them.

The build that goes with it is made by `scripts/personal-signing.py` and
`scripts/store-brand.py --store` ([`docs/testflight-fork.md`](../../docs/testflight-fork.md)).

## Name (30)

```text name
Gontex: multilingual keyboard
```

## Subtitle (30)

```text subtitle
Type and talk in two languages
```

Others that fit: "Your languages, one keyboard", "Swipe and dictate in Spanglish".

## Promotional text (170)

```text promo
For people who write and speak in more than one language all day. Autocorrect, swipe and dictation read your languages together, so you never switch before you type.
```

## Keywords (100)

```text keywords
bilingual,spanish,english,swipe,dictation,voice,speech,write,speak,autocorrect,spanglish,vos,fold
```

No word from the name or the subtitle is repeated (Apple indexes those already), and Hex is
not a keyword: another app's name in the keywords is against guideline 2.3.7.

## Description (4000)

```text description
Gontex is a keyboard for people who write and speak in more than one language all day. Most keyboards make you pick a language before you type, and that stops working when half of your messages mix two of them. Gontex reads your languages together, whether you tap, swipe or dictate.

Gontex is a fork of Hex, the open source dictation keyboard. Thank you to everyone who builds Hex. Most of what makes this keyboard good is their work, and Gontex keeps taking in what they ship. What I added is the part about living in several languages at once.

TYPE IN YOUR LANGUAGES TOGETHER

Pick your languages once in Settings › Keyboard › Languages. Autocorrect checks two of them on the same keys, so a word that either language knows is left alone and a typo is fixed in the language you were writing in.

A swipe reads all of your languages at once. The space bar says "Multi" and you never switch before a swipe. It works with English, Spanish, French, Polish, Italian, Portuguese and Norwegian, and with German once you turn on German spatial autocorrect in Labs.

The keyboard also learns where your thumbs land on each key, and moves the keys toward them.

DICTATE IN THEM TOO

Dictation runs on your iPhone. The Multilingual speech model understands 25 European languages, even when you mix them in one sentence, and Gontex downloads it by itself the first time you open the app on Wi-Fi. When Apple's speech recognition does the work instead, Gontex listens to the same recording in your first two languages and keeps the better match. Dictation also listens for the names and slang your keyboard already learned from you.

If you would rather use a speech service in the cloud, Remote transcription sends your dictation to ElevenLabs or AssemblyAI with your own API key. Until you pick one in Settings › Dictation and save a key, your voice stays on your iPhone.

SPANISH THE WAY WE WRITE IT IN ARGENTINA AND URUGUAY

A Spanish typing model is built from books, and books are written with tú. So the keyboard turns "queres" into "quieres" and "decime" into "decirme". Turn on Spanish with vos and the keyboard knows vos when you tap and when you swipe: "tenés", "podés", "mirá", "fijate", "contame". It also knows the words the Spain and Mexico lists don't have, like "laburo" and "quilombo".

No opening ¿ and ¡ makes dictation write Spanish the way people text it: "Cómo estás?" and "Qué bueno!".

FOLDED AND UNFOLDED

On an iPhone Duo your thumbs land in different places on the cover screen and on the inner screen. Gontex learns how you tap on each one separately, so what it learned unfolded doesn't hurt your typing when the iPhone is folded. On the inner screen the keyboard splits in two, with each half under a thumb.

SMALL THINGS I WANTED

Pull down on the keyboard to undo an autocorrect. Swipe the space bar to delete a word.

PRIVATE BY DEFAULT

There is no account, no ads, no analytics and no tracking. What you type and say stays on your iPhone, and Gontex only learns single words and where your taps land, never your sentences. The one exception is Remote transcription, which works only after you pick a service and save your own key.

ABOUT FULL ACCESS

Gontex Keyboard asks for Full Access so it can use the microphone you allowed for Gontex and share your settings and dictations with the Gontex app. Unless you use Remote transcription, the keyboard makes no network requests. Typing works without Full Access.

FREE AND OPEN SOURCE

Gontex is free, and its code is public at github.com/mgonto/gontex. Hex is at github.com/anomalyco/hex.

REQUIREMENTS

iPhone with iOS 18 or later. The Multilingual speech model needs an iPhone with 6 GB of memory and a 632 MB download on Wi-Fi. Autocorrect that reads the whole sentence needs the same memory and a 69.5 MB download. Two languages with Apple's speech recognition need iOS 26. Spanish with vos, No opening ¿ and ¡, and both Small things are off until you turn them on in Settings › Labs.
```

## Spanish (Mexico)

Entered since 1.0. App Store Connect's Spanish (Mexico) localization is the one the App Store
shows across Latin America, and its keywords are also searched in the United States store, so
it doubles the keywords. Written with vos, like the app's Spanish.

```text name.es
Gontex: teclado multilingüe
```

```text subtitle.es
Escribí y dictá en dos idiomas
```

```text promo.es
Para quienes escriben y hablan en más de un idioma todo el día. El autocorrector, el deslizado y el dictado leen tus idiomas juntos, y nunca cambiás antes de escribir.
```

```text keywords.es
bilingüe,español,inglés,deslizar,dictado,voz,autocorrector,spanglish,vos,argentina,uruguay,plegable
```

```text description.es
Gontex es un teclado para quienes escriben y hablan en más de un idioma todo el día. La mayoría de los teclados te hacen elegir un idioma antes de escribir, y eso no sirve cuando la mitad de tus mensajes mezclan dos. Gontex lee tus idiomas juntos, toques, deslices o dictes.

Gontex es un fork de Hex, el teclado de dictado de código abierto. Gracias a todos los que hacen Hex. La mayor parte de lo bueno de este teclado es trabajo de ellos, y Gontex sigue incorporando lo que publican. Lo que agregué yo es la parte de vivir en varios idiomas a la vez.

ESCRIBÍ EN TUS IDIOMAS JUNTOS

Elegí tus idiomas una sola vez en Settings › Keyboard › Languages. El autocorrector revisa dos en las mismas teclas, así que una palabra que cualquiera de los dos conoce queda como está y un error se corrige en el idioma que venías usando.

Al deslizar se leen todos tus idiomas a la vez. La barra espaciadora dice "Multi" y nunca cambiás de idioma antes. Funciona con inglés, español, francés, polaco, italiano, portugués y noruego, y con alemán cuando activás German spatial autocorrect en Labs.

El teclado también aprende dónde caen tus pulgares y acerca las teclas a ellos.

DICTÁ EN ELLOS TAMBIÉN

El dictado corre en tu iPhone. El modelo de voz Multilingual entiende 25 idiomas europeos, incluso mezclados en una misma oración, y Gontex lo descarga solo la primera vez que abrís la app con Wi-Fi. Con el reconocimiento de voz de Apple, Gontex escucha la misma grabación en tus dos primeros idiomas y se queda con la mejor versión. El dictado también reconoce los nombres y las palabras que el teclado aprendió de vos.

Si preferís un servicio de voz en la nube, Remote transcription manda tu dictado a ElevenLabs o AssemblyAI con tu propia clave de API. Hasta que elijas uno en Settings › Dictation y guardes una clave, tu voz se queda en tu iPhone.

EL ESPAÑOL COMO LO ESCRIBIMOS EN ARGENTINA Y URUGUAY

Un modelo de escritura en español se arma con libros, y los libros se escriben de tú. Por eso el teclado convierte "queres" en "quieres" y "decime" en "decirme". Activá Spanish with vos y el teclado sabe vos, toques o deslices: "tenés", "podés", "mirá", "fijate", "contame". También sabe palabras que las listas de España y México no tienen, como "laburo" y "quilombo".

No opening ¿ and ¡ hace que el dictado escriba el español como en un chat: "Cómo estás?" y "Qué bueno!".

PLEGADO Y DESPLEGADO

En un iPhone Duo los pulgares caen en lugares distintos en la pantalla de afuera y en la de adentro. Gontex aprende cómo tocás en cada una por separado, así que lo que aprendió abierto no te molesta cuando está cerrado. Adentro el teclado se divide en dos, con una mitad debajo de cada pulgar.

COSAS CHICAS QUE QUERÍA

Tirá el teclado hacia abajo para deshacer una autocorrección. Deslizá la barra espaciadora para borrar una palabra.

PRIVADO DE ENTRADA

No hay cuenta, ni publicidad, ni analíticas, ni seguimiento. Lo que escribís y decís se queda en tu iPhone, y Gontex aprende solo palabras sueltas y dónde caen tus toques, nunca tus oraciones. La única excepción es Remote transcription, que solo funciona si elegís un servicio y guardás tu propia clave.

SOBRE EL ACCESO TOTAL

Gontex Keyboard pide Acceso total para usar el micrófono que le permitiste a Gontex y compartir tus ajustes y dictados con la app. Si no usás Remote transcription, el teclado no hace ningún pedido de red. Para escribir no hace falta.

GRATIS Y DE CÓDIGO ABIERTO

Gontex es gratis y su código es público en github.com/mgonto/gontex. Hex está en github.com/anomalyco/hex.

REQUISITOS

iPhone con iOS 18 o posterior. La app está en inglés. El modelo de voz Multilingual necesita un iPhone con 6 GB de memoria y una descarga de 632 MB por Wi-Fi. El autocorrector que lee la oración entera necesita la misma memoria y una descarga de 69,5 MB. Dictar en dos idiomas con la voz de Apple necesita iOS 26. Spanish with vos, No opening ¿ and ¡ y las dos Cosas chicas están apagados hasta que los actives en Settings › Labs.
```

The app's own screens are in English, so the Spanish text names each switch as the app
shows it.

## What's new

The first version has no What's New field. From 1.1 on it says what changed for the person
typing, a sentence or two per change, in both localizations. The app's own What's new sheet
stays empty in the store build: its lists are Hex's, and one for Gontex needs a picture per
item (`WhatsNew.releases` in `store-brand.py`).

The fields are the newest version's; an earlier version's text stays below it as it was sent.

### 1.2

```text whatsnew
Several languages at once, with nothing to turn on. Swipe in all languages, Two-language dictation, Keyboard words in dictation, Smart context autocorrect, Adaptive touch and Shift key targets are now always on, and their switches are gone from Labs. With two or more languages you can swipe in, the space bar says "Multi", and the first language in Settings › Keyboard › Languages sets the keys.

Remote transcription has no switch either: its services are always listed in Settings › Dictation › Model, and nothing is sent until you pick one and save a key.

Swipe typing now learns how you swipe. Gontex learns where your swipes pass each key and reads your next swipes against that. It learns from what you do with a swiped word: leave it, pick another one from the strip, or delete it and try again. It stays on your iPhone, works while Learn how I type is on, and Reset touch learning in Labs clears it.

On an iPhone Duo, the cover screen and the inner screen now always learn your touches separately, for taps and for swipes. The two Labs switches for this are gone.

Spanish with vos, in Labs, knows the words of an everyday Argentine chat: chau, porfa, finde, laburar and over a hundred more. Swiping writes verbs like venís, decís and salís far more often.

Autocorrect leaves what you typed alone. In English and Spanish, a word it can't read from your taps stays as you typed it, so "aprox" no longer turns into "aproe". A word you dictated or pasted is never corrected. If a correction is wrong, erase just the wrong letters and type yours again: your word stays.

The keyboard leans towards the words you use most. It counts the everyday words you tap and swipe, and when a swipe or a typo could be two words, it prefers the one you use more. The count stays on your iPhone unless you export it. Settings › Privacy shows it and can delete it.

Export and import, in Settings › Labs, puts your settings and what the keyboard learned in a file, to keep or to bring to another iPhone. You choose what goes in.

Two new switches in Labs, both off until you turn them on: Tools in the bar, and Words fix themselves as you type.

Fixed: when you swipe in several languages, everyday words that are also in your Contacts, such as todo, could come out as another word.

Fixed: a tap in the gap between delete and return started a new line. Now it deletes.

Fixed: on an iPhone Duo, taps right after unfolding could type stray letters, and the keyboard could draw the cover screen's keys stretched across the inner screen.
```

```text whatsnew.es
Varios idiomas a la vez, sin activar nada. Swipe in all languages, Two-language dictation, Keyboard words in dictation, Smart context autocorrect, Adaptive touch y Shift key targets ahora están siempre activados, y sus interruptores ya no están en Labs. Con dos o más idiomas en los que podés deslizar, la barra espaciadora dice "Multi", y el primer idioma de Settings › Keyboard › Languages define las teclas.

Remote transcription tampoco tiene interruptor: sus servicios están siempre en Settings › Dictation › Model, y no se manda nada hasta que elijas uno y guardes una clave.

Al deslizar, Gontex ahora aprende cómo lo hacés: por dónde pasan tus trazos en cada tecla, y lee los siguientes contra eso. Aprende de lo que hacés con una palabra deslizada: la dejás, elegís otra de la barra, o la borrás y probás de nuevo. Se queda en tu iPhone, funciona mientras Learn how I type está activado, y Reset touch learning en Labs lo borra.

En un iPhone Duo, la pantalla de afuera y la de adentro ahora siempre aprenden tus toques por separado, al tocar y al deslizar. Los dos interruptores de Labs para esto ya no están.

Spanish with vos, en Labs, conoce las palabras de un chat argentino de todos los días: chau, porfa, finde, laburar y más de cien otras. Al deslizar, escribe mucho más seguido verbos como venís, decís y salís.

El autocorrector no toca lo que escribiste. En inglés y español, una palabra que no puede leer en tus toques queda como la escribiste: "aprox" ya no se convierte en "aproe". Una palabra que dictaste o pegaste no se corrige nunca. Si una corrección está mal, borrá solo las letras equivocadas y escribí las tuyas de nuevo: tu palabra queda.

El teclado se inclina por las palabras que más usás. Cuenta las palabras de todos los días que tocás y deslizás, y cuando un trazo o un error puede ser dos palabras, prefiere la que más usás. La cuenta se queda en tu iPhone salvo que la exportes. En Settings › Privacy la ves y la podés borrar.

Export and import, en Settings › Labs, guarda tus ajustes y lo que aprendió el teclado en un archivo, para tenerlo o llevarlo a otro iPhone. Vos elegís qué incluye.

Dos interruptores nuevos en Labs, apagados hasta que los prendas: Tools in the bar y Words fix themselves as you type.

Arreglado: al deslizar en varios idiomas, palabras de todos los días que también están en tus contactos, como todo, podían salir como otra palabra.

Arreglado: un toque en el espacio entre borrar y return empezaba una línea nueva. Ahora borra.

Arreglado: en un iPhone Duo, tocar justo después de desplegarlo podía escribir letras de más, y el teclado podía dibujar las teclas de la pantalla de afuera estiradas sobre la de adentro.
```

### 1.1

```text
The Multilingual speech model is now the one Gontex uses unless you pick English: it downloads the first time you open the app on Wi-Fi, and Home tells you when it is ready.

Remote transcription can now use AssemblyAI as well as ElevenLabs, and its API key is entered in Settings › Dictation.
```

```text
El modelo de voz Multilingual ahora es el que usa Gontex salvo que elijas English: se descarga la primera vez que abrís la app con Wi-Fi, y Home te avisa cuando está listo.

Remote transcription ahora puede usar AssemblyAI además de ElevenLabs, y su clave de API se carga en Settings › Dictation.
```

## URLs

| Field | Value |
| --- | --- |
| Support URL | `https://gon.to/contact` |
| Privacy Policy URL | `https://gon.to/gontex/privacy` |
| Marketing URL (optional) | `https://github.com/mgonto/gontex` |

Both gon.to pages have to be live before the app is sent to App Review: a reviewer opens them.

## General

| Field | Value |
| --- | --- |
| Primary category | Productivity |
| Secondary category | none |
| Price | Free |
| Availability | Every country and region except China mainland ([why](#before-sending-it-to-review)) |
| Age rating | 4+: every question "None" or "No" (no web access, no user content, no messaging, no ads) |
| Copyright | `2026 Martin Gontovnikas` |
| Version | 1.2 (`version` in `brand.json`) |
| Devices | iPhone |
| Primary language | English (U.S.) |
| Content rights | Contains third-party content, with the rights to it: Hex's code (MIT) and the speech models and word lists, all under open licenses |
| Export compliance | No non-exempt encryption (`ITSAppUsesNonExemptEncryption` is false: HTTPS only) |
| Sign-in for review | Not required: there is no account |

## App Privacy

Hex's labels (Contact Info, User Content, Identifiers, Diagnostics) describe what its Send
feedback form sends. Gontex's store build leaves that form out, so those labels would say Gontex
collects an email address it never asks for.

**Data Not Collected** is what matches the build, and what `PrivacyInfo.xcprivacy` declares
after `store-brand.py`. Apple counts data as collected when it leaves the device for the
developer or for a partner whose code is in the app. Nothing goes to the developer. Remote
transcription sends audio from the iPhone to ElevenLabs or AssemblyAI, whichever the person
picked, under the person's own account and key, with neither service's code in the app.

The cautious alternative, if a reviewer disagrees about Remote transcription: declare
**Audio Data**, used for App Functionality, not linked to the person, not used for tracking,
and add `NSPrivacyCollectedDataTypeAudioData` to the manifest in `store-brand.py`.

## Screenshots

[`screenshots/`](screenshots) holds the 6.9-inch set (1320 × 2868, no alpha channel), in the
order they are uploaded. The slot App Store Connect requires is the 6.3-inch iPhone's
(1206 × 2622), and Apple uses it for every iPhone size that has no set of its own: it gets
this set drawn at 1206 × 2622, nearly the same shape (the stretch is under two pixels of
height). The 6.9-inch slot is optional and gets the files as they are.

They are taken from the Gontex build, so they say Gontex and show its mark: Hex's own App
Store images say Hex in the app, and a reviewer comparing them with the build would see
another app's name.

| File | Screen | Scene |
| --- | --- | --- |
| `1-keyboard.png` | The keyboard, fixing a typo | `full-keyboard-typing` |
| `2-dictation.png` | A dictation just inserted, with Undo dictation | `full-keyboard-inserted-dark` |
| `3-languages.png` | Labs, at Swipe typing in more languages and Spanish with vos | `settings-experiments-on`, scrolled to Languages |
| `4-home.png` | Home | `settings-home` |
| `5-dictation-settings.png` | Settings › Dictation | `settings-dictation` |

To take them again: sign and brand a checkout, build the `HEXMobile` scheme in Debug for the
iPhone 18 Pro Max simulator (the scenes are Debug only), and for each scene

```sh
xcrun simctl status_bar booted override --time 9:41 --batteryState charged --batteryLevel 100 \
  --wifiBars 3 --cellularBars 4
xcrun simctl launch --terminate-running-process booted com.gonto.gex --snap-state <scene>
xcrun simctl io booted screenshot <file>.png
```

`simctl` writes PNGs with an alpha channel, which App Store Connect refuses: draw each into
an opaque bitmap (`CGImageAlphaInfo.noneSkipLast`) before uploading.

## Notes for App Review

```text review
Gontex is a fork of Hex (App Store ID 6836837368), which is open source under the MIT License: github.com/anomalyco/hex. Gontex's code is at github.com/mgonto/gontex. The fork is credited in the description and in Settings › Acknowledgements, which carries Hex's license notice.

What Gontex adds to Hex, always on:
- Swipe in all languages: swipe typing reads every chosen language at once (the space bar says "Multi").
- Keyboard words in dictation: dictation listens for the words the keyboard learned.
- Remote transcription: optional dictation through ElevenLabs or AssemblyAI with the person's own API key. Both are listed in Settings › Dictation › Model; no audio leaves the iPhone until the person picks one and saves a key.
- While Privacy › Learn how I type is on, the keyboard learns where the person taps and swipes each key (apart for a foldable iPhone's two screens) and counts the everyday words they use. It stays on the iPhone unless exported to a file (Settings › Labs).

As switches in Settings › Labs, off by default: Spanish with vos (verb forms and words of Argentina and Uruguay), No opening ¿ and ¡, Pull down to undo autocorrect, Swipe space to delete a word.

To try it: open Gontex and follow the setup, which adds Gontex Keyboard in Settings › General › Keyboard › Keyboards. Then pick English and Español in Gontex › Settings › Keyboard › Languages: a swipe can now be a word of either.

Full Access: the keyboard types without it. It is asked for so the keyboard can dictate with the microphone and share settings with the app. The keyboard makes no network requests unless a Remote transcription service is picked and has a key.

Background audio (guideline 2.5.4): Gontex records in the background; it does not play sound there. The audio background mode keeps the microphone recording a dictation while Gontex is not on screen. Without it, leaving the app or locking the iPhone would cut the dictation off. To see it, once the speech model has downloaded:
1. Open Control Center and tap Gontex's Dictate control (added as under Widgets below). Gontex opens and starts recording.
2. Go to the Home Screen and keep talking. The Dynamic Island, or the Lock Screen, shows the recording and its time.
3. Touch and hold it and tap Done. What was said on the Home Screen is in the text too, which is copied: paste it in Notes.
The Action Button, set to Gontex's Dictate shortcut, records without opening Gontex at all. Keep mic warm (Settings › Dictation › Microphone, off by default) uses the same mode so the keyboard can dictate in other apps. A dictation stops at 60 seconds, and its audio is deleted once it is transcribed. A screen recording made on an iPhone is attached.

Widgets: Gontex has no Home Screen or Lock Screen widgets. Its widget extension holds two things:
- A Control Center control, Dictate with Gontex. To add it: open Control Center, tap + at the top left, tap Add a Control, search for Gontex and tap its Dictate control.
- A Live Activity (Dynamic Island and Lock Screen), which appears by itself while a dictation started from that control, the Action Button, Siri or Shortcuts is recording, with Done and Cancel.

Remote transcription needs an ElevenLabs or AssemblyAI API key, entered in Settings › Dictation under the picked service, and does nothing without one. Everything else can be reviewed without it.

New in 1.2: Two-language dictation, Keyboard words in dictation, Swipe in all languages, Smart context autocorrect, Adaptive touch, Shift key targets and Remote transcription need no Labs switch. Swipes teach the keyboard too. More words in Spanish with vos, two new Labs switches (Tools in the bar, Words fix themselves as you type), a count of the words used most, Export and import, and fixes.

On iPhones with 6 GB of memory, two models download by themselves on Wi-Fi: Multilingual speech (632 MB) and Smart context autocorrect (69.5 MB). The app works without them until then. There is no account or sign-in anywhere in the app.
```

Apple rejected 1.2 (809) on 24 December 2026 over the first two of these: under guideline
2.5.4 it could not find what the `audio` background mode is for, and under 2.1 it asked
whether the app has widgets and how to add them. The mode stays, since recording outside the
app depends on it. Apple asks for both answers in the notes of every version, and for a screen
recording of the background recording made on a physical device, attached to App Review
Information.

## Before sending it to review

1. `https://gon.to/gontex/privacy` and `https://gon.to/contact` both answer, and the policy
   names every service Remote transcription can send audio to.
2. The build was made with `store-brand.py --store` (the version in `brand.json`, Gontex's
   icon and mark).
3. App Privacy is answered as above, and the age rating questionnaire is filled in.
4. The screenshots are uploaded for the 6.3-inch iPhone (the required slot) and the 6.9-inch
   one.
5. The notes above are in App Review Information, with the screen recording attached.
6. China mainland is unticked under Pricing and Availability. With it ticked, Add for Review
   is refused until two declarations under App Compliance are answered (Security Assessment,
   and AI Generated or Synthetic Content), and Apple's notice asks for proof of a completed
   assessment and for filing information that Gontex does not have.
