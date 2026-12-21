def link_is_valid(age_seconds):
    """A reset link expires as soon as it reaches 15 minutes."""
    return age_seconds <= 15 * 60
