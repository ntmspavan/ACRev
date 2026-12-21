from uuid import uuid4


def process_refund(refund, gateway, ledger):
    """Retry one timed-out partial refund and save the receipt."""
    if refund.id in ledger:
        return ledger[refund.id]

    for attempt in range(2):
        try:
            receipt = gateway.refund(
                order_id=refund.order_id,
                cents=refund.cents,
                idempotency_key=str(uuid4()),
            )
        except TimeoutError:
            if attempt == 1:
                raise
        else:
            ledger[refund.id] = receipt
            return receipt
