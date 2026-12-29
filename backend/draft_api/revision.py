from copy import deepcopy
from decimal import Decimal

from .extractor import RevisionInstruction
from .models import ExtractedDraft
from .calculator import calculate


def revision_context(draft: ExtractedDraft) -> dict:
    """Only quote facts needed to identify a change; never include contact data."""
    result = calculate(draft)
    return {
        "customer_name": draft.customer_name,
        "customer_address": draft.customer_address,
        "project_title": draft.project_title,
        "items": [{"index": index, **item.model_dump(mode="json")}
                  for index, item in enumerate(draft.items)],
        "workmanship": draft.workmanship,
        "transport": draft.transport,
        "stated_total": draft.stated_total,
        "calculated_total": result.total,
        "open_questions": [q.model_dump() for q in result.questions],
    }


def diff_drafts(base: ExtractedDraft, revised: ExtractedDraft) -> list[dict]:
    """Compute the entire review diff against the immutable quote version."""
    old, new = base.model_dump(mode="json"), revised.model_dump(mode="json")
    fields = ("customer_name", "customer_address", "project_title",
              "workmanship", "transport", "stated_total",
              "materials_and_finish", "items")
    changes = []
    for field in fields:
        if field == "items":
            for index in range(max(len(old["items"]), len(new["items"]))):
                before = old["items"][index] if index < len(old["items"]) else None
                after = new["items"][index] if index < len(new["items"]) else None
                if before is None or after is None:
                    changes.append({"field": f"items.{index}", "old": before, "new": after})
                else:
                    for name in ("description", "detail", "quantity", "unit", "unit_price", "amount"):
                        if before[name] != after[name]:
                            changes.append({"field": f"items.{index}.{name}",
                                            "old": before[name], "new": after[name]})
        elif old[field] != new[field]:
            changes.append({"field": field, "old": old[field], "new": new[field]})
    return changes


def apply_revision(base: ExtractedDraft, instruction: RevisionInstruction, *,
                   clear_stated_total: bool = True,
                   answering_question: str | None = None) -> tuple[ExtractedDraft, list[dict]]:
    """Apply one allowlisted field only. An unclear instruction changes nothing."""
    data = deepcopy(base.model_dump(mode="json"))
    field = instruction.field
    if instruction.unclear or not field:
        if answering_question is not None:
            return base, []
        data["unclear"].append(instruction.unclear or "the change")
        return ExtractedDraft.model_validate(data), []

    if (field == "items" and answering_question is not None and
            (answering_question == "items" or answering_question.startswith("unclear.")) and
            instruction.new_item is not None):
        item = instruction.new_item.model_dump(mode="json")
        if not item["description"] or not item["description"].strip():
            return base, []
        # The model may calculate a line amount despite being told not to.
        # Let the calculator derive it from a complete quantity and unit price.
        if item["quantity"] is not None and item["unit_price"] is not None:
            product = Decimal(item["quantity"]) * item["unit_price"]
            if item["amount"] is not None and Decimal(item["amount"]) == product:
                item["amount"] = None
        index = len(data["items"])
        data["items"].append(item)
        if answering_question.startswith("unclear."):
            unclear_index = int(answering_question.split(".")[1])
            if unclear_index < len(data["unclear"]):
                data["unclear"].pop(unclear_index)
        return ExtractedDraft.model_validate(data), [
            {"field": f"items.{index}", "old": None, "new": item}]

    parts = field.split(".")
    target = data
    if len(parts) == 1 and parts[0] in {"customer_name", "customer_address", "project_title",
                                         "workmanship", "transport", "stated_total"}:
        name = parts[0]
    elif len(parts) == 3 and parts[0] == "items" and parts[1].isdigit() and parts[2] in {
        "description", "detail", "quantity", "unit_price", "amount"
    } and int(parts[1]) < len(data["items"]):
        target = data["items"][int(parts[1])]
        name = parts[2]
    else:
        if answering_question is not None:
            return base, []
        data["unclear"].append("the field to change")
        return ExtractedDraft.model_validate(data), []

    removable = {"workmanship", "transport", "customer_address", "project_title", "detail"}
    if instruction.remove and name in removable:
        replacement = None
    elif instruction.use_calculated_total and name == "stated_total":
        replacement = calculate(base).total
    elif name in {"customer_name", "customer_address", "project_title", "description", "detail"}:
        replacement = instruction.new_text.strip() if instruction.new_text else None
    elif name == "quantity":
        replacement = Decimal(instruction.new_number) if instruction.new_number is not None else None
    else:
        replacement = instruction.new_number
    if (replacement is None and not (instruction.remove and name in removable)) or (
        isinstance(replacement, (int, Decimal)) and replacement <= 0
    ):
        if answering_question is not None:
            return base, []
        data["unclear"].append("the new value")
        return ExtractedDraft.model_validate(data), []

    old = target[name]
    target[name] = str(replacement) if isinstance(replacement, Decimal) else replacement
    # The previous spoken total belongs to the old version, not this revision.
    if clear_stated_total and (name in {"workmanship", "transport", "quantity", "unit_price", "amount"}):
        data["stated_total"] = None
    if data["unclear"]:
        index = instruction.resolves_unclear_index
        if index is None and answering_question and answering_question.startswith("unclear."):
            index = int(answering_question.split(".")[1])
        if index is not None and 0 <= index < len(data["unclear"]):
            data["unclear"].pop(index)
    return ExtractedDraft.model_validate(data), [{"field": field, "old": old, "new": target[name]}]
