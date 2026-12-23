"""Opt-in provider smoke checks using invented quote data and one local audio file.

Run with: python -m scripts.live_revision_check --audio PATH
Only structural results are printed; audio and transcript are never logged.
"""
import argparse
import asyncio
import json
from pathlib import Path

from draft_api.calculator import calculate
from draft_api.extractor import GeminiExtractor
from draft_api.models import ExtractedDraft
from draft_api.revision import apply_revision, revision_context


def sample(**changes) -> ExtractedDraft:
    value = {
        "customer_name": "Sample Customer",
        "items": [
            {"description": "Sample cabinet", "quantity": 2, "unit": "piece",
             "unit_price": 1_000_000, "amount": None},
            {"description": "Sample shelf", "quantity": 1, "unit": "piece",
             "unit_price": 200_000, "amount": None},
        ],
        "workmanship": 300_000,
        "transport": 100_000,
        "stated_total": 2_600_000,
        "materials_and_finish": [],
        "unclear": [],
        "transcript": None,
    }
    value.update(changes)
    return ExtractedDraft.model_validate(value)


async def run(audio_path: Path) -> int:
    provider = GeminiExtractor()
    cases = [
        ("indexed_item_context", sample(), "Change the second item, the sample shelf, to 250k each.",
         "items.1.unit_price", 250_000, False),
        ("accept_calculated_total", sample(stated_total=9_000_000),
         "Use the calculated total, not the nine million I said.",
         "stated_total", None, True),
        ("explicit_price_correction", sample(stated_total=2_800_000),
         "Correct the first item unit price to 1.1 million naira.",
         "items.0.unit_price", 1_100_000, False),
    ]
    passed = True
    for label, draft, text, expected_field, expected_number, expected_calculated in cases:
        try:
            instruction = await provider.extract_revision(text=text, data=None, mime_type=None,
                                                          context=revision_context(draft))
            revised, _ = apply_revision(draft, instruction, clear_stated_total=False)
            result = instruction.field == expected_field and instruction.new_number == expected_number \
                and instruction.use_calculated_total == expected_calculated
            if label == "accept_calculated_total":
                result = result and revised.stated_total == calculate(draft).total \
                    and revised.items == draft.items
            if label == "explicit_price_correction":
                result = result and revised.items[0].unit_price == 1_100_000 \
                    and revised.items[1] == draft.items[1]
            print(json.dumps({"case": label, "passed": result, "field": instruction.field,
                              "new_number": instruction.new_number,
                              "use_calculated_total": instruction.use_calculated_total,
                              "ready_after": calculate(revised).ready}))
            passed = passed and result
        except Exception as exc:
            print(json.dumps({"case": label, "passed": False,
                              "error_type": type(exc).__name__}))
            passed = False
    try:
        extracted = await provider.extract(text=None, data=audio_path.read_bytes(), mime_type="audio/m4a")
        result = calculate(extracted)
        print(json.dumps({"case": "phone_voice_note", "passed": True,
                          "items_count": len(extracted.items),
                          "has_transcript": bool(extracted.transcript),
                          "ready": result.ready,
                          "question_fields": [q.field for q in result.questions]}))
    except Exception as exc:
        print(json.dumps({"case": "phone_voice_note", "passed": False,
                          "error_type": type(exc).__name__}))
        passed = False
    return 0 if passed else 1


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--audio", type=Path, required=True)
    args = parser.parse_args()
    raise SystemExit(asyncio.run(run(args.audio)))


if __name__ == "__main__":
    main()
