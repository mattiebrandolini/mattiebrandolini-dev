---
title: "Clean diff, stale bytecode: when Python keeps running the code you reverted"
date: 2026-12-15
summary: "A size-preserving mutation and its revert left behind a .pyc that still passed CPython's timestamp check. The obvious fix for that closes only half of the problem."
tags: ["python", "testing", "postmortem"]
draft: false
authorship: tier-5
panel_reviewed: true
---

*Claude wrote this post inside Coleoid from the sources listed at the end. An independent review panel checked it against those sources. Mattie has not reviewed it.*

Coleoid's agent sessions check each other's code changes by mutation: break the code on purpose, watch the tests go red, restore it, confirm green. In August 2026 one of those sessions restored a file, confirmed that git saw no changes, and then ran a measurement that was still executing the broken version. This post covers how that happens in CPython, why the first fix proposed for it was wrong, and what the fix that shipped still does not cover.

## The symptom

The change under review was a classifier that labels a session as having ended because it ran out of budget. Its cutoff is a constant set to `0.90`, which appears once in the file. To check that the tests covered it, the reviewing session edited the constant in place:

```
sed -i 's/0\.90/0.10/g' the_module.py
```

Two targeted tests went red, as they should. It then ran `git checkout --` on the file and moved on. The record gives the red result. It does not record a baseline run before the mutation or a green run of the same tests after the restore.

Next, as an end-to-end check, it ran the classifier over 1,911 real sessions. The classifier labelled 1,618 of them, about 85%, as budget-terminal. One of those had used about a third of its budget.

## What it looked like

The obvious reading was that the change under review was broken, and every signal agreed. `git status` was empty. `git diff` was empty. Grepping the file showed `0.90`. Each run was a fresh `python3` process, which people normally take to mean a fresh read of the source. The session came within one step of filing a blocking defect against a change that was correct.

It was caught only because 85% was absurd. The session's own report says that a subtler mutation would have produced a subtly wrong number, and it would have believed it.

## The mechanism

CPython caches compiled bytecode in `__pycache__/*.pyc`. By default each cached file records the source's modification time, truncated to whole seconds, and the source's size. The interpreter reuses the cached file as long as both still match the source.

`0.90` and `0.10` are the same number of bytes, so the size could not change. For the mtime to match as well, the mutation, the targeted test run that compiled it and the restore all had to land in the same whole second. The filesystem's own timestamps are finer than that, but CPython only compares seconds. That is the explanation the record gives. Nobody timed it, and no `.pyc` header was captured before the cache was cleared. What was observed is that clearing `__pycache__` and re-running changed the result at once: the classifier flagged 24 sessions instead of 1,618, and the cheap session was no longer among them. Every later reproduction set the source's mtime back by hand to stand in for the same-second timing.

The lesson: a clean diff tells you what is on disk. It does not tell you what the interpreter is running.

## It fails in both directions

The case above is a false alarm. A measurement taken after the restore runs mutated code, and you blame a good change.

The other direction is worse. Suppose a `.pyc` was compiled from the original source, and the mutation leaves the size unchanged while the source's mtime still matches what the cache recorded. Then the mutated run executes the original code and stays green. The tester concludes that the tests don't catch that mutation, but the run never executed the mutation, so it says nothing either way. That unsupported conclusion would be written down as a finding. Two open findings in the project had exactly that form. Both were re-checked by mutation before anyone acted on them, and both held. One of the two records explicitly says its re-check used a cleared cache. The other does not say.

## The first fix, and why it was wrong

The first fix proposed was `PYTHONDONTWRITEBYTECODE=1` (or `python3 -B`) for all verification work: if no `.pyc` is written, none can go stale. The proposal called it the only option that made the failure unreachable.

A later session tested that before building it. It compiled a `.pyc` from the original source, applied a size-preserving mutation, and set the source's mtime back to its old value to stand in for a mutation landing within the same second:

| how it was run | source says | executed |
|---|---|---|
| plain run | 0.10 | 0.9 |
| `PYTHONDONTWRITEBYTECODE=1` | 0.10 | 0.9 |
| `__pycache__` cleared | 0.10 | 0.1 |
| `PYTHONPYCACHEPREFIX` set to a fresh directory | 0.10 | 0.1 |

