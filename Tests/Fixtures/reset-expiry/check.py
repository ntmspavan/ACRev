"""Reproduce the controlled defect without any credentials or external requests."""
from reset import link_is_valid

assert link_is_valid(14 * 60)
assert not link_is_valid(16 * 60)
print("Existing checks pass at 14 and 16 minutes.")
assert not link_is_valid(15 * 60), "At 15:00 the link must have expired"
