# The wiki index is a short map now, and the record lists are generated

2026-12-24. `llm-wiki/index.md` had grown to 337 KB, because every record added a paragraph. It is now a map of about 9 KB with a few
starting points for each subject and the 25 newest records. `llm-wiki/articles.md` lists every record by month.

- **Adding a record:** write `raw/articles/YYYY-MM-DD-topic.md` with a first heading that states the result, add an entry to
  `log.md`, then run `python3 -I ~/.agents/skills/aros-architecture/wiki_index.py --wiki llm-wiki`. Never edit the lists by hand.
- The audit runs the same command with `--check` and fails when a list is stale, a link of the map is dead or the page is over 20 KB.
- The old page is `raw/index-until-2026-12-24.md`, moved without a change (sha256 begins `cc566727e384d462`). Its links are relative
  to `llm-wiki/`, so they do not open from its new place.
- The script comes from Vulkan4AROS (`scripts/wiki_index.py`), deployed with the aros-architecture skill.
