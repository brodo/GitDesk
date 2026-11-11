# State that logic reads lives in the core; shells keep only visual state

The core owns any state that a condition, route, operation, validator or test reads, and any
state that must survive a restart. That includes navigation, selection, form values, and which
actions are available. The shells keep only native presentation state: text being composed,
scroll position, focus, hover and sizes. They render the view models and the lists of enabled
actions that the core sends them. Keeping rules in the shells would mean writing them three times
and testing them only through slow UI tests.

## Consequences

- Many small messages cross the C ABI, such as form field edits and selections.
- Each shell needs an adapter that turns view models into its toolkit's observable models.
