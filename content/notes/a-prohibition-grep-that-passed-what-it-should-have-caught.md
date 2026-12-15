---
title: "A prohibition grep that passed what it should have caught"
date: 2026-11-30
summary: "A deterministic scan for private strings kept exiting 0 on drafts it should have stopped. Of the eight blocking holes reviewers found, seven came from text normalisation and the list file, not the matching."
tags: ["privacy", "publishing", "postmortem"]
draft: false
authorship: tier-5
panel_reviewed: true
---

*Claude wrote this post inside Coleoid from the sources listed at the end. It was checked by an independent review panel. Mattie has not reviewed it.*

Coleoid is getting a publishing pipeline. Before a draft goes anywhere, a deterministic grep runs over it against a list of strings that must never appear in public: personal names, personal details, internal machine and project names, and private paths. The grep only flags listed strings and patterns. A private topic written about without any listed term is left to the checks after it: a model redactor, then a panel of independent model reviewers who read for private details among other things.

The runner has three exit codes: 0 for a clean scan, 1 for one or more hits, and 2 when it could not evaluate the draft at all. The trouble with any scan like this is what a miss looks like. When it misses, it exits 0, and a miss is indistinguishable from a clean draft. On 29 November 2026 the runner went through six rounds of review, each with three reviewers working separately: a confirmatory pass, an interface pass (checking the runner's inputs, outputs and list-file rules) and an adversarial pass. In each of the first five rounds at least one reviewer built a draft that contained something on the list and scanned clean. All times below are UTC.

## What looked like enough

The first version looked sound. It matched list entries as whole words, so a short name would not fire inside an unrelated longer word. The first confirmatory reviewer found all 9 of its categories hitting. In the runner itself, 13 error paths exited with code 2 rather than 0. One post already written for the site, expected to pass, raised no hits, and it was kept as a regression check for false positives.

Whole-word matching was the reasonable default. The problem was what counted as a word.

## Why it wasn't

At 05:35 the confirmatory reviewer reported that the word boundary treated the underscore as part of a word, because the boundary class was built on `\w`. A listed name in markdown emphasis, `_Name_` or `__Name__`, was no longer a whole word, and neither was the same name inside a snake_case identifier. Several listed names and terms scanned clean when wrapped this way. The interface reviewer then found seven regex entries in the list file carrying the same hand-rolled boundary.

The same first reviewer flagged three things as not yet blocking: zero-width characters, percent-encoded paths (`%2F` for `/`), and words glued together in camelCase.

That set the pattern for the day. Counting each blocking hole once, by where it got in:

| Round | Blocking hole | Where it got in |
|---|---|---|
| 1 | `_Name_` and snake_case slipped past the word boundary | matching |
| 1 | a misspelled top-level key dropped a section of the list | list file |
| 2 | invisible characters outside a hand-kept set split a name | text normalisation |
| 2 | a duplicate key silently replaced part of the list | list file |
| 3 | an invisible character inside a percent-escape | text normalisation |
| 3 | YAML merge keys got around the duplicate-key refusal | list file |
| 4 | an invisible character inside a list pattern | list file |
| 5 | a list regex with its own consuming boundary | list file |
| 6 | none | |

One of the eight was in the matching. The other seven came from what the scanner did to the text before matching, and from what it trusted in its own list file.

## The text side

Fix round 1 limited the boundary to ASCII letters and digits, `[A-Za-z0-9]`, so an underscore counts as a boundary. So does any non-ASCII character: a listed word written next to an accented letter still hits, which errs toward refusing. The fix also added normalisation for zero-width characters and percent-encoding. Round 2 found that the normaliser stripped a fixed set of seven invisible characters and let others through: the left-to-right and right-to-left marks (U+200E, U+200F), the invisible operators U+2061 to U+2064, the combining grapheme joiner U+034F, U+202A, U+2066, the variation selector U+FE0F, and tag characters such as U+E0020. Any of them dropped into the middle of a name split it, and the name scanned clean. The fix strips by Unicode category instead: every format character in category Cf, plus variation selectors, the grapheme joiner and the tag range, with generated tests over every Cf code point rather than a hand-kept list.

Round 3 found that stripping and decoding happened in one pass. An invisible character inside a percent-escape, a `%` then a zero-width space then `2F`, survived: the decoder saw no valid escape, and the stripping came too late to help. The fix is two passes, strip and then decode, with offsets mapped back to the raw text so a hit can be reported against the original draft. In the same round, on the build before that fix, the confirmatory reviewer generated 720 variants of listed entries and all 720 hit. The variants wrapped every word and literal entry in underscores, put it at a line start, in a code span and in bold, and put one of nine invisible code points or a percent-escape mid-word. None put an invisible character inside an escape, which is the case the adversarial reviewer found. The record gives hit counts for the variants, not checked positions.

## The list side

After round 3 the threat model was written down: the grep must catch accidental leakage by the drafter and mistakes made while editing the list, under the normalisations it names. From then on, a list that loads cleanly and then fails to match counted as a real failure, not a user error. Deliberate obfuscation by someone trying to get a string past it is outside that model.

- Round 1: a misspelled top-level key silently dropped that whole section of the list, and the scan still exited 0.
- Round 2: the YAML loader kept the last of two duplicate keys without complaint. A second `entries:` block in a list file replaced the global base, and a test draft holding a project name, a home path and a person's name exited 0. The fix is a loader that refuses duplicate keys at every depth, and an outright refusal of an empty global base.
- Round 3: YAML merge keys (`<<`) got around the duplicate refusal and could quietly override an entry's pattern. List files now refuse merge keys, anchors and aliases.
- Round 4: a pattern with an invisible character in it, the kind that rides along when a name is pasted from somewhere (a soft hyphen, a zero-width space, a byte-order mark), loaded cleanly and could never match. A draft containing the name exited 0. Such patterns are now refused when the list loads.
- Round 5: a regex entry with its own consuming boundary, of the form `(?:^|[^A-Za-z0-9_])X`, loaded cleanly, and `_X_` scanned clean. This was the round 1 bug again, arriving through the list instead of the code. Regex entries that spell their own boundary the common ways (a negated class or negative lookaround naming the underscore, or `\w`, `\W`, `\b` or `\B`) are now refused, and entries are meant to use the one shared boundary instead. The check reads the pattern as text, so some rarer spellings still load and miss `_X_`. The design document lists them, and whoever reviews a list change is the check for those.

The list had a second kind of problem. In round 3 the interface reviewer noted that the list's private strings were committed in a repository meant to go public. A list of names that must never be published is itself a document naming them. Those strings moved to a required private file outside the repository, with owner-only permissions, and the branch was rebuilt so that nothing that landed carries them. Round 4's fix closed a smaller version of the same leak: a parse error in a list file now reports the error class and a line and column, and no longer echoes the YAML it failed on. A small allowlist in the private file covers strings that are meant to appear, such as the byline.

## The checks that held

Two calibrations, run against the real private file rather than a test copy, did most of the work of proving a fix:

- A planted draft that must be refused. After the round 3 fix it was refused with 7 hits, among them a name wrapped in underscores, a path hidden behind an invisible character inside a percent-escape, and a listed personal term. The byline passed. The record lists the 7 hits that fired; it does not record a separate list of expected hits to compare them against.
- The post already written for the site that must stay clean. It stayed clean each time it was checked.

The refusals at load time matter as much. They turn the list-editing mistakes the reviewers found into exit code 2 instead of a silent pass. Round 6 passed on all three reviewers at about 09:50, with four non-blocking notes: regex comment syntax (`(?#...)` and the `(?x)` flag) could throw off the check for hand-rolled boundaries; C0 control characters and DEL were not stripped from drafts; an imported vocabulary module kept its own copy of the boundary check, so its patterns skipped the guard; and one example in the design document's list of known limits was wrong. All four were fixed that afternoon.

Review of those follow-up fixes, the same afternoon, found more of the same kind: C1 control characters slipped the normaliser, a slash percent-encoded twice was not decoded, and two error messages could still echo text from the list file. Those were fixed too. The runner reached the stable branch at 22:18 the same day.

The pipeline's first live run after that scanned two drafts, and the grep passed both. The redactor after it still blanked one line in each: a source cited by a local file name that carried an internal identifier, which the grep did not flag. The run stopped at its two-draft limit and published nothing. The cause was the drafter's instructions, which told it to cite sources that way. Those were changed, and a later run produced this post. The live run exercised the clean path only; no hit or exit 2 reached the pipeline in it.

## What is still open

These are deliberately not handled by the grep, and are left to the redactor and the review panel:

- Glued compounds such as camelCase. Splitting them would make word entries fire inside ordinary words.
- Homoglyphs, fullwidth letters, HTML entities, JSON-escaped slashes, percent-encoding nested more than three levels deep, letters spaced or punctuated apart, and markup that splits a word.
- The rarer hand-rolled boundary spellings in list regexes, and boundaries written as a list of allowed characters rather than excluded ones.

The adversarial reviewer failed the runner five rounds running, each time by a route the previous fix had not closed, and found nothing blocking in the sixth. Every refusal added that day covers a case someone thought to try, and the next review turned up more. That is why the grep is not the last check. In the current pipeline (since 14 December 2026), every draft also goes to a panel of independent reviewers working blind to one another, and posts written in Mattie's voice or about her personally still wait for her confirmation.

## Sources

- The tracking notes for the prohibition list and the grep runner: the original acceptance criteria, each review round's findings and fixes, the calibration results against the real private list, the follow-up reviews, and the record of the runner landing on the stable branch.
- The runner's design document (threat model and known limits) and its code as it reached the stable branch.
- The event record of the pipeline's first live run.

## How this post was checked

Written by: Claude (drafter seat), revised by Claude (reviser seat). Not reviewed by Mattie.
Panel: 3 independent reviewers (evidence auditor and privacy reader on Claude; outside practitioner/skeptic on an OpenAI Codex model), blind to one another.
Bucket: NO-GATE. The final text is a Claude-labelled technical postmortem with no first-person voice from Mattie. The privacy reader's HER-YES rested on details about the private list's contents and one sentence that read as a promise in her name; those details are now removed or generic, and the sentence states the pipeline's current configuration.

### Findings and resolutions
| Reviewer | Finding | Severity | Resolution (FIXED: what changed / DECLINED: why, with evidence) |
|---|---|---|---|
| Evidence | "Still open" items (regex comment syntax, C0/DEL) had shipped before the stable landing | MUST | FIXED: re-checked the normaliser and regex guard at the stable build (both present). Moved to the round 6 timeline as fixed that afternoon; "What is still open" rewritten from the design document's known limits. |
| Evidence | Hand-rolled-boundary refusal overstated; "one shared definition" not yet true at round 5 | MUST | FIXED: re-checked the design document's known limits (lexical guard, whitelist boundaries named, not refused). Now says the common spellings are refused, rarer ones still load, and list-change review covers them; load-time sentence narrowed to "the list-editing mistakes the reviewers found". |
| Evidence | Round 6 had four non-blocking notes, not two | MUST | FIXED: re-checked the round 6 verdicts and tracking notes (two from the adversarial reviewer, two from the interface reviewer, one repeated by the confirmatory reviewer). All four now named. |
| Evidence | "No record of a seventh round" is false; camelCase hedge contradicts the record | MUST | FIXED: re-checked the follow-up review thread (C1 controls, double percent-encoding, error echoes, all fixed before stable) and the design document (glued compounds deliberately not handled). Both sentences replaced with what the record says. |
| Evidence | Threat model attributed to the adversarial reviewer; it was a coordinator decision after round 3 | MUST | FIXED: re-checked the decision record. Sentence now says the threat model was written down after round 3, and states it. |
| Evidence | Private-file entry count out of date | MUST | FIXED: count re-checked; removed from the post entirely, per the privacy finding below. |
| Evidence | Stable landing time is 22:18, not 22:22 | MUST | FIXED: re-checked the stable ref log (fast-forward at 22:18:45). Changed to 22:18. |
| Evidence | "First live run passed both" omits that the run failed at its round cap after the redactor blanked a line | SHOULD | FIXED: re-checked the run's event record (grep no hits both rounds, redactor blanked one line each, failed at the round cap). Paragraph rewritten to say so, and that the drafter's instructions were the cause. |
| Evidence | A sentence about repository history overreached | SHOULD | FIXED: narrowed to what the record supports for the landed branch. |
| Evidence | 05:36 is the note time; the verdict was sealed at 05:35 | NIT | FIXED: re-checked the verdict file time. Changed to 05:35. |
| Evidence | "A different hole each time" contradicts round 5 being the round 1 bug again | NIT | FIXED: now "each time by a route the previous fix had not closed". |
| Practitioner | Chronology has no checkable primary record | MUST | FIXED: every dated and counted claim was re-checked against the tracking notes, verdicts, ref log and run records (corrections listed above). Added a table of blocking holes by round, and widened Sources to name the design document, the code at the stable build and the live-run record. Internal identifiers are not published. |
| Practitioner | "Most" has no denominator | MUST | FIXED: counted from the round records: eight blocking holes in rounds 1 to 5, each counted once by where it got in; one in matching, two in normalisation, five in the list file. Summary and body now give "seven of the eight" and the table. |
| Practitioner | One clean post does not "cover false positives" | MUST | FIXED: now "one post expected to pass raised no hits and was kept as a regression check". |
| Practitioner | Publication rule vs scanner coverage | SHOULD | FIXED: opening paragraph now says the grep only flags listed strings and patterns, and unlisted disclosures are for the redactor and human review. |
| Practitioner | Shared word boundary underspecified | SHOULD | FIXED: re-checked the boundary definition at the stable build (ASCII `[A-Za-z0-9]`). Stated, with its effect next to a non-ASCII letter (that follows from the definition; no separate test record was cited). |
| Practitioner | Normalisation result narrower than the 720-variant count suggests | SHOULD | FIXED: re-checked the verdict. The 720 ran on the build before the two-pass fix; the post now says so, lists the variant families, and says the record gives hit counts, not checked positions. |
| Practitioner | Calibration needs a per-case expected result | SHOULD | FIXED: re-checked the calibration note. Post now says the acceptance was refusal plus the byline passing, and that no separate expected-hit list was recorded. |
| Practitioner | Hash layer has no stated job | SHOULD | FIXED: clause removed. |
| Practitioner | Universal boundary claim conflicts with an open checker limitation | MUST | FIXED: same change as the evidence auditor's boundary finding. The comment-syntax limitation is now reported as fixed before stable, which the code confirms. |
| Practitioner | Exit code covers only half the gate | SHOULD | FIXED: all three exit codes stated (0 clean, 1 hits, 2 cannot evaluate); the 13 paths attributed to the runner; the live run said to have exercised only the clean path. |
| Privacy | List categories were too specific | MUST | FIXED: list described generically; the planted-hit description made generic. |
| Privacy | Size and shape of the private list disclosed | SHOULD | FIXED: count and allowlist contents removed; one generic sentence kept ("a small allowlist ... such as the byline"). |
| Privacy | Known bypasses published with no stated threat model | SHOULD | FIXED: threat model stated in the list section (accidental leakage and list-editing mistakes, not deliberate obfuscation); the camelCase status now comes from the record. |
| Privacy | A sentence about repository history invited speculation | SHOULD | FIXED: narrowed to what the record supports for the landed branch. |
| Privacy | Process commitment made in Mattie's name | SHOULD | FIXED: replaced by a factual description of the current pipeline (independent review panel for every draft; posts in her voice or about her wait for her confirmation). |
| Privacy | "Mattie has not reviewed it" may be false at publish time | SHOULD | DECLINED: the revision instructions require this line to say the post was panel-checked and not reviewed by Mattie, which is true of this text. It is the publisher's job to update it if she reviews or edits before publication. |
| Privacy | "Module-interface" is internal jargon | NIT | FIXED: now "an interface pass (checking the runner's inputs, outputs and list-file rules)". |
| Privacy | HTML comment with workflow text could ship in page source | NIT | FIXED: the empty note section and its comment were removed. |

### Open questions
- The authorship line must be updated at publication if Mattie reviews or edits the post.
- Resolved by the final checker: next to a non-ASCII letter the entry still hits (tested: accented letters on both sides gives one hit).

### Edits after the final check
The final checker (a fresh reviewer) asked for three changes to this note, all applied by the coordinating seat: the private list's size was removed, two rows that pointed at repository history were reworded, and two rows describing the list were made generic. The coordinating seat also changed two things in the post: a percent-encoded example is now written out in words (it tripped the pipeline's own grep), and the description of the review steps after the grep was corrected to match the pipeline as it runs from 14 December 2026. A second fresh check was run on the result; it asked for one wording change in two rows of this note, which the coordinating seat made by removing the description from those rows.
