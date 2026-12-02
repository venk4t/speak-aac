"""Live headlines for Explore -> Read via Google News RSS (no API key)."""
from __future__ import annotations

import xml.etree.ElementTree as ET
from urllib.parse import quote_plus

import httpx


async def fetch_headlines(topic: str, limit: int = 8) -> list[str]:
    url = (
        f"https://news.google.com/rss/search?q={quote_plus(topic + ' when:7d')}"
        "&hl=en-US&gl=US&ceid=US:en"
    )
    try:
        async with httpx.AsyncClient(timeout=6.0, follow_redirects=True) as client:
            resp = await client.get(url, headers={"User-Agent": "Mozilla/5.0 SpeakAAC"})
            resp.raise_for_status()
        root = ET.fromstring(resp.text)
    except Exception:
        return []
    items = []
    for item in root.iter("item"):
        title = (item.findtext("title") or "").strip()
        date = (item.findtext("pubDate") or "")[:16]
        if title:
            items.append(f"{title} ({date})" if date else title)
        if len(items) >= limit:
            break
    return items
