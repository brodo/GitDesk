# Profiles switch the name and email commits are made with

## What a person sees

**What happens now.** A commit is made with the name and email of git's config. Settings › Git
edits those of the global config, for every repository; Repository Settings, under "Git
Config", picks "Use my global Git config" or "Use a local Git config", whose Name and Email are
written into the repository's own config. A person who commits as "Ada Lovelace
<ada@work.example>" at work and as "Ada <ada@home.example>" in their own projects types the
other name and email into each repository's settings, and again when one of them changes. The
commit form doesn't say whom a commit will be made as: it shows after the commit, in the
history.

**What GitHub Desktop does.** GitHub Desktop has no profiles a person makes; it has an identity
per signed-in account. Settings › Git, "Commit name and email", offers two choices: "Use Git
configuration" (the global config, which Settings edits, as GitDesk does now) and "Use a separate
identity for each account", under which each account has a Name and an Email, taken from the
account until edited. A repository is given an account under "Account" in its settings, whose
note says this "also selects the commit identity used by GitHub Desktop"; the tab Git Config then
says that GitHub Desktop manages the repository's commit identity and shows its name and email,
and that other apps keep using the repository's git config. GitHub Desktop doesn't change git's
config for it: it runs git with the identity in its environment. Its commit form shows an avatar
of whom it commits as, whose popover shows the email and opens the settings that set it, with a
warning badge where the email doesn't match the account's.

**What Tower does.** Tower has "User Profiles": they are made and edited in Settings, in the tab
User Profiles; a profile is a committer identity, and one of the places a signing key, GPG or
SSH, is picked. A repository is given one in the Settings of the repository's sidebar. The
commit area shows the profile as the user's avatar, which is clicked to see, manage or change
it, and when the commit area is expanded a profile can be picked for one commit. Its help
doesn't say what it writes into git's config, nor what happens to a repository when its profile
is edited or deleted.

**What is recommended.**

- The settings get a pane **Profiles**, after Templates, drawn as Templates is: a list of the
  profiles by their names, with + and − under it, and beside it the selected profile's
  **Profile Name** ("Work"), **Name** ("Ada Lovelace") and **Email** ("ada@work.example"). Each
  change applies at once. + adds "New Profile", with the name and email of git's global config,
  and selects it; − deletes the profile selected after no question, as a template is.
- The commit form gets a pop-up button under the description, beside Templates, titled by the
  profile the repository commits with, or **Git Config** while it has none; its help says whom
  the next commit is made as, "Commits as Ada Lovelace <ada@work.example>". Its menu lists
  **Git Config**, a separator, the profiles by their names, the one in effect checked, and after
  a separator **Edit Profiles…**, which opens the settings at the pane Profiles, as Mail's
  pop-up of signatures ends with Edit Signatures…. Picking one gives the repository that profile
  from then on, in every window of it.
- Repository Settings, under "Git Config", gets a pop-up **Profile** over its radio buttons,
  **None** or a profile by name, the same choice the commit form makes. While a profile is
  picked, the radio buttons and the Name and Email are dimmed, and a line says "GitDesk commits
  in this repository as Ada Lovelace <ada@work.example>. Other apps use the repository's Git
  config."
- A profile is in effect for everything GitDesk does in that repository that writes a name:
  commits, amends, merges, rebases, cherry-picks, reverts, stashes, tags and issues. Editing the
  profile changes it for each repository given it, at once. Deleting it leaves those
  repositories with none: they commit as git's config says again.
- GitDesk writes nothing into git's config for a profile. git, a terminal and other apps go on
  committing as the repository's git config says.
- A repository has no profile until it is given one; there is no default profile, as git's
  global config is that default already.

It is Tower's feature, which the issue asks for, applied as GitHub Desktop applies its
identities: kept by the app, handed to git as it runs, git's config left as the person wrote it,
which ADR 0292 and ADR 0293 keep too. So a profile edited takes effect in each repository given
it without GitDesk rewriting their config, a repository on a disk not mounted included, and
deleting it leaves nothing behind in any repository. The commit form says before the commit
whom it is made as, as GitHub Desktop's avatar and Tower's do, in the control macOS has for one
choice among several, the place Templates already holds. The cost is that a commit made in a
terminal in that repository is made as git's config says, not as the profile: the line of
Repository Settings says so, as GitHub Desktop's does.

