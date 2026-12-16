# mattiebrandolini.dev

Source for my writing site. Hugo, no theme — layouts and CSS are in this repo.

- `content/notes/` — operational notes and postmortems
- `content/tools/` — small things worth handing to other people
- `layouts/`, `layouts/partials/style.html` — the whole design

Built and deployed by Cloudflare Pages on push to `main`.

## Local

```
hugo server -D
```

## New note

```
hugo new notes/some-slug.md
```

Front matter supports `summary` (shown in listings) and `canonical`
(set when the piece was published elsewhere first).

## License

Two licenses, because this repo holds two kinds of thing:

- **Code** (Hugo layouts, config, and any utilities here) — Apache License 2.0.
  See `LICENSE` and `NOTICE`.
- **Written content** (everything under `content/`) — Creative Commons
  Attribution 4.0 (CC BY 4.0): <https://creativecommons.org/licenses/by/4.0/>.
  Reuse and quote freely, with attribution.
