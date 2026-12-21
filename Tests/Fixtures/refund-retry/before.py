from uuid import uuid4


def process_refund(refund, gateway, ledger):
    """Issue a partial refund and save the receipt."""
    if refund.id in ledger:
        return ledger[refund.id]

    receipt = gateway.refund(
        order_id=refund.order_id,
        cents=refund.cents,
        idempotency_key=str(uuid4()),
    )
    ledger[refund.id] = receipt
    return receipt
