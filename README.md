# claude-skills

[Claude Code](https://claude.com/claude-code) skills by greenjon, packaged as a plugin marketplace.

| Plugin | What it does |
|---|---|
| [fdroid-publish](plugins/fdroid-publish) | Publish an Android app on F-Droid as a reproducible build signed with your own key |

## Install

Install one plugin directly:

```
/plugin install fdroid-publish --marketplace greenjon/claude-skills
```

Or add the marketplace once and browse it with `/plugin`:

```
/plugin marketplace add greenjon/claude-skills
```

Updates arrive with `/plugin marketplace update greenjon`.

## Adding a skill

Each plugin lives in `plugins/<name>/` with `.claude-plugin/plugin.json`, a `README.md` and its skills in
`skills/<skill-name>/SKILL.md`. List it in `.claude-plugin/marketplace.json`, bump the plugin's `version` on every
change, and check with `claude plugin validate .`.
