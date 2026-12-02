# Diktování — design

**Stav:** implementováno, čeká ruční ověření (skutečný mikrofon,
`DictationTranscriber`, vložení do jiné aplikace)
**Datum:** 2026-12-02

**Odchylky implementace od tohoto návrhu** (kromě těch vyznačených přímo v
§8 a §9):

- **§4 myš a modifikátory:** cokoli před potvrzením držení — klávesa,
  modifikátor, klik i kolečko — stisk zkazí a mikrofon se neotevře. Po
  potvrzení klik nahrávku zruší jako jiná klávesa, kolečko se ignoruje (dá se
  scrollovat a mluvit). Stisk sledované klávesy, když už je držený jiný
  modifikátor (⇧, ⌃, fn, ⌥ u ⌘ / ⌘ u ⌥), je zkratka a nikdy se nepotvrdí.
- **§5 `prepare(locale:)`:** `SpeechToTextProvider` má navíc
  `prepare(locale:)`, které ověří jazyk a stáhne jazyková data už při
  nastavení diktování, ne až při prvním držení.
- **§8 stahování jazykových dat:** stahuje se na pozadí; že data ještě
  nejsou, se oznámí až držením, které kvůli tomu selže — ne předem.
- **§8 oprávnění:** žádá se o ně i při startu, když konfigurace diktování už
  zapíná (vyznačeno v §8).

## 1. Záměr

Uživatel dnes diktuje skoro všude. V Claude Code to funguje pohodlně: podrží
klávesu, mluví, pustí a text je na místě. Chce totéž v každé aplikaci, s
českým přepisem a bez slovních berliček („ehm“ a vlastních vycpávek).

Diktování je zároveň první krok k novému vymezení czechatoru: z nástroje,
který „mění jen diakritiku“, se stává **pomocník s češtinou v anglickém
počítačovém světě**. Dalším krokem má být náhrada EasyDictu (překlady,
slovník) — samostatný projekt, mimo tento návrh.

## 2. Cíle, ne-cíle, anti-cíle

**Cíle**

- Držením klávesy se nahrává, po puštění se řeč přepíše, vyčistí od berliček
  a výsledek se vloží na místo kurzoru, uloží do schránky, nebo obojí —
  v libovolné aplikaci.
- Přepis lokálně, výchozí služba Apple `DictationTranscriber` (framework
  Speech), čeština, s interpunkcí.
- Berličky se mažou podle seznamu v nastavení, deterministicky, bez LLM.
- Přepis je za provider rozhraním (jako LLM providery), připraveným na druhou
  službu: Whisper běžící jako
  samostatná služba, ke které czechator dostane jen konfiguraci (adresu).
- README a vymezení czechatoru se přepíšou na „pomocníka s češtinou“.

**Ne-cíle**

- LLM nad přepisem. Uživatel výslovně nechce opravy přeřeků ani uhlazování:
  stačí smazat berličky a mít interpunkci.
- Implementace Whisperu. Jen rozhraní, do kterého ho jde později doplnit.
- Automatické učení berliček. Nejdřív seznam; učení až podle zkušenosti.
- Překlady a slovník (náhrada EasyDictu) — další projekt.
- Diktování na macOS starším než 26 (viz §8).

**Anti-cíle**

- Mikrofon zapnutý mimo diktování: běžný stisk klávesy nebo zkratka nesmí
  otevřít mikrofon (oranžová tečka, přepnutí AirPods do hovorového profilu).
- Ztracená první slova bez varování: uživatel musí poznat, kdy už se nahrává
  (§4, §10).
- Diktování spuštěné omylem při klávesové zkratce (držím ⌘, mačkám C).
- Přepis, který odejde z Macu bez vědomí uživatele: služba Apple musí běžet
  na zařízení.
- Rozbitá stávající oprava diakritiky: dvojí ťuknutí a hotkey musí fungovat
  dál beze změny.

## 3. Přístupy (zvažované, vybraný)

Pro přepis byly tři cesty k Whisperu:

