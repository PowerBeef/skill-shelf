# Skill Shelf

A small Mac app that shows the skills and plugins Claude Code uses in every project, and keeps them up to date.
It works with Claude Code in the terminal and in the Claude desktop app, which share the same skills.

Skill Shelf is an independent project. It isn't made or endorsed by Anthropic.

- **Add** skills from a GitHub page, a folder, or a `.skill` or `.zip` file. You read what each one says before it goes in.
- **Update** the skills and plugins that come from a repository, after seeing what changed.
- **Choose** how Claude may use each skill: On, Name only, When I type it, or Off. Turn plugins on or off.
- **See the cost**: about how many tokens each one adds to every session, and when it was last used.
- **Edit** the skills kept only on your Mac, and **remove** the ones you don't need.

## Install

1. Download the `.dmg` file from the [latest release](https://github.com/PowerBeef/skill-shelf/releases/latest).
   Open it and drag Skill Shelf to Applications.
2. Open it. Your skills and plugins are already there.

You need macOS 26 or later, on Apple silicon or Intel.

- Adding from GitHub and updating need Git. If it's missing, the app offers Apple's free developer tools, which include it.
- Plugins need Claude Code 2.1.287 or later. Without Claude Code, you can still manage skills.

To uninstall, move the app to the Trash. Your skills stay where they are. You can also delete `~/.claude/skill-shelf-backups`.

## What it changes on your Mac

Everything is in Claude Code's own folder, `~/.claude`. When Skill Shelf opens, it downloads the latest lists of changes there,
to compare them with what you have. The skills and plugins that Claude uses only change when you press something.

| You | Skill Shelf |
|---|---|
| add from GitHub | downloads the repository to `skill-sources` and links the skill from `skills` |
| add a folder or file | copies it to `skills`, or links to the folder if you choose that |
| remove a skill | moves its folder to the Trash, or removes the link and leaves the original alone |
| switch a skill | writes one line under `skillOverrides` in `settings.json` |
| switch or update a plugin | asks Claude Code to do it, with its own `claude plugin` command |
| update a skill | downloads the new version, and stops if that would overwrite your own edits |

Before each switch, it saves `settings.json` to `skill-shelf-backups` and keeps the latest 20. The app's own preferences, such
as its window size, are kept where macOS keeps them for every app.

It has no account and collects nothing. It connects to the internet only to:

- reach the repositories your skills and plugins come from, when it checks for updates and when you add or update something
- ask GitHub for the latest version of Skill Shelf, when it checks for updates. The request says nothing about your skills,
  and a new version is only offered as a link. Nothing installs by itself.

It checks when it opens and when you press the button.

## Safety

Claude does what a skill says, so a skill from a stranger deserves a look. Before you add one, Skill Shelf shows its full
text and points out scripts, commands that run by themselves, tools it may use without asking, and invisible characters.
That helps you decide. It doesn't prove that a skill is safe.

## Limits

- New Claude sessions follow your changes. Sessions already open may not.
- Skills and plugins that belong to a single project aren't shown.
- Costs are Claude Code's own way of estimating. Text that a plugin adds when a session starts isn't included.
- "Last used" comes from a record that Claude Code doesn't document. If that goes away, so does the line.
- If you set `CLAUDE_CONFIG_DIR` only in your shell, an app opened from Finder doesn't see it. Open Skill Shelf from that
  shell instead: `open -a "Skill Shelf" --env CLAUDE_CONFIG_DIR="$CLAUDE_CONFIG_DIR"`

## Build it yourself

You need macOS 26 and Swift 6.2 or later. It was made with Xcode 27.3 and uses no other packages. `Sources/SkillKit` reads
and changes the configuration, and `Sources/SkillShelf` is the interface.

- `./build.sh` makes `Skill Shelf.app` in this folder. Give another folder to put it there.
- `swift test` uses throwaway folders and repositories, never your real ones.
- `./release.sh` makes a `.dmg` signed with your own Developer ID. Run it without options for a test version.
- If you share your own version, change `CFBundleIdentifier` in `Support/Info.plist` so the two don't clash, and
  `SkillShelfRepository` so it looks for new versions in your repository.
- To try the app on a copy of your configuration: `open --env CLAUDE_CONFIG_DIR=/path/to/a/copy "Skill Shelf.app"`.
  Paths in the copy's `plugins/*.json` must point to the copy too.

## License

[MIT](LICENSE). You may use, change and share it, as long as you keep the copyright notice. It comes with no warranty.
