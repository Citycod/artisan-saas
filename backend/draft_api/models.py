from decimal import Decimal

from pydantic import BaseModel, ConfigDict, Field, StrictInt


class LineItem(BaseModel):
    model_config = ConfigDict(extra="forbid")

    description: str | None
    detail: str | None = Field(default=None, max_length=1000)
    quantity: Decimal | None
    unit: str | None
    unit_price: StrictInt | None
    amount: StrictInt | None


class ExtractedDraft(BaseModel):
    model_config = ConfigDict(extra="forbid")

    customer_name: str | None
    customer_address: str | None = Field(default=None, max_length=500)
    project_title: str | None = Field(default=None, max_length=200)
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
