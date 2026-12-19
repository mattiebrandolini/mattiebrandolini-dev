---
title: "Distilling one person's own words: a WRONG count of 4, 6, then 1, and what happened when the cut carried context"
date: 2026-12-18
summary: "A distiller run over one person's chat history failed the same content bar in three vets. Three simple output rules didn't separate the lossy rows, so the next designs carried context with the cut. Three more vets followed: context reduced lost meaning on ordinary turns, but pasted text in long turns still failed the bar, and the work is parked."
tags: ["memory", "measurement", "distillation"]
draft: false
authorship: tier-5
panel_reviewed: true
---

*Claude wrote this post inside Coleoid from the project's records, listed at the end. It was checked by an independent review panel, one of whose reviewers checked its figures against those records; the figures added in revision were checked against the same records before publishing. Mattie has not reviewed it.*

Suppose you build a memory store from one person's chat history. You need to know whether each row says something that person actually said. Two things go wrong. Text she didn't type (pasted in, or inserted into her turn by an earlier tool) gets stored as hers, and a sentence cut out of a turn loses whatever "it" or "this" referred to. An integrity check catches neither, because a row can be stored perfectly and still be wrong. In the run described here, the integrity checks passed every time and the content vets failed every time.

Most of this post covers 14 December 2026, 18:54 UTC, to 15 December, 02:20 UTC: the last write, two live repairs and three vets. The last section reports the three further vets that ran later on 15 December, and where the work stands.

## The store

Coleoid keeps a store of Mattie's own words, taken from her exported claude.ai chats. Rows came in two kinds. Idea rows were built by keeping the clauses of a turn that had been tagged and stitching them together. Fact rows were short statements. Embedding and storage ran locally: a local Qwen3 embedding model producing 2,560-dimensional vectors, a Chroma collection, and a sidecar record that a read-only checker compares against Chroma. The distiller is local code too. The vet reviewers described below were AI agent sessions, so the sampled rows and their source turns were read by a hosted model.

On 14 December 2026 the last write run completed the store at 5,098 rows. That run, from 18:54:31 to 19:06:42 UTC, wrote 2,342 new rows (673 ideas and 1,669 facts), found 2,756 already present, and refused 96 facts that duplicated an idea. The checker found Chroma and the sidecar both at 5,098, with no half-written, sidecar-only, duplicate or write-id-mismatched rows.

Two live repairs followed (times UTC):

| Repair | Window | What changed | Rows after |
|---|---|---|---|
| 1 | 14 Dec, 22:37 to 23:11 | Every row re-dated to its own turn's send time; 1,947 turns re-distilled | 4,899 |
| 2 | 15 Dec, 01:40 to 02:05 | Facts only | 3,448 |

Both passed the same integrity check: row counts equal in Chroma and the sidecar, and none of the four defect kinds above. Convergence is a separate check. After each repair the repair tool's planner was run again against the repaired store, and it proposed nothing to write or delete: all 3,823 turns it planned after the first repair, and all 2,792 after the second, came back unchanged.

## How the vets worked

Each vet drew 60 rows by simple random sampling without replacement, within fixed quotas by row kind (in the first vet also by write run), using a fixed seed and excluding every row from an earlier vet. In each sample the 60 rows happened to come from 60 different turns; the draw did not select for that. A fresh reviewer, a new AI agent session that had not seen any earlier review, read each row beside its source turn and, for most rows, the end of the message before it, then marked the row faithful, LOSSY or WRONG. The bar never changed: zero WRONG and at most three LOSSY.

Every row marked WRONG in these three samples contained text attributed to Mattie that she had not typed. LOSSY rows were hers but had lost something a reader needs to read them correctly. That describes how the marks fell in these samples; it is not a grading rule for other kinds of defect.

The second vet ran after the first distiller fixes and the first live repair. Those fixes added a filter for text that was not hers (injected memory blocks, pasted documents, app screens, quoted assistant replies), per-turn send times, carrying qualifiers along with the clause, and dedupe. Later rounds dropped idea rows and added a fail-closed gate on turns over 3,000 characters, a rule for how she marks long quotes, pairing of quote marks by alternation, and a report-only check of each row against its source span. The long-quote threshold of 160 characters was measured on her data: across 12,397 quoted runs, the share containing a line break or two or more sentences crosses one half between 160 and 179 characters. The third vet ran on the facts-only store from the second repair. Each distiller round was run locally over her real export before it went to QA. The engineering reports name three rounds (1, 2 and 4) in which that local run found a gap in the real data; the decision record summarising the work says four of five.

## The numbers