**What it costs to undo.** Hard: what GitDesk saves gets the profiles and which repository has
which. A GitDesk without them ignores both, and its commits in those repositories are made as
git's config says. The signing key, which issue f6c5e52 adds to a profile, is given its saved
form here, so that the saved form doesn't change twice.

## The machine and the types

### What is saved

- **The profiles,** with the settings: `t.StateSettings.profiles: []const t.Profile = &.{}`, in
  the order the pane lists them, read and written by the store as the other settings
  (`src/exec/store.zig`, `Saved.settings`). Saved state without the key, a first start's or an
  older GitDesk's, has none.

  ```zig
  pub const Profile = struct {
      /// Which profile a repository has, as `RepositoryProfile` names it: the next after the
      /// highest of the list as it is added, never given again in that list.
      id: u32,
      /// What the pane and the commit form's menu call it: "Work".
      name: []const u8,
      /// What the commits are made with: author and committer alike.
      identity: Identity,
      /// What a commit and a tag are signed with; null signs nothing of the profile's
      /// (issue f6c5e52, which reads and writes it; this step saves null and reads it as null).
      signingKey: ?SigningKey = null,
  };

  pub const SigningKey = struct {
      /// `gpg.format`: `openpgp` or `ssh`.
      format: SigningFormat,
      /// `user.signingKey`: a GPG key's id, or an SSH key's public key or its file's path, as
      /// git takes it.
      key: []const u8,
  };

  pub const SigningFormat = enum { openpgp, ssh };
  ```

  `Identity` is the name and email `t.Identity` holds now. The profile has an id, not its name,
  as a reference: renaming a profile changes no repository's choice.

- **The choice of each repository,** in GitDesk's saved state, beside `pinnedBranches`:
  `Saved.repositoryProfiles: []const t.RepositoryProfile = &.{}`, `RepositoryProfile =
  { repository, profile: u32 }`, of each repository that has one, by the path the list names it
  by. A new effect `State.RepositoryProfile` with the repository and its profile, or null for
  none, writes it, in the turn `SavedState`. Saved state without the key has no repository with
  a profile. A profile id the list doesn't hold, a profile deleted, reads as none and leaves the
  file at its next write. Removing the repository from the list forgets its choice, as its pins.
- The choice is not git's local config: writing `user.name` and `user.email` there is what
  "Use a local Git config" does now, and stays as it is.

### The settings pane

- `t.SettingsPane.profiles`, after `templates`, with its symbol (`person.crop.circle`) and the
  width of Templates.
- `AppSettingsFields` and `SettingsField` get `profileName`, `profileAuthorName` and
  `profileEmail`, labelled "Profile Name", "Name" and "Email", applied as a setting is
  (`Op.ApplySetting`): a profile name is required and unique among the profiles, a name is
  required and an email is checked as the repository settings check theirs (`forms.emailError`).
- The actions `settings.profile.add`, `settings.profile.remove` and `settings.profile.select`
  with `t.ProfileChoice = { place: u32 }`, as `settings.template.*` are.
- The shell: a `ProfileList` in `Settings.swift` drawn from `TemplateList`, and a part
  `profiles` of the smoke test.

### The commit form

- `t.ChangesModel.profile: t.CommitProfile = { title, help }`: the title of the pop-up button,
  the profile's name or "Git Config", and its help, "Commits as Ada Lovelace
  <ada@work.example>", from the profile or from what the status read of git's config; with
  neither name nor email set it is "Git's config names no author".
- In `ChangesView`, `commitProfile.open` opens `CommitProfileMenu`, whose model
  `CommitProfileModel` lists `{ pick: t.ProfilePick, name, checked }`, git's config first;
  `ProfilePick = { profile: ?u32 }`. `commitProfile.pick` runs `Op.SetRepositoryProfile`,
  which writes the choice (`State.RepositoryProfile`) and holds it in the model, as
  `Op.PinBranch` holds the pins; `commitProfile.edit` opens the settings at the pane Profiles.
- The status read gets `Status.identity: ?t.Identity`: what `git config user.name` and
  `git config user.email` say in the repository, without the profile, which includes `includeIf`
  and the local config.
- The shell: the pop-up button in `ChangesScreen.swift` beside Templates, and a part
  `commit-profile` of the smoke test.

