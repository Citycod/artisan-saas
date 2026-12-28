"""Generate fictional A4 documents for reviewing the quotation v2 layout."""

from datetime import datetime, timezone
from pathlib import Path

from draft_api.pdf import make_pdf
from draft_api.tables import Artisan, Customer, Quote, QuoteVersion


def main() -> None:
    root = Path(__file__).resolve().parents[1] / "samples"
    root.mkdir(exist_ok=True)
    artisan = Artisan(id="sample-artisan", business_name="Bright Oaks Works", phone="+234 800 111 2222",
                      bank_name="Community Bank", account_name="Bright Oaks Works",
                      account_number="1234567890")
    customer = Customer(id="sample-customer", artisan_id=artisan.id, name="Amina Bello",
                        address="18 Cedar Lane, Enugu")
    quote = Quote(id="sample-quote", artisan_id=artisan.id, customer_id=customer.id, quote_number=12)
    payload = {
        "customer_name": customer.name,
        "customer_address": customer.address,
        "project_title": "Study room furniture",
        "items": [
            {"description": "Reading desks", "detail": "Oak veneer, smooth corners", "quantity": 2,
             "unit": "set", "unit_price": 150000, "amount": None},
            {"description": "Bookshelves", "detail": "Open shelves with pine finish", "quantity": 4,
             "unit": "piece", "unit_price": 45000, "amount": None},
        ],
        "workmanship": 80000,
        "transport": 20000,
        "stated_total": None,
        "materials_and_finish": ["Hardwood with satin finish"],
        "unclear": [],
        "transcript": None,
    }
    version = QuoteVersion(id="sample-version", quote_id=quote.id, version_number=1,
                           payload=payload, total=580000)
    issued_at = datetime(2026, 12, 28, tzinfo=timezone.utc)
    for kind in ("quotation", "invoice"):
        (root / f"sample-{kind}.pdf").write_bytes(make_pdf(
            artisan=artisan, customer=customer, quote=quote, version=version,
            kind=kind, issued_at=issued_at,
        ))

    long_items = [
        {"description": f"Study room furniture section {number}",
         "detail": "Pine finish with rounded edges and wall fixings. " * 3,
         "quantity": 1, "unit": "piece", "unit_price": 10000, "amount": None}
        for number in range(70)
    ]
    long_payload = {**payload, "items": long_items, "workmanship": None, "transport": None,
                    "materials_and_finish": []}
    long_version = QuoteVersion(id="sample-long-version", quote_id=quote.id, version_number=2,
                                payload=long_payload, total=700000)
    (root / "sample-multipage-invoice.pdf").write_bytes(make_pdf(
        artisan=artisan, customer=customer, quote=quote, version=long_version,
        kind="invoice", issued_at=issued_at,
    ))


if __name__ == "__main__":
    main()