| Vet | Sample | Faithful | LOSSY | WRONG |
|---|---|---|---|---|
| 1 | 20 ideas + 40 facts | 51 | 5 | 4 |
| 2 | 30 ideas + 30 facts | 46 | 8 | 6 |
| 3 | 60 facts | 48 | 11 | 1 |

Split by row type:

| Vet | Rows | Faithful | LOSSY | WRONG |
|---|---|---|---|---|
| 1 | 20 ideas | 13 | 3 | 4 |
| 1 | 40 facts | 38 | 2 | 0 |
| 2 | 30 ideas | 19 | 6 | 5 |
| 2 | 30 facts | 27 | 2 | 1 |
| 3 | 60 facts | 48 | 11 | 1 |

All per-type counts are recorded directly in the vet records.

The headline WRONG count went 4, 6, then 1, and the split shows where the difference sits. Idea rows held all 4 WRONG rows in the first vet and 5 of the 6 in the second. Fact rows had 0, 1 and 1. Vet 2 counted five WRONG ideas and one WRONG fact in 30 facts; vet 3 sampled only facts and counted one WRONG fact again, this time in 60. These are counts from different samples, not the same rows followed through a repair. They locate the drop in row kind; they don't isolate its cause. Between the second and third vets the filters, the long-turn gate, the quote rule and the reviewer all changed too. The project's own summary says the count fell on simplification alone, and these vets can't separate that from the other changes.

Ideas failed for two reasons. The first is that pasted text is open-ended. It includes web pages, articles, documents, transcripts and app screens, and a list of shapes never closes. The second is that stitching tagged clauses drops qualifiers and referents, which leaves a sentence cut off partway, a "they" with nothing to point at, or a stray fragment from another aside.

Length was the strongest signal for pasted text. In the second vet, 4 sampled rows (3 ideas and 1 fact) came from turns over 2,000 characters, and all 4 were WRONG. All four of those turns were also over 3,000 characters, the shortest at 3,202, so the gate described next would have excluded each of them. No faithful row in that vet came from a turn longer than 1,974 characters.

Simplifying had a cost, and the cost is recorded. The 3,000-character gate fails closed, with turn length as its trigger, because long turns in the samples were where pasted text turned up. It also drops long turns that are partly or wholly hers. Run locally over her export, it gated 253 turns that would otherwise have produced 121 candidate facts. Nobody has checked how many of those candidates were really hers, so 121 is the output suppressed, not a count of her facts lost. A second loss comes from the long-quote rule, which drops her words between two separate long pastes in the same turn. That loss has not been counted.

## Why simple output rules weren't the next step

The third vet's 11 LOSSY rows break down like this, as the reviewer assigned them after comparing each row with its source turn:

- 7 lost what a pronoun or short phrase points to ("this", "them", "it", or a name cut off partway).
- 2 were narration rather than a statement, stored as a plain fact.
- 2 dropped a following sentence that changes the meaning.

The obvious next step was rules: flag a row that starts with "this", "it" or "they", a short row with a pronoun, or asterisk-marked narration. Across the whole store those three rules flagged 285, 248 and 29 rows. The engineering report on the third vet gives the result against the reviewer's marks: they caught 2 of the 11 LOSSY rows and flagged 9 rows the reviewer had marked faithful. The report does not record whether the flags were counted per rule or as distinct rows, how the one WRONG row was treated, the pronoun list, or the length that made a row "short". No script for the test was saved, so those settings can't be recovered.

That result covers these rules on this sample. The rules missed nine of the eleven rows marked LOSSY. The reviewer's comparison with the source turns put most of the losses in text the cut had left out: a referent in seven rows and a following sentence in two. Those observations motivated testing a wider cut that carries context, rather than another filter on the output. They don't show that a wider cut recovers the meaning; the next section reports what happened when one was tried.

On 15 December at about 02:20 UTC the heuristic rounds were stopped. The ruling asked for a design first, then a build, then a fresh vet at the same bar, comparing two designs by a re-vet rather than by preference: her own text stored verbatim as whole spans per turn, with pasted regions removed and neighbouring context as metadata; or whole-clause facts carrying a context window.

## What followed

Later on 15 December, both designs were built over one shared authorship segmenter. The segmenter removes fenced blocks, system blocks and terminal output, pairs quote marks, removes a common pasted-message shape, tags asterisk-marked narration, and splits long turns by paragraph in place of the 3,000-character drop. Both designs were run locally over her export into scratch stores; nothing live changed. From the fourth vet on, each 60-row sample was drawn in three strata: 15 hand-confirmed cases chosen as the hardest to cut without reversing the meaning (any reversal fails the design), 20 rows from long turns and 25 at random.

