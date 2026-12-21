# What happens at exactly 15 minutes?

A password reset link should stop working at 900 seconds. In this [controlled example](../Tests/Fixtures/reset-expiry/reset.py#L3), the changed code accepts an age of 900 seconds because it uses `<=`. The test at 14 minutes passes. So does the test at 16 minutes.

## Reproduce it

Run the [check](../Tests/Fixtures/reset-expiry/check.py) with Python 3 from the repository root.

```sh
python3 -B Tests/Fixtures/reset-expiry/check.py
```

The first two assertions pass. The third fails at exactly 900 seconds. Change `<=` to `<` in a copy of the example and all three pass. The example deliberately retains the defect.

## What the reviewers returned

Four independent calls to the same local Ollama model, `qwen2.5-coder:14b`, used the default reviewer skills and separate Git worktrees. Each call saw the change and source context. The Python checks ran separately.

| Reviewer | Elapsed | Result |
| --- | ---: | --- |
| Correctness | 20.3 s | Identified the comparison on line 3 and recommended `<`. |
| Security | 22.7 s | No finding. |
| Testing | 30.9 s | No finding. |
| Reliability | 44.1 s | Suggested keeping 30 minutes. This contradicts the requested change. |

The initial pass missed the bug. This run followed a prompt change asking reviewers to compare expected and actual behavior at boundaries. It is a development example tuned against the case, not an independent benchmark. The calls overlapped and took about 45 seconds overall including setup. Model inference can queue on the same machine.

**What to share with the author**

> At 900 seconds the link still works. Please use `age_seconds < 15 * 60` and test exactly 900 seconds.

The model also suggested the link could last an extra minute. The test proves only that the exact boundary is wrong. Leave the unsupported duration out of the comment. Both reviewers cited a real changed line, but only one identified a defect.

## Repeat the model run

On a supported Mac with Ollama running at `127.0.0.1:11434` and the model installed, run the opt-in test from the source checkout.

```sh
make test
.build/debug/acrev-tests expiry
```

The test uses ACRev’s worktree manager, skill catalog, live reviewer and evidence parser. It fails if no reviewer points to the comparison. Read the responses to judge whether the proposed fixes are correct. Outputs and timings vary. This exercise does not submit a PR, call GitHub, post comments or demonstrate live local-diff intake in the app.

## A separate public PR check

Four local reviewers also ran on [yt-dlp PR #9613](https://github.com/yt-dlp/yt-dlp/pull/9613) at `4b7ee3ea42acd95c5bf35dbfc7a5601efa38db0d`. They returned no findings both before and after adding source context, before the later boundary prompt change. This checked live GitHub intake and independent worktrees. It provides no evidence of a bug caught on that PR. A completed review with no findings still needs human judgment.
