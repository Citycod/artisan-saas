"""Evaluate real extraction against JSON samples without printing private content.

Sample shape: {"language": "Pidgin", "text": "...", "expected": {"items": [...]}}
For file samples, replace text with "file": "relative-name.ogg".
"""
import argparse
import asyncio
import json
from collections import defaultdict
from decimal import Decimal
from pathlib import Path

from draft_api.extractor import GeminiExtractor
from draft_api.media import detect_media


async def evaluate(folder: Path) -> None:
    extractor = GeminiExtractor()
    scores = defaultdict(lambda: [0, 0, 0, 0])
    for path in sorted(folder.glob("*.json")):
        sample = json.loads(path.read_text(encoding="utf-8"))
        if "text" in sample:
            result = await extractor.extract(text=sample["text"], data=None, mime_type=None)
        else:
            media_path = folder / sample["file"]
            data = media_path.read_bytes()
            result = await extractor.extract(text=None, data=data, mime_type=detect_media(media_path.name, data))
        expected = sample["expected"]["items"]
        actual = result.items
        score = scores[sample["language"]]
        for index, item in enumerate(expected):
            found = actual[index] if index < len(actual) else None
            expected_price = item.get("unit_price", item.get("amount"))
            if expected_price is not None:
                score[1] += 1
                field = "unit_price" if item.get("unit_price") is not None else "amount"
                if found is not None and getattr(found, field) == expected_price:
                    score[0] += 1
            if item.get("quantity") is not None:
                score[3] += 1
                if found is not None and found.quantity == Decimal(str(item["quantity"])):
                    score[2] += 1
    for language, (price_ok, price_count, qty_ok, qty_count) in sorted(scores.items()):
        p = price_ok / price_count if price_count else 0
        q = qty_ok / qty_count if qty_count else 0
        print(f"{language}: prices {price_ok}/{price_count} ({p:.0%}); quantities {qty_ok}/{qty_count} ({q:.0%})")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("folder", type=Path)
    asyncio.run(evaluate(parser.parse_args().folder))
