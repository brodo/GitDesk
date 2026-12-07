# Tasks

A store of tasks, written for the test of the tokeniser. It has **bold**, *emphasis*,
`code`, ~~struck~~ text, a [link](https://example.com/tasks "Tasks") and <https://example.org>.

## Install

1. Install [node](https://nodejs.org) 20 or later.
2. Run the commands below:

   ```sh
   npm install --save tasks
   export TASKS_HOME="$HOME/.tasks"
   ```

- an item
  - a nested item with `inline code`
* another item

> A quote, which goes on
> over two lines, with a [reference][docs].

---

## Use

```ts
import { Store } from "tasks";

const store = new Store<{ owner: string }>("work");
store.add("write the docs", { owner: "me" }, "docs");
console.log(`${store.size} tasks`); // 1 tasks
```

```javascript
// The same in JavaScript.
const { Store } = require("tasks");
const store = new Store("work");
export default store;
```

```python
def summary(store, verbose=False):
    """How far the store is done."""
    done = sum(1 for t in store if t.done)
    return f"{done} of {len(store)}" if verbose else "busy"
```

```json
{ "name": "tasks", "version": "1.0.0", "private": true, "tags": [1, 2.5, null] }
```

```yaml
store:
  name: work
  limit: 1000 # at most
  tags: [docs, "code"]
```

```css
.task:hover { color: #0366d6; margin: 0 auto !important; }
```

```html
<p class="task">Write <em>the docs</em></p>
```

```diff
- old line
+ new line
```

```
plain text in a fence, in no language
```

    an indented block of code

| Column | Other |
| ------ | ----: |
| a      |     1 |

<details>
<summary>More</summary>

Text inside HTML.
</details>

[docs]: https://example.com/docs
