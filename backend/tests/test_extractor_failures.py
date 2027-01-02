import asyncio
import logging
from types import SimpleNamespace

import pytest
from httpx import ConnectError

from draft_api.extractor import GeminiExtractor, ProviderFailure


class FakeApiError(Exception):
    def __init__(self, status_code):
        self.status_code = status_code
        super().__init__("PRIVATE_RESPONSE_DO_NOT_LOG")


class FakeModels:
    def __init__(self, outcomes):
        self.outcomes = list(outcomes)
        self.calls = 0

    async def generate_content(self, **_):
        self.calls += 1
        outcome = self.outcomes.pop(0)
        if isinstance(outcome, Exception):
            raise outcome
        return outcome


def extractor(*outcomes):
    models = FakeModels(outcomes)
    client = SimpleNamespace(aio=SimpleNamespace(models=models))
    return GeminiExtractor(model="test-model", client=client), models


def valid_response():
    return SimpleNamespace(parsed={
        "customer_name": None, "items": [], "workmanship": None,
        "transport": None, "stated_total": None,
        "materials_and_finish": [], "unclear": [], "transcript": None,
    }, text=None)


def run_extract(provider):
    return asyncio.run(provider.extract(text=None, data=b"PRIVATE_AUDIO", mime_type="audio/m4a"))


@pytest.mark.parametrize("error,category", [
    (FakeApiError(429), "busy"),
    (asyncio.TimeoutError(), "busy"),
    (ConnectError("PRIVATE_NETWORK_DETAILS"), "busy"),
    (FakeApiError(401), "configuration"),
    (FakeApiError(403), "configuration"),
    (FakeApiError(400), "configuration"),
    (FakeApiError(404), "configuration"),
])
def test_provider_failures_are_categorized_and_redacted(error, category, caplog):
    provider, models = extractor(error)
    with caplog.at_level(logging.WARNING, logger="draft_api.extractor"):
        with pytest.raises(ProviderFailure) as raised:
            run_extract(provider)
    assert raised.value.category == category
    assert models.calls == 1
    assert "exception_class=" in caplog.text
    assert "model=test-model" in caplog.text
    assert "mime_type=audio/m4a" in caplog.text
    assert "byte_size=13" in caplog.text
    assert "duration_ms=" in caplog.text
    assert "PRIVATE_AUDIO" not in caplog.text
    assert "PRIVATE_RESPONSE_DO_NOT_LOG" not in caplog.text
    assert "PRIVATE_NETWORK_DETAILS" not in caplog.text


def test_503_retries_once_then_succeeds(caplog):
    provider, models = extractor(FakeApiError(503), valid_response())
    with caplog.at_level(logging.WARNING, logger="draft_api.extractor"):
        assert run_extract(provider).items == []
    assert models.calls == 2
    assert "provider_failure" not in caplog.text


def test_503_stops_after_second_failure(caplog):
    provider, models = extractor(FakeApiError(503), FakeApiError(503))
    with caplog.at_level(logging.WARNING, logger="draft_api.extractor"):
        with pytest.raises(ProviderFailure, match="busy"):
            run_extract(provider)
    assert models.calls == 2
    assert caplog.text.count("provider_failure") == 1


@pytest.mark.parametrize("response", [
    SimpleNamespace(parsed=None, text="not json PRIVATE_TRANSCRIPT"),
    SimpleNamespace(parsed={"customer_name": "PRIVATE_NAME"}, text=None),
])
def test_bad_json_or_schema_is_bad_response_without_content_in_logs(response, caplog):
    provider, _ = extractor(response)
    with caplog.at_level(logging.WARNING, logger="draft_api.extractor"):
        with pytest.raises(ProviderFailure) as raised:
            run_extract(provider)
    assert raised.value.category == "bad_response"
    assert "PRIVATE_TRANSCRIPT" not in caplog.text
    assert "PRIVATE_NAME" not in caplog.text
