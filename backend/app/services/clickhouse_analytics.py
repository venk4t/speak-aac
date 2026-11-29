from __future__ import annotations

from collections import Counter, deque
from datetime import datetime, timezone
import json
import uuid
from typing import Any

import httpx

from app.config import Settings

CREATE_TABLE_SQL = """
CREATE TABLE IF NOT EXISTS speak_aac_events (
    event_id String,
    ts DateTime64(3, 'UTC'),
    mode LowCardinality(String),
    topic LowCardinality(String),
    engine LowCardinality(String),
    latency_ms UInt32,
    selected_rank UInt8,
    regenerated UInt8,
    is_emergency UInt8
) ENGINE = MergeTree()
ORDER BY (ts, event_id)
""".strip()

SUMMARY_QUERY_SQL = """
SELECT
    count() AS total_events,
    round(avg(latency_ms), 1) AS avg_latency_ms,
    round(avgIf(latency_ms, engine = 'local-lfm2.5'), 1) AS local_avg_latency_ms,
    round(avgIf(latency_ms, engine = 'gemini-multimodal'), 1) AS gemini_avg_latency_ms,
    round(100.0 * sum(regenerated) / greatest(count(), 1), 1) AS regen_rate_pct,
    sum(is_emergency) AS emergency_count,
    countIf(topic IN ('Comfort & Pain', 'Pain')) AS pain_count,
    countIf(topic IN ('Medicine & Care', 'Medicine')) AS medicine_count,
    countIf(topic = 'Bathroom') AS bathroom_count,
    countIf(topic IN ('Love & Family', 'Family')) AS family_count
FROM speak_aac_events
FORMAT JSON
""".strip()

TOPICS_QUERY_SQL = """
SELECT
    topic,
    count() AS turns,
    round(avg(latency_ms), 1) AS avg_latency_ms,
    sum(regenerated) AS retries
FROM speak_aac_events
GROUP BY topic
ORDER BY turns DESC
LIMIT 8
FORMAT JSON
""".strip()

RECENT_QUERY_SQL = """
SELECT
    event_id,
    toString(ts) AS ts,
    mode,
    topic,
    engine,
    latency_ms,
    selected_rank,
    regenerated,
    is_emergency
FROM speak_aac_events
ORDER BY ts DESC
LIMIT 20
FORMAT JSON
""".strip()