1. **Whisper jako lokální HTTP služba** (whisper.cpp `whisper-server`, API
   kompatibilní s OpenAI `/v1/audio/transcriptions`) — czechator posílá audio
   jako dnes text Ollamě; model spravuje uživatel. **Vybráno jako budoucí
   druhá služba**, teď se jen připraví rozhraní.
2. Whisper přímo v aplikaci (WhisperKit) — velká závislost, aplikace by si
   spravovala GB modelů. Zamítnuto.
3. Volání `whisper-cli` pro každý diktát — model se pokaždé načítá znovu,
   sekundy čekání. Zamítnuto.

Výchozí a jedinou implementovanou službou je **Apple `DictationTranscriber`**:
na Macu uživatele (macOS 27.2.1) češtinu podporuje, běží lokálně a nic se
nestahuje navíc. Novější `SpeechTranscriber` češtinu nemá; starší
`SFSpeechRecognizer` ji má, ale `DictationTranscriber` je jeho nástupce pro
dlouhé diktáty.

## 4. Spouštění

- **Držení modifikační klávesy** (výchozí pravý ⌘), nezávisle na tom, jestli
  je oprava diakritiky nastavená na hotkey, nebo na dvojí ťuknutí.
- **Mikrofon se otevře až po potvrzení držení**: klávesa musí vydržet
  stisknutá déle než `holdMs` (výchozí 300 ms). Teprve pak se spustí
  nahrávání, zazní krátký zvuk a ikona přejde do stavu nahrávání; uživatel
  mluví až potom (jako v Claude Code). *Rozhodnutí uživatele* — mikrofon
  otevřený při každém stisku by blikal u každé zkratky a přepínal AirPods do
  hovorového profilu; trvale otevřený by svítil pořád. Cena: kdo začne
  mluvit před zvukem, přijde o první slabiky (README, Known limitations).
- Kratší stisk (ťuknutí) mikrofon vůbec neotevře a nechá ho dvojímu ťuknutí.
- **Jiná klávesa nebo modifikátor během držení diktování zruší** — před
  potvrzením se nic neotevře, po potvrzení se nahrávka zahodí a relace
  zruší (`cancel()`). *Upřesněno při implementaci:* myš a modifikátory
  držené předem — viz Odchylky v záhlaví.
- Po puštění: konec nahrávání, přepis, úklid, výstup. *Doplněno po ručním
  testu:* mikrofon nahrává po puštění ještě 250 ms — bez toho se ztrácelo
  poslední slovo.
- Horní mez délky nahrávky (bezpečnost proti zaseknuté klávese); hodnota je
  na builderovi, rozumně jednotky minut.
- Sdílí detekci událostí s `DoubleTapMonitor` (`NSEvent` global + local
  monitor, `flagsChanged`/`keyDown`), proto vyžaduje oprávnění Accessibility
  jako dvojí ťuknutí.

**Souběh s dvojím ťuknutím na stejné klávese:** ťuknutí je kratší než
`maxHoldMs`, držení delší než `holdMs`; výchozí `holdMs` (300) ≤ výchozí
`maxHoldMs` (500) znamená, že stisk mezi 300 a 500 ms je pro obojí. Builder
zajistí, že jeden stisk nespustí obojí: potvrzené diktování ruší rozpracované
dvojí ťuknutí. Konfigurace musí odmítnout `holdMs` > `maxHoldMs`, pokud
diktování a dvojí ťuknutí sdílí klávesu? — ne: delší `holdMs` je v pořádku,
jen se diktování potvrdí později. *Můj návrh:* žádné omezení, jen zmínka v
README.

## 5. Přepis — provider pattern

Stejný vzor jako u LLM: dnes `LLMProvider` (protokol v
`CzechatorCore/Providers`) má implementace `OllamaProvider` a
`OpenAICompatProvider`, vybírá je `Profile.kind` (`ProfileKind`) a skládá je
továrna `makeProvider(_:)` v `AppModel`. Pipeline zná jen protokol, testy
dostanou falešný provider. Přepis řeči to zopakuje 1:1:

| LLM (dnes) | přepis (nové) |
|---|---|
| `protocol LLMProvider` | `protocol SpeechToTextProvider` |
| `OllamaProvider`, `OpenAICompatProvider` | `AppleDictationProvider`; později `OpenAICompatSpeechProvider` |
| `ProfileKind` (`ollama`, `openai-compat`) | `TranscriberKind` (`apple`; později `openai-compat`) |
| `Profile` (endpoint, model, timeout, apiKey) | `TranscriberConfig` (kind; později endpoint, model, timeoutSeconds, apiKey) |
| `makeProvider(_:)` | `makeTranscriber(_:)` |
| `ProviderFailure` → `ErrorMessages` | `TranscriptionFailure` → `ErrorMessages` |

Na rozdíl od LLM, kde jde dovnitř hotový text, přepis dostává audio
průběžně, dokud uživatel drží klávesu. Proto provider vrací **relaci**:

```swift
public protocol SpeechToTextProvider: Sendable {
    /// Připraví přepis (oprávnění, jazyk, jazyková data) a otevře relaci.
    func start(locale: Locale) async throws -> any TranscriptionSession
}
// Odchylka: navíc `prepare(locale:)` — viz Odchylky v záhlaví.

public protocol TranscriptionSession: Sendable {
    func append(_ chunk: AudioChunk)          // volá se během držení
    func finish() async throws -> String      // puštění klávesy → text
    func cancel()                             // zkratka / krátký stisk
}
```

- `AudioChunk` je neutrální typ (vzorky PCM + vzorkovací frekvence), aby
  rozhraní nezáviselo na AVFoundation a falešný provider v testech byl
  triviální. Převod na `AVAudioPCMBuffer` je uvnitř Apple provideru.
  *Moje volba.*
- **`AppleDictationProvider`** — `DictationTranscriber` přes
  `SpeechAnalyzer`, lokálně, s interpunkcí. Streamuje: přepisuje už během
  držení, `finish()` jen dokončí poslední úsek. `@available(macOS 26, *)`.
- **Budoucí `OpenAICompatSpeechProvider`** (Whisper jako služba, např.
  whisper.cpp `whisper-server`) — relace jen sbírá audio a po `finish()` ho
  pošle jako WAV na `endpoint` (`/v1/audio/transcriptions`, multipart).
  Konfigurace je **jen adresa služby**, model, timeout a volitelně
  `apiKey` jako `SecretRef` — stejně jako LLM profil. Pro takové dávkové
  služby bude společný adaptér `BufferedTranscriptionSession` (sbírá
  `AudioChunk`, při `finish()` zavolá jednorázové
  `transcribe(audio:) async throws -> String`), takže nová služba
  implementuje jen tu jednu metodu. Ten adaptér se teď **nepíše**; vznikne
  s první dávkovou službou.
- **Přidání Whisperu později** = nový case v `TranscriberKind`, nová
  implementace, jedna větev v `makeTranscriber`, klíče v `TranscriberConfig`
  a v ukázce konfigurace v README. Nic dalšího (spouštění, úklid, výstup) se
  nemění.

Chyby: `TranscriptionFailure` s kategoriemi *oprávnění odmítnuto*, *jazyk
nepodporován*, *jazyková data se stahují*, *nedostupné na této verzi macOS*,
*služba nedostupná / timeout* (ta poslední až pro HTTP službu). Oznámí se
stejnou cestou jako dnešní chyby opravy a **nic se nevloží ani nezapíše do
schránky**.

**Prázdný výsledek není chyba.** *Moje volba.* Když po přepisu a úklidu
nezbude žádný text (nic neřekl, jen berličky, váhavé krátké držení, pomalé
druhé ťuknutí mezi `holdMs` a `maxHoldMs`), diktování skončí tiše jako
zrušené: žádná notifikace, žádný chybový stav, žádný záznam v historii, nic
do schránky. Jen ikona se vrátí do klidu a zazní koncový zvuk. Výsledek
pipeline proto rozlišuje `text`, `cancelled` a `failed`.

