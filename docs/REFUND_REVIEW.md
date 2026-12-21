# When a successful refund looks like a timeout

A customer returns one item from a $240 order. Support approves an $80 refund. A developer adds a single retry so a brief network failure won’t leave the customer waiting.

The [original worker](../Tests/Fixtures/refund-retry/before.py) creates one random key for one call. The [proposed change](../Tests/Fixtures/refund-retry/worker.py#L9-L21) moves the call inside a retry loop. That changes the meaning of an otherwise ordinary line of code.

```diff
- idempotency_key=str(uuid4()),
+ idempotency_key=refund.id,
```

In this example the gateway remembers each key for an order. Repeating a key returns the original receipt. A new key requests another payout. Our worker saves a receipt only when it receives the reply. If a reply is lost, checking the local ledger cannot tell us whether the payout happened.

## Reproduce the mismatch

Run the [standalone Python test](../Tests/Fixtures/refund-retry/check.py) from this checkout. It uses an in-memory gateway and synthetic data. No accounts, network calls or real money are involved.

```sh
python3 -B Tests/Fixtures/refund-retry/check.py
```

| Scenario | Gateway paid | Ledger recorded |
| --- | ---: | ---: |
| Normal response | $80 | $80 |
| First request never arrives, retry succeeds | $80 | $80 |
| First payout succeeds, reply lost, retry uses a new key | **$160** | **$80** |
| Same lost reply, retry reuses the refund ID | $80 | $80 |

The test asserts that the original discrepancy occurs, patches a temporary copy, and verifies the fixed behavior. It also replays the request with an empty ledger to simulate a restart and checks that a different partial refund on the same order still goes through.

Generating a key once outside the retry loop would handle an immediate retry. A stable refund ID also survives redelivery to a new worker. That assumes each logical refund has a unique, immutable ID and the gateway retains the key throughout the retry window.

## What ACRev found

Four specialist calls used the same local Ollama model, `qwen2.5-coder:14b`, with separate Git worktrees. They reviewed the worker diff and source excerpts. The test harness ran separately, so the reviewers did not see the gateway simulation or its expected output.

| First run | What the model reported |
| --- | --- |
| Reliability | A new key on retry could cause a duplicate refund. Also suggested backoff and logging. |
| Testing | Flagged the changing key and missing retry and ledger tests in the diff. |
| Correctness and security | No findings. |

**Reviewer decision.** Combine the duplicate warnings into one comment, ask for a lost-response test, and leave logging for another discussion. Backoff changes when the second request runs. It cannot prevent the second payout.

**Citation accuracy.** The first run failed the exact-line check. Reliability cited line 11 and Testing cited line 12. Both are part of the call, but the expression that generates the key is on line 14.

**Second run.** After adding a numbered index of changed lines to the local prompt, Reliability flagged the changing key and cited line 14 exactly. Testing suggested additional coverage without identifying the duplicate. Correctness and Security returned no findings. The four calls took about 63 seconds overall. This is one rerun, so it does not establish a general improvement in accuracy.

## Repeat the review

With the Mac development toolchain and Ollama running locally, install the model above and run the optional reviewer test.

```sh
make test
.build/debug/acrev-tests refund
```

The optional check requires a citation on line 14. Read the explanation as well. A line match alone cannot prove the bug. This is a controlled example of ACRev’s reviewer components, not a historical production incident or a measure of general accuracy.
