from decimal import Decimal

from pydantic import BaseModel, ConfigDict, Field, StrictInt


class LineItem(BaseModel):
    model_config = ConfigDict(extra="forbid")

    description: str | None
    quantity: Decimal | None
    unit: str | None
    unit_price: StrictInt | None
    amount: StrictInt | None


class ExtractedDraft(BaseModel):
    model_config = ConfigDict(extra="forbid")

    customer_name: str | None
    items: list[LineItem]
    workmanship: StrictInt | None
    transport: StrictInt | None
    stated_total: StrictInt | None
    materials_and_finish: list[str]
    unclear: list[str]
    transcript: str | None


class Question(BaseModel):
    field: str
    message: str


class DraftLineItem(LineItem):
    line_total: int | None = Field(description="Backend-calculated whole-naira line total")


class DraftResponse(ExtractedDraft):
    items: list[DraftLineItem]
    total: int | None = Field(description="Calculated total, or null if incomplete or disputed")
    questions: list[Question]
    suggestions: list[Question]
    ready: bool
