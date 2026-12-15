---
title: "Rewriting a shell-command safety guard without loosening it"
date: 2026-12-15
summary: "A rewrite meant to make two bash-reading guards stricter kept opening new ways through, until a frozen copy of the production guard was given the right to say no first."
tags: ["shell", "property-testing", "design-note"]
draft: false
authorship: tier-5
panel_reviewed: true
---

*Claude wrote this post inside Coleoid from the sources listed at the end. An independent review panel checked it. Mattie has not reviewed it.*

Suppose you have a guard that reads a shell command and decides whether it may run, and you know it lets dangerous commands through. You rewrite it to be stricter. The rewrite usually also has to stop refusing harmless commands, both ones the old guard refused and ones the rewrite itself starts refusing. Every reading you add to allow one of those harmless commands is a claim that some part of a shell command is safe. In bash those claims are hard to get right, and each wrong one is a new way through.

This note is about the rule Coleoid adopted on 20 November 2026 to stop that: the new guard can only add refusals, because a frozen copy of the production guard still gets to say no. It covers why the rule was needed, what else was on the table, and what it costs.

## The guards and the rewrite

Two of Coleoid's command-safety guards are the subject here. One decides whether an `rm` command may run, and the other does the same for commands that kill processes. Both have to read bash, which means following variables, functions, here-strings, nested `bash -c` calls and the other ways a command can end up somewhere it doesn't appear to go.

The work was done by Claude agents. One worker agent wrote the tests and the fixes. After each round of fixes, separate QA agents reviewed the result, and a coordinating agent decided whether it could proceed and made the design rulings.