class ClickHouseAnalyticsService:
    """Real-time care insights & AI observability backed by ClickHouse HTTP API."""

    def __init__(self, settings: Settings) -> None:
        self.settings = settings
        self._table_ready = False
        self._local_buffer: deque[dict[str, Any]] = deque(maxlen=500)

    @property
    def is_configured(self) -> bool:
        return bool(self.settings.clickhouse_url.strip())

    def _headers(self) -> dict[str, str]:
        headers = {
            "X-ClickHouse-User": self.settings.clickhouse_user,
            "X-ClickHouse-Database": self.settings.clickhouse_database,
        }
        if self.settings.clickhouse_password:
            headers["X-ClickHouse-Key"] = self.settings.clickhouse_password
        return headers

    async def ensure_schema(self) -> bool:
        if not self.is_configured or self._table_ready:
            return self._table_ready
        try:
            async with httpx.AsyncClient(timeout=10.0) as client:
                resp = await client.post(
                    self.settings.clickhouse_url.rstrip("/"),
                    headers=self._headers(),
                    content=CREATE_TABLE_SQL.encode("utf-8"),
                )
                resp.raise_for_status()
            self._table_ready = True
            return True
        except Exception:
            return False

    async def record_event(
        self,
        *,
        mode: str,
        topic: str,
        engine: str,
        latency_ms: int,
        selected_rank: int = 0,
        regenerated: bool = False,
        is_emergency: bool = False,
    ) -> dict[str, Any]:
        """Record an anonymized AAC interaction event via ClickHouse JSONEachRow (safe, zero SQL interpolation)."""
        event = {
            "event_id": str(uuid.uuid4()),
            "ts": datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M:%S.%f")[:-3],
            "mode": mode[:32],
            "topic": (topic or "General")[:64],
            "engine": engine[:64],
            "latency_ms": max(0, int(latency_ms)),
            "selected_rank": max(0, min(8, int(selected_rank))),
            "regenerated": 1 if regenerated else 0,
            "is_emergency": 1 if is_emergency else 0,
        }
        self._local_buffer.appendleft(event)

        if self.is_configured:
            try:
                await self.ensure_schema()
                body = json.dumps(event, separators=(",", ":")) + "\n"
                async with httpx.AsyncClient(timeout=5.0) as client:
                    resp = await client.post(
                        self.settings.clickhouse_url.rstrip("/"),
                        params={"query": "INSERT INTO speak_aac_events FORMAT JSONEachRow"},
                        headers=self._headers(),
                        content=body.encode("utf-8"),
                    )
                    resp.raise_for_status()
            except Exception:
                # Never block patient speech if telemetry network blips
                pass
        return event

    async def get_insights(self) -> dict[str, Any]:
        """Query ClickHouse for caregiver care trends + AI model latency/retry observability."""
        if self.is_configured:
            try:
                await self.ensure_schema()
                summary_rows = await self._query_json(SUMMARY_QUERY_SQL)
                topic_rows = await self._query_json(TOPICS_QUERY_SQL)
                recent_rows = await self._query_json(RECENT_QUERY_SQL)
                return {
                    "source": "clickhouse",
                    "summary": summary_rows[0] if summary_rows else self._empty_summary(),
                    "by_topic": topic_rows,
                    "recent_events": recent_rows,
                }
            except Exception:
                pass
        return self._local_insights()

    async def _query_json(self, sql: str) -> list[dict[str, Any]]:
        async with httpx.AsyncClient(timeout=10.0) as client:
            resp = await client.post(
                self.settings.clickhouse_url.rstrip("/"),
                headers=self._headers(),
                content=sql.encode("utf-8"),
            )
            resp.raise_for_status()
            return resp.json().get("data", [])

    def _local_insights(self) -> dict[str, Any]:
        events = list(self._local_buffer)
        if not events:
            return {
                "source": "local-buffer",
                "summary": self._empty_summary(),
                "by_topic": [],
                "recent_events": [],
            }
        total = len(events)
        avg_lat = round(sum(e["latency_ms"] for e in events) / total, 1)
        local_lats = [e["latency_ms"] for e in events if e["engine"] == "local-lfm2.5"]
        gem_lats = [e["latency_ms"] for e in events if e["engine"] == "gemini-multimodal"]
        regen_pct = round(100.0 * sum(e["regenerated"] for e in events) / total, 1)
        emergencies = sum(e["is_emergency"] for e in events)
        pain_count = sum(1 for e in events if e["topic"] in ("Comfort & Pain", "Pain"))
        medicine_count = sum(1 for e in events if e["topic"] in ("Medicine & Care", "Medicine"))
        bathroom_count = sum(1 for e in events if e["topic"] == "Bathroom")
        family_count = sum(1 for e in events if e["topic"] in ("Love & Family", "Family"))

        topic_counts = Counter(e["topic"] for e in events)
        by_topic = []
        for topic, count in topic_counts.most_common(8):
            t_events = [e for e in events if e["topic"] == topic]
            by_topic.append(
                {
                    "topic": topic,
                    "turns": count,
                    "avg_latency_ms": round(sum(e["latency_ms"] for e in t_events) / count, 1),
                    "retries": sum(e["regenerated"] for e in t_events),
                }
            )
        return {
            "source": "local-buffer",
            "summary": {
                "total_events": total,
                "avg_latency_ms": avg_lat,
                "local_avg_latency_ms": round(sum(local_lats) / len(local_lats), 1) if local_lats else 0.0,
                "gemini_avg_latency_ms": round(sum(gem_lats) / len(gem_lats), 1) if gem_lats else 0.0,
                "regen_rate_pct": regen_pct,
                "emergency_count": emergencies,
                "pain_count": pain_count,
                "medicine_count": medicine_count,
                "bathroom_count": bathroom_count,
                "family_count": family_count,
            },
            "by_topic": by_topic,
            "recent_events": events[:20],
        }

    @staticmethod
    def _empty_summary() -> dict[str, Any]:
        return {
            "total_events": 0,
            "avg_latency_ms": 0.0,
            "local_avg_latency_ms": 0.0,
            "gemini_avg_latency_ms": 0.0,
            "regen_rate_pct": 0.0,
            "emergency_count": 0,
            "pain_count": 0,
            "medicine_count": 0,
            "bathroom_count": 0,
            "family_count": 0,
        }
