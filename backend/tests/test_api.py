from __future__ import annotations

from unittest.mock import AsyncMock, patch

from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app


def make_test_client(**overrides) -> TestClient:
    settings = Settings(
        session_secret="test-secret-key-at-least-32-chars-long",
        gradium_api_key="test-gradium-key",
        gemini_api_key="test-gemini-key",
        vonage_api_key="test-vonage-key",
        vonage_api_secret="test-vonage-secret",
        # These tests cover the archived legacy paths (local LFM2.5 + Gemini) with mocks,
        # so never hit the live Nemotron key from .env.
        nemotron_api_key=overrides.pop("nemotron_api_key", ""),
        enable_legacy_partners=overrides.pop("enable_legacy_partners", True),
        **overrides,
    )
    app = create_app(settings=settings)
    return TestClient(app)


def test_health_and_security_headers() -> None:
    client = make_test_client()
    with patch.object(client.app.state.services.local_slm, "is_healthy", new=AsyncMock(return_value=True)):
        resp = client.get("/api/health")
    assert resp.status_code == 200
    assert resp.headers["X-Content-Type-Options"] == "nosniff"
    assert resp.headers["X-Frame-Options"] == "DENY"
    body = resp.json()
    assert body["local_slm"]["healthy"] is True
    assert body["partners"]["gradium"] is True
    assert body["partners"]["gemini"] is True
    assert body["partners"]["vonage"] is True
    assert len(body["topics"]) == 10


def test_local_slm_phrases_returns_exactly_8_and_logs_analytics() -> None:
    client = make_test_client()
    sample = [
        "Soup sounds really good right now.",
        "I'd love some pasta please.",
        "I'm not hungry just yet.",
        "Maybe a little later.",
        "Could I just have some water?",
        "What kind of soup do you have?",
        "Either one is fine with me.",
        "Thank you for offering.",
    ]
    with patch.object(
        client.app.state.services.local_slm,
        "generate_phrases",
        new=AsyncMock(return_value=(sample, 145)),
    ):
        resp = client.post(
            "/api/phrases",
            json={"mode": "respond", "partner": "Are you hungry? I can make soup or pasta."},
        )
    assert resp.status_code == 200
    body = resp.json()
    assert body["engine"] == "local-lfm2.5"
    assert body["latency_ms"] == 145
    assert len(body["phrases"]) == 8
    assert body["phrases"][0] == sample[0]


def test_gemini_vision_live_core_path() -> None:
    client = make_test_client()
    vision_result = {
        "scene_summary": "A cafe menu showing soup, salad, and oat latte.",
        "detected_cues": ["tomato soup", "iced oat latte", "menu"],
        "phrases": [
            "I'd like the tomato soup please.",
            "Can I get an iced oat latte?",
            "Could you read the specials?",
            "I'm not ready to order yet.",
            "Let's share a salad.",
            "Just water for me please.",
            "Does the soup have dairy?",
            "What are you getting?",
        ],
        "latency_ms": 420,
        "model": "gemini-2.5-flash",
    }
    with patch.object(
        client.app.state.services.gemini,
        "generate_vision_phrases",
        new=AsyncMock(return_value=vision_result),
    ):
        resp = client.post(
            "/api/vision/phrases",
            files={"image": ("menu.jpg", b"\xff\xd8\xff\xe0fakejpeg", "image/jpeg")},
        )
    assert resp.status_code == 200
    body = resp.json()
    assert body["engine"] == "gemini-multimodal"
    assert len(body["phrases"]) == 8
    assert "tomato soup" in body["detected_cues"]


def test_gradium_tts_and_stt() -> None:
    client = make_test_client()
    with patch.object(
        client.app.state.services.gradium,
        "synthesize_wav",
        new=AsyncMock(return_value=(b"RIFF....WAVE", 95)),
    ):
        resp = client.post("/api/voice/tts", json={"text": "Soup sounds really good."})
    assert resp.status_code == 200
    assert resp.headers["content-type"] == "audio/wav"
    assert resp.headers["X-Voice-Engine"] == "gradium"
    assert resp.content.startswith(b"RIFF")

    with patch.object(
        client.app.state.services.gradium,
        "transcribe_audio",
        new=AsyncMock(return_value=("Would you like some water?", 110)),
    ):
        resp = client.post(
            "/api/voice/stt",
            files={"audio": ("partner.wav", b"RIFF....WAVE", "audio/wav")},
            data={"input_format": "wav"},
        )
    assert resp.status_code == 200
    assert resp.json()["transcript"] == "Would you like some water?"


