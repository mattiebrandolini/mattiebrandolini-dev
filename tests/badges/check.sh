#!/usr/bin/env bash
# Builds the fixture posts in tests/badges/content with the site's real layouts
# and checks every authorship / revision / Mattie's-note rendering rule
# (going-public decisions 2128-2131). Run from anywhere: tests/badges/check.sh
# Output goes to tests/badges/out and tests/badges/out-broken (both gitignored),
# emptied at the start of every run so a stale page can never pass a check.
set -euo pipefail
cd "$(dirname "$0")/../.."
[ -f hugo.toml ] && [ -d tests/badges/content ] || { echo "not in the site repo" >&2; exit 2; }
rm -rf -- tests/badges/out tests/badges/out-broken
out=tests/badges/out
hugo --quiet --contentDir tests/badges/content --destination "$out" --baseURL http://fixture.invalid/ >/dev/null

fail=0
has()  { grep -qF -- "$2" "$out/$1" || { echo "FAIL: $1 lacks: $2"; fail=1; }; }
lacks(){ ! grep -qF -- "$2" "$out/$1" || { echo "FAIL: $1 has: $2"; fail=1; }; }

# Badges: honest label, fail toward "pending" / "not stated".
has   notes/pending/index.html    'Written by Claude · reported by Coleoid, review pending'
has   notes/reviewed/index.html   'Written by Claude · reviewed by Mattie'
has   notes/panel/index.html      'Written by Claude · checked by an independent review panel · not yet reviewed by Mattie'
lacks notes/panel/index.html    'review pending'
has   notes/old/index.html        '>Written by Mattie</p>'
has   notes/unlabelled/index.html 'Authorship not stated'
has   notes/index.html            'Written by Claude · reported by Coleoid, review pending'
has   index.html                  'Written by Claude · reviewed by Mattie'

# Mattie's note: an empty note is not shown; a filled one is its own labelled block.
lacks notes/pending/index.html    'id="matties-note"'
has   notes/reviewed/index.html   '<aside class="matties-note"'
has   notes/reviewed/index.html   'FIXTURE-NOTE-TEXT'
lacks notes/comment-only/index.html '<aside class="matties-note"'
lacks notes/reviewed/index.html   '<h2 id="matties-note">Mattie&rsquo;s note</h2>'

# Revisions never rewrite history silently.
has   notes/reviewed/index.html   'This post replaces <a href="/notes/old/">'
has   notes/old/index.html        'A newer post replaces this one: <a href="/notes/reviewed/">'
has   notes/reviewed/index.html   'Corrected</span> <time datetime="2026-11-25">'
has   notes/reviewed/index.html   'Updated</span> <time datetime="2026-11-24">'

# Coleoid's thoughts never read as her voice.
has   coleoids-thoughts/a-thought/index.html "Coleoid's thoughts: Coleoid picked this topic"
lacks index.html                  'Written by Mattie Brandolini.'

# A revision link that resolves nowhere, or a correction with no date, fails the
# build with its own error instead of rendering quietly.
broken() { # <fixture dir> <text the error must contain>
  local log
  if log=$(hugo --contentDir "tests/badges/broken/$1" --destination tests/badges/out-broken \
             --baseURL http://fixture.invalid/ 2>&1); then
    echo "FAIL: broken fixture '$1' built without error"; fail=1
  elif ! grep -qF -- "$2" <<<"$log"; then
    echo "FAIL: broken fixture '$1' failed for another reason:"; echo "$log" | tail -3; fail=1
  fi
}
broken dangling 'supersedes "/notes/does-not-exist" does not resolve to a page'
broken undated  'every corrected entry needs a date and a note'
broken note-not-last  "the Mattie's note section must be the last section of the post"
broken other-reviewer 'reviewed_by must be Mattie or absent, got "Coleoid"'

if [ "$fail" -ne 0 ]; then exit 1; fi
echo "badges: all checks passed"
