from decimal import Decimal

from .models import DraftLineItem, DraftResponse, ExtractedDraft, Question


def calculate(draft: ExtractedDraft) -> DraftResponse:
    questions: list[Question] = []
    suggestions: list[Question] = []

    def ask(field: str, message: str) -> None:
        questions.append(Question(field=field, message=message))

    if not draft.customer_name or not draft.customer_name.strip():
        ask("customer_name", "Who is this quote for? Enter the customer's name.")
    if not draft.items:
        ask("items", "Wetin be the work and the items?")

    line_sum = 0
    response_items: list[DraftLineItem] = []
    complete = bool(draft.items)
    for index, item in enumerate(draft.items):
        field = f"items.{index}"
        if not item.description or not item.description.strip():
            ask(f"{field}.description", "Wetin be this item?")
        if item.quantity is not None and item.quantity <= 0:
            ask(f"{field}.quantity", "How many? Quantity must pass zero.")
            complete = False
        for name in ("unit_price", "amount"):
            value = getattr(item, name)
            if value is not None and value <= 0:
                ask(f"{field}.{name}", "This money no fit be zero or minus. Wetin be correct price?")
                complete = False
        product = None
        if item.quantity is not None and item.unit_price is not None and item.quantity > 0 and item.unit_price > 0:
            product = item.quantity * Decimal(item.unit_price)
            if product != product.to_integral_value():
                ask(field, "This calculation get part of naira. Wetin be correct whole-naira amount?")
                complete = False
        if item.amount is not None and product is not None and Decimal(item.amount) != product:
            ask(field, "The line total and quantity times price no match. Which one correct?")
            complete = False
        if item.amount is None and (product is None or product != product.to_integral_value()):
            ask(f"{field}.amount", "How much this item cost?")
            complete = False
        line_total = None
        if item.amount is not None and item.amount > 0 and (product is None or Decimal(item.amount) == product):
            line_total = item.amount
        elif item.amount is None and product is not None and product > 0 and product == product.to_integral_value():
            line_total = int(product)
        response_items.append(DraftLineItem(**item.model_dump(), line_total=line_total))
        if item.amount is not None and item.amount > 0:
            line_sum += item.amount
        elif product is not None and product > 0 and product == product.to_integral_value():
            line_sum += int(product)
        else:
            complete = False

    if len(draft.items) == 1:
        only = draft.items[0]
        if only.amount is not None and only.quantity is None and only.unit_price is None:
            suggestions.append(Question(field="items", message="Fit you break this lump sum down into items and prices?"))

    for name in ("workmanship", "transport", "stated_total"):
        value = getattr(draft, name)
        if value is not None and value <= 0:
            ask(name, "This money no fit be zero or minus. Wetin be correct amount?")
            complete = False

    total = line_sum + (draft.workmanship or 0) + (draft.transport or 0) if complete else None
    if total is not None and draft.stated_total is not None and draft.stated_total != total:
        ask("stated_total", "The total you talk and the calculated total no match. Which one correct?")
    for index, detail in enumerate(draft.unclear):
        ask(f"unclear.{index}", f"Abeg clarify this one: {detail}")

    response_fields = draft.model_dump()
    response_fields["items"] = response_items
    return DraftResponse(**response_fields, total=total, questions=questions,
                         suggestions=suggestions, ready=not questions)
