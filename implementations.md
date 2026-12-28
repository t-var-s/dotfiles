# Installer and distribution decisions

The repository publishes a self-contained Bash installer and independent web
assets through Netlify. `main` supplies the latest successful deployment; there
is no release pin. The generated installer reports a Git revision, with a
`-dirty` suffix for changes to the installer templates, manifest, build script,
or manifest-listed payloads. Unrelated generated build-service files do not
affect the installer revision label.

`installer/manifest.tsv` is the explicit installation boundary. It maps IDs and
repository sources to paths below the current user's canonical home directory,
with an application validator and minimum version. Builds reject unsafe paths,
duplicate IDs, overlapping destinations, reserved backup paths, non-text files,
and heredoc delimiter collisions. Payloads use quoted heredocs and must end in
a newline; empty files are permitted.

The build publishes only its generated `dist/`. It stages output before replacing
the previous generated directory, validates canonical cleanup targets and
sentinels, and copies Git-tracked `web/` assets into a separate `/web/` namespace.
Remote installation needs no Git checkout or subsequent network request.

Netlify's ignore command compares `CACHED_COMMIT_REF` with `COMMIT_REF`, excluding
only the root `README.md`. A README-only change between two different commits skips
the build. Any other change, including new paths, triggers it. Missing references
or Git comparison failures explicitly return 1 so deployment can proceed.

Identical references also build, because they carry no comparison history. Netlify can pass the commit being built as `CACHED_COMMIT_REF`, apparently when no build cache is available. The push of 707a1f2, almost three months after the previous build, was cancelled as "no content change" although it differed from the published 0032fe1 in .vimrc and .shellrc, which leaves identical references as the only way the old command could exit 0. A manual retry of an already built commit therefore builds again.

The runtime targets Bash 3.2, Vim 7.4 and tmux 1.8. Vim settings guard clipboard
features and declare UTF-8 encoding. Version checks precede candidate validation.
Vim loads the candidate without user plugins, swap or viminfo; validation also
triggers Markdown settings. Tmux validation sources the candidate in its own
uniquely named server, then shuts down that server. Application validation is a
smoke test, not a proof of every interactive mapping or installed runtime build.

Vim disables modelines, so options written inside an opened file are ignored. Modelines have repeatedly been a way for a crafted file to run commands on open, most recently through key codes in Vim before 9.2.1608 (CVE-2026-160591, GHSA-f7c2-f595-5frh), and the Vim 7.4 targets cannot be assumed patched. A trusted file's modeline can still be applied by hand with :setlocal modeline followed by :e.

Netrw navigation uses `<Plug>NetrwLocalBrowseCheck` when available. Older netrw
releases, including v149, lack that action, so the Vim configuration copies the
buffer's native Enter mapping onto `l` before replacing Enter with search. The
copy resolves `<SID>` against netrw's original script ID so its private browsing
functions remain callable from the vimrc mapping.

Tmux checks its binary version with `tmux -V`, which does not connect to a server
still loading its startup configuration. It selects the unified 2.1+ mouse
setting or the four legacy mouse settings, and selects 1.8's empty `-c` argument
or 1.9+'s `pane_current_path` format. The centered
workspace uses a shell test of `window_panes`, percentage splits and pane swapping
instead of newer format comparisons, `if-shell -F` or `split-window -b`. It keeps
the original shell active in the middle, starts both margins in its directory,
and leaves existing multi-pane layouts alone. Proportions are approximate because
pane borders and integer cell widths affect rounding.

Each `if-shell` branch starts with `run-shell true`. The original 1.8 release
can free its conditional callback data before the job's cleanup accesses it
when a branch finishes synchronously. Yielding the branch through a shell job
avoids that lifetime bug without changing the resulting settings or layout.

