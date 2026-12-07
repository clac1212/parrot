# Fork ADR-024 :: The microphone, chosen in the panel

Last updated: `2026.12.07` · Status: **built**, the relay to be measured over a few days

> Dictating across a desk or in a noisy room, the Mac's microphone hears
> badly; the iPhone held near the mouth, used as the Mac's microphone
> through Continuity, hears well (the user's test). Parrot already records
> from it when it is macOS's input, but going to System Settings › Sound
> each time is "unbearable" (the user, 2026-12-02). The panel's Dictée card
> now has a « Micro » row: the microphone Parrot records from, the others
> one click away. Only when there is a choice.

## 1. What the user asked for, and what came before

- First request: an iPhone companion app (record on the phone, send the
  clip to the Mac over the local network, paste at the cursor). Challenged
  and not built: the user dictates sitting at the Mac, so the problem is
  the microphone, not the trigger. An iOS app would mean pairing,
  encryption, local-network discovery, a second audio source in
  `DictationController`. Days of work, for the user alone: friends with the
  DMG can't install an iOS app without TestFlight.
- Continuity already does the audio part: the iPhone shows up on the Mac
  as an input device (`Micro de « iPhone de César »`, transport
  `ContinuityCaptureWireless`, 48 kHz). fork-007 only replaces Bluetooth
  inputs, so Parrot recorded from it as soon as it was the system input.
- I proposed leaving the choice to System Settings (no new control). The
  user's answer: too much friction for something switched often. Their
  call; this is the smallest version of it.

## 2. Decision

- **A « Micro » row** under « Raccourci », the same menu control. Its icon
  is an iPhone when the iPhone records.
- **Shown only when there is a choice**: more than one offered microphone
  connected. A Mac alone shows nothing. The list follows devices coming
  and going (a Core Audio listener while the row exists).
- **Offered**: the Mac's microphone (« Mac »), an iPhone (by the phone's
  name), a Bluetooth headset (since §3b), wired ones (USB, a display's) by
  name. **Not offered**: virtual and aggregate devices.
- **Parrot's choice only**: macOS's input, the one Meet or Zoom use, is
  untouched. Saved as the device's UID in `settings.json`
  (`audio.microphone`).
- **The choice holds while the device is there**: the iPhone out of range,
  Parrot records from what macOS would use (fork-007's rule included); back
  in range, from the iPhone again. The row shows the one recording now, so
  a fallback is visible.
- **Rejected**: switching to the iPhone automatically when it appears. An
  iPhone in a pocket or across the table hears worse than the Mac, and
  Parrot can't know where it lies.
- **Plumbing**: `PreferredInput.choose` returns the chosen device first
  (`Microphones.resolve`). Each press reads the input afresh, so a new
  choice takes effect at the next press. After a choice the input is built
  ahead (`AudioCapture.microphoneChosen`), so that press doesn't pay for it.

## 3. The iPhone's wake-up, and the relay (2026-12-02)

First test by the user: a delay at each press, and sometimes no notch at
all while dictating. The log (`input …` lines, press to first sample):

| Microphone | Press → first sample |
|---|---|
| Mac | 57–85 ms, every time |
| iPhone, cold | 1,882, 2,848, 2,895, 3,051, 3,646 ms |
| iPhone, right after another dictation | 96, 149, 201 ms |

- The iPhone drops its microphone link a few seconds after each use;
  starting it again wakes the link (the « Connecté à MacBook Pro »
  banner on the phone). Everything said meanwhile was lost; two
  dictations came out empty, the key released before the iPhone answered.
- `capture.start()` runs on the main thread, and the notch shows only
  once it returns: for those seconds Parrot was frozen, no notch, no
  waveform.
- **Decision, the user's pick of three**: a relay (`MicrophoneRelay`).
  From the press the Mac's microphone records (~60 ms to start); the
  iPhone starts on its own queue, and its first buffer takes over. What
  follows is the iPhone's. Release never waits for it: a start still
  running is stopped after it, and its buffers are dropped. The log says
  `relay: the iPhone took over after N ms`, or that it didn't answer
  before the release.
- **Rejected**: keeping the iPhone awake for a minute after each dictation
  (the first press stays at 3 s, and the microphone indicator stays on on
  both devices); only showing « iPhone… » in the notch and waiting
  (3 s at each press).
- Each input's device watcher now follows the device it was started for,
  not the default input: in a relay, the Mac's unit isn't the default
  (the iPhone is), and any device notification would have discarded the
  recording as a route change.
- **The notch shows the source**, once a microphone was chosen in the
  panel: a laptop while the Mac records, an iPhone once it took over. The
  user asked for it: see where the recording comes from.
- Not fixed: a slow microphone other than the iPhone still holds the main
  thread at the press. None is known; the `hal start` field would show it.

### Relayed dictations, first days (2026-12-07)

14 relayed dictations in the log: the iPhone took over 9 times, after
250–3,776 ms (most 2–3.7 s); 3 times it didn't answer before the release
and 2 times it failed to start (`'stop'`); in those 5 the Mac's
microphone recorded it all, and none came out empty. So the relay keeps
every word, but a short dictation is often the Mac's from end to end.

## 3b. AirPods, without Airband (2026-12-07)

The user found [Airband](https://tangled.org/kaeden.codes/airband)
(MIT, macOS 26): it keeps AirPods in 48 kHz stereo hands-free through a
private property of Apple's Bluetooth audio plugin (`btfo`), and keeps
their microphone awake with a zero-stream `IOProc` so it starts in under
100 ms. The user doesn't want Parrot to depend on it, nor to carry its
3,000 lines around a private property, mostly about music quality.

What Parrot takes instead: AirPods (any Bluetooth headset) are offered in
the row, and go through the same relay. Their problem is the iPhone's,
shorter: 0.5–0.65 s of exact zeros at each start (fork-007). The relay
now hands over on the other microphone's first buffer **with sound in
it**, not its first buffer; the iPhone's case too.

- **Manual only**, the user's rule: Mac, iPhone or AirPods, chosen in the
  row; nothing switches by itself when AirPods are put on. Without a
  choice, fork-007 still records the Mac's microphone rather than a
  Bluetooth one.
- Nothing is kept awake between dictations: no permanent microphone
  indicator, no battery, music in its normal quality. During a
  dictation the AirPods are in call mode, as in any call app; media is
  paused then anyway (fork-008).
- Their microphone in call mode runs at 16–24 kHz; Parakeet works at
  16 kHz, so the rate costs nothing. Whether it transcribes better than
  the Mac's across a quiet desk is not known: the `mic bluetooth`
  dictations will tell.
- The notch shows headphones while the headset records.

## 4. To measure

Each recording's `input …` log line now ends with `mic mac|iphone|wired`,
beside `press→first sample` and `first sound`. After a few days with the
iPhone, from the log and the corpus, as fork-007 did for AirPods:

- how long the iPhone takes to take over (`relay:` lines), and whether
  the words at the join survive;
- release → text: the same as the Mac's?
- an iPhone held in a hand near the mouth against the Mac's microphone: the
  share of dictations the user corrected.

Also to check: whether the input built ahead keeps the iPhone's
microphone awake between dictations (orange dot on the phone, its
battery).

## 5. When to revisit

- The relay's join hurts the transcription (a word cut at the switch):
  compare relayed dictations' corrections with the others in the corpus.
- The iPhone's UID changes between connections: the choice would be lost
  each time; match on the kind instead.
- The user dictates away from the Mac: then the trigger matters too, and
  the iPhone app comes back on the table.
