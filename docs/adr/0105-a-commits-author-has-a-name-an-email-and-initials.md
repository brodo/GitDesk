# A commit's author has a name, an email and initials

The details of a commit named its author in one text, "Ada Lovelace <ada@example.com>", and the
history's rows had a byline. A layout that shows the name in bold and the email lighter, or an
avatar with the author's initials, would have to take the text apart, and a shell can't know how
the core put it together.

- **`CommitDetails` has `authorName` and `authorEmail`** as git keeps them, beside `author`,
  the two in one text, and `initials`.
- **An item of the history has `initials`** beside its `byline`, as the app core adds both in
  the copy it lists; `CommitInfo.author` has the name and the email apart already.
- **The initials are the first letter of the name's first word and of its last,** in capitals:
  "AL" of "Ada Lovelace", "G" of "grace". A letter outside ASCII is kept whole and as it is. A
  name without a word has none (`texts.initials`).

## Considered options

- **The shell takes the initials from the name.** Each shell would decide which words count
  and how a letter is made a capital.
- **An avatar from the email,** as GitHub Desktop fetches one. GitDesk is a client for plain
  git with no account ([ADR 0041](0041-gitdesk-is-a-client-for-plain-git.md)), and the core
  does no IO of its own.
- **Drop `author`, the two in one text.** The macOS shell draws it; the parts are added beside
  it.

## Consequences

- `CommitDetails` has `authorName`, `authorEmail` and `initials`; `CommitInfo` has `initials`,
  null in a result.
- A journey checks the parts and the initials in the details and in the history's items.