Shell startup files hold machine-local state that tools keep appending to, so ~/.bashrc and ~/.zshrc are the one place where the installer merges instead of replacing. One source file, .shellrc, is listed in the manifest twice, once per destination. The bash and zsh validators select block mode; there is no separate manifest column for it. The installer wraps the payload in two exact marker lines plus a one-line notice and merges that block into a snapshot of the existing file: replaced in place when one well-formed block exists, appended after a blank line when there is none, refused when markers are repeated, unpaired or reversed. Slicing uses line numbers with head and tail so bytes outside the block, including a missing final newline further down, are reproduced exactly. The build rejects a source that contains a marker line.

The merged result is an ordinary whole-file candidate, so up-to-date detection, diff, backup, the change checks before replacement and the rename are shared with every other file. The merge works from the same snapshot those checks compare against; an edit made to the startup file during review therefore aborts instead of being silently dropped from the merged copy.

The source has comment-delimited common, bash and zsh sections. Shell sections are guarded by BASH_VERSION and ZSH_VERSION, expanded with a default so the block also loads under set -u. A shell parses a whole compound command before running any of it, so the guard does not hide one shell's exclusive syntax from the other; definitions must parse in both. Splitting the source per shell at build time would lift that constraint but was not worth the extra build rules. Options missing from older releases, such as autocd before Bash 4.0, are attempted with errors silenced instead of gated on a version.

The bash validator applies its minimum to the Bash executing the installer, read from BASH_VERSINFO, since that shell is always present even when PATH has no bash. The zsh validator needs zsh on the path and skips its row otherwise. Both parse only the block, with -n, rather than the merged file: sourcing would execute the definitions, and parsing the user's own lines could reject a file for content the installer does not own. The zsh 5.0 minimum matches the era of Vim 7.4 and tmux 1.8 and is a declared target, not an exercised one. The destinations are fixed paths; ZDOTDIR and Bash login-shell files are left to the machine's own setup.

Restore keeps its exact path: a startup file unchanged since installation returns to its original bytes, or is moved into the backup if the installer created it. Because these files are edited far more often than the others, and one changed file stops the whole restoration, restore also has a block-only path. The backup manifest records the mode. When the file has changed but its block still equals the installed block, restore swaps that block for the one found in the original, or removes it, and keeps the later edits. A changed block still stops restoration; an absent block counts as already undone. Removing a block leaves the separating blank line behind.

Local validation on macOS exercised startup, reload, mouse options, pane
navigation, zoom, the single-pane guard and directory inheritance using both
tmux 3.7c and an uninstalled build of the original 1.8 release. The 1.8 build
used the bundled vis compatibility implementation and an explicit ARM Darwin
build target with the existing compiler and libraries. Target-machine checks
remain separate from this local runtime validation.

The installer is interactive, with prompts on `/dev/tty` and explicit opt-in for
each changed file followed by one final confirmation. No terminal means no
installation. The entry point appears after all generated functions/payloads,
reducing premature execution on interrupted piped downloads. Downloading to a
file and checking curl's exit status before execution is still stronger.

Symlink destinations/ancestors and non-file destinations are skipped. Existing
files are compared again after review and immediately before replacement to
catch intervening edits. This is not a filesystem transaction or protection
against a concurrently hostile process changing paths between checks.

All selected originals and installed snapshots are saved before replacement.
Files are individually replaced by same-directory renames. Existing permissions
are preserved; new dotfiles are private. Whole installations are not atomic:
if a later replacement fails, earlier replacements remain and can be restored.

Each backup run includes its own restore script and completion markers. Restore
compares current bytes with that run's installed snapshot and refuses to discard
later edits. It restores originals, moves newly created files into the backup,
and can resume partial restoration. It retains backup history and empty parent
directories. Subsequent updates should be undone newest first.

Stage one is local implementation and validation. Stage two is publishing through
the existing Git-connected Netlify project and exercising the served installer
on target machines, including actual minimum-version binaries. Browser toolbox
behavior can be developed independently under `web/`.
