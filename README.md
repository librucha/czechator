# Czechator

A Czech helper on the Mac. It does two things, and they make very different
promises:

- **Diacritics correction.** Restores Czech diacritics in whatever is on your
  clipboard — press a hotkey, paste the fixed text. Checked before anything is
  written, unless a profile switches verification off.
- **Dictation.** Hold a key, speak Czech, release: the transcript is pasted at
  the cursor, left on the clipboard, or both. Off by default, macOS 26 or
  newer, app only. Nothing checks it.

Czech text typed without diacritics ("Prilis zlutoucky kun" instead of "Příliš
žluťoučký kůň") is everywhere: chat messages, commit messages, notes written on
a foreign keyboard. Czechator sends that text to a language model and puts the
corrected version back on your clipboard.

The point of the correction is what it does **not** touch. If the clipboard
holds JSON, XML or HTML, only the text nodes are corrected — keys, tags,
attributes, indentation and formatting come back byte-for-byte identical. And,
with verification on, nothing is written back at all unless it passes.

Dictation has none of those guarantees. It writes what macOS's on-device
recogniser heard, punctuation included; the one thing czechator does to the
transcript is remove the filler words you list (`ehm`, `hm`, …) and tidy the
commas, spaces and capitals they leave behind. No language model sees it, so
nothing rewords it — and nothing verifies it either. See
[Dictation](#dictation).

```
$ echo 'Prilis zlutoucky kun upel dabelske ody.' | czechator fix -
Příliš žluťoučký kůň úpěl ďábelské ódy.

$ echo '{"popis":"Vcera jsem koupil novy pocitac.","id":"abc"}' | czechator fix -
{"popis":"Včera jsem koupil nový počítač.","id":"abc"}
```

## How the correction protects your text

Everything in this section is about the diacritics correction. Dictation goes
through none of it.

A language model asked to "fix the diacritics" will happily do more than that.
During development `gemma3:4b` turned *"schůzka se koná v úterý"* into *"schůzka
se koná ve středu"* — it changed the day of a meeting. Czechator caught it and
left the clipboard alone.

By default the guarantee is a single invariant, checked before anything is
written:

```
fold(output) == fold(input)
```

where `fold` strips Czech diacritics. If the model changed a word, the casing,
the whitespace, the structure, or added a comment of its own, the two sides
differ and the result is refused.

A profile may relax this. In **Drobné opravy** and **Korektura** the model is
also allowed to fix typos, punctuation and capitalization, and the check becomes
a per-word edit budget: no word may change by more than its allowance. That is a
weaker guarantee — it bounds how much was rewritten, it does not prove that
nothing was. Every shipped profile stays strict; relaxing it is a deliberate
choice per profile.

**With verification on, when the correction cannot do the job safely it does
nothing at all and tells you why** — a correction never leaves your clipboard
worse than it was.

A profile can also switch verification off entirely. That is a different thing
from relaxing the budget: it removes the check altogether, so whatever the
model returns is written back unexamined — a rewritten sentence, a dropped
word, a swallowed non-breaking space, anything the model does reaches the
clipboard as-is. Every shipped profile keeps verification on; turning it off
is a deliberate choice per profile, for a model you already trust completely.

Your [personal dictionary](#personal-dictionary) is applied to the model's
answer before the check. Its rules may change diacritics only, so they never
change what the check accepts or refuses; with verification off they still
apply. Where a rule applies, it overrides the model — except over accents you
typed yourself, which it leaves alone.

## Features

- **Two ways to trigger a correction** — a global hotkey (`Cmd+Ctrl+D` by
  default), or a double tap of the right ⌘ that takes no shortcut away from
  anything.
- **Structure-aware.** Plain text, Markdown, JSON, XML and HTML. In structured
  formats only text nodes are corrected; the document is reassembled from the
  original bytes around them.
- **Verification before every correction is written.** With it on, nothing
  unverified from the model reaches the clipboard. A profile can switch it off,
  deliberately and per profile.
- **Local first.** The correction runs against [Ollama](https://ollama.com) on
  your machine, so the clipboard never leaves it. Any OpenAI-compatible API
  works too. Dictation uses Apple's on-device recogniser; there is no server
  option for it yet.
- **Rich clipboard preserved.** An HTML clipboard is written back as both HTML
  and plain text, so pasting into Word keeps the formatting.
- **Hold-to-dictate** (macOS 26+, off by default). Hold a modifier (right ⌘ by
  default), wait for the start sound, speak Czech, release. The microphone
  opens only once the hold is confirmed, so a tap, or a shortcut whose second
  key or click comes within `holdMs`, never opens it. Filler words are removed
  and what they leave behind is tidied — commas, spaces, and the capital of the
  word that now starts a sentence; nothing else in the transcript is changed,
  and nothing in it is checked.
- **Menu bar app** with run state, history and undo — click a history entry to
  put the original text back on the clipboard (for a dictation, the dictated
  text).
- **Personal dictionary.** Terms the model keeps getting wrong — `google docs`
  turned into `google dočš`, a name without its accents — are written once in
  the settings and fixed wherever the model gets them wrong. Rules change
  diacritics only, and never accents you typed yourself.
- **Tunable segmentation.** URLs, e-mails, code spans and fenced blocks are
  skipped by default; the rules live in the config file, not in the source.
- **Debugging built in.** `czechator segments` shows exactly what would be sent
  to the model, and why anything was left out.
- **CLI as a first-class citizen.** `git diff | czechator fix -` works, and the
  core is free of AppKit so it can be ported off macOS.

### Not in scope

The correction never translates, never reformats, never reorders and never
swaps a word for a synonym — in any mode. By default it adds accents and nothing
else; a profile can additionally allow typos, punctuation and capitalization to
be fixed, bounded per word. See [Correction modes](#correction-modes).

Dictation does not fix slips of the tongue, does not smooth the wording, and no
language model touches the transcript: apart from removing the fillers you
list and tidying up after them, it is written as recognised. It is Czech only
and app only — the CLI has no dictation — and Apple's recogniser is the only
transcriber so far.

## Requirements

- macOS 14 or newer for the diacritics correction; macOS 26 or newer for
  dictation (on older systems the dictation tab of the settings is disabled
  and says why — the correction is unaffected)
- Swift 6.0 toolchain (Xcode or just the Command Line Tools — `xcode-select
  --install`)
- [Ollama](https://ollama.com) with a small instruct model (for the correction;
  dictation does not use it)

## Install from source

```bash
git clone https://github.com/librucha/czechator.git
cd czechator

ollama pull qwen3:4b-instruct     # ~2.5 GB
make install                      # app to /Applications, CLI to ~/.local/bin
```

Then open `/Applications/Czechator.app`. It has no Dock icon — look for it in
the menu bar. macOS will ask once for permission to show notifications.

Copy some Czech text without diacritics, press `Cmd+Ctrl+D`, and paste.

Dictation starts switched off; turn it on in the **Diktování** tab of the
settings — see [Dictation](#dictation).

Without a signing certificate the build is ad-hoc signed, and macOS then sees a
different application on every build. `make install` clears the app's
Accessibility record for you in that case, because the stale one would otherwise
sit in the list looking granted while pointing at a binary that no longer exists
— the double tap and dictation would then do nothing at all, silently. Run
`make reset-accessibility` on its own if you ever need to.

With a Developer ID certificate in your keychain the signature stops changing,
`make install` leaves the permission alone, and you grant it once. See
[Signing](#signing).

### Just the CLI

```bash
make install-cli                       # to ~/.local/bin
make install-cli BINDIR=/usr/local/bin # somewhere else (may need sudo)
```

`make install-cli` warns if the target directory is not on your `PATH`.

### Signing

`make app` and `make install-cli` sign with the first *Developer ID Application*
identity they find in your keychain, and fall back to an ad-hoc signature when
there is none. Nothing to configure — check what it picked:

```bash
security find-identity -v -p codesigning   # what is available
make app                                   # prints the identity it used
```

Override with `make app SIGN_ID="Developer ID Application: Name (TEAMID)"`, or
force the fallback with `SIGN_ID=-`.

The identity is worth having because macOS keys both the Accessibility
permission and the Keychain ACL on the code signature. Ad-hoc signing produces a
new one every build, so both have to be granted again every time; a Developer ID
does not change, so both survive. Switching to one costs granting each of them
one final time.

Getting the certificate, with no Xcode required: create a CSR in Keychain Access
(*Certificate Assistant → Request a Certificate From a Certificate Authority*,
saved to disk), upload it at *developer.apple.com → Certificates* as **Developer
ID Application** with profile type **G2 Sub-CA**, download and double-click the
`.cer`. Back up the private key — without it the certificate is worthless, and a
team is limited to five.

Two things that break signing after that, both with the same unhelpful
`errSecInternalComponent`:

- **Do not set the certificate to *Always Trust* in Keychain Access.** That makes
  macOS treat the leaf as a trust anchor, and `codesign` then refuses because a
  leaf is not a self-signed root. Trust must stay at *Use System Defaults*.
- **The *Developer ID Certification Authority (G2)* intermediate has to be in
  your login keychain.** The copy macOS ships in `SystemRootCertificates.keychain`
  serves as an anchor but is not used to build the chain. Download it from
  [Apple](https://www.apple.com/certificateauthority/) and double-click it.

Verify what you got:

```bash
codesign -dv --verbose=2 build/Czechator.app
```

Three `Authority=` lines — the identity, the Developer ID CA and Apple Root CA —
mean the chain is complete.

The build is signed but **not notarized**, so `spctl` rejects it as
`Unnotarized Developer ID`. That is harmless here: a locally built app carries
no quarantine attribute and Gatekeeper never evaluates it. It is what would have
to change before handing the `.app` to someone else.

### Building without installing

```bash
make build     # both targets
make test      # 567 tests
make icon      # build/Czechator.icns from img/exports/AppIcon.appiconset
make app       # build/Czechator.app
make fixtures  # regenerate the embedded fixtures after editing Fixtures/
```

Tests run through `make test`, never bare `swift test`: with only the Command
Line Tools installed, `Testing.framework` sits outside the default search paths
and the Makefile supplies the flags.

## Tuning

`czechator fix --debug` prints what went to the model and what came back, on
stderr, so a refused run shows the actual answer instead of just a count:

```
$ echo 'Prilis zlutoucky kun.' | czechator fix - --debug
── režim ──
  opravy: Přísný
  ověřování: zapnuto

── dávka (1 položek) ──
  1. posláno: Prilis zlutoucky kun.
     vráceno: Příliš žluťoučký kůň.
     → jen diakritika, v pořádku
```

The header says what the run was judged by, which is the first thing to check
when a correction is refused you expected to pass — or accepted you expected to
be refused.

On a rejection it also points at the first character where the folded forms
diverge. In a tolerant mode it additionally names the word that went over its
allowance and by how much:

```
── ZAMÍTNUTO ──
  originál: schuzka se kona v utery
  model:    schůzka se koná ve středu
  rozdíl:   na pozici 17: „v utery" vs „ve stredu"
  přes rozpočet: „utery" — 4 editů, povoleno 1
```

Five things are worth turning, roughly in order of effect: the **model**
(`profiles.<name>.model`), the **correction mode** (`profiles.<name>.corrections`
— see [Correction modes](#correction-modes)), the **prompt**
(`prompt.override`), the **batch size** (`limits.maxBatchChars` — set it low
while tuning so each line goes on its own), and **what gets sent at all**
(`segmentation`, inspected with `czechator segments --show-skipped`).

Measure rather than guess: `czechator quality` runs the built-in fixtures and
reports three numbers per profile and correction mode — how many came out
exactly right, how many the tool accepted, and how many it refused. They are
different numbers and all three matter.

With no `--corrections` and no `--letter-case` it measures each profile in the
correction mode and under the letter-case policy your configuration actually
uses, so bare `czechator quality` answers "how is what I run doing" rather than
"how is the default doing". `verification` is the one setting it does not take
from the profile — see [Known limitations](#known-limitations).

```bash
czechator quality                                   # the active profile, as configured
czechator quality --profile local --profile claude --corrections all
czechator quality --format md > docs/quality.md     # a table to commit
czechator quality --fixtures-dir ./my-samples       # your own text
```

Two fixture sets ship with the tool and answer different questions. **`clean`**
is correct Czech missing only its accents, so in a tolerant mode it measures how
often the model touches text that was already fine. **`typos`** carries
deliberate mistakes and measures how many the mode actually fixes. A high
refusal count for `typos` under `strict` is the **correct** result, not a
failure: the model cannot fix a typo and still pass exact verification.

> **Running this against a paid API costs money.** There is no confirmation
> prompt and no spending guard — it is a measurement tool and it does what you
> ask. Two built-in sets across three correction modes is 105 measured runs per
> profile, each of which is one or more model calls depending on how the
> samples batch. `--corrections strict` and `--fixtures-dir` with a handful of
> samples keep a trial cheap.

## Which model to use

`qwen3:4b-instruct` is the default, because it is the one you can `ollama pull`.
On the 23-sample suite in `Fixtures/quality/` it got 15 exactly right and 22
past verification. Its misses are almost all a missing `ě`.

**Two models fine-tuned for this tool do better**, and neither needs any change
to czechator — they are trained on its own prompt and wire format:

| model | `quality` exact / verified | p50, 300 chars | use it when |
|---|---|---|---|
| `czechator-gemma3-270m:v1-q8_0` | 18/23, 23/23 | 0.5 s | speed matters: the answer arrives before you reach for paste |
| `czechator-gemma4-e2b:v1-q8_0` | 23/23, 23/23 | 2.1 s | accuracy matters: half the errors of the small one on web text |
| `qwen3:4b-instruct` (default) | 15/23, 22/23 | 1.9–2.7 s | you have not built either of the above |

Measured on an M4 Max with Q8_0 quantization. On a larger held-out set — 500
lines of web text and 297 hand-checked Czech/English workplace messages — the
small model is exact on 37 % and 77 % of lines, the larger one on 54 % and 89 %,
the default on 14 % and 23 %.

They are not on the Ollama registry: **you build them yourself** with the
pipeline in [`llm/`](llm/README.md) — data preparation, an MLX LoRA run (about
1.5 h for 270M, 11 h for E2B on an M4 Max) and the export to Ollama. Both are
diacritics-only (`corrections: strict`); a tolerant mode sends them a prompt
they were not trained on. The fine-tuning adds no safety of its own: words
whose spellings differ only in diacritics (`byt`/`být`) are still guessed from
context, and verification cannot catch a wrong guess there.

A fast and an accurate profile side by side:

```yaml
profiles:
  fast:
    kind: ollama
    endpoint: http://localhost:11434
    model: czechator-gemma3-270m:v1-q8_0
    temperature: 0
    timeoutSeconds: 30
    corrections: strict        # the only mode these models were trained for
  accurate:
    kind: ollama
    endpoint: http://localhost:11434
    model: czechator-gemma4-e2b:v1-q8_0
    temperature: 0
    timeoutSeconds: 30
    corrections: strict
```

`gemma3:4b` was measured too and is **not recommended** — 4/10 exact, 5/10
verified, and its failures included swapping whole words (see above). Nothing
unsafe reaches the clipboard either way, but you get refusals instead of
corrections.

Bigger models should do better. Avoid reasoning models: they emit paragraphs of
deliberation and turn a keystroke into a half-minute wait.

## Configuration

Written to `~/.config/czechator/config.yaml` on first launch, with every default
spelled out so the rules can be edited without reading the source. Unknown keys
you add by hand survive being saved from the settings window, and so does a
`dictation:` section the app could not read (see [Dictation](#dictation)).

```yaml
activeProfile: local

profiles:
  local:
    kind: ollama
    endpoint: http://localhost:11434
    model: qwen3:4b-instruct
    temperature: 0
    timeoutSeconds: 30
    corrections: strict        # strict | minor-fixes | proofread
    editBudget:
      percent: 20              # of each word's length
      minimum: 1               # floor, in edits
    verification: true
  openai:
    kind: openai-compat
    endpoint: https://api.openai.com/v1
    model: gpt-4o-mini
    temperature: 0
    timeoutSeconds: 30
    apiKey: { source: keychain, account: czechator-openai }
    corrections: strict
    editBudget:
      percent: 20
      minimum: 1
    verification: true

hotkeys:
  - shortcut: cmd+ctrl+d
    source: clipboard
    sink: clipboard

trigger:
  kind: combination        # combination | doubleTap
  modifier: rightCommand   # rightCommand | leftCommand | rightOption | leftOption
  intervalMs: 300
  maxHoldMs: 500
  debug: false

limits:
  maxInputBytes: 51200
  maxBatchChars: 1500

segmentation:
  common:
    minLength: 2
    requireLetters: true
    skipPatterns:
      - 'https?://\S+'
      - '\S+@\S+\.\S+'
  html:
    skipElements: [script, style, code, pre, kbd, samp, var]
    skipAttributes: true
    skipComments: true
  json:
    skipKeys: true
    skipValuesForKeys: [id, uuid, url, href, path, type, kind]
  plain:
    skipPatterns:
      - '`[^`]+`'

features:
  preview: false
  history: true
  historySize: 20
  letterCase: preserve   # preserve | segmentStart | model

dictionary: []           # personal dictionary, default empty; rules change diacritics only
# dictionary:
#   - from: google docs
#     to: google docs    # the same text twice protects a term from added accents
#   - from: Ahmadinezad
#     to: Ahmadínežád

dictation:
  enabled: false           # true | false; needs macOS 26 and the app (no CLI)
  modifier: rightCommand   # rightCommand | leftCommand | rightOption | leftOption
  holdMs: 300              # ms held before the microphone opens; 100–2000 — a value
                           # outside is clamped, not refused (other bad values in
                           # this section disable dictation)
  output: both             # cursor | clipboard | both
  locale: cs-CZ            # a locale identifier (cs-CZ, en-US, …); only cs-CZ is
                           # tested. One the system's recogniser does not support
                           # makes every dictation fail with "nepodporuje jazyk";
                           # an empty one disables dictation
  transcriber:
    kind: apple            # apple — on-device; the only value accepted so far
    # Planned, NOT available yet: an HTTP transcription service such as
    # whisper.cpp's whisper-server. Any kind other than apple is refused today,
    # which disables dictation (and nothing else) until it is fixed.
    # kind: openai-compat
    # endpoint: http://localhost:8080
    # model: large-v3-turbo
    # timeoutSeconds: 30
  fillers: [ehm, eh, hm, hmm, eee]   # words or phrases, case and accents ignored
  sound: true              # true | false — start (Tink) and end (Pop) sounds
```

### Correction modes

Three settings, one per profile, each doing one thing. They are per profile
because trustworthiness is a property of the model, not of the tool: a local 4B
model and Claude do not deserve the same latitude.

| setting | what it controls |
|---|---|
| `corrections` | what the model is **asked** for — it picks the prompt |
| `editBudget` | how much is **tolerated** |
| `verification` | whether anything is **checked** |

`corrections` and `verification` are not two steps of one scale. The first
chooses the prompt, the second decides whether the result is inspected at all.

| `corrections` | in the window | the model may also… | checked by |
|---|---|---|---|
| `strict` (default) | Přísný | nothing — accents only | `fold(output) == fold(input)`, exact |
| `minor-fixes` | Drobné opravy | fix typos, spacing, punctuation, capitalization | per-word edit budget |
| `proofread` | Korektura | additionally fix spelling and grammatical agreement | per-word edit budget |

The budget is per **word**, not per segment: a segment-wide allowance grows with
length, so a 300-character paragraph would be permitted enough edits to rewrite
a whole sentence. Each word gets `max(minimum, length * percent / 100)` edits,
counted as Damerau-Levenshtein — two swapped letters cost 1, because that is the
commonest typo there is and scoring it 2 would put it out of reach.

The defaults are tight rather than generous. At 20 % with a floor of 1,
`kndeliky` → `knedlíky` and `bil` → `byl` each land exactly on the allowance.

Switching mode in the settings window pre-fills `(20 %, 1)` for *Drobné opravy*
and `(35 %, 2)` for *Korektura*, once. Tuned numbers are never reset by touching
another control.

**What you give up.** In a tolerant mode the tool can no longer prove that only
diacritics changed — it can only bound how much any single word changed. On a
short word that bound is loose: at `(35 %, 2)` a three-letter word may change
two of its three characters, so `pes` → `kos` passes. There is also no cap on
how many words in a segment may change, so a long paragraph can be reworded a
word at a time within budget. Both are the reason every shipped profile stays
`strict`, and the reason *Korektura* on a small local model is a bad idea.

Segments longer than 2000 characters are compared strictly whatever the mode
says: the alignment is O(n·m) and not worth running on a paragraph that size.

### Letter case

Capitalizing the first word of a sentence is good Czech, and small models do it
whatever the prompt says. But case is not diacritics, and `fold(output) ==
fold(input)` is what proves nothing else changed — so how much freedom the model
gets is a choice:

| `letterCase` | `proc se to stalo v praze` becomes | guarantee |
|---|---|---|
| `preserve` (default) | `proč se to stalo v praze` | intact — case is forced back |
| `segmentStart` | `Proč se to stalo v praze` | only the first letter of a segment may change |
| `model` | `Proč se to stalo v Praze` | given up — `PRAHA` may come back as `Praha` |

A segment is a line of plain text, a JSON string value or one HTML text node —
often a sentence, but not always one, which is why `segmentStart` is a rule about
segments rather than about sentences.

**`letterCase` only acts in `strict` mode.** A tolerant mode asks the model to
fix capitalization, so forcing the original case back would undo the very thing
that was requested. The settings window greys the control out when the active
profile is tolerant.

### Personal dictionary

Some terms a model gets wrong every time: it puts accents into `google docs`
(`google dočš`), or leaves them out of a name it has never seen. The
**Slovník** tab of the settings takes pairs of *zadaný text* → *požadovaný
text*, and czechator writes them into every answer of every model, before the
check:

| rule | the model returned | what is written |
|---|---|---|
| `google docs` → `google docs` | `google dočš` | `google docs` |
| `Ahmadinezad` → `Ahmadínežád` | `AHMADINEZAD rekl` | `AHMADÍNEŽÁD rekl` |

- **Diacritics only.** The two sides must be the same letters apart from
  accents and case; anything else is refused, in the window and in a
  hand-edited file. The same text on both sides protects a term.
- **A match ignores accents and case** and must stand on word boundaries:
  `docs` does not touch `docsy`. A space in a rule also matches a non-breaking
  one. The longer of two overlapping rules wins.
- **Case comes from the answer, accents from the rule** — so strict mode's case
  alignment survives.
- **What you typed yourself is left alone.** If the input already had any
  accent in the matched stretch, the rule does not apply there: the dictionary
  corrects the model, not you.
- **One word is a blunt rule.** It hits every occurrence whatever the context —
  `rad` is *rád*, *řád* and *řad* — so the window warns and suggests a phrase
  (`chce byt` → `chce být`).

The rules live under `dictionary:` in `config.yaml` as `from`/`to` pairs, which
is also the format the fine-tuning pipeline in [`llm/`](llm/README.md) will read
to turn them into training data.

### API keys

Config files hold a *reference*, never the key itself:

```yaml
apiKey: { source: keychain, account: czechator-openai }   # macOS app
apiKey: { source: env, name: OPENAI_API_KEY }             # CLI
```

Enter the key in the settings window and it goes to the Keychain. The key is
read lazily, right before the request is built, so nothing logged or kept in
history can contain it.

### Trigger

There are two ways to start a correction, and they trade off against each other.

**A key combination** (the default) needs no permission and works the moment you
install the app. Its cost is that a global hotkey is unconditional: whatever
combination it registers, it holds in every application, for as long as the app
runs. `Cmd+B` is deliberately not the default for exactly that reason —
registering it would steal "bold" everywhere. Anything that parses works —
`cmd+ctrl+d`, `cmd+alt+k`, `ctrl+shift+p` — and the settings window warns you
about the single-⌘ combinations (`cmd+c`, `cmd+b`, …) that every application
relies on. It cannot warn about the rest: nothing on macOS can enumerate what
other applications have registered.

For a developer that is often still not enough: the combinations worth reaching
are already taken by an editor, a terminal, a launcher, or the keyboard-layout
switcher.

**A double tap of a modifier key** steals nothing, because a single press passes
straight through. Tap right ⌘ twice and the clipboard gets fixed; press it once
and it behaves exactly as it always did. (With dictation on the same key, a
press held on its own past `holdMs` starts a dictation — see
[Dictation](#dictation).)

```yaml
trigger:
  kind: doubleTap          # combination | doubleTap
  modifier: rightCommand   # rightCommand | leftCommand | rightOption | leftOption
  intervalMs: 300          # allowed gap between the two taps
  maxHoldMs: 500           # longer than this counts as holding, not tapping
  debug: false             # log every modifier event with its key code
```

**Upgrading an existing install does not switch this on.** The config file is
written once and from then on overrides the built-in values, so a config that
predates this feature has no `trigger:` block at all and keeps the combination.
Choose the double tap in the settings window, or add the block by hand.

The side matters: `rightCommand` and `leftCommand` are different keys, which is
what keeps `⌘C ⌘V` typed with the left hand from ever looking like a double tap.
A tap only counts if nothing else happened during it — no other key, no other
modifier, and the key released within `maxHoldMs`.

The thresholds are deliberately strict. A false trigger rewrites the clipboard
when you did not ask for it, which is worse than a tap that did not register.

If a double tap does nothing at all, the key codes are the thing to check
first — they are the one part that cannot be verified without your keyboard.
Set `debug: true` under `trigger:`, restart the app, then watch:

```sh
log stream --predicate 'subsystem == "cz.czechator.app"'
```

Right ⌘ should report `keyCode=54`, left ⌘ `55`, right ⌥ `61`, left ⌥ `58`.

Setting `CZECHATOR_TRIGGER_DEBUG=1` does the same thing and is handier when you
run the binary straight from a terminal — but an app launched from the Dock or
by Finder never sees an environment you set in a shell, which is why the config
key is the one that works in the normal case.

It costs the Accessibility permission, which is why `combination` stays the
default. Choose the double tap (or switch dictation on) and save, and macOS
asks there and then — its own dialog, where you accept or decline. The
Accessibility dialog appears at no other time: not on launch, not on opening the
settings window. Dictation's microphone and speech-recognition dialogs follow a
rule of their own, described under [Dictation](#dictation). If you decline, the
menu keeps a button that opens the Accessibility pane, since macOS shows that
dialog only once per application.
There is no silent fallback: if the permission is missing, the menu says so and
nothing is registered, rather than quietly going back to stealing a combination.

### Dictation

Hold a modifier key, wait for the start sound, speak, release — the transcript
lands where `output` says. It is off by default: switch it on in the
**Diktování** tab of the settings, or with `enabled: true` under `dictation:`.
It needs macOS 26 and the app; the CLI has no dictation.

1. **Press and hold** the key (right ⌘ by default). Nothing opens yet. A press
   made while another modifier (⇧, ⌃, fn, or ⌥ for a ⌘ key and ⌘ for an ⌥ key)
   is already down is a shortcut, not a hold, and never opens anything.
2. **After `holdMs`** (300 ms) with no other key, modifier, click or scroll, the
   hold is confirmed: the icon shows an hourglass while the recogniser opens,
   then the microphone opens, the start sound plays (*Tink*) and the menu bar
   icon turns into a microphone. **Speak now** — anything said before the sound
   is not recorded.
3. **Release.** The microphone keeps recording for another 250 ms — the last
   word is usually still being spoken, or still in flight, when the key comes
   up — then stops. The icon shows an hourglass while the transcript is
   finished, fillers are removed, the text is written out and the
   end sound plays (*Pop*). `sound: false` silences both sounds; the icon shows
   the state either way.

The microphone opens only after a confirmed hold. That is the point of the
wait: a microphone opened on every press would light the orange indicator at
every ⌘C and switch AirPods into their headset profile. A tap, or a shortcut
whose second key or click comes within `holdMs`, therefore never opens it. The
price is that you have to wait for the sound — and that a hesitant shortcut,
one held longer than `holdMs` before its second key, does open it (see
[Known limitations](#known-limitations)).

- **Another key or modifier during the hold cancels it.** Before confirmation
  nothing has opened; after it the recording is thrown away, with no sound and
  nothing written. A mouse click counts as another key either way: a ⌘-click
  within `holdMs` never opens the microphone, and a click while recording
  throws the recording away. Scrolling spoils the hold only before
  confirmation; once recording it is ignored, so you can scroll while you
  speak — which also means a slow ⌘-scroll does not stop the recording.
- **A recording stops by itself after 5 minutes** — a safety net for a stuck
  key — and what was recorded is transcribed.
- **Nothing recognised is not an error.** Silence, or nothing but fillers,
  leaves no trace: the end sound plays, but there is no notification, no
  history entry, and the clipboard is untouched. Releasing the key while a
  (rarely) slow start is still under way never opens the microphone and ends
  the same way.
- **A failure writes nothing.** Nothing is pasted and the clipboard is left
  alone; the error shows in the menu, in a notification and in the history,
  like a failed correction. Audio that was recorded but could not be handed to
  the recogniser counts as a failure, not as silence.
- **History.** A dictation appears with a preview; clicking it puts the
  dictated text on the clipboard again.

| `output` | what happens |
|---|---|
| `cursor` | the text goes to the clipboard, marked as transient so clipboard-history tools can skip it, a synthetic ⌘V pastes it into the focused app, and 300 ms later the previous clipboard is put back — unless something else was copied meanwhile |
| `clipboard` | the text goes to the clipboard, nothing is pasted |
| `both` (default) | pasted as with `cursor`, and left on the clipboard |

The paste is a synthetic keystroke: whatever has focus receives it, and
czechator cannot tell whether it landed anywhere.

**Fillers** are removed as whole words or phrases, ignoring case and accents —
`ehm` takes `Ehm` and `EHM` but not `ehmota`. A comma right after a filler goes
with it; the comma before it only when what follows is the end of the text or
`.` `?` `!` `,`. A filler that is a sentence of its own takes its full stop with
it, and at the start of a sentence a capitalised filler passes its capital to
the next word. Case is only ever raised: a lowercase filler never lowercases
what follows.

| dictated | written |
|---|---|
| `Ehm, zítra přijdu.` | `Zítra přijdu.` |
| `ehm Praha je hezká.` | `Praha je hezká.` |
| `Řekl, ehm, že přijde.` | `Řekl, že přijde.` |
| `Přijdu. Ehm. Pak půjdu.` | `Přijdu. Pak půjdu.` |
| `Půjdu, ehm, zítra.` | `Půjdu, zítra.` — see [Known limitations](#known-limitations) |

Text that contains no filler is written byte for byte as recognised.

**Recognition** is Apple's `DictationTranscriber` (through `SpeechAnalyzer`),
on the device, with punctuation on. The first time dictation is set up, macOS
may need to download the Czech speech data; that starts in the background, and
a hold before it finishes reports that the data is still downloading. The
recogniser gets 10 s to start and 30 s to finish a transcript before the
dictation is reported as failed.

**Permissions.** Dictation needs three:

- **Microphone** and **Speech Recognition** are asked for when dictation gets
  switched on — when you save the settings with it on, or at launch (and on
  reload) when the config already enables it, e.g. by hand, and macOS has never
  had an answer. They come after Accessibility, if that is still missing. While
  dictation is off, they are never asked for.
- **Accessibility**, to see the key being held and to send the paste — the same
  permission the double tap uses, asked for the same way.

If one is denied, the menu says where to enable it in System Settings. Granting
it there later is picked up the next time you open the menu or switch to the
app.

**Sharing a key with the double tap works**, with one overlap to know about: a
press that lasts between `holdMs` and `maxHoldMs` (300–500 ms by default)
counts as dictation, not as a tap. A confirmed hold cancels a pending double
tap, so one press never does both — but a slow second tap opens the microphone
and ends as an empty dictation instead of fixing the clipboard. Nothing
enforces a gap; if it bothers you, set `holdMs` above `maxHoldMs` or put
dictation on another key. While a dictation is recording the correction
triggers are ignored, and a hold is ignored while a correction runs.

**A broken `dictation:` section disables dictation and nothing else.** An
unknown transcriber `kind`, a misspelled `modifier`, an empty locale or an
empty filler turns dictation off; the correction and `czechator fix` keep
working. The menu and the dictation tab say what is wrong, saving from the
other tabs leaves the hand-written section as it is, and the dictation tab
offers *Nahradit výchozím nastavením* to replace it with the defaults.

## Tuning segmentation

The rules are in *Settings → Advanced → Segmentation*, and in the config file.
When the tool corrects something it should have left alone, or skips something
it should have fixed, `czechator segments` shows what is actually being sent:

```bash
$ printf '{"id":"x","popis":"Prilis kun na https://example.com"}' \
    | czechator segments - --show-skipped
formát: json
segmentů: 1
1. [19+13] jsonString: Prilis kun na

vyloučené spany:
  [33] https://example.com   <- https?://\S+

aktivní pravidla:
  common.minLength = 2
  common.requireLetters = true
  common.skipPatterns = ["https?://\\S+", "\\S+@\\S+\\.\\S+"]
  json.skipKeys = true
  json.skipValuesForKeys = ["id", "uuid", "url", "href", "path", "type", "kind"]
```

Add a pattern to `segmentation`, re-run, and see the effect immediately — no
rebuild.

## Known limitations

- **The CLI asks for Keychain access the first time.** A key stored from the
  app belongs to the app, and the CLI is a different program as far as macOS is
  concerned, so it prompts once — click *Always Allow*. The terminal blocks
  until you answer. The approval is tied to the code signature: with an ad-hoc
  one a rebuilt CLI asks again every time, with a Developer ID it asks once.
- **Without a Developer ID, the Accessibility permission has to be granted
  again after every build.** It is tied to the code signature, and ad-hoc
  signing produces a new one each time. `make install` then clears the stale
  record for you (`make reset-accessibility` does it on its own), but granting
  it again is yours to do. A Developer ID signature does not change, so the
  permission survives — see [Signing](#signing). This affects the double-tap
  trigger and dictation; the key combination needs no permission.
- **Neither correction trigger fires into a secure input field.** While a
  password field has focus, macOS delivers no key events to any application.
  What dictation does under secure input (a password field, or Terminal's or
  iTerm's *Secure Keyboard Entry*) is unverified — see the dictation
  limitations below.
- **Wrong diacritics are not detected.** Verification proves nothing *but*
  diacritics changed; it cannot prove the diacritics are right. `bít` and `byt`
  fold identically, so picking the wrong one passes. That is a model-quality
  problem, and the reason the model matters.
- **The personal dictionary knows exact forms only.** `Ahmadínežád` does not
  cover `Ahmadínežáda`; every declined form is a rule of its own. A one-word
  rule ignores context and fixes `rad` the same way in every sentence.
- **The personal dictionary leaves alone what it cannot be sure of.** A matched
  stretch whose input already had an accent is not touched, even when that
  accent is wrong. In a tolerant mode, where the model may change the length of
  a segment, a rule applies only where its stretch lines up with the input; a
  match inside text the model rebuilt is left as the model wrote it. A rule
  never spans two segments: in plain text, where every line is a segment, it
  cannot match across a line break.
- **A tolerant mode bounds the damage, it does not prevent it.** The per-word
  budget proves no word changed by more than its allowance — not that no word
  should have changed. Nothing caps how many words in one segment may each spend
  their allowance, so a long paragraph can be reworded a word at a time and pass.
- **With `verification: false`, a swallowed non-breaking space is lost
  silently.** Non-breaking spaces are hidden from the model and restored by
  position afterwards; the check that catches a failed restoration is part of
  verification. Turning verification off turns that off with it. Entities and
  JSON escapes are still protected — those would corrupt the document rather
  than merely lose a character, so they are refused in every mode.
- **`czechator quality` measures again every time; there is no cache.** The
  same profile on the same model is re-asked from scratch on every run, so
  against a paid API a repeated measurement is repeated spend. There is no
  confirmation prompt and no spending guard anywhere in the command — an
  unknown profile, a bad `--format` or an unreadable fixtures directory is
  refused before the first call, but a sweep you meant to run costs what it
  costs.
- **`--model` is sent to every measured profile.** It is a shortcut for
  comparing models, not backends. A matrix that mixes an Ollama profile with an
  OpenAI-compatible one gets one model name pushed into both, and the run fails
  on the second call.
- **Measured comparison is exact equality against the reference.** A legitimate
  different correction of the same typo counts as a miss, and so does a
  different but equally correct comma placement. The number is a floor, not a
  verdict.
- **Measurement forces `verification: true`,** even against a profile that has
  it turned off — without it the *accepted* and *refused* columns would be
  constant. The provenance line says `ověřování vynuceno` when that happened,
  but the profile's own numbers are not what you measured.
- **In a tolerant mode the comparison ignores letter case,** because
  `letterCase` does not act there. A sample that exists to measure a missing
  capital therefore cannot be measured — see `Fixtures/typos/README.md` on
  `09-velke-pismeno`.
- **RTF-only clipboards** are reported as unsupported rather than mangled.
- **Structure that does not parse is refused, not guessed.** JSON with comments
  or a trailing comma, NDJSON, a truncated fragment, and config formats that are
  not supported at all — TOML, INI, YAML, .properties — are declined rather than
  treated as prose, which would let the model rename your keys. Verification
  cannot catch that on its own, because `fold("název") == fold("nazev")`.
  Telling a config file from a note that happens to use labels is a heuristic
  with no exact answer, so it is tuned to err on the side of refusing: a line
  that assigns with `=`, a dotted or underscored key, a `[section]` header or a
  YAML block will be declined even when it was prose.
- **CSV headers are not protected.** A CSV handler is not implemented, so a
  header row is corrected like any other line — `jmeno,prijmeni` becomes
  `jméno,příjmení`.
- **Changing a built-in default does not reach existing installations.** The
  config file is materialized in full on first run and then wins. Rules that
  exist to prevent corruption are therefore kept out of the config entirely.
- **A correction replaces the clipboard silently.** There is no diff preview
  yet; the history in the menu bar is the undo.
- **Distribution needs notarization.** A Developer ID signature is enough on
  your own machine, where a locally built app carries no quarantine attribute.
  Handing the `.app` to someone else would additionally need notarization, which
  this project does not do — `spctl` rejects the bundle as
  `Unnotarized Developer ID`.

Dictation has limitations of its own:

- **The transcript is what the recogniser heard.** Nothing checks it, and
  nothing corrects it: there are no slip-of-the-tongue fixes, and English terms
  inside Czech speech often come out mangled.
- **Speaking before the start sound loses the first syllables.** The
  microphone opens only after the hold is confirmed; the sound is the signal.
- **Releasing mid-word can still cut the word.** Recording runs on for 250 ms
  after release, enough for a word you have just finished, not for one you
  are still saying.
- **A hesitant shortcut or ⌘-click on the dictation key opens the
  microphone.** The hold is confirmed for any press still clean after
  `holdMs`. Hold ⌘ for 400 ms (default `holdMs` 300) and then press C or
  click, and the microphone opens, the start sound plays and the orange
  indicator lights before the recording is thrown away. A slow ⌘-scroll is
  worse: after confirmation scrolling is ignored, so the recording runs on
  until ⌘ is released and is then transcribed — normally silence, which ends
  without a trace, but anything said meanwhile is written out (pasted, with the
  default `output`). A modifier already down when the key goes down spoils the
  press, except the other key of the same pair (left ⌘ while watching right ⌘):
  both set the same flag, and czechator cannot tell them apart.
- **Secure input is unverified.** While secure input is on (a password field
  has focus, or Terminal's or iTerm's *Secure Keyboard Entry* is enabled),
  macOS may hide key presses from czechator. A ⌘ shortcut on the dictation key
  held past `holdMs` can then start a dictation — start sound, orange
  indicator, then an empty, silent result. Nothing is pasted into a secure
  field.
- **The paste needs a focused text field.** A secure field, or a window with no
  focused field, gets nothing, and czechator cannot tell. With `both` or
  `clipboard` the text is still on the clipboard; with `cursor` it is not.
- **The paste is ⌘ plus virtual key 9**, which is V on QWERTY and QWERTZ. On
  Dvorak and other layouts that move V, key 9 is a different letter, and the
  synthetic keystroke may do something other than paste there.
- **`cursor` restores the clipboard only if nothing else was copied within
  300 ms.** The restore puts back every type that could be read as data; what
  an app only promised to provide later, such as a file promise, is lost. An
  app slower than that to read the clipboard would paste the restored content
  instead.
- **Clipboard-history tools may still record dictated text.** In `cursor` mode
  the temporary copy is marked with the nspasteboard.org transient and
  concealed types; a tool that honours them skips it, one that does not still
  sees the text for those 300 ms. With `both` and `clipboard` the text is
  deliberately unmarked — it stays on the clipboard for you, and lands in the
  history like any copy.
- **A comma before a removed filler can survive.** `Půjdu, ehm, zítra.` becomes
  `Půjdu, zítra.` — the comma may belong to the sentence (`Řekl, ehm, že
  přijde.` needs it), and the cleaner cannot tell which. `Ehm...` can leave
  `..` behind, and `To je hm-hm dobré.` becomes `To je - dobré.` — a lone `-`.
- **A slow double tap on the dictation key becomes a dictation.** With both on
  the same key, a press between `holdMs` and `maxHoldMs` opens the microphone
  instead of counting as a tap; nothing enforces a gap between the two values.
- **An audio device change during a hold** (AirPods connecting, say) can end
  the recording early. czechator does not watch for it, so it is not reported
  as a failure.
- **Czech only, macOS 26 or newer, on-device Apple recogniser only.** The first
  use may have to download the Czech speech data, and dictation reports that
  it is downloading until it is done.

## Architecture

```
Sources/
  CzechatorCore/     format detection, segmentation, verification, providers,
                     dictation logic
  czechator/         CLI
  CzechatorApp/      menu bar app, hotkey, clipboard, Keychain, microphone,
                     speech recognition
llm/                 Python pipeline that fine-tunes the czechator-* models
```

`CzechatorCore` never imports AppKit, SwiftUI, Security, Carbon, AVFoundation or
Speech — the clipboard, the hotkey, the Keychain, the microphone and the
recogniser all live in the app shell. The core is therefore portable and every
interesting rule in it is tested headlessly.

Dictation is split along the same line. The core holds what can be decided
without hardware: `DictationConfig`, `FillerCleaner`, `HoldDetector` (a press
becomes a hold, a tap or part of a shortcut — fed events and times, no clock)
and the `SpeechToTextProvider` protocol with its `TranscriptionSession`. The
app holds what touches the system: `AppleDictationProvider` (the only
implementation, `@available(macOS 26, *)`), `MicrophoneCapture`, `HoldMonitor`
(the `NSEvent` monitors that feed `HoldDetector`), and the controller and output
writer that tie them together. The transcriber is chosen by
`transcriber.kind` the way an LLM backend is chosen by a profile's `kind`, so an
HTTP service can be added later as one more implementation.

The central design decision: **handlers report ranges, they never serialize.**
`JSONSerialization` would lose key order and formatting, so a handler only says
"characters 19 to 34 are correctable text" and the document is rebuilt around
those ranges from the original string. Everything outside them is untouched by
construction rather than by care.

[`docs/design.md`](docs/design.md) is the design note the tool was built from —
why segments are ranges rather than tree nodes, why the prompt is English with
Czech examples, which alternatives were rejected and on what grounds. It records
the reasoning, not the current code: the implementation moved on in several
places, notably how JSON escapes and HTML entities are tracked (by grapheme
position rather than by flag) and everything around whitespace and letter case,
none of which the design anticipated.

[`docs/superpowers/specs/2026-08-24-tolerance-oprav-design.md`](docs/superpowers/specs/2026-08-24-tolerance-oprav-design.md)
supersedes its section on verification: it is the design note for the per-word
budget, and it records what the relaxation costs as well as what it buys.

[`docs/superpowers/specs/2026-12-02-diktovani-design.md`](docs/superpowers/specs/2026-12-02-diktovani-design.md)
is the design note for dictation, and it supersedes the original note's
statement of purpose: czechator is a Czech helper now, not a tool that only
ever changes diacritics.

### Testing

`make test`, never `swift test` — the flags that let swift-testing run under
Command Line Tools live in the Makefile.

`CzechatorCoreTests` covers the portable core. `CzechatorAppTests` covers the
macOS layer by injecting the parts that touch the system: `AppModel` takes its
config store, its permission check and its trigger factory from outside, so the
rules for choosing and replacing a trigger are tested without registering a
global hotkey or asking macOS for anything.

The settings window's rules — whether saving is allowed, whether a change
should ask for the Accessibility permission, what the warning says, which
controls are live — live in `SettingsFormState` rather than inside the view, so
they are tested as ordinary logic. Every bug that has escaped review is pinned
by a test that fails if it is reintroduced.

Dictation is tested the same way, through fakes in
`Tests/CzechatorAppTests/DictationFakes.swift`: a `SpeechToTextProvider` and
session, a microphone, a pasteboard and a paste keystroke. Holds,
cancellations, failures, empty transcripts, the 5-minute limit and the
clipboard restore all run without a microphone, the Speech framework or a real
paste; `AppModel` takes its dictation trigger, controller factory and
permission checks from outside, like the correction trigger.

One of those is worth naming, because no ordinary test could have caught it:
`protectedIndices` was declared only in a protocol extension, so through an
`any FormatHandler` it dispatched statically to the empty default and the whole
protected-index branch was dead code. The handler tests passed because they call
concrete types, where the override dispatches normally. It surfaced only because
a mutation check stayed green when it should have gone red, and it is now pinned
by a test that goes through the existential.

What is still not covered is SwiftUI itself: that the right controls appear in
the right sections is verified by review, not by tests. ViewInspector would
cover it but cannot be built here — it imports XCTest unconditionally, and
Command Line Tools ship only Testing.framework. Nor are the real microphone,
`DictationTranscriber` or a paste into another application covered — those must
be checked by hand.

## Versioning

The version lives in one place, `Sources/CzechatorCore/Version.swift`. The
Makefile stamps it into the bundle's `Info.plist` at build time, so the app, the
CLI (`czechator --version`) and the About panel can never disagree.

The CLI has no default subcommand — `czechator fix` and `czechator segments` are
always spelled out, which leaves `--version` and `--help` at the root where they
are expected.

## Contributing

Issues and pull requests are welcome. Two things to know before you open one:

- `make test` must stay green, and it runs with only the Command Line Tools
  installed — no Xcode required.
- Rules that exist to prevent data corruption are deliberately **not**
  configurable. The config file is materialized on first run and then wins, so a
  safety default shipped later would never reach an existing installation.

## License

MIT — see [LICENSE](LICENSE).

Dependencies are linked statically; their notices are in
[THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
