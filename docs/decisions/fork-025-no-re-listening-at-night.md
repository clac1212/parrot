# Fork ADR-025 :: The nightly review no longer re-listens

Last updated: `2026.12.07` · Status: **built** — Cohere removed, the judge kept

> The nightly review (fork-009) re-transcribed every dictation with a second,
> heavier model (Cohere Transcribe, 2.1 GB) to find the errors the user let
> through. The user's call (2026-12-07): it brings almost nothing, takes a
> second model's space, and weighs on the Mac while it runs. What stays:
> Claude judging the words the user corrected, and auditing the entries
> learned before. Cohere's model and its transcripts are deleted at the
> first review after the update.

## 1. What it was for

Cohere heard the dictation again; where it disagreed with Parakeet on a
word twice or more, the pair went to the judge, even if the user never
corrected it. It was the only part of the review that caught errors the
user left in the text. It also counted, in the audits, when it heard
something other than a learned entry's word.

fork-023 (2026-12-02) kept it on that ground: of the 6 entries learned since
2026-11-18, 5 had only Cohere's evidence; 47 of 153 judged candidates were
Cohere-only. That was the argument; it was a real one.

## 2. Why it goes

- **Nothing learned lately.** 20 entries learned since 2026-10-04, the last
  on 2026-11-30; the five reviews of 2026-12-02 → 12-06 learned none.
  Since fork-019 (2026-11-19) the user's own fixes are offered in the notch
  as they are made, so the night mostly re-judges what was already learned.
- **The Mac.** Loading Cohere took ~2 GB of memory and 8–16 min a day on
  AC power (fork-023). On 2026-12-07 the review started at 13:16 and was
  still compiling the model for the Neural Engine 20 minutes later, the disk
  being 99–100 % full; a hand run in parallel failed to write its first
  transcript. The user felt the Mac slow down.
- **Space.** 2.1 GB downloaded at the first review, on every Mac with the
  DMG (fork-012), plus a transcript of every dictation in
  `dream/references` (5,944 files here).
- **Product rule**: a second recognition engine to keep the dictionary
  tidy is a lot of machinery for a gain the user doesn't see.

## 3. Decision

- `parrot dream prepare` no longer transcribes anything. Candidates come
  from the user's corrections after a paste only (`status: edited`); one is
  enough to be judged, as before (the apply step still asks for 2
  sightings, `minOccurrences`).
- Audits look at the user's reverts only; the `reference_disagreed` column
  and the judge prompt's mentions of a heavier model are gone.
- `CohereReference.swift` and the corpus WAV reader are removed.
- **Clean-up, on every Mac**: the first `prepare` after the update deletes
  `~/Library/Application Support/parrot/fluidaudio/cohere-transcribe` (the
  model) and `dream/references` (its transcripts, text owner-only). Logged
  as `dream: removed …`. Parakeet, in `fluidaudio/parakeet-ultra`, is not
  touched.
- Corpus audio is still deleted after 30 days, now whether or not anything
  listened to it (it was only deleted once re-listened).
- Kept: the judge (Claude), the schedule, the audits, `learned.json`,
  `verdicts.json`, the report.

## 4. What is lost

Errors the user doesn't correct are no longer found. A word Parakeet always
gets wrong, that the user never fixes by hand, won't be learned.

## 5. When to revisit

- A recurring error left in the text shows up (the user notices it, or the
  corpus shows the same wrong word in many unchanged dictations): a cheap,
  targeted check (Parakeet's own token confidence, say) before a second
  model.
- A re-listener that costs nothing: on-device, already loaded, under a
  minute a day.
