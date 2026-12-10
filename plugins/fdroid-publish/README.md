# fdroid-publish: a Claude Code skill

Gets an Android app onto F-Droid as a **reproducible build**: F-Droid builds your app from source, finds it identical to
the APK you signed and put on GitHub, and ships *your* APK. Same key everywhere, so F-Droid and GitHub installs update
each other.

## Install

In Claude Code:

```
/plugin install fdroid-publish --marketplace greenjon/claude-skills
```

(Or copy `skills/fdroid-publish/` to `~/.claude/skills/`.) Then, in Claude Code in your app's repo:

> Publish this app on F-Droid.

Claude audits your build for things that break reproducibility, writes the F-Droid metadata and store listing, proves
the build matches in F-Droid's own build container *before* you release, and prepares the merge request to F-Droid. It
asks before releasing, pushing or opening the merge request.

## What you need

- Linux (or WSL) with podman or docker, and a few GB of disk for F-Droid's build image.
- Your app's source on GitHub/GitLab, release APKs signed with your own key (not only Play App Signing).
- A GitLab account with a fork of https://gitlab.com/fdroid/fdroiddata. The `glab` CLI, logged in, lets Claude open the
  merge request for you; otherwise it gives you the web steps.

Each F-Droid build takes 10–30 minutes; Claude runs them in the background.

F-Droid usually turns away apps younger than about 3 months unless you already have apps there. Claude checks this
first and tells you how likely acceptance is before you put in the work.
