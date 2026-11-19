# Requests name their subject and are tracked by id

Every request carries its `subject`: what it acts on, named by the app core when the request is
made. In GitDesk that is the path of the repository that was current then, and an executor acts
on it. The app core keeps its record of a request in flight under the request's id, which each
call carries, and it is told about every request's end, including one that a newer request
replaced (`Superseded`). The runtime reads the subject for one thing: the calls of one subject
that write it run one at a time
([ADR 0060](0060-an-operation-is-steps-the-app-core-orders-and-an-executor-runs-one-effect.md),
[ADR 0081](0081-a-call-that-only-reads-its-subject-takes-no-turn.md)), across every window. A
call has one subject; what calls of many subjects touch for one step, such as the app's saved
state, is a turn the machine names, which an effect takes at its step
([ADR 0216](0216-a-machine-has-windows-each-with-its-own-views-and-calls.md)).

## Considered options

- **Executors use the repository that is current when a request arrives.** They would have to
  track the current repository beside the core, and the two can disagree.
- **Put the repository into every request payload.** It mixes addressing with arguments, and
  some payloads already use `repository` for the repository to switch to or remove.
- **Keep the record under the operation's name.** Two requests of one operation would share an
  entry; only guards in the machine file kept that from happening.