## 6. Úklid berliček

- Seznam slov a frází v nastavení, výchozí: `ehm`, `eh`, `hm`, `hmm`, `eee`.
  *Můj návrh* výchozího seznamu; uživatel si doplní vlastní.
- Mazání bez ohledu na velikost písmen a diakritiku (`fold`), jen celá slova a
  fráze na hranicích slov.
- Po smazání se srovná, co by zůstalo rozbité: zdvojené mezery, osiřelá čárka
  („ehm, zítra“ → „zítra“), velké písmeno na začátku věty („Ehm zítra“ →
  „Zítra“). Přesná pravidla jsou na builderovi; testy je musí ukázat.
- Žádné LLM, žádné jiné změny textu.

## 7. Výstup

Volba v nastavení, výchozí **obojí**:

| volba | co se stane |
|---|---|
| `cursor` | text do schránky, `Cmd+V` do aplikace s fokusem, pak se schránka vrátí do předchozího stavu |
| `clipboard` | jen do schránky |
| `both` | do schránky a `Cmd+V`; text ve schránce zůstane |

`Cmd+V` se posílá jako syntetická událost (`CGEvent`), což vyžaduje
Accessibility. Když vstupní pole nemá fokus, aplikace vložení ignoruje; to se
nedá zjistit, zůstává to jako omezení (README).

## 8. Platforma a oprávnění

- `DictationTranscriber` existuje od macOS 26. Balík má dnes minimum macOS
  14. *Moje volba:* minimum se nemění; na macOS < 26 je diktování v
  nastavení nedostupné s vysvětlením, oprava diakritiky funguje dál.
- Nová oprávnění: mikrofon (`NSMicrophoneUsageDescription`) a rozpoznávání
  řeči (`NSSpeechRecognitionUsageDescription`), česky, v
  `Resources/Info.plist`. Žádá se o ně až při zapnutí diktování, ne při
  startu aplikace.

  *Upřesněno při implementaci:* „při zapnutí“ znamená každé nastavení
  diktování, které ho najde zapnuté — po uložení nastavení se zapnutým
  diktováním, ale i při startu aplikace (a při znovunačtení konfigurace),
  když je diktování zapnuté už v konfiguraci (třeba ručně) a systém se na
  oprávnění ještě nikdy neptal. Jinak by ručně zapnuté diktování nemělo jak
  o oprávnění požádat. Dokud je diktování vypnuté, nežádá se nikdy;
  oprávnění už odmítnuté se znovu nežádá (to jde jen v Nastavení systému),
  menu jen řekne kde.
- Jazykové prostředky pro češtinu může systém poprvé stáhnout
  (`AssetInventory`); stav stahování se oznámí, diktování do té doby
  nedostupné. *Odchylka:* oznámí se až držením, které selže (viz Odchylky v
  záhlaví).

## 9. Konfigurace

Nový klíč nejvyšší úrovně, výchozí vypnuto:

```yaml
dictation:
  enabled: false
  modifier: rightCommand     # rightCommand | leftCommand | rightOption | leftOption
  holdMs: 300                # jak dlouho držet, než se diktování potvrdí
  output: both               # cursor | clipboard | both
  locale: cs-CZ
  transcriber:
    kind: apple              # apple (zatím jediná hodnota)
  fillers: [ehm, eh, hm, hmm, eee]
```

*Doplněno při implementaci:* klíč `sound: true` (`true | false`) vypíná
zvuk na začátku i na konci; ikona stav ukáže vždy (§10).

Budoucí Whisper služba by vypadala takto (teď neplatné, `kind` mimo `apple`
konfigurace odmítne se srozumitelnou chybou):

```yaml
  transcriber:
    kind: openai-compat
    endpoint: http://localhost:8080
    model: large-v3-turbo
    timeoutSeconds: 30
```

Starý konfig bez klíče se načte s výchozími hodnotami.