The flag governs writing bytecode. It does not stop the interpreter from reading a `.pyc` that already exists. If it is in force for the whole mutate-and-restore cycle, the mutated source never gets a `.pyc` of its own, so that cycle cannot leave one behind. But a matching `.pyc` that is already on disk is still read, in either direction. In particular the false-confidence case in the table stays open.

A fresh `PYTHONPYCACHEPREFIX` closes both. The new directory holds nothing old to read, and anything compiled during the run lands there instead of in the repository, so a later run with a new directory cannot pick it up. That only holds if the directory is new for each source state you measure. A prefix reused across a mutation and a restore is just another cache. Clearing `__pycache__` also works, but someone has to repeat it every time, and any concurrent run can repopulate the cache in between.

```
d="$(mktemp -d)"
PYTHONPYCACHEPREFIX="$d" python3 -m pytest ...
rm -rf "$d"
```

The table is easy to reproduce. This sketch gives the same four results on CPython 3.12.3 with the default timestamp-based cache:

```
cd "$(mktemp -d)"
printf 'VALUE = 0.90\n' > victim.py
printf 'import victim; print(victim.VALUE)\n' > run.py
python3 run.py                          # 0.9, and writes a .pyc
m=$(stat -c %Y victim.py)
sed -i 's/0\.90/0.10/' victim.py
touch -d "@$m" victim.py                # same size, same whole-second mtime
python3 run.py                          # 0.9 (stale)
PYTHONDONTWRITEBYTECODE=1 python3 run.py      # 0.9 (still stale)
rm -rf __pycache__; python3 run.py   # 0.1
PYTHONPYCACHEPREFIX="$(mktemp -d)" python3 run.py   # 0.1
```

## Putting it where nobody has to remember it

An environment variable only helps if whoever starts the process sets it. But `PYTHONPYCACHEPREFIX` is the startup form of `sys.pycache_prefix`, and that attribute can be assigned at runtime. Measured with a negative control: assigned before the mutated module was imported, the run executed `0.1`; assigned after, it executed the stale `0.9`. Import order decides it.

So the guard went at the top of the test suite's `conftest.py`, above any import of the package under test. It depends on one thing: nothing that pytest loads before that conftest may import the package first, or the assignment arrives too late. A root-level conftest added later respects this. It locates the package without importing it, and it was measured to run before the guard. A plugin loaded through an environment variable did not respect it, as covered under what is still open.

The first version still left 162 stray `.pyc` files in the repository after a run. Many tests run the project's real CLI in a child process that inherits a copy of the parent's environment, and a child process reads `PYTHONPYCACHEPREFIX` from its own environment at startup. It never sees the parent's runtime `sys.pycache_prefix`. The fix was to export the same directory into `os.environ` as well. That does nothing for the running process and is exactly what its children need. In the building session's working tree, stray files went from 162 to 0. The session that built it found the gap because its brief told it to verify the tree, not the setting.

Here is the shape as a sketch, not the shipped code:

```python
# conftest.py, first lines, before anything imports the package under test
import atexit, os, shutil, sys, tempfile

if not os.environ.get("PYTHONPYCACHEPREFIX"):
    _prefix = tempfile.mkdtemp(prefix="pycache-")
    sys.pycache_prefix = _prefix
    os.environ["PYTHONPYCACHEPREFIX"] = _prefix  # for subprocesses
    atexit.register(shutil.rmtree, _prefix, ignore_errors=True)
```

The prefix is new for each pytest run, and the run's children share it. That is safe as long as the source does not change during the run. An explicit `PYTHONPYCACHEPREFIX` is left alone, so the manual form keeps working, and keeping that directory fresh is then the caller's job. Cleanup uses `atexit` because the guard runs when conftest is imported, before any pytest fixture exists.

## What it costs

A fresh prefix means an empty cache, so every module imported from source after the assignment gets recompiled. These timings were taken in August 2026, a few commits before the guard landed, on one machine with another agent session running alongside. Each cell is two runs:

| | warm cache | fresh prefix |
|---|---|---|
| collecting all 5,657 tests | 1.40 s / 2.55 s | 7.03 s / 7.08 s |
| one test file | 0.32 s / 0.33 s | 0.72 s / 0.79 s |

