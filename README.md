<div align="center">

<img src="docs/images/icon.webp" width="128" height="128" alt="">

# Skill Shelf

**Every skill and plugin Claude Code uses, on one shelf.**<br>
See what you have, what it costs, and what needs an update.

<a href="https://github.com/PowerBeef/skill-shelf/releases/latest"><img src="docs/images/download.webp" width="280" alt="Download for Mac"></a>

Free and open source. For macOS 26 or later, on Apple silicon and Intel.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/shelf-dark.webp"><img src="docs/images/shelf-light.webp" width="920" alt="The Skill Shelf window. Ten skills stand on a wooden shelf as books, two of them with a red ribbon. Below them is a shelf of plugins."></picture>

</div>

Skills are easy to collect and easy to lose track of. Each one adds a little to every Claude session, some fall behind the
repository they came from, and they all sit in a hidden folder. Skill Shelf brings them out. You add, update, edit and remove
skills in one window, without the terminal, and turn plugins on or off or update them next to your skills.

It works with Claude Code in the terminal and in the Claude desktop app, which share the same skills.

## Read the shelf at a glance

<table>
<tr>
<td align="center" valign="bottom" width="25%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/thickness-dark.webp"><img src="docs/images/thickness-light.webp" width="88" alt="A thick red book next to a thin paper one"></picture></td>
<td align="center" valign="bottom" width="25%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/cloth-dark.webp"><img src="docs/images/cloth-light.webp" width="75" alt="A red book next to a green one"></picture></td>
<td align="center" valign="bottom" width="25%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/ribbon-dark.webp"><img src="docs/images/ribbon-light.webp" width="60" alt="A blue book with a red ribbon"></picture></td>
<td align="center" valign="bottom" width="25%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/faded-dark.webp"><img src="docs/images/faded-light.webp" width="30" alt="A faded, grey book"></picture></td>
</tr>
<tr>
<td align="center" valign="top"><b>Thickness</b><br>How much is inside</td>
<td align="center" valign="top"><b>Cloth</b><br>Where it comes from. Plain paper is only on your Mac</td>
<td align="center" valign="top"><b>Ribbon</b><br>An update is waiting</td>
<td align="center" valign="top"><b>Faded</b><br>Claude can’t pick it</td>
</tr>
</table>

## Look inside before you add

Start from a GitHub page, a folder, or a `.skill` or `.zip` file. You read the full text of each skill first, and Skill Shelf
points out scripts, commands that run by themselves, and tools it may use without asking. Then pick the ones you want.

<div align="center">

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/add-dark.webp"><img src="docs/images/add-light.webp" width="750" alt="The Add window for the anthropics/skills repository. Two of its 20 skills are ticked, and the text of algorithmic-art is open, with a note that it contains a script."></picture>

</div>

## See what changed, then update

A ribbon means the repository has something newer. Open the skill to see each change and its date. Update one, or all of them
at once. If an update would overwrite your own edits, it stops.

<div align="center">

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/update-dark.webp"><img src="docs/images/update-light.webp" width="800" alt="The page of the web-design-guidelines skill. Two changes are waiting, each with its description and date, next to an Update button."></picture>

</div>

## Decide how Claude uses each one

<div align="center">

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/choose-dark.webp"><img src="docs/images/choose-light.webp" width="800" alt="The page of the release-notes skill, with four settings: On, Name only, When I type it, and Off. It adds about 45 tokens to every session and was used 14 times."></picture>

</div>

| Setting | What Claude does | Adds to every session |
|---|---|---|
| **On** | Picks the skill when it fits your request | Its name and description |
| **Name&nbsp;only** | Sees the name but not the description, so it picks the skill less often | Its name |
| **When&nbsp;I&nbsp;type&nbsp;it** | Can’t pick it. You type `/` and its name | Nothing |
| **Off** | Can’t see it, and it’s gone from the `/` menu | Nothing |

You also see how often you used each skill, and when you last did. Plugins turn on and off as a whole.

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

Skill Shelf is an independent project. It isn't made or endorsed by Anthropic. The pictures show an example shelf, and the
skills and plugins in it belong to their authors.