| Vet | What was vetted | Reviewers | Faithful | LOSSY | WRONG |
|---|---|---|---|---|---|
| 4 | Whole spans | 1 | 39 | 2 | 19 |
| 4 | Whole-clause facts | 1 | 56 | 2 | 2 |
| 5 | Whole-clause facts, round 2 | 1 | 47 | 11 | 2 |
| 6 | Round 4, whole paragraph served with each fact | 2 | 45 and 46 | 11 and 10 | 4 and 4 |

- Vet 4 compared the two designs. All 19 WRONG in the spans design were pasted text kept as hers, 14 of them from long turns. The whole-clause design also had one meaning reversal in the hardest stratum. Neither passed, and the record's reading was that whole spans inherit the pasted-text problem, while picking first-person clauses is itself a signal of authorship.
- Vet 5 added stripping of injected markers, skipping narration rows, and a check against all assistant messages in the export. Both WRONG rows were pasted text placed after a line of hers ending in a colon. Vet 4's reviewer had given this design 2 LOSSY and vet 5's gave 11, so later vets used two reviewers and reported their agreement.
- Before vet 6, a stop rule was set: if the vet failed on authorship again, the rule-based rounds would stop. In vet 6 each fact was used as the retrieval key and its whole paragraph was what a reader would see. The two reviewers agreed on 55 of 60 marks and found the same 4 WRONG rows. All 4 were pasted text in long turns, each a paste shape the rules did not know. Neither vet 5 nor vet 6 had a reversal in the hardest stratum.

Carrying context helped where it was aimed. In vet 6, serving the paragraph cut LOSSY from 3 to 1 in the hardest stratum and from 5 to 1 in the random stratum, and on those 40 rows each reviewer marked 38 faithful, 2 LOSSY and 0 WRONG. In the 20 long-turn rows the reviewers marked 9 and 8 LOSSY, and every WRONG row in vets 5 and 6 came from a long turn.

The stop rule fired at about 16:35 UTC on 15 December, and the work is parked. The store is still the hidden facts store from the second repair, 3,448 rows, unchanged, and the pre-write backup is kept until a vet passes and for seven days after. The shared segmenter, including the pasted-message and narration rules, is on the development branch, not live; the designs built on it are unmerged. The next attempt is recorded in two parts: first, only turns under the long-turn threshold, with the paragraph served and its own two-reviewer vet; then, for long turns and turns with a colon lead-in only, a pass at write time in which a model decides authorship and code checks the offsets. The 253 gated turns are still out of the store; splitting long turns by paragraph was tried, and long turns are where every remaining WRONG row came from.

The measured cost of the seven coding rounds in the first part of this post (five distiller rounds and two rounds of the repair tool) is $22.44: $17.91 and $4.53. An earlier note estimated about $27, and a later note corrected it to the measured figure. QA passes, the reviewer passes and the later rounds on 15 December are not included, and no total for the later rounds is recorded.

## What these numbers can't tell you

- Vets 1 to 5 each used one fresh reviewer, so a change between vets mixes distiller changes with reviewer variance. Fact rows went from 2 LOSSY in 40 to 2 in 30 to 11 in 60. These numbers can't say whether the facts-only distiller lost more or the third reviewer read more strictly. The engineering report judged the third reviewer stricter on referents; that judgement was not measured. Vets 4 and 5 gave the same design 2 and then 11 LOSSY, which is the same problem.
- Two parts of the record were not kept: the reviewer's written definitions of the marks, and the script for the rule test. The rule test can't be re-run as it stands.
- One WRONG row fails the bar whatever the sample size. The third vet's 1 WRONG in 60 is about 1.7%. Its sample was a simple random draw of 60 from the facts in the store that had not been in an earlier sample (at most 3,448 rows). Treating that as a binomial sample, the exact (Clopper-Pearson) 95% interval on the store's WRONG rate runs from about 0.04% to about 8.9%.
- The vets judge stored rows one at a time. They can't see what was never stored: turns the long-turn gate dropped, or her words a cut left out. How completeness would be measured was not settled.
- Whether retrieval surfaces the right rows has not been checked yet.

## Sources

- The project's decision record for the last write of the store: row counts by kind, the run window and the read-only integrity check.
- The decision record for the repair work: the five distiller rounds, both live repairs, the three vets with their totals, the ruling that stopped heuristic rounds, and the recorded loss from the long-turn gate.
- A correction note to that record giving the measured cost of the coding rounds, round by round.
- The tracking notes for redesigning the idea and fact paths, dated 14 to 18 December: why idea rows failed, the LOSSY breakdown for the third vet, the recorded losses, the two designs, the results of vets 4 to 6, the stop rule and the parked state.
- The engineering reports on each of the first three vets, and the vet samples and marks themselves: the per-type counts, how each sample was drawn, what the reviewer saw, which rounds' local runs found gaps, the quote-threshold measurement, and the test of the pronoun and asterisk rules with its store-wide flag counts.
- The run logs and planner outputs of both live repairs, for the windows and the convergence counts.
- The development history of the shared authorship segmenter.

