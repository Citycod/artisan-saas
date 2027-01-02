"""Evaluate extraction against local JSON samples without printing private content.

Sample: {"language": "Pidgin", "text": "...", "expected": {"customer_name":
"...", "items": [...], "workmanship": 123, "transport": 45}}.
For audio, replace text with "file": "relative-name.m4a".
"""
import argparse
import asyncio
import json
import time
from collections import Counter, defaultdict
from decimal import Decimal
from pathlib import Path

from draft_api.extractor import GeminiExtractor, ProviderFailure
from draft_api.media import detect_media


def _language(value: object) -> str:
    allowed = {"English", "Pidgin", "Yoruba", "Hausa", "Igbo", "Mixed"}
    return value if isinstance(value, str) and value in allowed else "Other"


async def evaluate(folder: Path, extractor=None) -> None:
    if extractor is None:
        try:
            extractor = GeminiExtractor()
        except ProviderFailure as error:
            print("latency_ms: count=0")
            print("failures: " + ", ".join(
                f"{category}={int(category == error.category)}" for category in
                ("busy", "configuration", "bad_response")))
            return
    scores = defaultdict(Counter)
    failures = Counter()
    latencies = []
    for path in sorted(folder.glob("*.json")):
        sample = json.loads(path.read_text(encoding="utf-8"))
        score = scores[_language(sample.get("language"))]
        if "text" in sample:
            source = {"text": sample["text"], "data": None, "mime_type": None}
        else:
            media_path = folder / sample["file"]
            data = media_path.read_bytes()
            source = {"text": None, "data": data,
                      "mime_type": detect_media(media_path.name, data)}
        started = time.monotonic()
        try:
            result = await extractor.extract(**source)
        except ProviderFailure as error:
            failures[error.category] += 1
            score["failed"] += 1
            latencies.append((time.monotonic() - started) * 1000)
            continue
        latencies.append((time.monotonic() - started) * 1000)
        score["succeeded"] += 1
        expected = sample["expected"]
        expected_items = expected.get("items", [])
        actual = result.items
        score["expected_items"] += len(expected_items)
        score["actual_items"] += len(actual)
        score["missing_items"] += max(0, len(expected_items) - len(actual))
        score["extra_items"] += max(0, len(actual) - len(expected_items))
        for field in ("customer_name", "workmanship", "transport"):
            if field in expected:
                score[f"{field}_checked"] += 1
                value = getattr(result, field)
                wanted = expected[field]
                if field == "customer_name":
                    value = value.strip().casefold() if value else None
                    wanted = wanted.strip().casefold() if wanted else None
                if value == wanted:
                    score[f"{field}_matched"] += 1
        for index, item in enumerate(expected_items):
            found = actual[index] if index < len(actual) else None
            expected_price = item.get("unit_price", item.get("amount"))
            if expected_price is not None:
                score["price_checked"] += 1
                field = "unit_price" if item.get("unit_price") is not None else "amount"
                if found is not None:
                    actual_prices = (found.unit_price, found.amount) if (
                        item.get("quantity") is not None and
                        Decimal(str(item["quantity"])) == 1
                    ) else (getattr(found, field),)
                    if expected_price in actual_prices:
                        score["price_matched"] += 1
            if item.get("quantity") is not None:
                score["quantity_checked"] += 1
                if found is not None and found.quantity == Decimal(str(item["quantity"])):
                    score["quantity_matched"] += 1
    for language, score in sorted(scores.items()):
        print(f"{language}: samples {score['succeeded']} success, {score['failed']} failed; "
              f"items expected {score['expected_items']}, actual {score['actual_items']}, "
              f"missing {score['missing_items']}, extra {score['extra_items']}; "
              f"prices {score['price_matched']}/{score['price_checked']}; "
              f"quantities {score['quantity_matched']}/{score['quantity_checked']}; "
              f"customer_name {score['customer_name_matched']}/{score['customer_name_checked']}; "
              f"workmanship {score['workmanship_matched']}/{score['workmanship_checked']}; "
              f"transport {score['transport_matched']}/{score['transport_checked']}")
    print(f"latency_ms: count={len(latencies)} "
          f"average={sum(latencies) / len(latencies):.0f}" if latencies else
          "latency_ms: count=0")
    print("failures: " + ", ".join(
        f"{category}={failures[category]}" for category in
        ("busy", "configuration", "bad_response")))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("folder", type=Path)
    asyncio.run(evaluate(parser.parse_args().folder))
