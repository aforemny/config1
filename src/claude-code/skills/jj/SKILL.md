---
name: jj
description: How to do version control in Jujutsu (jj) repositories, and how to do non-trivial changes in a separate jj workspace so parallel agents don't trample each other's edits. Use this whenever the current directory is inside a jj repo (a `.jj` directory exists, or `git status` shows a detached HEAD) and you are about to inspect history, commit, describe, rebase, discard changes, or start any change that touches more than a line or two -- even if the user only says "commit this", "make a branch" or "use git", and even if the repo is colocated with git.
---

# Working in jj repositories

These repos are Jujutsu (jj) repos, most of them colocated with git. jj is the
source of truth: git commands that change state (`checkout`, `switch`, `commit`,
`add`, `stash`, `reset`, `rebase`, `merge`, `branch`) bypass jj's model and
leave stray snapshots, detached HEADs and moved bookmarks that the user then has
to clean up by hand. Use the jj equivalent instead, even when the user says
"git" or "branch" casually -- they mean the concept, not the tool. Read-only git
plumbing that other tools run (e.g. Nix reading the git tree of a flake) is
fine.

## The model, in brief

- The working copy *is* a commit, `@`. Every jj command first snapshots your
  file edits into it, so there is no staging area and nothing to `add`.
- Changes have a stable **change ID** (e.g. `kxqsotwn`) that survives rewrites;
  prefer it over commit hashes when you refer to your work.
- Bookmarks (jj's branches) do not follow new commits automatically. Leave them
  alone unless a step below says otherwise.
- Commands that would open an editor hang in an agent shell. Always pass the
  message: `jj commit -m …`, `jj describe -m …`, `jj new -m …`. Never use `-i`
  / `--interactive` or `jj split` without paths; for `jj squash` pass `-m` or
  `-u`.

| Instead of (git)               | Use (jj)                                         |
|--------------------------------|--------------------------------------------------|
| `git status`, `git diff`       | `jj st`, `jj diff` (`--git` for a patch)         |
| `git log`                      | `jj log`; `jj log -r 'main..@'` for your work    |
| `git add … && git commit -m`   | `jj commit -m "msg" <paths>`                     |
| `git commit --amend`           | `jj describe -m`, or `jj squash <paths>` into @- |
| `git checkout -b x` / `switch` | `jj new <rev>` (no branch needed)                |
| `git checkout -- file`         | `jj restore <paths>`                             |
| `git stash`                    | `jj new` (the old @ simply stays as a commit)    |
| `git rebase`                   | `jj rebase -b @ -d <dest>`                       |
| `git reset --hard HEAD~`       | `jj abandon <rev>`                               |
| anything went wrong            | `jj op log`, then `jj undo` / `jj op restore`    |

## The default working copy is shared

The repo's main checkout is used by the user and by other agent sessions at the
same time, so its `@` often holds edits that are not yours. Before every
commit there, run `jj st`, pick out only the files you changed, and commit by
path: `jj commit -m "msg" path/a path/b`. A bare `jj commit` or `jj describe`
sweeps everyone's edits into your commit.

Filesets: pass one fileset per argument. A separate `'~ glob:…'` argument is
*unioned* with the others and selects nearly everything; write an exclusion as
one expression, e.g. `'src/ ~ glob:"src/*.lock"'`.

## Use a workspace for non-trivial changes

A jj workspace is a second working copy of the same repo with its own `@`.
Doing your change there means nobody's edits mix with yours and you can commit
freely. Use your judgement:

- **Workspace**: the change spans several files or steps, will take a while,
  involves builds/experiments that leave the tree half-broken, or `jj st` /
  `jj workspace list` shows that someone else is working in the default copy.
- **Default copy is fine**: read-only questions, and small self-contained edits
  (a line or two in one file) that you commit by path right away.

If you are unsure, use a workspace; it costs a few seconds.

If your current directory is already under `~/s/.ws/`, you are in a workspace;
just work there.

### Create

Workspaces live centrally under `~/s/.ws/<repo>/<task>`, where `<repo>` is the
basename of the repo's main checkout and `<task>` is a short kebab-case name for
the task (it doubles as the workspace name).

Start from the repo's **local** main bookmark -- `main`, or `master`/`trunk` if
that is what `jj bookmark list` shows. Don't use `trunk()`: it resolves to the
remote bookmark (often behind local `main`) or to the root commit in repos
without a remote. If the task builds on unmerged work, start from that change
instead.

```bash
repo=$(basename "$(jj root)")          # run in the main checkout
ws=~/s/.ws/$repo/<task>
mkdir -p "$(dirname "$ws")"            # workspace add needs the parent to exist
jj workspace add --name <task> -r main "$ws"
```

Then:

- Do all edits and commands inside `$ws` (absolute paths, or `cd "$ws"`).
  Editing the main checkout by accident defeats the point -- check paths.
- If the repo has an `.envrc`, run `direnv allow "$ws"` so its dev shell (tools
  like `colmena`, `agenix`, `npins`) is available there.
- In a colocated repo the workspace also gets a git worktree, so tools that
  read git (Nix flakes, linters) keep working.
- Commit as you go with `jj commit -m …` inside the workspace; there is no one
  else's work in it, so a bare commit is fine there.

### Finish

When the task is done and verified (build/eval/tests the repo's CLAUDE.md asks
for):

1. In the workspace, make sure everything is committed with a real description
   and `@` is empty: `jj st`.
2. Rebase your work onto the current local main (it may have moved since you
   started): `jj rebase -b <task>@ -d main`.
3. Check for conflicts: `jj log -r 'main..<task>@ & conflicts()'`. If there are
   any, resolve them in the workspace (edit the files, then `jj squash` into
   the conflicted change) and re-verify. If you cannot resolve them, stop here,
   keep the workspace and tell the user.
4. Remove the workspace: `jj workspace forget <task>`, then
   `rm -rf ~/s/.ws/<repo>/<task>` (forget drops the empty `@` and the git
   worktree but leaves the directory).
5. Do **not** move `main` or push; the user integrates. Report the change IDs
   and one-line descriptions: `jj log -r 'main..' --no-graph -T builtin_log_oneline`
   (run in the main checkout).

If the user asks you to stop partway, leave the workspace in place and say
where it is.

## Running under herdr

When `HERDR_ENV=1`, you are in a herdr pane. herdr shows each agent in its
sidebar as `<herdr workspace> · <tab>`, and the user tells parallel agents
apart by that. Keep one herdr workspace per repo (labelled after the repo) and
one tab per task, labelled with the same `<task>` name as the jj workspace:

- When you create a jj workspace for your task, label your own tab with it:
  `herdr tab rename "$HERDR_TAB_ID" <task>`.
- When the user wants another agent on a separate task, create its jj
  workspace as above and open a tab for it in the same herdr workspace, so the
  new agent starts inside it:

  ```bash
  herdr tab create --workspace "$HERDR_WORKSPACE_ID" --cwd "$ws" --label <task> --focus
  ```

  The new agent then finds itself under `~/s/.ws/` and follows *Finish* when
  done.

Don't rename the herdr workspace or other agents' tabs.
