import asyncio
import json
from types import SimpleNamespace

from google.genai import types

from draft_api.extractor import GeminiExtractor, RevisionInstruction


def test_gemini_revision_context_is_user_data_not_system_instruction():
    seen = {}

    async def generate_content(**kwargs):
        seen.update(kwargs)
        return SimpleNamespace(parsed=RevisionInstruction(
            field="workmanship", new_number=400_000, new_text=None, unclear=None), text=None)

    extractor = GeminiExtractor.__new__(GeminiExtractor)
    extractor.types = types
    extractor.client = SimpleNamespace(aio=SimpleNamespace(
        models=SimpleNamespace(generate_content=generate_content)))
    extractor.model = "test-model"
    extractor.timeout_seconds = 2
    context = {"items": [{"index": 0, "description": "Cabinets"}],
               "workmanship": 500_000, "transport": 100_000,
               "stated_total": 2_600_000,
               "open_questions": [{"field": "unclear.0", "message": "finish"}]}
    result = asyncio.run(extractor.extract_revision(
        text="workmanship is 400k", data=None, mime_type=None, context=context))
    assert result.new_number == 400_000
    assert json.loads(seen["contents"][1].text) == {"current_quote_data": context}
    assert "Cabinets" not in seen["config"].system_instruction
    assert "phone" not in json.dumps(context)
