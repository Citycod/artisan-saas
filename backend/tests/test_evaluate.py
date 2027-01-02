import asyncio
import json

from draft_api.extractor import ProviderFailure
from draft_api.models import ExtractedDraft
from scripts.evaluate import evaluate


class FakeExtractor:
    async def extract(self, *, text, **_):
        if text == "fail":
            raise ProviderFailure("busy")
        if text in {"single_amount", "single_unit"}:
            return ExtractedDraft.model_validate({
                "customer_name": None,
                "items": [{"description": "Fictional tap", "quantity": 1,
                           "unit": None,
                           "unit_price": 100 if text == "single_unit" else None,
                           "amount": 100 if text == "single_amount" else None}],
                "workmanship": None, "transport": None, "stated_total": None,
                "materials_and_finish": [], "unclear": [], "transcript": None,
            })
        return ExtractedDraft.model_validate({
            "customer_name": "PRIVATE_CUSTOMER", "items": [
                {"description": "Fictional tap", "quantity": 2, "unit": None,
                 "unit_price": 100, "amount": None},
                {"description": "Extra item", "quantity": None, "unit": None,
                 "unit_price": None, "amount": 200},
            ], "workmanship": 300, "transport": 40, "stated_total": None,
            "materials_and_finish": [], "unclear": [], "transcript": "PRIVATE_TRANSCRIPT",
        })


def test_evaluate_reports_counts_failures_and_latency_without_private_text(tmp_path, capsys):
    (tmp_path / "one.json").write_text(json.dumps({
        "language": "English", "text": "PRIVATE_SOURCE", "expected": {
            "customer_name": "PRIVATE_CUSTOMER", "items": [
                {"quantity": 2, "unit_price": 100},
            ], "workmanship": 300, "transport": 50,
        },
    }), encoding="utf-8")
    (tmp_path / "two.json").write_text(json.dumps({
        "language": "English", "text": "fail", "expected": {"items": []},
    }), encoding="utf-8")
    asyncio.run(evaluate(tmp_path, FakeExtractor()))
    output = capsys.readouterr().out
    for phrase in ("items expected 1, actual 2, missing 0, extra 1",
                   "customer_name 1/1", "workmanship 1/1", "transport 0/1",
                   "latency_ms: count=2", "busy=1", "configuration=0",
                   "bad_response=0"):
        assert phrase in output
    for private in ("PRIVATE_SOURCE", "PRIVATE_CUSTOMER", "PRIVATE_TRANSCRIPT"):
        assert private not in output


def test_single_quantity_price_can_use_amount_or_unit_price(tmp_path, capsys):
    for name, source, expected_price_field in (
        ("one", "single_amount", "unit_price"),
        ("two", "single_unit", "amount"),
    ):
        (tmp_path / f"{name}.json").write_text(json.dumps({
            "language": "English", "text": source,
            "expected": {"items": [{"quantity": 1, expected_price_field: 100}]},
        }), encoding="utf-8")
    asyncio.run(evaluate(tmp_path, FakeExtractor()))
    output = capsys.readouterr().out
    assert "prices 2/2" in output
    assert "quantities 2/2" in output
