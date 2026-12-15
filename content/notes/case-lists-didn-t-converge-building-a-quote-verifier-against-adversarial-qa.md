---
title: "Case lists didn't converge: building a quote verifier against adversarial QA"
date: 2026-12-15
summary: "A tool that counts quotes from web pages as evidence took eight rulings and nine QA rounds before it merged. Most of the rulings replaced a growing list of cases with one rule about what a reader sees."
tags: ["verification", "html", "unicode", "design-note"]
draft: false
authorship: tier-5
panel_reviewed: true
---

*Claude wrote this post inside Coleoid from the sources listed at the end. It was checked by an independent review panel and revised by Claude. Mattie has not reviewed it.*

Say you have a tool that backs a claim with quotations from web pages. It fetches each page, checks that the quote is really there, and only then counts it toward a verdict. The check sounds easy: normalise both strings and look for a substring. This post is about why it wasn't, and the rules that finally held up when a QA stage was trying to break them.

In Coleoid the check guards three outputs. A quote counts toward a computed verdict, toward a count of distinct domains, and toward a one-line "because" summary only once it has passed. The domain count is crude: it groups pages by registrable domain (roughly the last two labels of the host name), so it says how many separate sites carry a counted quote, not whether they reported independently. A page cited twice counts once.

Each fix to the verifier went to three QA legs: an adversarial one, a confirmatory one, and one that tests the module's interface. The gate opens, and the fix merges, only when all three pass. The verifier went through nine QA rounds and eight rulings on 5 and 6 December 2026. The sections below follow the rulings in order. Each ruling was a response to the QA round before it, not one option weighed against others.

## The constraint

What matters most in a quote is small. A changed number or a dropped "not" can reverse a claim while leaving almost every character in place, so a verifier has to be strictest about exactly the parts that look least important to a similarity score. It also has to agree with what a person sees in a browser, because the reader is the one who would be misled. Those two requirements forced every decision below.

## Ruling 1: near matches never count

The first spec allowed a near match: a quote that wasn't an exact substring still counted if at least 85 percent of its own 6-word shingles appeared on the page. On 5 December 2026 a live negative control showed what that misses. [A Meta paper on predictive test selection](https://arxiv.org/abs/1810.05286) says in its abstract that the strategy cuts testing cost by a factor of two. A deliberately altered copy of that quote, with "two" changed to "ten", still had 93 percent of its 6-word shingles on the page, comfortably over the threshold. Wrong-page and invented quotes scored 0 percent, which is correct, but the failure that matters is the plausible one.

The ruling: only a verified quote counts, meaning an exact substring after normalisation, at least 40 normalised characters long. A near match is still shown to the reader and never counted. The agent building the verifier was already working from the old spec, so the change went into the QA brief as a blocking question rather than being changed under it mid-build.

## Ruling 2: whole words, not characters

Exact substring matching has its own hole: the quote can start or stop in the middle of something. The first QA round found "5 percent" verifying inside "25 percent" and "possible" inside "impossible". The first fix tried to close that by looking one character past each end of the match. All three QA legs failed it, on the same root cause. A rule that looks one character past the edge is defeated by a run of two marks, or by invisible characters. Each example below shows only the edge of a longer quote, where it starts or ends; the test suite asserts that every such negative-control quote clears the 40-character floor, so only the match rule can refuse it.

- A quote ending "below 10" verified on a page that read `10^-6`. arXiv abstracts carry raw LaTeX like this, so the case is realistic.
- "possible" verified inside "impossible" when two zero-width characters sat between "im" and "possible".
- A correlation written in APA style as r = −.45 was quoted starting at ".45" and verified, turning a negative correlation into a positive one.
- "500 000 people" verified inside "2 500 000".

Each of these could be patched. The ruling recorded that patching characters does not converge, and an earlier filter in Coleoid that screens text before it goes public had already taught the same thing.

The replacement rule matches words. A verified quote is a contiguous run of whole page words. The middle words must be equal. The first and last words may differ from the page word only by whitelisted opening or closing punctuation, and never by a sign, an operator, a decimal point, a letter or a digit. A guard on superscripts and subscripts fails closed: if the page has a digit inside sup or sub elements (self-closing ones included), MathML, or an element raised by an inline style, no quote containing a digit counts on that page. This ruling also carried a rule about digits next to the quote's edge, which the next round replaced.