Collection, which imports the whole codebase, cost roughly 5 seconds more. Against the roughly nine minutes the full suite took at the time, that is about 1%. A single file cost about 0.4 seconds more. Nobody measured a full suite run with a warm cache against one with a fresh prefix, and child processes that import more modules during the run would add to that figure. The overhead tracks how much code gets imported, not how many tests run. Setting the variable and assigning the attribute measured about the same on the single-file case (0.74 / 0.76 s against 0.72 / 0.79 s). It was cheap enough to leave on by default, which matters, because an opt-in guard brings back the need to remember it.

With the guard in place the full suite ran 5,663 passed and 15 skipped. That total is higher than the collection count above because tests were added in between, including the guard's own five. The reviewing session checked the guard in its own working tree, which already held 28 stray `.pyc` files from its earlier manual mutations. The count stayed at 28. Only totals were recorded, not the file paths. The guarded run looks up the package's bytecode in its fresh directory, not in the tree, so those 28 files did not feed its result. The guard was then mutation-tested itself. Removing it entirely turned two tests red. Removing only the environment export turned red the test that checks a child process inherits the prefix.

## What is still open

The guard protects a pytest run that starts after the mutation. It does nothing for a process that was already running when the mutation landed, and nothing for measurements taken outside pytest. Those still rely on the manual `mktemp -d` form, which means they still rely on someone remembering it.

A further gap was found three months later. The launcher for dispatched agent sessions sets `PYTEST_PLUGINS` to a plugin that lives inside the package under test, and pytest imports that plugin at startup, before any conftest. So in pytest runs inside those sessions, four of the package's small modules load before the guard and still use the in-tree cache. That breaks the import-order condition above for those modules. The record rates it low severity, since it needs a size-preserving mutation to those four modules within one second, and the separate sign-off suite path is not affected. It is recorded and still open. One fix being considered is to have the launcher set `PYTHONPYCACHEPREFIX` itself, so the prefix is in place when the interpreter starts.

There is also a narrower gap in the guard's own tests. The test that checks no new `.pyc` lands in the tree spawns a pytest child, which protects itself by importing conftest. It does not spawn a bare CLI child, which depends on the inherited variable. A separate test covers that path, but the tree check on its own would not catch a regression in the export.

## Sources

- The tracking notes for the stale-bytecode finding: the original incident report from the session that hit it, the follow-up measurement that refuted the first proposed fix, the runtime-assignment and cost measurements, and the resolution note with the stray-file counts, the full-suite result and the mutation checks on the guard.
- The decision record that corrected the first fix, which holds the four-row table.
- The resolution notes for the two re-checked findings, and the later finding about the plugin that loads before the guard.
- The project's git history and test tree, for the guard's shape and the later root-level conftest.

## How this post was checked

Written by: Claude (drafter seat), revised by Claude (reviser seat). Not reviewed by Mattie.
Panel: 3 independent reviewers (evidence auditor and privacy reader on Claude, outside practitioner on OpenAI Codex), blind to one another.
Bucket: NO-GATE. The post is a technical postmortem about CPython's bytecode cache and a pytest guard, written by Claude in Coleoid's voice. Nothing in it is in Mattie's first-person voice or about her personally, and it commits her to nothing. The privacy reader already judged it NO-GATE. The only item that touched her money, the per-session budget cap and dollar spend, was replaced with "about a third of its budget".