### The repository settings

- `t.RemoteFields.profile: ?t.ProfilePick`, labelled "Profile", whose choices
  `FormDialogModel.profiles` lists by name after None; `identityEditable` is false while a
  profile is picked, and the dialog's `explanation` holds the line on other apps. Saving writes a
  changed choice with `State.RepositoryProfile` beside what `Git.SetLocalConfig` writes.

### How git is given the profile

- `t.Subject` gets `profile: ?t.Profile`: the app core sets it, for each call whose subject is a
  repository with a profile, to that profile as the call starts. The executors add its config to
  the call's environment, after `fixed_config` (`src/exec/git.zig`), as `GIT_CONFIG_KEY_<n>`
  and `GIT_CONFIG_VALUE_<n>` pairs: `user.name` and `user.email`; issue f6c5e52 adds
  `user.signingKey`, `gpg.format`, `commit.gpgSign` and `tag.gpgSign` where the profile has a
  key. Config handed so stands over every file of git's, the local one and what an `includeIf`
  includes, and under a `-c` of the command itself. `Environments` keeps the repository's map;
  a call with a profile copies it into its arena with the pairs added.
- What it relies on is git's order of config, which is tried before this is decided: a test of
  `test/exec_test.zig` makes a repository whose local config names one author and whose
  `includeIf "gitdir:…"` includes a file naming another, commits with a profile handed in, and
  reads `git log -1 --format=%an%n%ae%n%cn%n%ce`, which must name the profile's author and
  committer; a second commit without a profile names the included file's.
- The simulation's worlds implement the author of a commit: a world's commit, merge,
  cherry-pick, revert and stash are made as the subject's profile says where it names one, and
  a property checks that a commit made in a repository with a profile has its name and email.

## Consequences

- To undo: hard. The saved state gets two keys, `settings.profiles` and `repositoryProfiles`,
  and every world of the simulation implements the author a profile gives. A GitDesk without
  them ignores the keys and commits as git's config says; taking the feature out later leaves
  the keys in the files of those who used it.
- The settings the shell passes don't change: the profiles come with the saved state.
- The executors' input changes: the subject of a call carries the profile, whose config every
  command of the call runs with.
- A commit made outside GitDesk in a repository with a profile is made as git's config says. The
  repository settings say so; the history shows the author either way.
- Issue f6c5e52 reads and writes `Profile.signingKey` in the form given here, and hands the
  signing config the same way; signing for all repositories, without a profile, is git's global
  config, which that issue's settings write.

## Considered options

- **The profile written into the repository's own git config** (`user.name`, `user.email`, and
  later `user.signingKey`), as "Use a local Git config" writes a name now, so that a terminal
  commits as the profile too. Refused: an edited profile would have to be written again into
  every repository given it, which fails for one that isn't there, and a deleted one would leave
  its name behind in each; GitHub Desktop, the reference, leaves git's config as it is.
- **The choice read back from the repository's config,** the profile whose name and email the
  local config holds, with nothing saved per repository. Refused: it is the option above, and
  two profiles with the same name and email are told apart by nothing.
- **A profile picked for one commit,** as Tower's expanded commit area offers. Refused: the
  issue asks for the repository's profile; a pick that lasts for one commit is one more state of
  the form, and switching back is one pick of the same menu.
- **An avatar as the commit form's control,** as GitHub Desktop and Tower draw it. Refused:
  GitDesk shows no avatar of a picture anywhere, and macOS's control for one choice among a few
  is a pop-up button, which names the profile in words.
- **GitHub Desktop's warning where the email doesn't match an account's.** Refused: GitDesk has
  no accounts to match the email with.
- **A default profile for every repository without one.** Refused: git's global config is that
  default, which Settings › Git edits.
- **A profile chosen by the repository's folder or remote,** as git's `includeIf` does by
  folder. Refused: neither reference app does it, git's `includeIf` does it already, and the
  status's identity shows what it chose.
- **The profile handed in `GIT_AUTHOR_*` and `GIT_COMMITTER_*`,** as GitHub Desktop hands it.
  Refused: the signing key can't be handed so, and handing all of a profile as config keeps one
  way for both.
- **The profiles in the shell's user defaults.** Refused: which name a commit is made with is
  the core's, and a second shell would keep profiles of its own.