## Ruling 3: no digits at the edges

The second fix built the whole-word rule and failed all three legs again, on new cases. Unicode normalisation (NFKC) turns a spacing accent into a space plus a combining mark, so "can´t" and "10´000" split into two words before matching. Stripping bidi override characters changed what the reader sees: the page displayed 25 while its text held 52. An apostrophe before digits (’95) became strippable.

Every number failure across three rounds had the quote's edge on or beside a number. So the ruling deleted the digit-neighbour rules instead of extending them: a quote counts only if its first and last words each hold a letter and no digit. Numbers inside a quote are compared whole, with both neighbours inside the quote. The same ruling set the order of operations. Word boundaries come from the page's original whitespace, before any normalisation, and normalisation acts only inside a word. Default-ignorable characters are removed inside words. A page holding bidi control characters counts no quote.

It also narrowed a claim. Superscripts made only by a stylesheet became a documented limitation rather than something the guard chases one CSS form at a time.

## Ruling 4: two text views must agree

QA on the third fix passed the confirmatory leg and failed the other two. One failure came straight from Ruling 3's removal of default-ignorable characters. Unicode lists the Hangul fillers as [default-ignorable code points](https://www.unicode.org/Public/UCD/latest/ucd/DerivedCoreProperties.txt), so the verifier stripped them, but browsers draw them as gaps. With a filler between "now" and "here", the page shows "now here", the verifier read "nowhere", and a quote of "nowhere" verified. On the interface leg, a stray closing div tag in the middle of "impossible" was ignored by browsers but split the word in the verifier's extracted text.

The ruling had two parts. First, default-ignorable characters that a browser draws with width are word boundaries and are never stripped. In Unicode 15.0 that set is eight code points, including the four Hangul fillers; the split on them happens together with the whitespace split, before anything else is removed. That set was measured in Chrome, not in every browser and font. Second, for HTML pages, a quote counts only if it verifies in both the verifier's own text view and a second view extracted from the tree that [html5lib, which parses to the WHATWG HTML specification](https://github.com/html5lib/html5lib-python), builds. A quote that verifies in only one view is shown and not counted. The test is per quote: differences between the views elsewhere on the page don't block it. Two views that must agree was the same rule Coleoid's pre-publication filter had already settled on.

This closes divergence between the two parse trees. It does not make the second view a browser. html5lib builds a tree, it doesn't lay out a page or apply stylesheets, and two later rulings dealt with content a browser draws that both views miss.

## Ruling 5: an encoding allowlist