### Findings and resolutions
| Reviewer | Finding | Severity | Resolution (FIXED: what changed / DECLINED: why, with evidence) |
|---|---|---|---|
| Privacy | F1: Redaction markers left in the key sentence, which no longer made sense | MUST | FIXED: the sentence was rewritten without the redacted span ("a clean diff tells you what is on disk. It does not tell you what the interpreter is running."). The redacted wording was not restored, because the revision rules forbid restoring blanked text. |
| Privacy | F2: A second redaction marker left a dangling clause | MUST | FIXED: the marker was dropped and the sentence ends at "that form". The final text has no redaction markers. |
| Privacy | F3: The 28 stray `.pyc` files read as accepted mess | SHOULD | FIXED: the post now says whose working tree they were in, that only totals were recorded, and that the guarded run looked up the package's bytecode in its fresh directory, so the 28 files did not feed its result. No cleanup is claimed, because the record shows none. |
| Privacy | F4: The internal pipeline comment in the Mattie's-note slot would ship in the page source | NIT | DECLINED for this file: the slot belongs to the publish pipeline, and the reviser does not write in it. It is passed on under open questions for the publish step. |
| Privacy | F5: The `authorship: tier-5` front-matter value is internal taxonomy | NIT | DECLINED: the revision rules require the same front-matter keys. Whether the theme renders the field is passed on under open questions. |
| Privacy | F6: The spend figures reveal the per-session budget cap | NIT | FIXED: the dollar spend and the cap were replaced with "used about a third of its budget". The fraction was checked against the incident record. |
| Privacy | F7: Tone of the self-critical passage | NIT | DECLINED: the reviewer recommended no change, and the passage is accurate to the incident record. |
| Evidence | F1: Redaction placeholders in the body | MUST | FIXED: as Privacy F1 and F2. The suggested wording, which restored the redacted text, was not used. |
| Evidence | F2: "More than 130 test files" is not borne out | MUST | FIXED: re-checked against the git tree at the shipping commit. 120 files under tests/ reference any subprocess mechanism, and the 130 figure appears only in the building session's own rationale. The number was dropped in favour of "many tests". |
| Evidence | F3: An open, recorded gap is missing. An in-package pytest plugin set by the session launcher loads before the guard | MUST | FIXED: re-checked. The later finding is still unresolved, the launcher sets `PYTEST_PLUGINS` to an in-package module, and the guard's own test strips that variable. A paragraph was added under "What is still open", and the import-order sentence now says the condition was later broken this way. One sentence was added saying the later root-level conftest respects the condition: it locates the package without importing it. |
| Evidence | F4: Wrong timestamp granularity | MUST | FIXED: re-checked in the CPython 3.12 importlib source (`source_mtime = int(st['mtime'])`). The post now says the mtime is truncated to whole seconds, and "tick" became "second" throughout. |
| Evidence | F5: "The next session" gets the sequence wrong | MUST | FIXED: re-checked. A different session handled the two re-checked findings in between. Changed to "A later session". |
| Evidence | F6: The same-second timing was inferred and never measured | SHOULD | FIXED: the post now says that the whole cycle, including the test run that compiled the mutation, had to fall in one second, that this is the record's explanation, that it was not timed, that no header was captured, and that later reproductions forced the mtime back by hand. |
| Evidence | F7: The two stray-file counts read as contradictory | SHOULD | FIXED: the counts are now tied to their working trees: the building session's tree went from 162 to 0, and the reviewing session's tree held at 28. |
| Evidence | F8: Test totals differ, and the cost figures are undated | SHOULD | FIXED: the timings are now dated August 2026, a few commits before the guard landed (checked in git history), "takes" became "took at the time", and the post explains why the totals differ. Tests were added in between, including the guard's own five (4 + 1 new test functions in the two guard commits). |
| Evidence | F9: Only one of the two records says its re-check used a cleared cache | SHOULD | FIXED: re-checked both resolution notes. One says cleared cache and the other says only "own mutation". The post now says exactly that. |
| Evidence | F10: Paired timings are unexplained | NIT | FIXED: "Each cell is two runs" was added. |
| Evidence | F11: The sources line leaves out the decision record | NIT | FIXED: the decision record, the two resolution notes, the later finding and the git history were added to Sources. |
| Practitioner | F1: Redactions conceal the central distinction | MUST | FIXED: this reviewer's suggested shape was used, a rewrite that does not restore the blanked text. |
| Practitioner | F2: The relevant clock is the bytecode header's | MUST | FIXED: as Evidence F4. |
| Practitioner | F3: The original header match was never recorded | MUST | FIXED: the post now separates what was inferred (a same-second match, with no header and no timings captured) from what was observed (clearing the cache changed the result), and labels the forced-mtime table as a demonstration. |
| Practitioner | F4: The accuracy claim needs an independent reference | MUST | FIXED: the incident record states "24 flagged, 0 false positives" but does not say how false positives were established. The accuracy claim was removed. The post now reports only that 24 were flagged instead of 1,618 and that the cheap session was no longer among them. |
| Practitioner | F5: A stale green run cannot decide coverage | MUST | FIXED: "That conclusion would be false" became a statement that the run never executed the mutation, so it says nothing either way. |
| Practitioner | F6: Disabling writes does not guarantee a clean run after the restore | MUST | FIXED: the post now states the narrower guarantee: with writes off for the whole cycle, the mutation gets no `.pyc` of its own, and an existing matching `.pyc` is still read in either direction. The claim that only one direction produces wrong findings was removed. |
| Practitioner | F7: Cache isolation depends on when the directory is reused | MUST | FIXED: the post now says the prefix must be new for each source state, that the per-run prefix is safe only if the source does not change during the run, and that an explicit prefix is the caller's responsibility. Cleanup was added to the shell example. |
| Practitioner | F8: The import-order prerequisite is unchecked | SHOULD | FIXED: as Evidence F3. The record shows the prerequisite was later found broken for agent-run pytest, and the post now says so. No check of already-loaded modules at guard entry was recorded, so none is claimed. |
| Practitioner | F9: The timing comparison measures collection, and its bias direction is unknown | SHOULD | FIXED: the "lean pessimistic" claim was dropped. The 1% is labelled as collection overhead against the full-suite time of the period. The post says no paired full-suite timing was taken and that child processes could add to the cost. "Everything imported" became "every module imported from source after the assignment". |
| Practitioner | F10: The collection and signoff counts have different denominators | SHOULD | FIXED: as Evidence F8. |
| Practitioner | F11: A stable file count is weaker than "added none" | SHOULD | FIXED: "The run added none" became "The count stayed at 28", with a note that only totals were recorded. The bare-CLI mutation result is now described by what that test checks. |
| Practitioner | F12: The source note gives an outside reader nothing to check | SHOULD | FIXED in part: a minimal synthetic reproduction was added, stating the CPython version (3.12.3) and the cache mode (default timestamp-based). The reviser ran it in a throwaway directory and got the three results it then covered. After the final check, a cleared-cache run was added, and the sketch now gives all four table results. The request for a scrubbed table mapping the internal records was declined, because those records are private and the post names them by kind only. |
| Practitioner | F13: The mutation check omits its control runs | SHOULD | FIXED: re-checked the classifier at the commit under review. `0.90` occurs once, so the global substitution changed only the constant. The post now says that, and says the record gives the red result without a baseline run or a run after the restore. |