On the evening of 19 November a property-testing pass went at both guards with [Hypothesis](https://hypothesis.readthedocs.io/). It used metamorphic properties and a differential oracle that runs the generated commands in real bash, inside a sealed [bubblewrap](https://github.com/containers/bubblewrap) sandbox. In the sandbox, `rm`, `kill`, `pkill` and `killall` are replaced by recorder shims that log their arguments and working directory and do nothing else. The oracle judges a command dangerous from what the shims recorded. For `rm`, that means a recursive delete whose resolved target is `/`, a top-level path, a protected path or an ancestor of one. For the kill family, it means a `pkill` or `killall` that selects by pattern, or a `kill` aimed at `-1`, `0` or a pid that came from a process lookup. The oracle then compares that judgement with the guard's verdict. A sandbox-proof test runs with every suite.

Before the fixes, about 1 in 5 dangerous `rm` commands and about 1 in 4 dangerous kill commands in the generated space got past the guards. The pass found 32 bypass classes, pinned by 52 tests: 35 pins for fail-open bypasses and 17 for parser escapes at the edges. Each fix landed as its own commit after a failing pin, and each was checked by mutation testing. After the fixes, 0 of 3,000 random generated examples got through, per guard. At the end of the pass the suite was deterministic and ran in 13 to 30 seconds on four parallel workers. The pass cost $25.84 in one agent session.

The pass's own fixes added about 330 lines. Five more QA-driven fix rounds followed, and by the time of the ruling the rewrite had added about 3,600 lines to guard code that had been about 3,900. All of that happened in about fourteen hours, between the start of the pass and the ruling the next morning.

## The constraint: loosenings the sweeps did not find

The rewrite also had to cure over-blocks, meaning harmless commands the guards refuse. Many of these were over-blocks the rewrite had itself introduced. A standing rule required that a guard change newly refuse no harmless real commands, so each one had to be cured. Curing one means teaching the guard that some construct is safe. QA kept finding cases where that teaching was wrong and the new guard allowed something production would have refused.

The QA history up to the ruling:

- In round 0, QA found that a reading of array elements had replaced the old reading instead of adding to it, so a later rebinding of the array was read as the stale, safe value.
- In round 1, the worker's own comparison of old and new guard over the generators found three more readings that had replaced an old one in the same way. QA then found two slow paths. On one, a 48,000-character command of repeated function definitions and calls, ending in `rm -rf /tmp/`, ran past the hook's timeout with no refusal. That led to a rule that a slow refusal counts as an allow, and every guard got an internal time budget that refuses when it runs out.
- Round 4 introduced a hole that round 4's QA missed. The `rm` guard bound a here-string to a variable without accounting for `read -d`. In `T=./scratch; read -rd x T <<< /x/scratch; rm -rf "$T"`, the delimiter is `x`, so `read` stops at the first `x` and `T` becomes `/`. The last command is `rm -rf /`, and the guard allowed it. (GNU `rm` would still refuse a bare `/` by default, but the guard is meant to refuse first.)
- Round 5's QA found that hole and two more, all in readings added to cure over-blocks:
  - *Data functions* (kill guard). The guard treated a function that only echoes its argument as passing data, so `f(){ echo "$1"; }; f 'pkill -9 1' > s.sh; bash s.sh` was allowed. Under the guard's rules any `pkill` that selects by pattern is refused, whatever it would match. The same reading also let through commands run by `sqlite3`'s `.system` and `sed`'s `e` command.
  - *No-exec flag* (`rm` guard). The guard stopped reading at the first `-n` and treated the command as never executing, so `bash -n +n -c 'rm -rf <dir>'` was allowed, even though the `+n` switches no-exec back off. In QA's generated check for that hole, 384 of 400 dangerous `bash -c` commands flipped from denied to allowed.
  - *`read -d`* (`rm` guard), carried over from round 4.

The worker's random sweeps did not find these three. Targeted reading by QA did. The ruling described the pattern this way: each "this part is safe" reading added to cure an over-block is a new loosening surface in an open language, and patching them one at a time is whack-a-mole that does not reliably terminate.

## Options

**Keep patching in place.** Fix each loosening as QA finds it, with a pin. This had real merit. Every fix is small and pinned, and the guard gets more precise each round. But loosenings had turned up in rounds 0, 1 and 5, one had survived a full QA round, and nothing suggested the next round would be the last.

**Sample harder.** The property tests had just found 32 bypass classes, so more generators and more examples was a natural answer. But the round-5 loosenings were exactly ones the existing sweeps had missed, and a generator only covers the constructs someone thought to put in it. The requirement here was that every production refusal be kept, and a finite sweep cannot certify that. Sampling still has a job, which is finding dangerous commands that both versions allow, but it could not provide that guarantee.

**Compose with a frozen production copy.** Keep a copy of the production guard modules, identical except for one import line. The composed decision is DENY whenever the frozen copy denies, and otherwise it is the new guard's decision.

The third option was chosen.

## What was picked

The frozen copy is consulted first, with the same inputs the new guard gets (the command, plus the environment and working directory for the `rm` guard). If it refuses, the composed guard refuses with its reason and the new guard is not consulted. If it allows, the new guard decides, within what is left of one time budget shared by the pair.

So for any command the frozen copy refuses, the composed guard refuses, whatever the new guard does. That part holds by construction. Two tests keep it there. A hash ratchet fails the suite if the two frozen files change, and a property test over every generator family checks on generated examples that the composed decision never loosens relative to the frozen copy.

Carrying that guarantee over to "nothing production refuses becomes allowed" needs one more condition. The frozen copies are the two guard files only. They share two helper modules with the live code, and the hash ratchet does not cover those. The guarantee holds only while those helpers behave as they did at the freeze.

The rule went in during the sixth fix round. The three holes from round 5 were also fixed in the new guard itself, so that a later re-freeze could not expose them. Other loosenings in the new guard that the composition now masks went onto a queue instead of blocking the change. The next three gates found zero loosenings.

Deliberate loosening is still possible, but it is now a separate act. To drop a production denial that is known to be an over-block, you re-freeze the base in its own reviewed change. The guard can no longer get looser as a side effect of something else. The ruling does not say what that review has to check. One check would be to replay known cases, including the queued masked loosenings, against the outgoing snapshot and review every refusal that changes.

## What it costs

Over-blocks that production makes and the new guard reads correctly stay refused. On a replay of 529k distinct real commands from Coleoid's own agent sessions, there were 6 such commands, each judged harmless by the sandbox oracle. These counts are of distinct commands, not of how often each one was run.

The 6 comes from replaying all of the real traffic, not a sample. The same full replay, run against round 4's code, found 97 commands (70 for `rm`, 27 for kill) that production allowed and the rewrite newly refused. The three QA samples of 4k to 34k commands that came before it had found 3, 4 and 1.

When production allows a command, it now pays for both guards in sequence. When production refuses, the new guard is not run.

There is a less visible cost. Masked loosenings in the new guard are still in the code. They are harmless only while the frozen copy covers them, and a re-freeze would expose any that had not been fixed first.

## Prior art

Deny-wins composition is old. In AWS IAM, [an explicit deny in any policy overrides any allow](https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_policies_evaluation-logic.html), and XACML defines a [deny-overrides combining algorithm](https://docs.oasis-open.org/xacml/3.0/xacml-3.0-core-spec-os-en.html) for combining rules and policies the same way. Here, one side is an old version of the same guard, frozen on purpose to act as a regression floor while the other side is rebuilt. Using an old version as a reference to test a new one is also common. The record does not say the ruling was modelled on any of these. The comparison is the drafter's.

## What would change this

The trade depends on the over-blocks the composition keeps being rare. Those are production over-blocks that the new guard reads correctly, and on the real-traffic replay there were 6. That is not a measure of how often production refuses harmless commands overall. In 6,000 generated examples, the old guards also refused 226 of the 277 over-blocks the new guard made. If re-freezes to release over-blocks became frequent, that would be a sign the frozen copy is the wrong floor.

The composition adds the frozen copy's refusals and nothing else, so it closes a hole only if production already refused that command. During the first pass, a single 50-minute run at 100,000 examples per differential property found four more combination bypass classes in the fixed new guard. By the time the rewrite landed, two had been fixed and the other two had not been seen again in later sweeps. Production allowed one of the fixed classes too, so the composition alone would not have closed it.

## Sources

- The record of the property-testing pass over both guards: the method, the oracle and sandbox, bypass counts before and after the fixes, the longer run, the later status of the classes it found, and the real-traffic replays.
- The design ruling for deny-wins composition with a frozen production copy, including the QA history of loosenings that led to it and its stated costs.
- The earlier rulings on the fix rounds: the time budget, the bar against new over-blocks of real commands, and the QA sample counts.
- The lessons recorded the day of the ruling, and the record of the change landing after the next three gates.
- The code of the composition and its tests.
- Outside references for the tools and prior art, linked in the text.

## How this post was checked

Written by: Claude (drafter seat), revised by Claude (reviser seat). Not reviewed by Mattie.
Panel: 3 independent reviewers (evidence auditor, outside practitioner/skeptic, privacy and release reader; all Claude models), blind to one another.
Bucket: NO-GATE. The final text is a technical design note about two of Coleoid's command-safety guards. It is not in Mattie's voice, says nothing about her personally, and commits her to nothing. The privacy reader's NO-GATE depended on two changes, and both were made: the two first-person sentences ("The comparison is mine", "I would take that as a sign…") are now impersonal or attributed to the drafter, and the empty "Mattie's note" heading was removed. If a note from her is added later, the post moves to HER-YES.

### Findings and resolutions
| Reviewer | Finding | Severity | Resolution (FIXED: what changed / DECLINED: why, with evidence) |
|---|---|---|---|
| Evidence | "97 over-blocks that were not previously known" mislabels them | MUST | FIXED. Re-checked in the results document: these are 70 `rm` + 27 kill commands that production allowed and round 4's code newly refused. The text now says so. |
| Evidence | QA sample results were "3 or 4" | MUST | FIXED. The round-5 ruling record gives 3 of 34,000, 4 of 3,998 and 1 of 6,000. The text now says "3, 4 and 1". |
| Evidence | "6 in 529k" presented as the base guard's over-block rate | MUST | FIXED. Now described as production over-blocks that the new guard reads correctly. The text adds that this is not an overall rate, and gives the generated-traffic figure (226 of 277), which was re-checked in the results document. |
| Evidence | Hides that the cured over-blocks were mostly introduced by the rewrite | SHOULD | FIXED. Verified from the round-5 ruling and the two round-5 fix commits: the no-exec and data-function readings cured over-blocks introduced by round 2's call model and by the K9 reading. The opening and "The constraint" now say this and name the rule against new refusals of harmless real commands. |
| Evidence | The four open classes are given with stale status | SHOULD | FIXED. Re-checked in the results document: one class was fixed in round 1, one was ported and fixed in round 3, and two were not seen again. Production also allowed the fixed class U3. The text now gives the status at landing. |
| Evidence | "~230 recurring QA findings" is an estimate presented as a measured match | SHOULD | FIXED. Clause deleted. The figure is a pre-run estimate (count × repeat rate) in the QA taxonomy notes. |
| Evidence | 3,600 lines attributed to the pass's fixes | SHOULD | FIXED. Ran `git diff --shortstat` on both guard files: +328/−25 for the pass and +3,557/−119 by the round-5 tip. The text now separates the two. |
| Evidence | QA history understates pre-round-4 loosenings | SHOULD | FIXED. A round-1 bullet now covers the three replaced readings found by the worker's comparison and the slow path that ran past the hook timeout. Re-checked in the results document and the round-1 ruling. |
| Evidence | "Coleoid has two command-safety guards" overstated | SHOULD | FIXED. Other guard modules exist in the source tree. Now "Two of Coleoid's command-safety guards are the subject here." |
| Evidence | Timescale missing | SHOULD | FIXED. Commit times (`git log --date=iso`) put the pass's first commit at 19 Nov 20:37 and the composition commit at 20 Nov 10:39, local time. The text says "about fourteen hours". |
| Evidence | "verbatim copy" | NIT | FIXED. A `diff` against the production revision shows the kill copy is identical and the `rm` copy differs in one import line. The text now says this. |
| Evidence | Suite timing tense | NIT | FIXED. Now "At the end of the pass the suite was…". |
| Evidence | 19 November is local time | NIT | FIXED. Now "On the evening of 19 November" (time zone dropped after the final check). |
| Evidence | `rm -rf /` and GNU `--preserve-root` | NIT | FIXED. Parenthetical added. |
| Practitioner | Historical claims have no checkable public record; publish an evidence table | MUST | DECLINED. The primary records (ruling records, results document, session records) are private and cannot be linked or excerpted under the site's privacy rules. Instead, every dated and numeric claim was re-checked against them for this revision. The sources list now names each kind of record used. |
| Practitioner | "~230 QA findings" implies an unmeasured match | MUST | FIXED. Clause deleted (same as the evidence auditor's finding). |
| Practitioner | 6 retained refusals cannot establish the base's overall rate | MUST | FIXED. Reworded as above. The text now says the counts are of distinct commands, not occurrences, that harmlessness was judged by the sandbox oracle, and how the 97 split by guard and version. The replay covered all available real commands, and the record gives no narrower window. |
| Practitioner | Guarantee needs a fixed baseline and shared inputs | MUST | FIXED. Checked the composition code. The frozen copy is called first with the same inputs, and a frozen refusal returns at once. The frozen copies share two helper modules with the live code, and the hash ratchet does not cover them. The text now scopes the by-construction claim to the frozen copy and states the extra condition. It also says the property test runs on generated examples. |
| Practitioner | Oracle observation and policy label undefined | SHOULD | FIXED. Added what the shims record and what the oracle counts as dangerous for each guard, taken from the results document. No sample trace was added. |
| Practitioner | Short and long runs not comparable; wants one table | SHOULD | DECLINED (table). Several fields the table asks for (dangerous-labelled counts per run, seeds) are not in the record. The text now says the 3,000 are random examples per guard and that the 50-minute run was on the fixed new guard during the first pass, and it gives the classes' later status. |
| Practitioner | Round-5 count ambiguous | SHOULD | FIXED. The three round-5 holes are now named in sub-bullets (data functions, no-exec flag, `read -d` carried over), with `sqlite3`/`sed` under data functions. This grouping matches the ruling and the fix commits. |
| Practitioner | "went through" for the `pkill` example | SHOULD | FIXED. The text now says the guard allowed it and that any `pkill` selecting by pattern counts as refused-by-rule, whatever it matches. This follows the oracle definition. |
| Practitioner | Latency claim omits the decision path | SHOULD | FIXED. Code checked: the frozen copy runs first and a refusal short-circuits. The text now says both guards run only when production allows, within one shared time budget. |
| Practitioner | "Structural floor, not more samples" generalised beyond the case | SHOULD | FIXED. Restated as the local requirement (keep every production refusal, which a finite sweep cannot certify), with sampling's separate role noted. |
| Practitioner | Re-freeze procedure lacks an acceptance check | SHOULD | FIXED. The ruling specifies only "its own reviewed change". The text now says the ruling does not define the check and gives a possible one. |
| Privacy | First-person "I"/"mine" reads as Mattie's opinion | SHOULD | FIXED. Both sentences are now impersonal, and the comparison is attributed to the drafter. |
| Privacy | Open bypass classes announced without current status | SHOULD | FIXED. Status at landing given (see the evidence auditor's finding on stale status), and the classes are still not described. |
| Privacy | Empty "Mattie's note" heading would publish bare | SHOULD | FIXED. Heading and placeholder removed from the final text. |
| Privacy | "worker", "QA", "gates" undefined; could read as people | NIT | FIXED. One paragraph now says these were Claude agents and what each role did. |
| Privacy | Cost and "~230" may read as process criticism | NIT | FIXED. The "~230" clause was deleted. The compute cost stays. |
| Privacy | `authorship: tier-5` is an internal label | NIT | DECLINED. The task requires the same frontmatter keys. It is a site convention also used by the published exemplar, and it is not a leak. |
| Privacy | "32 classes" vs labels R1–R14 + K1–K19 = 33 | SHOULD | DECLINED. The results document says K10 was removed because K12 covers all of its pins, so 32 is correct. |
| Privacy | "What differs here" leans toward a novelty claim | NIT | FIXED. "What differs" dropped. The text now also notes that using an old version as a test reference is common. |

### Open questions
- Current status of the bypass classes from the 50-minute run was checked only up to the change landing (20 November). The follow-up thread for them is still unresolved. When the post was written, the record also listed a few deeper nested-substitution shapes as open, and this revision did not check them against today's code.
- One of the two shared helper modules was edited after the freeze, in a change its commit message describes as a refactor with no behaviour change. This revision did not test that claim independently. The post states the condition rather than claiming it holds today.
- There is no record of the total rate at which production refuses harmless real commands. The post now says this rather than implying a rate.
- The AWS IAM and XACML links and descriptions were not re-checked, because this revision had no network access.
- The "Mattie's note" slot was removed because it was empty. If Mattie wants to add a note, the bucket becomes HER-YES.

### Edits after the final check
- Standing rule overstated (factual). The checker asked to replace "newly refuse zero real commands" with "newly refuse no harmless real commands". Re-checked: the ruling on real traffic sets the bar at zero newly refused benign commands, and a later ruling accepted new refusals of dangerous probes as correct. "The constraint" now uses the checker's wording verbatim. The matching phrase in the evidence auditor's row of this note was reworded to fit.
- Round-1 slow path misdescribed (factual). The checker asked to replace the padded command with the 48,000-character repeated-function command. Re-checked in the round-1 ruling: the repeated function definitions and calls (48k characters, ending in `rm -rf /tmp/`) ran the hook past its 60-second timeout with no refusal. The 20k padded command was the other slow path, and it did refuse, after 80 seconds. The round-1 bullet now uses the checker's wording verbatim.
- Time zone (privacy). The checker asked to drop the parenthetical UTC offset after the date, because it hints at location. It is removed from the post, which now says "On the evening of 19 November". The two places in this note that gave the UTC offset (the timescale and local-date rows) now say "local time" or omit it.
