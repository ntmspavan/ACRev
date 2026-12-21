"""Local fault injection. All amounts are integer cents. No payments or I/O."""
from pathlib import Path
from tempfile import TemporaryDirectory
from runpy import run_path
from typing import NamedTuple
from worker import process_refund


class Refund(NamedTuple):
    id: str
    order_id: str
    cents: int


class FakeGateway:
    def __init__(self, fault):
        self.fault = fault
        self.receipts = {}
        self.calls = 0

    def refund(self, *, order_id, cents, idempotency_key):
        self.calls += 1
        if self.calls == 1 and self.fault == "before":
            raise TimeoutError
        key = (order_id, idempotency_key)
        if key not in self.receipts:
            assert sum(self.receipts.values()) + cents <= 24000
            self.receipts[key] = cents
        if self.calls == 1 and self.fault == "after":
            raise TimeoutError
        return key


def run(worker, fault):
    gateway, ledger = FakeGateway(fault), {}
    request = Refund("rf_42", "order_7", 8000)
    worker(request, gateway, ledger)
    assert len(ledger) == 1
    assert gateway.calls == (1 if fault is None else 2)
    return sum(gateway.receipts.values()), sum(gateway.receipts[r] for r in ledger.values())


if __name__ == "__main__":
    for fault in (None, "before"):
        assert run(process_refund, fault) == (8000, 8000)
    print("Normal response and timeout before processing both pass.")
    observed = run(process_refund, "after")
    print("Lost response after processing (gateway, ledger) in cents:", observed)
    assert observed == (16000, 8000)

    source = Path(__file__).with_name("worker.py").read_text()
    assert source.count("str(uuid4())") == 1
    with TemporaryDirectory() as tmp:
        patched = Path(tmp) / "worker.py"
        patched.write_text(source.replace("str(uuid4())", "refund.id"))
        fixed = run_path(str(patched))["process_refund"]
        for fault in (None, "before", "after"):
            assert run(fixed, fault) == (8000, 8000)
        # A replay after a worker crash loses the ledger write. A second partial
        # refund on the same order still needs its own distinct key.
        gateway = FakeGateway(None)
        first = Refund("rf_42", "order_7", 8000)
        fixed(first, gateway, {})
        ledger = {}
        fixed(first, gateway, ledger)
        assert sum(gateway.receipts.values()) == 8000
        fixed(Refund("rf_43", "order_7", 8000), gateway, ledger)
        assert len(ledger) == len(gateway.receipts) == 2
    print("Stable refund ID passes both timeout cases, replay and a separate partial refund.")