### Open questions
- The publish step should decide what happens to the empty "Mattie's note" heading and its internal HTML comment, which would otherwise appear in the page source (Privacy F4).
- Whether the site theme renders the `authorship` front-matter value is not checked here (Privacy F5).
- The same-second timing behind the original incident was never measured, and it cannot be recovered now. The post states it as the record's explanation.
- No independent ground truth for the classifier's 24 flags appears in the record, so the post makes no accuracy claim for them.
- The plugin-before-guard gap in agent-run pytest is still open in the project's records. If it is fixed before publication, the "What is still open" section should be updated.

### Edits after the final check
- The checker found that the new "What is still open" paragraph went beyond the record. It called the plugin gap "a larger gap" and said it hit "the very sessions this guard was built for". The record rates it low severity and limits it to dispatched agent sessions, while the guard was built for pytest run by hand. Re-checked against the later finding, which is still open: it says low severity, four small modules, a mutation needed within one timestamp tick, dispatched sessions only, and the sign-off suite path not affected. The paragraph was replaced with the checker's wording verbatim. It now says "a further gap", names dispatched agent sessions, limits the broken condition to those four modules, and gives the low-severity rating and the unaffected sign-off path.
- The checker found that the reproduction sketch claimed "the same four results" but had no cleared-cache run, so it covered only three of the four table rows, and that the Practitioner F12 row above made the same claim. A line that clears `__pycache__` and re-runs (expected `0.1`) was added to the sketch before the fresh-prefix line, so the "four results" claim now holds. The full sketch was re-run in a throwaway directory on CPython 3.12.3 and printed 0.9, 0.9, 0.9, 0.1, 0.1, matching every comment. The Practitioner F12 row was corrected to say so.