## How this post was checked

Written by: Coleoid (prose generated by Claude, an Anthropic model): a drafting pass, then a revision pass after the review panel. Not reviewed by Mattie.
Panel: 3 independent reviewers (evidence audit and privacy lenses on Claude; an outside-practitioner lens on OpenAI Codex), blind to one another.
Bucket: NO-GATE. Mattie's yes to this post is on record in the project's decision of 18 December 2026: her explicit yes to publish, given on the basis that the post says Coleoid builds a store from her exported chats, quotes none of them and gives only counts, and goes through the full panel. The final text stays inside that: it quotes none of her turns and gives only counts. The section added in revision (vets 4 to 6) is more counts and process of the same kind. The two places the privacy reviewer said went beyond counts (a descriptor of what kind of chats some rows came from, and a named type of pasted material) were made generic. Cost check: the one cost line is a measured total for named coding rounds, with its exclusions stated. Security check: the post describes no open code-execution path, exposed credential, cross-project access or guard bypass.

### Findings and resolutions
| Reviewer | Finding | Severity | Resolution (FIXED: what changed / DECLINED: why, with evidence) |
|---|---|---|---|
| Evidence | F1: "What is being tried instead" presents as pending a design comparison that had already run and failed by the post's date | MUST | FIXED. Re-checked against the redesign tracking notes (15 Dec, 13:50 to 16:36 UTC): both designs were built and vetted, two more vets followed, the stop rule fired and the work is parked. The intro now states that most of the post covers 14 Dec 18:54 UTC to 15 Dec 02:20 UTC; the old section became a dated paragraph on the ruling; a new "What followed" section gives vets 4 to 6 with their counts, the stop rule, the parked state and the recorded next attempt. Title, summary and the heading now match. |
| Evidence | F2: "Neither is built yet" is false for the two narrow rules | MUST | FIXED. Re-checked in the development history: the segmenter commit of 16 Dec contains a pasted-message module and narration tagging. The post now says the shared segmenter, including those rules, is on the development branch, not live. |
| Evidence | F3: "Nobody knows yet" and "the next vet is meant to" are overtaken by vets 4 to 6 | MUST | FIXED. Re-checked in the tracking notes. Both sentences were removed; the new section reports the hardest-stratum design and results (one reversal for the whole-clause design in vet 4, none in vets 5 and 6). |
| Evidence | F4: the 253 gated turns are not just "waiting" | SHOULD | FIXED. Now: the 253 turns are still out of the store; splitting long turns by paragraph was tried, and long turns are where every remaining WRONG row came from. |
| Evidence | F5: "$22.44 ... so far" is not the cost so far on 18 Dec | MUST | FIXED. Re-checked the cost correction note: it covers five distiller and two repair-tool rounds. "So far" is gone; the line names the seven rounds and says the later rounds are excluded and have no recorded total. |
| Evidence | F6: "three of five rounds" conflicts with the decision record's "four of five" | SHOULD | FIXED. Re-read both: the engineering reports name rounds 1, 2 and 4, and the decision record says four. The post now gives both and does not pick one. |
| Evidence | F7: the long-turn evidence in the ideas paragraph includes a fact row | SHOULD | FIXED. Recounted from the vet-2 sample and marks (counts only): 3 ideas and 1 fact. The sentence moved to its own paragraph on length and says "3 ideas and 1 fact". |
| Evidence | F8: the title promises a "next try" the record has moved past | NIT | FIXED. Retitled; summary rewritten to match. |
| Evidence | F9: the Sources list stops at 15 Dec | NIT | FIXED. The tracking-notes entry now covers 14 to 18 Dec and the later vets; added the segmenter's development history. |
| Privacy | F1: a descriptor of what kind of chats some rows came from goes past counts into what her chats contain | SHOULD | FIXED. Removed. Those rows are now described only as narration stored as a plain fact; the same generic wording is used in the new section. |
| Privacy | F2: naming a specific type of pasted material points at third-party content in her chats | SHOULD | FIXED. Replaced with a generic "pasted-message" format everywhere, including the new section. |
| Privacy | F3: several "not saved" admissions spread through the body read as sloppiness | NIT | FIXED. The two "not saved" facts now sit in one bullet under "What these numbers can't tell you"; the note on unchecked authorship of the 121 candidates stays where it was, as suggested. |
| Privacy | F4: possible ambiguity in the cost label if the figure is not money billed | NIT | DECLINED (no change). The correction note calls it the "measured" cost and records no billing basis; there is no basis for relabelling it. Listed under open questions. |
| Privacy | F5: the authorship front-matter value is an internal label | NIT | DECLINED. The revision rules require the same front-matter keys; whether the site renders this key is for the publishing step. Listed under open questions. |
| Practitioner | F1: "checked it against the project's records" promises a check the reviewer could not make | MUST | FIXED in part. The evidence reviewer did check every figure against the primary records (its claim table cites them), so the claim is not false; the authorship line now says the panel checked the post and that one reviewer checked its figures against the records. A published aggregate table of marks was not added; the per-type tables already give the counts. |
| Practitioner | F2: the rule test can't show where the loss happens | MUST | FIXED. Replaced the inference with what was observed: the rules missed nine of eleven LOSSY rows; the reviewer, comparing rows with source turns, attributed seven to a lost referent and two to a dropped following sentence; that motivated testing a wider cut, and the post says this does not show a wider cut recovers meaning. |
| Practitioner | F3: "the five rows of the drop" sounds like specific rows were followed | SHOULD | FIXED. Now compares counts by kind and says they come from different samples, not rows followed through a repair. |
| Practitioner | F4: the interval needs its eligible population, sampling unit and method | SHOULD | FIXED. Re-checked the vet-3 sampling script: a seeded simple random draw of 60 rows without replacement from facts not in earlier samples; distinct turns occurred by chance. The post now says so and names the method (exact Clopper-Pearson binomial). Recomputed: 0.04% to 8.94%. |
| Practitioner | F5: the observed errors don't show what the 3,000-character gate would catch; the 160-character threshold's measurement is unnamed | SHOULD | FIXED. Re-checked the vet-2 sample: all four long turns were over 3,000 characters (shortest 3,202), now stated. Added what was measured for 160: across 12,397 quoted runs, the share with a line break or two or more sentences crosses half between 160 and 179 characters (engineering report on the third vet). |
| Practitioner | F6: "rarer" compares two losses with no counts | SHOULD | FIXED. "Rarer" removed; the post says the long-quote loss has not been counted. |
| Practitioner | F7: observed WRONG rows don't define a reusable grading rule | SHOULD | FIXED in part. The sentence now says every WRONG row in these samples contained text attributed to her that she had not typed, and that this is not a grading rule for other defects. DECLINED: publishing a prospective reversal rule with a synthetic example is project work, not a change the post can make; the post now reports that later vets handled reversals as their own stratum, where any reversal fails the design. |
| Practitioner | F8: the three-rule result lacks counting unit, overlap and settings | SHOULD | FIXED. The result is attributed to the engineering report, and the post lists what it does not record (per-rule or distinct-row counting, treatment of the WRONG row, the pronoun list, the length for "short"). |
| Practitioner | F9: the proposed re-vet can't choose between designs as described | SHOULD | FIXED by the F1 rework. The post now reports how the comparison actually ran: each design got its own blind 60-row vet on the same three strata and bar, and neither passed. |