**Chybná sekce `dictation` vypne jen diktování.** *Moje volba*, plyne z
anti-cíle „rozbitá oprava diakritiky“: dnes každá chyba dekódování
(`ConfigStore.load()` → `validate()`) zastaví celou aplikaci i CLI
`czechator fix`. Sekce `dictation` se proto dekóduje a validuje zvlášť; při
chybě je diktování vypnuté, chyba se ukáže v menu a v nastavení (jako dnešní
problém při startu), oprava diakritiky i CLI běží dál. Při uložení z
nastavení se chybná sekce nepřepíše bez vědomí uživatele. Nastavení dostane
novou záložku **Diktování** se stejnými volbami (zapnout, klávesa, výstup,
seznam berliček jako u slovníku).

## 10. Zpětná vazba během diktování

Ikona v menu baru ukáže stav nahrávání (nový stav vedle `idle`/`working`).
Zvuk při startu je **povinný signál „teď mluv“** (mikrofon se otevírá až po
potvrzení, §4); zvuk při konci také. Výběr zvuků je na builderovi
(systémové, krátké); vypnout jde jen zvuk, ikona stav ukáže vždy.
Historie v menu zaznamená i diktáty (náhled textu); „vrátit“ u nich znamená
dát text znovu do schránky.

## 11. Nové vymezení czechatoru (README)

- Úvod: pomocník s češtinou na Macu — oprava diakritiky ve schránce a
  diktování.
- Sliby po funkcích, ne globálně: oprava diakritiky si ponechává svou
  verifikaci a všechny současné záruky (platí dál); diktování žádnou takovou
  záruku nemá — přepis je, jaký je, mažou se jen berličky. *Moje volba:*
  stávající záruky opravy diakritiky nerušit, jen přestat tvrdit, že
  czechator jako celek nikdy nemění nic jiného než diakritiku.
- Projít všechna *never/only/nothing else* tvrzení (Not in scope, How it
  protects your text, Features, Known limitations) — každé buď omezit na
  opravu diakritiky, nebo zrušit.
- Known limitations pro diktování: anglické výrazy v české větě přepis často
  zkomolí; žádné opravy přeřeků; vložení nefunguje do polí bez fokusu a do
  zabezpečených polí; jen macOS 26+; první spuštění může stahovat jazyková
  data; kdo začne mluvit dřív než zazní startovní zvuk, přijde o první
  slabiky.

## 12. Testy

TDD tam, kde je logika bez hardwaru:

- detektor držení (stav: stisk → potvrzení po `holdMs` → puštění; zrušení
  jinou klávesou; krátký stisk = ne-diktování; souběh s dvojím ťuknutím);
- úklid berliček (slova, fráze, diakritika, velikost písmen, čárky, mezery,
  velké písmeno na začátku);
- výstup podle volby (cursor/clipboard/both, obnova schránky) přes testovací
  náhradu schránky a vkládání;
- konfigurace (round-trip, starý konfig bez klíče, neplatné hodnoty);
- diktovací pipeline přes falešný `SpeechToTextProvider` (zrušení, chyba,
  prázdný text → nic se nevloží; audio dorazí do relace celé a ve správném
  pořadí);
- `TranscriberConfig` (výchozí `apple`, neznámý `kind` odmítnut se
  srozumitelnou chybou);
- stav formuláře nastavení jako u `SettingsFormState`.

Skutečný mikrofon, `DictationTranscriber` a vkládání do jiné aplikace se
ověří ručně (a snímkem obrazovky), ne unit testem.

## 13. Co je na builderovi

Formát a délka vyrovnávací paměti audia, horní mez délky nahrávky, zvuky,
přesná pravidla úklidu po smazání berličky, rozvržení záložky, rozdělení do
souborů. Daná je jen hranice: protokoly `SpeechToTextProvider`,
`TranscriptionSession`, `AudioChunk`, `TranscriberConfig`,
`TranscriptionFailure`, úklid berliček a detektor držení patří do
`CzechatorCore` (testovatelné bez hardwaru, bez AVFoundation);
`AppleDictationProvider`, nahrávání mikrofonu a vkládání `Cmd+V` do
`CzechatorApp`. CLI diktování nemá.
