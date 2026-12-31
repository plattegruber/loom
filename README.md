# Loom · Engineering principles

[Decision log](docs/decisions.md) · [Step 6A plan](docs/plans/6a-dredger.md) · [Run Argosy v0.0.1](RUNNING.md) · [Domain model](docs/domain-model.md) · [Service radio](docs/plans/6d-radio.md) · [Review a rule](docs/quality.md) · [Universe](lib/loom/universe.ex) · [See the tests](test/argosy_test.exs)

Loom is a persistent universe written in Elixir. People should be able to read its source and understand why something happened in that universe.

**Why is this Skiff still waiting?**

That question is our test for readability. A reader should be able to find the rule, see what the watch knew, follow the decision and open a test that proves it. If the author has to walk them through the code, the change needs another pass.

These principles apply to every contribution, including code written by agents. A violation blocks the change. Amend a principle openly, in a separate review, with a concrete example of where it fails.

## 1. Write in the language of the world

Use the same words in the [field guide](https://loom.voyage/), code, tests and Mission Control. Give each concept one name. Make units visible wherever quantities cross a boundary, as in `fuel_kg` and `duration_ms`.

```elixir
BerthRegister.reserve(register, hangar_id, skiff_id)
```

A reader can search for `reserve` and find the rule. Give each module a purpose you can explain in a sentence. Reject catch-all modules like `Utils` and generic operations like `EntityManager.process/2`.

## 2. Keep the decision in one place

Write simulation rules as functions over values. Pass in the facts a decision needs, including simulation time and any random draw. Return the decision and resulting state. Keep database calls, radio traffic, timers and rendering outside the rule.

A test should be able to choose a hangar using just a berth register and a request. If the test has to start a database, a process tree or Unreal to answer that question, move the rule into a function of its own.

## 3. Give every process a job

A fuel tank can keep its identity for a century without a dedicated `GenServer`. Introduce a process when you need to serialize competing reservations, isolate failures or run work concurrently.

For each long-lived process, name its responsibility, its supervisor and what happens to its state on restart. Hide the message protocol behind named functions so callers can ask for a berth without constructing a `GenServer` message. A PID must never become a persistent identity.

## 4. Give every fact one owner

Identify who can change a fact and where competing writes are resolved. Two Skiffs may both see Hangar 2 as free. Only one may receive a valid reservation. Check availability and claim the berth in one operation.

The tank owns its fuel quantity. A gauge reports a reading. The watch acts on the reading it received. Preserve those distinctions even when the numbers agree. Mission Control may inspect the truth. Characters must use information available to them.

## 5. Make failure readable

A busy hangar is an ordinary outcome. Return a value such as `{:error, :occupied}` and handle it where the caller can decide whether to queue or try another berth. Use pattern matching, `case` or `with` to make the paths visible. Let unexpected failures surface with enough context to identify the operation and the entities involved.

A timeout tells us only that the caller stopped waiting. The transfer may already have happened. For operations that change durable state, define how to recover after interruption. Retrying a transfer after a lost reply must never deliver fuel twice.

## 6. Keep interfaces small and explicit

Document each public module's responsibility. Use `@spec` for public function signatures and `@doc` to explain outcomes and side effects. Include a tested example when correct use is easy to misunderstand. Use comments to explain constraints a reader cannot infer from the code.

Translate external messages at the boundary. Unreal, LiveView and future agents use the same domain operations. When a dependency needs interchangeable implementations, define the contract Loom needs and test each adapter against it.

## 7. Make time and consequences testable

Production time runs at 1×. Tests own their clocks and resources. Advance time explicitly and wait for observable results. Never use a sleep to guess when work has finished.

Cover every changed rule with a test named for the behavior. For rules that must hold across many inputs or orderings, test the property across those variations. Keep enough information to reproduce a failure.

- Two simultaneous requests from eligible Skiffs for the last berth produce one reservation.
- A transfer conserves the total fuel in the source and destination tanks.
- Restarting the watch preserves a confirmed clearance.
- Moving the Director's camera leaves the simulation unchanged.

## 8. Build the smallest model that explains what we see

Start with one working interaction. Add detail when it changes a decision, a consequence or something the audience can observe. A faulty gauge can change a pilot's plans. Simulating its wiring needs a reason of its own.

Before introducing a framework, macro or dependency, show the concrete problem that ordinary functions and existing tools cannot solve clearly. Remove obsolete paths when replacing them.

## Before merge

- [ ] [Review the rule](docs/quality.md). Identify what the actor knows, the decision it can make and who can commit the result. Validate domain values at entry. Test a boundary case, a refusal and the relevant restart points.

- [ ] A reader can trace the change from a domain operation to its rule and test.
- [ ] Each new piece of state has an owner and a recovery policy. Changes to stored data explain how existing worlds will load.
- [ ] Tests cover expected refusals and any new retry, concurrency or recovery behavior. Bug fixes include a regression test.
- [ ] The public contract and examples match the implementation.
- [ ] For Elixir changes, `mix check` passes, including formatting, warnings, dependency checks, focused Dialyzer analysis and tests. Never silence a warning or skip a failing test to get a green build.

## Influences

These are Loom's decisions. The following work informed them.

- The Elixir team on [processes](https://hexdocs.pm/elixir/process-anti-patterns.html), [API design](https://hexdocs.pm/elixir/design-anti-patterns.html) and [writing documentation](https://hexdocs.pm/elixir/writing-documentation.html)
- Chris Keathley on [keeping control flow readable](https://keathley.io/blog/good-and-bad-elixir.html)
- José Valim on [explicit contracts](https://dashbit.co/blog/mocks-and-explicit-contracts)
- Andrea Leopardi on [isolating concurrent tests](https://andrealeopardi.com/posts/async-tests-in-elixir/) and [property testing](https://andrealeopardi.com/posts/the-guts-of-a-property-testing-library/)
- Tarn Adams on [simulation design in Dwarf Fortress](https://www.gameaipro.com/GameAIPro2/GameAIPro2_Chapter41_Simulation_Principles_from_Dwarf_Fortress.pdf)