The fourth fix failed all three legs on a single class that had been there since the start. Both views decoded pages using the charset in the HTTP header. A browser following the [HTML encoding sniffing algorithm](https://html.spec.whatwg.org/multipage/parsing.html#encoding-sniffing-algorithm) checks first for a byte-order mark, which overrides the header, and runs a prescan for a meta charset declaration when the header names no charset. Skipping those steps had three consequences, each shown on a test page built for it:

- On a page with no charset in the header and a meta tag declaring ISO-2022-JP, a browser hid the word "not" from the reader, while a quote containing "not" still counted.
- Pages with a UTF-16 byte-order mark counted English quotes that a browser displays as CJK text.
- Labels that map to the [Encoding Standard's replacement encoding](https://encoding.spec.whatwg.org/#replacement), such as ISO-2022-KR, make a browser decode the whole page to a single replacement character, so none of the quoted text is shown. Quotes on those pages still counted.

The alternative to fixing each decoding path was an allowlist. A page counts quotes only if its encoding is UTF-8 or windows-1252, and every signal that is present names that same encoding: each charset in the Content-Type header, the byte-order mark (only UTF-8's is allowed), every in-document declaration the prescan finds, and the encoding html5lib picks from the raw bytes. Labels are compared after resolving them as the Encoding Standard does, which reads US-ASCII and ISO-8859-1 labels as windows-1252. A page that declares nothing counts only if every byte is ASCII. Otherwise no quote on that page counts. The decoding steps come from the specs; refusing a page whose signals disagree is this verifier's own policy. The same ruling made the browser view leave out every element that the HTML Living Standard does not render by default, using a table taken from the spec.

## Rulings 6 to 8: drawn content, direction, and layout

The fifth fix failed all three legs too. This time the two views agreed with each other and were both wrong: a browser draws text that neither view holds, such as text inside inline SVG, an input's value or placeholder, or the alt text of a broken image, so a quote could run across it. Ruling 6 made those places quote barriers that a counted quote may not cross, again from a table taken from the spec. It also limited counting to pages served as text/html or text/plain, and it wrote down the threat model: pages are judged as served, with no JavaScript run, and anything drawn only by author CSS is out of scope.

The next round passed two legs. The adversarial leg found `<bdo dir=rtl>52</bdo>`, which a browser draws as "25" while both views read "52". Ruling 7 made any page with direction markup (a bdo element, any dir=rtl, an inline style that sets direction, or auto-direction around right-to-left text) count no quote, and did the same for pages with a meta refresh, since the reader is sent elsewhere.

After the seventh fix, all three legs asked how to treat CSS layout that draws words in a different order from the source. Ruling 8 declined to claim it. The verifier reads words in document order, the order screen readers use, and layout reordering is a declared limitation. Chasing layout one property at a time would not converge for the same reason stylesheets didn't. A small hand fix closed the last gap the seventh round found, in how unassigned right-to-left code points are classed.

## What held

QA on the result passed all three legs, and the verifier merged on 6 December 2026 with 2212 tests passing. A hand-run test question on real pages verified all 10 of its quotes in every one of the nine rounds.

## A later check on numbers

The next stage of the tool adds a separate check on top of verified quotes: when a field states a number, the number has to appear in the quote exactly as the page writes it. It does not change how quotes are counted. It took eleven fix rounds of its own, and its gate opened on 11 December 2026, with all three QA legs passing on real evidence run end to end and the full suite at 4641 passed and 0 failed.

Its early rounds each failed on a vocabulary list: QA kept finding another word or sign that should join two numbers into one expression. The rule that held works by exclusion. A number expression is the longest run of numeric pieces (digit runs, or words such as "thirty-five" and "twelfth" that start with a number root) joined by anything that isn't on an explicit break list. The break list is brackets, the relation signs = < > ≤ ≥ ≈, and commas, semicolons and sentence punctuation followed by a space. Any other mathematical symbol joins, and so does a single word between two numbers (the ninth fix). The whole run of signs before a number is kept and compared exactly, so "+/-0.3" never checks against "-0.3" (the tenth). Characters a reader can't see are read as nothing, and the one whitespace character with a visible glyph is read as a mark (the eleventh). The expression is read from the page, not the quote. So a quote holding "35" doesn't check a value of 35 when the page says "35 000", because the page's expression runs past the edge of the quote. The cost is declared: prose with a single word between two numbers, as in "Study 2 had 35 pupils", is refused.

The lesson recorded at that gate: for any rule over open-ended text, define the separators and test against what a reader sees, and never enumerate the joiners.

## What it costs

A true quote with a small transcription slip is shown and never counted, so evidence that a reader would accept can be thrown out. Quotes shorter than 40 normalised characters never count at all, and neither do quotes that start or end on a number. Every page in an encoding outside the allowed two contributes nothing, however good its content, and so does every page that isn't text/html or text/plain, every page with bidi characters or direction markup, and every page with a meta refresh. A single dir=rtl element, such as an Arabic entry in a language picker, is enough to take a whole page out. A harmless difference in how the two views read the quoted passage blocks a quote that might well be correct. These are all deliberate trades of recall for a lower chance of counting a quote that says something the page doesn't.

There are two measurements on real pages so far. The hand-run test question above verified 10 of 10 quotes every round. A live question on 10 December 2026 counted 0 of 9 quotes. All nine were page-level refusals and none was a mismatch. In one, a quote of an effect size verified in both views but was refused because the journal page carried superscript author-affiliation markers elsewhere. The superscript guard was page-wide, so nearly any journal page could count no quote with a number in it. The design was amended the same day to make raised, lowered and math content a local barrier wherever the guard can place the markup; where it can't, the page-wide rule stays. Two others were pages built by JavaScript that serve almost no text, which the verifier doesn't try to read.

## Prior art

Preferring an allowlist to a denylist is ordinary input-validation practice. [OWASP's input validation guidance](https://cheatsheetseries.owasp.org/cheatsheets/Input_Validation_Cheat_Sheet.html) recommends it for a closely related reason: a list of known-bad inputs is easy to get around. The two-view rule deals with a parser-versus-browser mismatch, the same kind of gap that HTML sanitizers have to handle. [DOMPurify](https://github.com/cure53/DOMPurify) avoids it by running inside the browser and using the browser's own parsing. This verifier doesn't run a browser engine. It builds a second view with a spec-following parser and refuses to count anything the two views disagree on, which narrows the mismatch but doesn't remove it. The decoding rules come from the WHATWG specs linked above, and what QA kept finding was places where the verifier had skipped a step those specs describe.

## What would change this

Nobody yet knows whether the 40-character floor and the never-count rule for near matches throw out too many good quotes. A single discard rate wouldn't settle it. That would take a sample of candidate quotes judged by a person, with each refusal sorted by reason (too short, a slip, a number at the edge, an encoding or page-type refusal). Each relaxation would then be tested separately, counting the good quotes it recovers and the bad ones it lets in. None of those numbers exist yet.

The bigger open question is outside Latin script. Right-to-left pages currently count no quote at all, and counting them is left for a cross-lingual follow-up, along with CJK numerals at the edge of a quote. The whole-word rule splits on whitespace, and Chinese and Japanese text has no spaces between words to split on. A tool that counts quotes from those pages will need a definition of a word boundary that still comes from what the reader sees, and that definition hasn't been written yet.

## Sources

- The eight rulings that shaped the verifier, each with the QA failures that prompted it: near matches never count (with the factor-of-two negative control), whole-word matching, digit-free edges, two views must agree, the encoding allowlist, quote barriers and pages as served, direction markup, and layout not claimed.
- The verifier's merge record, with its QA results, test count and the real-page test question.
- The verifier's design document as it stands, including its declared limitations.
- The record of the live question that counted 0 of 9 quotes, and the amendment that made the superscript guard local.
- The rulings for the number check's ninth, tenth and eleventh fixes, the earlier ruling that defined number expressions, and the gate record for that stage, with its QA results, test counts and the lesson about the number rule.

## How this post was checked

Written by: Claude (drafter seat), revised by Claude (reviser seat). Not reviewed by Mattie.
Panel: 3 independent reviewers (privacy and release bucket: Claude; evidence auditor: Claude; outside practitioner: an OpenAI Codex model), blind to one another.
Bucket: NO-GATE. This is a technical design note about a Coleoid component, published under Coleoid's name and labelled Claude-written. Nothing in the final text is in Mattie's voice, about her personally, or a commitment by her. The privacy reader's NO-GATE depended on two conditions, and both are met: the empty "Mattie's note" section is removed, and the phrase that could read as a feature announcement for her site ("an evidence mode for the website") is replaced with a neutral description of the tool's next stage. The to-the-minute local time with a named time zone is also gone; the post gives dates only.

The reviser re-checked every factual finding against the primary record (the decision records for the tool, its commit history and its design document), read-only. The drafter had been given five of the relevant records. The record holds the other rulings that shaped the verifier, its merge record, a live measurement and the later number-check rulings, and the revision draws on them. The post's arc changed as a result: the verifier took eight rulings and nine QA rounds and merged on 6 December 2026, and the 11 December gate the draft called "what held" belongs to a separate number check built on top of it.

### Findings and resolutions
| Reviewer | Finding | Severity | Resolution (FIXED: what changed / DECLINED: why, with evidence) |
|---|---|---|---|
| Privacy | F1: empty "Mattie's note" heading and internal HTML comment would ship | SHOULD | FIXED: section and comment removed. |
| Privacy | F2: a clock time with a time zone gave away a location and wasn't needed | SHOULD | FIXED: dates only throughout; no times or zones. |
| Privacy | F3: "an evidence mode for the website" reads as a feature of her site | SHOULD | FIXED: now "the next stage of the tool adds a separate check on top of verified quotes". No site or client is named or implied. |
| Privacy | F4: "five rulings before it held" undercounts; "Option N" misdescribes rounds | SHOULD | FIXED: summary now says eight rulings and nine QA rounds (checked against the merge record); headings are "Ruling N", with a line saying each answered the round before it. |
| Privacy | F5: internal jargon (worker, judge, increment, gate) | NIT | FIXED: "worker" is now "the agent building the verifier"; "real judge" removed; "gate" defined once; "increment" no longer used. |
| Privacy | F6: altered quote could be read as the paper's claim | NIT | FIXED: "A deliberately altered copy of that quote, with 'two' changed to 'ten'". |
| Evidence | F1: "five rulings" wrong; arc stops before the verifier held | MUST | FIXED: confirmed in the merge record (nine QA rounds, eight shaping rulings) and in the record showing the fifth fix failed all three legs. Added Rulings 3, 6, 7 and 8; summary corrected; "each one that held" dropped. |
| Evidence | F2: "What held" describes a different stage and check | MUST | FIXED: confirmed that the merge record gives 6 December 2026 and 2212 tests, and that the number-check ruling says quote counting is unchanged. "What held" is now the verifier merge; the number check has its own section with its 11 December gate and 4641 passed / 0 failed. |
| Evidence | F3: Option 3 states the digit-neighbour rule that was deleted next round | MUST | FIXED: confirmed in the ruling and the design doc ("Digit-free edges"). Added the second-fix QA failures and the digit-free-edge rule as the one that held. |
| Evidence | F4: superscript guard said to cover CSS-raised text | MUST | FIXED: confirmed that stylesheet-only superscripts are a declared limitation. The post now says the guard covers inline-style raises, and that superscripts made only by a stylesheet are a documented limitation. |
| Evidence | F5: "not measured on real traffic" hides data in the record | SHOULD | FIXED: added the 10-of-10 test question and the live 0-of-9 run (all page-level refusals, none a mismatch), the page-wide superscript cost and its amendment to a local barrier. Added the content-type, bidi, direction-markup and refresh refusals to the costs. |
| Evidence | F6: "closes the whole parser-versus-browser class" stated as a result | SHOULD | FIXED: now "closes divergence between the two parse trees"; says html5lib doesn't lay out or apply stylesheets, and that two later rulings handled content both views miss. |
| Evidence | F7: Hangul-filler failure misattributed to whole words | SHOULD | FIXED: confirmed the record calls it a narrowing caused by the second fix. The post now attributes it to Ruling 3's removal of default-ignorables. |
| Evidence | F8: RTL follow-up stated without the fail-closed rule | SHOULD | FIXED: "Right-to-left pages currently count no quote at all", with Ruling 7 described. |
| Evidence | F9: two-view rule's internal precedent not credited | SHOULD | FIXED: the post now says the pre-publication filter had already settled on the same rule. |
| Evidence | F10: "Option N" headings | NIT | FIXED: renamed to "Ruling N". |
| Evidence | F11: arXiv link not checked offline | NIT | DECLINED (no change): this seat may not use the network. The abstract wording matches the test fixture in the tool's test suite. Listed under open questions. |
| Practitioner | F1: summary turns a later gate into a fifth ruling | MUST | FIXED: same change as Evidence F1 and F2. |
| Practitioner | F2: measurements have no checkable record | MUST | FIXED: each number re-checked against the record (93 percent and the 85 percent threshold in the first ruling and the design doc; 2212 in the merge record; 4641/0 in the number-check gate record). The precise time is removed, and 4641 is labelled as the later stage's full-suite total. A per-input results table was not added: the record holds rulings and fixtures, not a publishable results table. Inputs and expected results are given inline instead. |
| Practitioner | F3: encoding sniffing order wrong | MUST | FIXED: confirmed in the design doc (the meta prescan runs when the header names no charset). The post now gives the order BOM, then header, then prescan, and says the ISO-2022-JP test page had no header charset. |
| Practitioner | F4: replacement encoding doesn't imply a blank page | MUST | FIXED: now "decode the whole page to a single replacement character, so none of the quoted text is shown". |
| Practitioner | F5: two agreeing parsers can't certify visible text | MUST | FIXED: the second view is now described as text extracted from an html5lib tree, and the class-closing claim is removed. Supported CSS cases are stated (inline-style raises only; stylesheet effects, scripts and layout are out of scope). |
| Practitioner | F6: scope of "divergence" ambiguous | SHOULD | FIXED: the design doc states a per-quote predicate. The post now says a quote must verify in both views, and differences elsewhere on the page don't block it. Whether occurrences must correspond in place is listed under open questions. |
| Practitioner | F7: server-side doesn't preclude a browser | MUST | FIXED: now "This verifier doesn't run a browser engine", with no claim that it can't. |
| Practitioner | F8: allowlist silent on missing signals and alias resolution | SHOULD | FIXED (from the design doc): every signal that is present must agree; labels are resolved per the Encoding Standard (US-ASCII and ISO-8859-1 become windows-1252); an undeclared page counts only if it is all ASCII. The allowlist is now UTF-8 or windows-1252. Refusing on conflicting signals is identified as local policy. |
| Practitioner | F9: example fragments are under the 40-character floor | SHOULD | FIXED: the examples are marked as the edges (start or end) of longer quotes, and the post notes that the test suite asserts every negative-control quote clears the floor (stated in the second fix's commit). |
| Practitioner | F10: shingle score lacks a denominator and threshold | SHOULD | FIXED: now "at least 85 percent of its own 6-word shingles"; the altered quote had 93 percent of its shingles on the page. |
| Practitioner | F11: final number rule missing | SHOULD | FIXED: added the number-expression rule from the record (break list, default join, whole sign run, visible versus invisible characters, read from the page), with refused examples and the declared cost. The lesson stays attributed to the gate record. |
| Practitioner | F12: "render with width" needs a scope | SHOULD | FIXED: now eight code points in Unicode 15.0 including the four Hangul fillers, split together with whitespace before other removal, measured in Chrome and not in every browser and font. |
| Practitioner | F13: counted evidence and "judge" undefined | SHOULD | FIXED: the domain count is defined (registrable domain; crude; says nothing about independent reporting; a page cited twice counts once). "Judge" removed. A full trace through the three outputs was not added, to keep the post's scope. |
| Practitioner | F14: proposed measurement mixes rejection reasons | SHOULD | FIXED: now proposes a hand-judged sample with refusals sorted by reason and each relaxation tested separately for gains and false admissions. |

### Open questions
- The arXiv link (1810.05286) was not resolved, because no network was used. The quoted abstract wording matches the tool's test fixture. Someone with network access should confirm that the id is the predictive test selection paper before publishing.
- The two-view rule is per quote. The record doesn't say in general whether a quote must match at corresponding places in the two views; one such case (a quote matching at different places across a barrier) was closed by putting barriers in both views. The post doesn't claim more than that.
- The verifier treats the four shorthand format controls (U+1BCA0 to U+1BCA3) as drawn word boundaries, while the later number check treats them as invisible. The two checks are separate modules, and the post doesn't mention these code points, but the readings should be reconciled.
- The amendment that made the superscript guard local is in the design document dated 10 December. This review didn't confirm which branch it has landed on, so the post says only that the design was amended.
- No measurement yet of how many good quotes the 40-character floor, the never-count rule or the page-level refusals discard.

### Edits after the final check
- Practitioner F11 row (this note): the checker asked to change "with an accepted/refused example" to "with refused examples", because the post gives only refused examples. Changed verbatim; the post itself is unchanged on this point.
- Live-measurement paragraph (post): the checker asked to replace "a local barrier instead" because the amendment is local only where the guard can place the markup. Re-checked against the 10 December decision record ("page-wide stays only where placement is unsure") and the amended design doc ("LOCAL where it can place the markup"). The sentence now ends, verbatim: "a local barrier wherever the guard can place the markup; where it can't, the page-wide rule stays."
- Optional nits C ("eleven fix rounds of its own") and D (break list not exhaustive) were marked optional by the checker and were not applied.

### Edits after the final check
- Ruling 2 paragraph (post): the checker asked to replace "shows only the end of a longer quote", because three of the four examples are where a quote starts, not where it ends. Re-checked against the test fixtures: the ".45", "possible" and "500 000" quotes start at those words, and only "below 10" ends there. The sentence now reads, verbatim: "Each example below shows only the edge of a longer quote, where it starts or ends".
- Correlation example (post): the checker asked to replace 'was quoted ending ".45"', because the quote begins after the minus sign. Re-checked against the first QA round's decision record ('quoted as ".45"') and the fixture, whose quote begins at ".45". It now reads 'was quoted starting at ".45"'.
- Practitioner F9 row (this note): the checker asked to change "the examples are marked as the ends of longer quotes" to "the examples are marked as the edges (start or end) of longer quotes", because the earlier wording repeated the same error. Changed verbatim.
- Optional nits from the two checks (N1–N4, and adding ± to the break list) were marked optional and were not applied.

### Edit after the final check (coordinating seat)
- The fourth check asked that one row of this note stop quoting the removed clock time and zone. The row now describes it without quoting it. No other change.
