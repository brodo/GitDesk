# Views and operations declare the params they hold

A view or an operation takes only the params it declares from an action's context: the top view's
params, the action's constants and its payload. Everything else is dropped, and a view or
operation that declares nothing holds nothing. The checker verifies that every required param is
supplied on every way that leads to it.

Params that every opened view inherits are an implicit, untyped bag. A main view then keeps the
context of whatever menu or dialog the user came from, and later operations read it: the menu
bar's "Delete branch" deletes the branch of a context menu that closed long ago, and "New branch"
starts from a commit that was checked out earlier. Nothing in the machine file says which params
an operation needs, so the checker can't see either mistake.

## Considered options

- **Main views drop all params, everything else inherits.** This fixes the stale context in main
  views. But dialogs and operations still receive params they never asked for, and required
  params stay unchecked.
- **Global actions don't see the view's params.** Context menus reuse global actions such as
  `commit.copySha`, and those need the menu's params.
- **Explicit mappings on each action**, such as `"with": {"branch": "$.params.branch"}`. This is
  the most precise, but it adds an entry to most of the 261 actions.

## Consequences

- A view or operation that reads a param must declare it, or it silently gets nothing. Request
  builders in the app core can only read what the machine file declares.
- An action that needs an optional param guards itself with `when`, which may read `$.params`.
- Two views can declare the same name with different meanings, and scoping alone then passes the
  param on. An action leaves it out with `drop`.
- The checker proves that required params are present, not that their types match. A param of the
  wrong type fails at run time: `Internal` for an operation, `Machine.Params` for a view.
