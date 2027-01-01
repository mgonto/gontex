# Hex

<a href="https://opencode.ai"><picture><source media="(prefers-color-scheme: dark)" srcset="https://opencode.ai/brand/badges/opencode-built-with-g-dark-20.svg"><img alt="Built with OpenCode" src="https://opencode.ai/brand/badges/opencode-built-with-g-light-20.svg" height="20" /></picture></a>

Hex is local voice dictation for Mac, Windows and Linux. Hold a key, speak, and
it pastes.

## This fork (Gontex)

Gontex is a fork of [Hex](https://github.com/anomalyco/hex) that changes the
iPhone keyboard (`ios/`), for people who write and speak in more than one
language all day. It follows upstream's `dev`, and ships as an iPhone app of its
own, Gontex, with its own name, mark and icon
([`docs/testflight-fork.md`](docs/testflight-fork.md#gontex-the-app); the App
Store page is [`ios/store/listing.md`](ios/store/listing.md)). Thank you to
everyone who builds Hex: most of what makes this keyboard good is their work.

What Gontex adds. Some of it is always on; the rest is a switch in Settings ›
Labs that is off until you turn it on:

- **Swipe in all languages** (always on, with Swipe typing). With two or
  more keyboard languages that swipe, for example English and Español, one
  keyboard reads a swipe in all of them: "hola", "thanks" and "gracias" swipe
  one after another with no switching. The space bar says "Multi" instead of
  naming a language; a language that cannot join (another script, or no swipe
  model) keeps its own stop on the space bar. The first language in Settings ›
  Keyboard › Languages gives the keys and leads autocorrect; reorder them there.
  Deep in a stretch of one language (this message and the one before), a
  swipe that could be a word of either goes to that language; a word only the
  other has is still read. With Smart context, a close swipe can switch to its
  second reading when the next word strongly favors it, even at the start of
  a line. Delete takes the change back.
  French, Polish, Italian, Portuguese and Norwegian join while Labs › Swipe
  typing in more languages is on, as it is until you turn it off. See
  [`ios/docs/keyboard.md`](ios/docs/keyboard.md#swipe-typing-settings--keyboard--swipe-typing).
- **Spanish with vos** (Settings › Labs, off by default). Español learns the
  Spanish of Argentina and Uruguay beside the tú it already knows: vos's verb
  forms ("tenés", "querés", "mirá", "decime", "fijate", "sentate"), everyday
  words ("pibe", "laburo", "quilombo", "bondi"), what is said in a chat
  ("chau", "jaja", "porfa", "tranqui", "peli", "seño") and the verbs no
  dictionary has, whole ("bancar", "laburar": "bancame", "laburando").
  "queres" becomes "querés" rather than "quieres", "tenes" gets its accent,
  "decime" and "dejame" stay as typed rather than turning into "decirme" and
  "déjame", "vos sabes" becomes "vos sabés", and swipes write them: one over
  "chau" writes it rather than "chat". Books have a chat least of all, so the
  words one has most ("jaja", "chau", "finde", "laburo", "boludo", "holis",
  "pasame", "bancame") cost what a chat makes of them, not what the books
  count. Tú is untouched. See
  [`ios/docs/keyboard.md`](ios/docs/keyboard.md#spanish-with-vos-settings--labs--spanish-with-vos).
- **It keeps what you typed** (always on). In English and Spanish, a word
  autocorrect can't read from your taps stays as typed: it no longer takes the
  iPhone dictionary's guesses, which made "aproe" of "aprox", "teens" of "tenes"
  and "grazier" of "grazie". A slip in a contraction ("dom't") is still fixed,
  and a name still gets its capital ("mary's"). A word you didn't type (you went
  back to it, dictated it or pasted it) is never corrected, and erasing just the
  wrong end of a correction and typing your letters again keeps your word. A
  space typed right before a period shows at once, as does one typed before
  another word, a tap in the gap between
  delete and return deletes instead of starting a new line, and "aprox." is
  known as an abbreviation. Two words typed in your second language are not
  joined into a word of the first ("con que" stays, where English made
  "connie" of it), and deleting a word you selected no longer leaves a letter
  of the next one you type stuck to the one before. On bilingual keys a
  common two-letter word like "ni" can start a sentence. The strip prefers
  "ahí" to "ahijado" for "ahi", and a tap on the border between Q and W
  takes the language of the preceding words into account. See
  [`ios/docs/keyboard.md`](ios/docs/keyboard.md#words-autocorrect-leaves-alone).
- **Lean towards the words you use most** (always on). The keyboard counts the
  everyday words you tap and swipe, on the iPhone only, and when a swipe or a
  typo could be two words, it leans towards the one you use more; the
  suggestions while you type do too. A word typed right is never changed by it.
  It learns from the swipes you put right as well: the word you keep correcting
  a swipe to gains, and the word swipes keep typing and you keep taking back
  loses ("si" where a swipe wrote "su"). A word you tap in where a swipe was
  wrong counts even when the swipe was never read as it, and so does one you
  fix by hand letter by letter.
  Settings › Privacy lists them under Learn how I type as "Words you use most";
  "Delete what Hex learned" erases the count, and turning Learn how I type off
  stops it. See
  [`ios/docs/keyboard.md`](ios/docs/keyboard.md#lean-towards-the-words-you-use-most).
- **It learns where you tap** (always on, with Learn how I type). The keyboard
  learns where your thumbs land on each key and reads your taps by that. It
  now learns from the taps that say most (a letter autocorrect swapped for
  you, a letter read off the key beside it), a key you plainly miss is reason
  enough to use what was learned, and the border between two keys moves only
  towards the key you were aiming at, by how often you type each. One rule
  for every key, nothing set by hand for any letter. A key aimed a little
  high right after another no longer picks a suggestion. See
  [`ios/docs/keyboard.md`](ios/docs/keyboard.md#adaptive-touch).
- **Dictation learns a name the first time you correct it** (always on, with
  Learn how I type). Correct a name in a dictation once and it is a word of
  your dictionary from then on: dictation listens for it, on the iPhone's
  models and a remote service alike, and spells it your way, and the keys
  never autocorrect it away, complete it and swipe it. Before, a fix had to
  be made twice the same way, and a name the speech model doesn't know is
  heard differently each time. A name is a word your languages' word lists
  don't have, or one written with a capital that is no everyday word; slips
  between everyday words are left alone. The words the keys learn go to
  dictation too (Keyboard words in dictation, below), so both share one set
  of your words. Typing insights lists the names, each with a switch. A later
  dictation that hears the name as something that is no word ("Zorvex" as
  "Sorbex", or as two words that spell it) is written as the name, on the
  iPhone, whichever speech model heard it; a word any of your languages has
  is never rewritten that way. See
  [`ios/docs/dictation.md`](ios/docs/dictation.md#names-you-corrected-with-learn-how-i-type).
- **In-keyboard dictation asks for the microphone before it reads its
  settings** (always on). A dictation read its settings and your learned words
  first; now the microphone is asked for at once and they are read meanwhile.
  That is a small part of the half second between the tap and the first audio
  (3 ms in the simulator, 26 ms the first time a keyboard dictates; not yet
  measured on an iPhone), and the microphone still opens only when you tap or
  hold. Record typing logs writes the new step (`settings`), so a log says what
  it costs on yours. While logging is on, it also records how much audio
  arrived, why a service fell back to the phone and whether a transcript was
  ready to insert. See [`ios/docs/typing-logs.md`](ios/docs/typing-logs.md)
  and [`ios/docs/dictation.md`](ios/docs/dictation.md).
- **Keyboard words in dictation** (always on). The words
  the keyboard learned from you (a name you kept over an autocorrection, a word
  of your own you keep typing) are handed to dictation as words to listen for.
  The keyboard may know thousands and dictation takes 100 hints, so they are
  ranked each time: your Custom vocabulary first, then the keyboard's words no
  dictionary has, the ones you use most and most recently ahead (a word just
  learned starts near the top and stays only if you keep using it), and never
  a token nobody says ("jajaja", "tmb", "holaaa"). See
  [`ios/docs/dictation.md`](ios/docs/dictation.md#keyboard-words-in-dictation).
- **Pull down to undo autocorrect** (Settings › Labs, off by default). When
  space changes a word you meant, pull down from the suggestion bar and lift:
  what you typed comes back, space included, and you keep typing. It is one
  move instead of delete, tap the undo, space, and it works in every keyboard
  language ("tambien " made "también " comes back as typed). From
  [Jex](https://github.com/joelhooks/jex), another fork of this keyboard. See
  [`ios/docs/keyboard.md`](ios/docs/keyboard.md#pull-down-to-undo-autocorrect-settings--labs--typing-off-by-default).
- **Export and import** (Settings › Labs › Your data; nothing to switch on).
  Save your keyboard and dictation data in one file (`.hexbackup`) to keep or
  bring to another iPhone. It includes your settings with their Labs
  switches, the dictation dictionary, the words Hex learned and the ones you
  use most, your typing and dictation corrections, the tap map, the swipe map
  and your emoji. Each has a switch, so you choose what goes in; clipboard
  history and API keys are left out until you turn them on, because the file
  isn't encrypted. Importing shows what the file has beside what this iPhone
  has, replaces only what you leave on, and can be undone for a week. Meetings,
  typing logs and downloaded models stay out of the file. See
  [`ios/docs/settings-and-home.md`](ios/docs/settings-and-home.md#export-and-import-settings--labs--your-data).
- **Remote transcription** (Settings › Dictation › Model). Dictation can be
  transcribed by a speech service instead of the model on the iPhone, with an
  API key of your own that stays in the iPhone's Keychain. There are three
  models from two companies, each company with its own key: ElevenLabs Scribe
  v3, and AssemblyAI's Universal-3.6 Pro and STT-3.7. They are always listed
  in the **Model** menu in Settings › Dictation, after the models on the iPhone,
  and the picked service's key is pasted and saved right under that menu.
  That menu decides what transcribes: "Local · English", "Local ·
  Multilingual", "Remote · Scribe v3", "Remote · Universal-3.6 Pro" or
  "Remote · STT-3.7". Pick a local model to
  keep your voice on the iPhone, and a service to send it again, without
  touching the key. The service is told to expect
  your dictation language and your other keyboard languages, so English and
  Español can be spoken in one dictation, and it gets the same word hints the
  iPhone's model gets. With Scribe, Clean up what I say has the service leave
  out filler words as well, and the words shown while the keyboard records
  come from its streaming model. AssemblyAI is sent the finished recording
  alone, and the words shown while recording stay the iPhone's. Universal-3.6
  Pro answers at once through AssemblyAI's Sync API (the speech model without
  the Dictation API's rewriting, at about half that API's price). STT-3.7 is
  AssemblyAI's newest model and runs only on its pre-recorded API, where a
  recording is uploaded, queued and asked after, so it answers later; Hex
  deletes the transcript and the recording from your AssemblyAI account once
  it has read it.
  AssemblyAI warns that ordinary words among its hints make it write words
  nobody said, so it is sent only the names and terms from your hints, never
  the everyday words Hex learned from your typing.
  Whenever the service can't be reached, the
  iPhone transcribes the recording itself, with the local model picked last.
  Until a service is picked in the Model menu and has a key saved, no audio
  leaves the iPhone. See
  [`ios/docs/dictation.md`](ios/docs/dictation.md#remote-transcription-settings--dictation--model-remote).
- **Two-language dictation, Smart context autocorrect, Adaptive touch and Shift
  key targets, always on**. Upstream has each as a switch in Labs; here they have
  none. Where Apple Speech dictates, it listens in your first two languages and
  keeps the better match; Smart context downloads its 69.5 MB typing model by
  itself on Wi-Fi, on iPhones with 6 GB of memory; and the keys move toward where
  your thumbs land, learned from the words of both languages you type in, while
  Privacy › Learn how I type is on. Settings › Labs ›
  **Reset touch learning** starts your touches over. See
  [`ios/docs/dictation.md`](ios/docs/dictation.md#two-language-dictation-ios-26)
  and [`ios/docs/keyboard.md`](ios/docs/keyboard.md#adaptive-touch).
- **No opening ¿ and ¡** (Settings › Labs, off by default). Dictation leaves
  out the opening marks, so Spanish reads the way people text it: "Cómo
  estás?", "Qué bueno!". The closing marks stay, in every style, and typing on
  the keys is unchanged. See
  [`ios/docs/dictation.md`](ios/docs/dictation.md#no-opening--and--settings--labs--output).
- **Touch learning by screen** (no switch; on an iPhone that folds). Thumbs
  land differently on the cover screen and on the inner screen, so the keyboard
  keeps what it learns about your touches apart for each: Learn how I type's
  tap averages, Adaptive touch's centres and the swipe map. Each screen starts
  from the taps learned before. See
  [`ios/docs/keyboard.md`](ios/docs/keyboard.md#touch-learning-by-screen-and-the-swipe-map).
- **The swipe map** (no switch; on with Privacy › Learn how I type and Swipe
  typing). Swipe typing learns where your swipes pass each key and how widely,
  from swipes alone, and reads your next swipes against that instead of the
  keys as drawn; taps teach it nothing and it teaches taps nothing. It learns
  from what happens to a swiped word: left alone, replaced by another reading
  from the strip, or deleted and swiped or typed again. The last word of a
  message counts once the message is sent, where before it taught nothing
  because no word followed it (a quarter of all swipes). A map is read only
  after about 25 swipes on a keyboard and only while swipes read better with
  it. A foldable iPhone has four maps: taps and swipes, folded and unfolded.
  Reset touch learning clears it. In tests that swipe the way a thumb does it
  changes nothing for a thumb that lands where most do and reads more words
  right for one that lands off-centre; against recordings of real people's
  swipes it is not measured yet. Same section of
  [`ios/docs/keyboard.md`](ios/docs/keyboard.md#touch-learning-by-screen-and-the-swipe-map).
- **Swipe space to delete a word** (Settings › Labs, off by default). A quick
  slide left along the space bar deletes the last word, one word a swipe. With
  two or more keyboard languages it takes the place of the swipe to the next
  language; the swipe right still goes to the one before. See
  [`ios/docs/keyboard.md`](ios/docs/keyboard.md#spaces-full-keyboard).

Not a switch: the speech model is **Multilingual unless you pick English**
(Settings › Dictation › Model; upstream starts on English). Its 632 MB download
starts by itself the first time Gontex opens on Wi-Fi, Home shows it downloading
and then that it is on the iPhone, and the keyboard says "New speech model" with
Open Hex until it is. English, once picked, stays picked. See
[`ios/docs/dictation.md`](ios/docs/dictation.md#multilingual-model-settings--dictation--model-multilingual-ios-18).

Swipe in all languages is also on a branch of its own on top of upstream's
`dev`: `labs-swipe-all-languages`.

Gontex also includes two experiments from Hex for iPhone. Both are off by
default in Settings › Labs.

- **[Meetings](ios/docs/meetings.md)** adds a recorder to Home. Mark moments
  in your notes, search the transcript and tap a timestamp to listen back.
  Transcription runs on your iPhone even if you picked a remote service for
  dictation. Speaker labels and copying meetings to a folder are optional.
- **[Delete slider](ios/docs/keyboard.md#hold-delete-and-slide-full-keyboard)**
  shows a ruler when you hold delete and slide left. The suggestion bar
  crosses out the words you remove. Slide all the way back before lifting
  your finger to restore the original text.

To run it on your own iPhone, sign it with your own Apple team:
`ios/scripts/personal-signing.py <TEAM_ID> <bundle prefix>`, then
`xcodegen generate` in `ios/`. See "A fork on your own iPhone" in
[`ios/docs/build-and-test.md`](ios/docs/build-and-test.md).

## How it works

- hold the shortcut, speak, then let go
- Hex transcribes on your device and pastes into whatever app you're in
- the first run downloads a speech model; after that nothing leaves your machine
- experimental features live in Labs, at the bottom of the sidebar

## What it does

- hold the shortcut to dictate, or set Shortcut mode to Tap to start and stop
  with a press
- the text lands at the cursor in whatever app you're in
- Option-Shift-V pastes the last dictation again (Ctrl-Alt-V on Windows and Linux)
- History keeps your dictations, searchable, for 7 days by default
- Output runs every dictation through steps you choose (word replacements,
  built-in cleanups, your own scripts, an optional OpenCode rewrite), with
  different steps per app or website
- Vocabulary is one list of names Hex should know; Whisper and Qwen3-ASR read
  it while transcribing, Parakeet models read it with Labs › Vocabulary help
  on, and the OpenCode rewrite uses it
- Annotate records the screen while you draw and talk, on macOS, Linux and
  Windows (GNOME Wayland needs Labs › Annotate on GNOME)
- Turn on Labs › Screenshots on macOS to save and copy a still image.
  In stable builds, press ⌘⇧4 and drag to select an area, or press Space
  and click a window. If macOS uses that shortcut, choose another in the Lab.
  In macOS dev builds, **Open capture toolbar** defaults to ⌃⌥⌘1.
  To skip the toolbar, press ⌃⌥⌘2 and drag to **Capture area**, ⌃⌥⌘4
  and click to **Capture window**, or ⌃⌥⌘5 to **Capture full screen**
  on the display under the pointer. **Copy text** (⌃⌥⌘3) also skips the
  toolbar and shows only **OCR** beside the pointer. Press Escape to cancel
  a selection. Hex keeps your saved shortcuts.

  To use Apple's keys instead, go to **Capture → Screenshots → Shortcuts**
  and choose **Set up…** beside **Use macOS screenshot shortcuts**.
  Confirm to use ⇧⌘3 for full screen, ⇧⌘4 for area and ⇧⌘5 for the toolbar.
  The matching macOS shortcuts stay off when Hex quits. Choose **Restore…**
  in the same row to bring back your previous macOS and Hex bindings.
  Hex keeps any shortcuts you changed after setup.

  Click the thumbnail to edit. To hide
  details, select **Redact** and drag over them, then use **Copy**,
  **Send to…**, or **Save as…** (⌘S or the canvas context menu; stills no
  longer show a **Save** button in the toolbar). Still tools also have
  single-key shortcuts: **P** Pen, **A** Arrow, **B** Box, **T** Text,
  **R** Redact, and **C** Crop. **Annotate** on a card or history entry
  opens markup and never starts recording; choose **Narrate** in the editor
  when you want a live narrated Annotate capture of the canvas. The
  original file and the initial clipboard copy still contain the details
  you redact.
  In macOS dev builds, the Lab brings screenshots and Annotate together
  under **Capture** in the sidebar. **History** lists both. Use the
  **Screenshots** and **Annotate** tabs to configure each separately.
  Under **Screenshots → After capture**, choose **Save file**, **Copy
  file**, **Show quick access**, and **Open automatically** (**None**,
  **Markup**, or **Pin**); at least one action must stay on. Saving,
  copying and showing quick access are on by default, and **Open
  automatically** is off. **Copy file** puts the image (and its saved file)
  on the clipboard; with **Save file** off, Hex keeps a private temporary
  file alive while the clipboard references it. **Copy only** skips the
  saved file, quick-access card and history, copying just the image bytes.
  Choose lossless PNG or set the quality for JPEG. Both default to native
  pixels. **Scale Retina to 1x** under Image saves one pixel per point
  without changing recording resolution. For window shots, choose a
  wallpaper or transparent background, padding and shadow. Use PNG to keep
  transparency.
  Area and full-display shots freeze the screens before the picker opens,
  so you can select a tooltip or an open menu. Window shots capture just
  the selected window when you click. In dev builds, turn off **Freeze
  screen** to capture the live display at selection time instead.
  Shots are instant unless you click the timer in the picker. It counts
  down after selection, then captures the live screen. Press Escape to
  cancel. Under **Capture → Screenshots**, set **Timer delay** to 2s
  (default), 3s, 5s, or 10s. **Off** hides the timer button.
  In dev builds, **Toolbar position** puts the capture toolbar at **Top**
  (default), **Bottom**, **Center**, or **None** (**None** hides it while
  dragging an area or picking a window still works). **Show cursor
  coordinates and selection size** adds display-local coordinates in
  points and drag dimensions to the picker, and **Hide desktop icons**
  leaves Finder desktop icons out of still area and display captures
  (window captures and recordings are unchanged; your live desktop is
  untouched). Both are off by default. On stable, Unified capture and
  Auto-close screenshot cards remain separate Labs.
- In macOS dev builds, quick-access cards stack from **Quick access
  corner** (**Bottom left** by default, or another corner) and show
  **Copy**, **Delete…**, **Dismiss**, **Annotate** (or **Open video
  editor** for movies), and **Pin to screen** for stills when hovered or
  focused. **Dismiss** hides the card and preserves saved exports and history.
  A temporary file can expire once the clipboard and other views release it.
  **Delete…** asks before moving the card's file to the Trash, keeping any
  private history copy; **Pin to screen** opens a movable, resizable,
  always-on-top still (movies cannot be pinned).
- In macOS dev builds, **Keep screenshot history** is off by default. When
  on, Hex keeps private local copies and previews of still screenshots, for
  **7 days** by default (**Keep for** 1, 3, 7, or 30 days). Hex removes
  the oldest items first when history exceeds 500 screenshots or 512 MiB. Saved exports
  are separate and are never deleted when history expires or is cleared.
  History covers stills only, not text recognition, recordings, or narrated
  Annotate captures. **Show screenshot history** (⌃⌥⌘6 by default)
  opens a floating panel with the newest screenshot selected:
  arrow keys navigate, Return opens markup, Esc or ⌘W closes, and **Copy**,
  **Annotate**, and the **More** menu offer **Pin to screen**, **Save
  as…**, and **Remove from history…**. Shortening retention asks before
  removing older items; turning history off stops collecting and offers to
  clear private history without touching saved files.
- On macOS, Labs › Screen recording (off by default) records the screen with
  its own **Record screen** shortcut (⌃⌥⌘7 in dev builds, ⇧⌘5 in stable)
  and settings, independent of
  Screenshots and Annotate. Upgrades where recording was already available
  under Screenshots keep it on with the saved shortcut and preferences;
  otherwise it starts off. In dev builds, **After recording** offers **Save
  file** and **Show quick access** by default, plus **Copy file** (copies the
  movie file) and **Open video editor**; at least one must stay on.
  Choose a microphone and whether to record computer audio in the Lab,
  even with the toolbar hidden. Recording settings also cover **Scale Retina
  to 1x**, **Max resolution**, **Frame rate** (30 or 60 fps), **Codec**,
  and **Quality**. In dev builds the **Quick access corner** is shared
  with screenshots. **Send to…** reuses a matching saved movie or exports
  one to the configured folder so the link works after the editor closes.
  If saving or combining audio and video fails, Hex keeps the private
  recording bundle for recovery. It checks for bundles older than 24 hours
  at startup and hourly while any remain.
- On Windows and Linux, turn on Labs › Screen recording (off by default) to
  record independently of Annotate and Screenshots. Use **Start recording**
  and **Stop recording** on the Lab card, or assign a shortcut in the Lab;
  the shortcut starts unbound. On Windows, and on Linux under X11, Hex
  records the display under the pointer; on Wayland it goes through the
  desktop's ScreenCast portal to choose a screen. Hex saves the recording as
  an MP4 in **Saves to** (default `<Pictures>/Hex`). **Microphone** offers
  **None** or **Same as dictation**; with a microphone, Hex adds the audio
  to the MP4 as AAC when it can and otherwise saves a matching `.wav`
  file beside the MP4. In dev builds, **Copy file** copies the saved MP4 to
  the clipboard after saving; saving is required. Windows and Linux have no
  quick-access cards, video editor, encoding settings, or computer audio.
  If saving or adding audio fails, Hex keeps the private recording bundle
  for recovery; bundles older than 24 hours are removed at startup and
  hourly while any remain.
- To copy text in a macOS dev build, press ⌃⌥⌘3 or choose **Text** in
  the picker, then drag across the text. Apple Vision recognizes it on
  your Mac without a separate installation. Hex copies the text without
  saving an image or adding it to History. An empty or failed recognition
  leaves the clipboard unchanged; if you copy something else while Hex is
  reading, it preserves the newer clipboard and keeps the recognized text
  for 30 seconds. Press the Copy Text shortcut again during that time to
  copy the recognized text.
- an authenticated local API and the [TypeScript SDK](sdk/typescript/README.md)
  transcribe with the same model, for your own tools
- Meetings records a call and writes the transcript on macOS, Windows and Linux (off by default)

Output and History:

<img src="docs/images/output.png" width="600" alt="Hex output: the steps every dictation runs, a Try box, and different steps per app">

<img src="docs/images/history.png" width="600" alt="Hex history: past dictations, a search field, and one entry's raw transcript, app, processing and model">

## Speech models

Hex downloads one model the first time it runs and transcribes with it on your
machine from then on. On an English system that's Parakeet Unified English: it
writes while you talk, so the text is ready when you let go. Other languages
start with the model recommended for them. That model also serves meetings and
`hex transcribe`.

Settings' picker offers more, among others:

- Parakeet v3: 25 European languages, and it hears which one you speak
- Cohere Transcribe 2: the fewest wrong words, in 14 languages, with auto-detect and word timing
- Whisper large-v3-turbo: almost any language, and it reads your vocabulary
- Qwen3-ASR 0.6B: Chinese and 29 more, and it reads your vocabulary
- Nemotron 3.5 ASR: writes while you talk, in 27 languages
- Granite Speech 5.0: IBM's model, seven languages, with punctuation
- one-language models: ivrit.ai Whisper for Hebrew, GigaAM v3 for Russian,
  NB-Whisper for Norwegian, KB-Whisper for Swedish, QwenCleo-ASR for Egyptian
  Arabic
- more English models: Parakeet v2 and Underdog Bark 3.0

Add a GGUF model of your own with "Add model file…" in the picker.

## Downloads

Stable is the current release. Dev is the newest build of `dev` and updates
itself from the dev channel. The [changelog](https://anoma.ly/hex/changelog)
says what each release changed.

| Platform | Stable | Dev |
| --- | --- | --- |
| macOS (Apple silicon) | [DMG](https://anoma.ly/hex/download/macos-arm64-dmg) | [DMG](https://anoma.ly/hex/download/dev/macos-arm64-dmg) |
| Windows x64 | [Installer](https://anoma.ly/hex/download/windows-x64-setup) | [Installer](https://anoma.ly/hex/download/dev/windows-x64-setup) |
| Windows ARM64 | [Installer](https://anoma.ly/hex/download/windows-arm64-setup) | [Installer](https://anoma.ly/hex/download/dev/windows-arm64-setup) |
| Linux x86_64 | [Executable](https://anoma.ly/hex/download/linux-x64) | [Executable](https://anoma.ly/hex/download/dev/linux-x64) |
| Linux x86_64 (Debian, Ubuntu) | [.deb](https://anoma.ly/hex/download/linux-x64-deb) | [.deb](https://anoma.ly/hex/download/dev/linux-x64-deb) |
| Linux x86_64 (Fedora, openSUSE) | [.rpm](https://anoma.ly/hex/download/linux-x64-rpm) | [.rpm](https://anoma.ly/hex/download/dev/linux-x64-rpm) |
| Linux ARM64 | [Executable](https://anoma.ly/hex/download/linux-arm64) | [Executable](https://anoma.ly/hex/download/dev/linux-arm64) |
| Linux ARM64 (Debian, Ubuntu) | [.deb](https://anoma.ly/hex/download/linux-arm64-deb) | [.deb](https://anoma.ly/hex/download/dev/linux-arm64-deb) |
| Linux ARM64 (Fedora, openSUSE) | [.rpm](https://anoma.ly/hex/download/linux-arm64-rpm) | [.rpm](https://anoma.ly/hex/download/dev/linux-arm64-rpm) |

Or install with:

- Homebrew: `brew install --cask anomalyco/tap/hex`
- AUR: `yay -S hex-bin`
- install script (Linux): `curl -fsSL https://anoma.ly/hex/install-linux.sh | sh`
- Nix (Linux): `nix profile add github:anomalyco/hex`

## Command line

`hex transcribe meeting.m4a` prints a recording's transcript, whether or not
the app is running. It reads WAV, AIFF, CAF, FLAC, MP3, AAC, Ogg, WebM, MKV, and
MP4/M4A/MOV, including a video's soundtrack. The same `hex` controls the
running app (`hex status`, `hex dictation`, `hex settings`); see
[`docs/cli.md`](docs/cli.md).

On macOS the CLI is inside the app. Homebrew links it for you; otherwise link
it somewhere on your `PATH` that you own:

```sh
ln -s /Applications/Hex.app/Contents/MacOS/hex ~/.local/bin/hex
```

Linux and Windows installs put `hex` on your `PATH`.

## MCP server

Hex includes a built-in local Model Context Protocol (MCP) server. `hex mcp`
speaks MCP over stdio and serves the meetings Hex recorded on this machine,
read-only. It runs against Hex's local data without launching the app, needs no
API key, and sends no audio or text anywhere. Its tools are:

- `list_meetings`: recorded meetings, newest first
- `search_transcripts`: stemmed, fuzzy, BM25-ranked search over transcripts and notes
- `get_transcript`: a meeting as You/Them turns, optionally one time range or speaker
- `get_meeting_notes`: the stored title and summary, when there is one
- `get_chapters`: the topics a meeting moved through, when it has chapters

Each meeting is also a `hex-meeting://<meeting_id>` resource holding its
metadata, notes, and transcript as Markdown. Point an MCP client at it:

```json
{
  "mcpServers": {
    "hex": { "command": "hex", "args": ["mcp"] }
  }
}
```

The tools share their queries with `hex meetings`; see
[`docs/transcript-cli.md`](docs/transcript-cli.md) and
[anoma.ly/hex/mcp](https://anoma.ly/hex/mcp).

More docs are in [`docs/`](docs/README.md).

## Contributing

We don't take pull requests. [Open an issue](https://github.com/anomalyco/hex/issues/new/choose)
describing the bug or idea, and our agents usually turn it around fast.
Diagnoses, redacted logs, or diff snippets are welcome in the issue; if your
analysis shapes the fix, we credit you in the pull request that lands it.

MIT licensed.
