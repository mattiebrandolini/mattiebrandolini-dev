---
title: ""
date: 2026-08-19
summary: ""
tags: ["claude-code", "oauth", "postmortem"]
draft: true
---

RAW MATERIAL — not prose. Facts, timeline, commands. Mattie writes the post.

## The core finding

Two Claude Code config dirs holding credentials from the same account
invalidate each other. OAuth refresh tokens rotate on use; when two holders
exist, each refresh orphans the other's token family. Symptom is alternating
"401 expired" / "401 invalid" that looks like a server-side revocation and
isn't.

## The health check that lies

`claude --print` refreshes on demand and returns exit 0 while the STORED
access token is dead. It confirms that a fresh subprocess can get a token,
not that the credential on disk is live — which is the exact state the SDK
subprocess fails on.

Real check: is `.claudeAiOauth.expiresAt` in `.credentials.json` in the future.

## Second-order trap (this is the good part)

A running `claude` process reads `.credentials.json` ONCE at launch and holds
it in memory. After a correct fix, sessions started during the bad window keep
401ing. On 8/19, three sessions on pts/3-5 (started 14:59, 15:06, 15:08) were
still failing after the 18:53 repair, while a freshly spawned `claude --print`
succeeded.

So: verifying with a fresh subprocess proves the credential, NOT that the
user's existing surface works. Check for stale long-lived processes
(`ps` + `/proc/PID/environ` for CLAUDE_CONFIG_DIR) before declaring recovery.

## The wrong turn worth including

The tool's own RECOVERY text says "the stored token is dead; a fresh login is
required." That advice is wrong whenever a refresh token is present, and
following it triggers a /login — which is the rotation path that causes the
original outage. An expired access token with a live refresh token is fully
recoverable. An expired access token in an old backup is not evidence the
credential family is dead.

## The unresolved thing to end on

The two-holder rule is only evaluated at swap time. On 8/19 a stray holder at
`~/.claude` turned out to be work's credentials, sitting there since Aug 15 —
four days of the condition undetected because nothing checks continuously.

## Timeline (8/19, UTC)

- 14:42  swap installs personal slot
- ~14:4x refresh returns "401 OAuth access token has been revoked"
- 14:59 / 15:06 / 15:08  interactive sessions started against dead creds
- 18:53  `mirage-account work` restores work; verified with one real
         `CLAUDE_CONFIG_DIR=~/.claude-work claude --print` (exit 0)
- ~19:35 personal recovered via isolated-scratch-dir login
- after  pts/3-5 still 401ing — the in-memory-credential discovery

## Prior incident for context

7/22: same two-holder condition, hours of alternating 401s, "only a fresh
/login fixed it." 8/13: an apparently-dead personal credential was recoverable
from a newer backup — no login needed.

## CHECK BEFORE PUBLISHING

- [ ] confirm exact UTC timestamps against logs, not notes
- [ ] confirm the pts session start times
- [ ] decide whether to name mirage-account or describe it generically
- [ ] scrub: no emails, no /home/mattie paths, no tunnel hostnames
