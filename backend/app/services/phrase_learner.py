from __future__ import annotations

from datetime import datetime, timezone
import json
from pathlib import Path
from typing import Any


class PhraseLearnerService:
    """Tracks typed AAC phrases and promotes frequent ones into a distil-labs-ready JSONL training set."""

    def __init__(self, data_dir: Path | None = None, promote_threshold: int = 2) -> None:
        self.data_dir = data_dir or (Path(__file__).resolve().parents[2] / "data")
        self.data_dir.mkdir(parents=True, exist_ok=True)
        self.counts_path = self.data_dir / "learned_phrases.json"
        self.jsonl_path = self.data_dir / "training_candidates.jsonl"
        self.promote_threshold = max(1, promote_threshold)
        self._records: dict[str, dict[str, Any]] = self._load()

    def _load(self) -> dict[str, dict[str, Any]]:
        if not self.counts_path.exists():
            return {}
        try:
            data = json.loads(self.counts_path.read_text(encoding="utf-8"))
            return data if isinstance(data, dict) else {}
        except Exception:
            return {}

    def _save(self) -> None:
        self.counts_path.write_text(
            json.dumps(self._records, indent=2, ensure_ascii=False),
            encoding="utf-8",
        )

    def record_typed_phrase(
        self,
        *,
        phrase: str,
        partner_context: str | None = None,
    ) -> dict[str, Any]:
        cleaned = " ".join(phrase.strip().split())
        key = cleaned.lower()
        now_iso = datetime.now(timezone.utc).isoformat()

        entry = self._records.get(key)
        if entry is None:
            entry = {
                "phrase": cleaned,
                "count": 0,
                "promoted": False,
                "partner_context": (partner_context or "").strip()[:300],
                "first_used": now_iso,
                "last_used": now_iso,
            }
        entry["count"] = int(entry.get("count", 0)) + 1
        entry["phrase"] = cleaned
        entry["last_used"] = now_iso
        if partner_context and partner_context.strip():
            entry["partner_context"] = partner_context.strip()[:300]

        just_promoted = False
        if entry["count"] >= self.promote_threshold and not entry.get("promoted", False):
            entry["promoted"] = True
            just_promoted = True
            self._append_training_row(entry)

        self._records[key] = entry
        self._save()

        return {
            "phrase": cleaned,
            "count": entry["count"],
            "promoted_to_training": bool(entry["promoted"]),
            "just_promoted": just_promoted,
            "total_promoted_phrases": sum(1 for r in self._records.values() if r.get("promoted")),
        }

    def list_frequent_phrases(self, limit: int = 12) -> list[dict[str, Any]]:
        ordered = sorted(
            self._records.values(),
            key=lambda r: (bool(r.get("promoted")), int(r.get("count", 0)), r.get("last_used", "")),
            reverse=True,
        )
        return ordered[:limit]

    def _append_training_row(self, entry: dict[str, Any]) -> None:
        """Append a clean user-authored AAC training candidate row for the next distillation run."""
        ctx = entry.get("partner_context") or ""
        user_input = (
            f"Mode: respond\nPartner: {ctx}"
            if ctx
            else "Mode: initiate\nTopic: Personal Frequent"
        )
        row = {
            "input": user_input,
            "preferred_phrase": entry["phrase"],
            "usage_count": entry["count"],
            "promoted_at": entry["last_used"],
            "source": "typed_eye_keyboard",
        }
        with self.jsonl_path.open("a", encoding="utf-8") as fh:
            fh.write(json.dumps(row, ensure_ascii=False) + "\n")