def test_vonage_2fa_full_flow_protects_clickhouse_insights() -> None:
    client = make_test_client()

    # Access denied before 2FA
    denied = client.get("/api/caregiver/insights")
    assert denied.status_code == 401
    assert denied.headers["Cache-Control"] == "no-store"

    # Step 1 & 2: Trigger OTP
    with patch.object(
        client.app.state.services.vonage,
        "start_verification",
        new=AsyncMock(
            return_value={
                "request_id": "req-12345",
                "status": "otp_sent",
                "delivery_channel": "sms",
                "masked_phone": "+********4567",
            }
        ),
    ):
        start_resp = client.post(
            "/api/caregiver/auth/start",
            json={"phone": "+491701234567", "channel": "sms"},
        )
    assert start_resp.status_code == 200
    assert start_resp.json()["request_id"] == "req-12345"

    # Step 3 & 4: Verify OTP -> Access granted
    token = client.app.state.services.vonage.create_session_token(subject="491701234567")
    with patch.object(
        client.app.state.services.vonage,
        "check_verification",
        new=AsyncMock(
            return_value={
                "verified": True,
                "access_token": token,
                "token_type": "bearer",
                "expires_in": 3600,
            }
        ),
    ):
        verify_resp = client.post(
            "/api/caregiver/auth/verify",
            json={"request_id": "req-12345", "code": "654321"},
        )
    assert verify_resp.status_code == 200
    bearer = verify_resp.json()["access_token"]

    # Record a selection event and read ClickHouse insights using verified 2FA token
    sel_resp = client.post(
        "/api/events/select",
        json={
            "mode": "initiate",
            "topic": "Emergency",
            "engine": "local-lfm2.5",
            "latency_ms": 130,
            "selected_rank": 1,
            "is_emergency": True,
        },
    )
    assert sel_resp.status_code == 200

    insights_resp = client.get(
        "/api/caregiver/insights",
        headers={"Authorization": f"Bearer {bearer}"},
    )
    assert insights_resp.status_code == 200
    insights = insights_resp.json()
    assert insights["summary"]["total_events"] >= 1
    assert insights["summary"]["emergency_count"] >= 1


def test_typed_phrase_promotes_to_training_set(tmp_path) -> None:
    from app.services.phrase_learner import PhraseLearnerService

    client = make_test_client()
    client.app.state.services.learner = PhraseLearnerService(data_dir=tmp_path, promote_threshold=2)

    r1 = client.post("/api/training/phrase", json={"phrase": "Could you open the window?"})
    assert r1.status_code == 200
    assert r1.json()["count"] == 1
    assert r1.json()["promoted_to_training"] is False

    r2 = client.post(
        "/api/training/phrase",
        json={"phrase": "Could you open the window?", "partner_context": "Is it warm in here?"},
    )
    assert r2.status_code == 200
    body = r2.json()
    assert body["count"] == 2
    assert body["promoted_to_training"] is True
    assert body["just_promoted"] is True
    assert (tmp_path / "training_candidates.jsonl").exists()


def test_explore_gemini_and_youtube() -> None:
    client = make_test_client()
    gem_reply = {
        "title": "Why the Sky Looks Blue",
        "summary": "Sunlight contains every color, and Earth's atmosphere scatters shorter blue wavelengths more strongly in every direction.",
        "key_points": [
            "Blue light has shorter waves than red light.",
            "Air molecules scatter blue light across the sky.",
        ],
        "follow_ups": ["Why are sunsets red?", "What color is Mars's sky?", "How do rainbows form?"],
        "model": "gemini-3.8-flash",
        "latency_ms": 340,
    }
    with patch.object(
        client.app.state.services.gemini,
        "ask_explore",
        new=AsyncMock(return_value=gem_reply),
    ):
        g = client.post("/api/explore/gemini", json={"query": "Why is the sky blue?"})
    assert g.status_code == 200
    assert g.json()["title"] == "Why the Sky Looks Blue"
    assert len(g.json()["follow_ups"]) == 3

    sample_videos = [
        {
            "video_id": "Dx5qFachd3A",
            "title": "Relaxing Jazz Piano Radio",
            "channel": "Cafe Music BGM",
            "duration": "LIVE",
            "thumbnail_url": "https://i.ytimg.com/vi/Dx5qFachd3A/hqdefault.jpg",
        }
    ]
    with patch.object(
        client.app.state.services.youtube,
        "search",
        new=AsyncMock(return_value=(sample_videos, 180)),
    ):
        y = client.post("/api/explore/youtube", json={"query": "relaxing jazz"})
    assert y.status_code == 200
    assert y.json()["videos"][0]["video_id"] == "Dx5qFachd3A"