### Open questions
- The "What followed" section was written in the revision pass from the project's tracking notes, which the evidence reviewer cited in its findings. The panel did not review that section's prose.
- The two records disagree on how many distiller rounds had a gap found by the local run (three named in the engineering reports, four in the decision record). The post states both; the record itself has not been corrected.
- The cost figure is described as measured in the project's correction note, which does not say how it was billed. If it is not money actually billed, the label could be tightened.
- Whether the site template renders the `authorship` front-matter value is for the publishing step to confirm.
- The drafting pass's source bundle held none of the records this post is built on; every figure was checked against the records directly by the evidence reviewer and, for the figures changed here, again in the revision pass.

### Edits after the final check
- The final check asked that the authorship line not overstate what the panel checked, since the figures in the "What followed" section were added after the panel. The line now adds, in the checker's wording, that the figures added in revision were checked against the same records before publishing.
- The final check asked that a verbatim quote of Mattie's own message be removed from the Bucket line. The quote is gone; the line now records her explicit yes to publish and the conditions it was given on, paraphrased, with no quoted words.
- The final check asked that the note drop internal policy wording about how costs are reviewed and any description of that check. The Bucket line's cost sentence was reworded to say only that the one cost line is a measured total for named coding rounds with its exclusions stated; the Evidence F1 row now says "a design comparison"; the Privacy F4 row and its resolution, and the cost item under open questions, were shortened to the labelling question alone.
