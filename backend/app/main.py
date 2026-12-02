from __future__ import annotations

import asyncio
import json
import time
from pathlib import Path
from typing import Annotated

from fastapi import Depends, FastAPI, File, Form, Header, HTTPException, Request, Response, UploadFile, WebSocket, WebSocketDisconnect
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse, JSONResponse
from starlette.middleware.base import BaseHTTPMiddleware

from app.config import Settings, get_settings
from app.prompts import EMERGENCY_SAFE_FALLBACK_PHRASES, GENERIC_SAFE_FALLBACK_PHRASES
from app.schemas import (
    CORE_TOPICS,
    CaregiverAuthStartRequest,
    CaregiverAuthStartResponse,
    CaregiverAuthVerifyRequest,
    CaregiverAuthVerifyResponse,
    CaregiverProfile,
    ExploreGeminiRequest,
    ExploreReadRequest,
    SocialDraftRequest,
    SocialDraftResponse,
    ExploreGeminiResponse,
    PhraseRequest,
    PhraseResponse,
    STTResponse,
    SelectionEventRequest,
    TTSRequest,
    TypedPhraseRequest,
    TypedPhraseResponse,
    VisionPhraseResponse,
    YouTubeSearchRequest,
    YouTubeSearchResponse,
    YouTubeVideoItem,
)
from app.services.clickhouse_analytics import ClickHouseAnalyticsService
from app.services.gemini_vision import (
    ALLOWED_IMAGE_MIMES,
    MAX_IMAGE_BYTES,
    GeminiNotConfiguredError,
    GeminiService,
)
from app.services.gradium_voice import (
    MAX_AUDIO_BYTES,
    GradiumNotConfiguredError,
    GradiumVoiceService,
)
from app.services.local_slm import LocalSLMService
from app.services.nemotron import NemotronService
from app.services.news import fetch_headlines
from app.services.phrase_learner import PhraseLearnerService
from app.services.vonage_auth import (
    VonageAuthError,
    VonageAuthService,
    VonageNotConfiguredError,
)
from app.services.youtube_search import YouTubeSearchService

STATIC_DIR = Path(__file__).parent / "static"


class SecurityHeadersMiddleware(BaseHTTPMiddleware):
    async def dispatch(self, request: Request, call_next):
        response = await call_next(request)
        response.headers["X-Content-Type-Options"] = "nosniff"
        response.headers["X-Frame-Options"] = "DENY"
        response.headers["Referrer-Policy"] = "no-referrer"
        if request.url.path.startswith("/api/caregiver"):
            response.headers["Cache-Control"] = "no-store"
        return response


class AppState:
    def __init__(self, settings: Settings) -> None:
        self.settings = settings
        self.local_slm = LocalSLMService(settings)
        self.nemotron = NemotronService(settings)
        self.gemini = GeminiService(settings)
        self.gradium = GradiumVoiceService(settings)
        self.vonage = VonageAuthService(settings)
        self.analytics = ClickHouseAnalyticsService(settings)
        self.learner = PhraseLearnerService()
        self.youtube = YouTubeSearchService()
        self.profile = CaregiverProfile(
            patient_name="Venkat",
            emergency_contact_name="Primary Caregiver",
            emergency_contact_phone="",
            custom_phrases=[
                "Please adjust my headrest a bit.",
                "Could I have some cold water with a straw?",
                "I'm tired, can we rest for ten minutes?",
            ],
            medications=["Riluzole 50mg (Morning/Evening)", "Ibuprofen as needed"],
        )


def create_app(settings: Settings | None = None) -> FastAPI:
    cfg = settings or get_settings()
    app = FastAPI(
        title="Speak AAC API",
        version="0.1.0",
        description="Assistive eye-tracking AAC backend for ALS patients.",
    )
    app.state.services = AppState(cfg)

    app.add_middleware(SecurityHeadersMiddleware)
    app.add_middleware(
        CORSMiddleware,
        allow_origins=cfg.cors_origins,
        allow_credentials=False,
        allow_methods=["GET", "POST", "PUT", "OPTIONS"],
        allow_headers=["Authorization", "Content-Type"],
    )

    def get_services(request: Request) -> AppState:
        return request.app.state.services

    def require_caregiver_session(
        authorization: Annotated[str | None, Header()] = None,
        services: AppState = Depends(get_services),
    ) -> dict:
        if not authorization or not authorization.startswith("Bearer "):
            raise HTTPException(
                status_code=401,
                detail="Caregiver 2FA authentication required (missing Bearer token)",
            )
        token = authorization.removeprefix("Bearer ").strip()
        try:
            return services.vonage.verify_session_token(token)
        except VonageAuthError as exc:
            raise HTTPException(status_code=exc.status_code, detail=str(exc)) from exc

    @app.get("/", include_in_schema=False)
    async def index() -> FileResponse:
        return FileResponse(STATIC_DIR / "index.html")

    @app.get("/api/health")
    async def health(services: AppState = Depends(get_services)) -> dict:
        local_ok = await services.local_slm.is_healthy()
        return {
            "status": "ok",
            "local_slm": {
                "healthy": local_ok,
                "model": services.settings.local_slm_model_name,
            },
            "nemotron": {
                "configured": services.nemotron.is_configured,
                "model": services.nemotron.model,
                "fine_tuned": services.nemotron.is_fine_tuned,
            },
            "partners": services.settings.partner_status(),
            "topics": list(CORE_TOPICS),
        }

    @app.post("/api/phrases", response_model=PhraseResponse)
    async def generate_phrases(
        req: PhraseRequest,
        services: AppState = Depends(get_services),
    ) -> PhraseResponse:
        topic_label = req.topic or ("Conversation" if req.mode == "respond" else "Small Talk")
        is_emergency = topic_label.strip().lower() == "emergency"

        # Route 1: Explicit Gemini text request
        if services.settings.enable_legacy_partners and req.prefer_engine == "gemini" and services.gemini.is_configured:
            phrases, latency_ms = await services.gemini.generate_text_phrases(
                mode=req.mode,
                partner=req.partner,
                prior=req.prior,
                topic=req.topic,
                context=req.context,
            )
            await services.analytics.record_event(
                mode=req.mode,
                topic=topic_label,
                engine="gemini-multimodal",
                latency_ms=latency_ms,
                regenerated=req.regenerated,
                is_emergency=is_emergency,
            )
            return PhraseResponse(
                phrases=phrases,
                engine="gemini-multimodal",
                model=services.settings.gemini_model,
                latency_ms=latency_ms,
            )

        # Route 2: Primary engine - NVIDIA Nemotron (stock or fine-tuned on our AAC dataset)
        nemotron_engine = "nemotron-finetuned" if services.nemotron.is_fine_tuned else "nemotron"
        if req.prefer_engine in ("auto", "nemotron") and services.nemotron.is_configured:
            try:
                phrases, latency_ms = await services.nemotron.generate_phrases(
                    mode=req.mode,
                    partner=req.partner,
                    prior=req.prior,
                    topic=req.topic,
                    context=req.context,
                    temperature=0.6 if req.regenerated else 0.2,
                )
                await services.analytics.record_event(
                    mode=req.mode,
                    topic=topic_label,
                    engine=nemotron_engine,
                    latency_ms=latency_ms,
                    regenerated=req.regenerated,
                    is_emergency=is_emergency,
                )
                return PhraseResponse(
                    phrases=phrases,
                    engine=nemotron_engine,
                    model=services.nemotron.model,
                    latency_ms=latency_ms,
                )
            except Exception:
                pass  # fall through to the offline-capable local model

        # Route 3: Local fine-tuned model (Nemotron Bolt via MLX, or LFM2.5 GGUF via llama.cpp)
        local_engine = (
            "local-nemotron"
            if "nemotron" in services.settings.local_slm_model_name.lower()
            else "local-lfm2.5"
        )
        try:
            if not services.settings.enable_legacy_partners:
                raise RuntimeError("local SLM archived (legacy partners disabled)")
            phrases, latency_ms = await services.local_slm.generate_phrases(
                mode=req.mode,
                partner=req.partner,
                prior=req.prior,
                topic=req.topic,
                context=req.context,
                temperature=0.45 if req.regenerated else 0.2,
            )
            await services.analytics.record_event(
                mode=req.mode,
                topic=topic_label,
                engine=local_engine,
                latency_ms=latency_ms,
                regenerated=req.regenerated,
                is_emergency=is_emergency,
            )
            return PhraseResponse(
                phrases=phrases,
                engine=local_engine,
                model=services.settings.local_slm_model_name,
                latency_ms=latency_ms,
            )
        except Exception:
            # Route 3: Graceful cloud fallback to Gemini if local SLM server isn't running
            if services.settings.enable_legacy_partners and req.prefer_engine != "local" and services.gemini.is_configured:
                try:
                    phrases, latency_ms = await services.gemini.generate_text_phrases(
                        mode=req.mode,
                        partner=req.partner,
                        prior=req.prior,
                        topic=req.topic,
                        context=req.context,
                    )
                    await services.analytics.record_event(
                        mode=req.mode,
                        topic=topic_label,
                        engine="gemini-multimodal",
                        latency_ms=latency_ms,
                        regenerated=req.regenerated,
                        is_emergency=is_emergency,
                    )
                    return PhraseResponse(
                        phrases=phrases,
                        engine="gemini-multimodal",
                        model=services.settings.gemini_model,
                        latency_ms=latency_ms,
                        fallback_used=True,
                    )
                except Exception:
                    pass

        # Route 4: Hard offline safety net so an ALS patient NEVER faces an empty screen
        fallback = (
            EMERGENCY_SAFE_FALLBACK_PHRASES
            if is_emergency
            else GENERIC_SAFE_FALLBACK_PHRASES
        )
        await services.analytics.record_event(
            mode=req.mode,
            topic=topic_label,
            engine="safe-fallback",
            latency_ms=0,
            regenerated=req.regenerated,
            is_emergency=is_emergency,
        )
        return PhraseResponse(
            phrases=list(fallback),
            engine="safe-fallback",
            model="static-safety-net",
            latency_ms=0,
            fallback_used=True,
        )

    @app.post("/api/vision/phrases", response_model=VisionPhraseResponse)
    async def generate_vision_phrases(
        image: UploadFile = File(...),
        partner: str | None = Form(default=None),
        topic: str | None = Form(default=None),
        services: AppState = Depends(get_services),
    ) -> VisionPhraseResponse:
        mime_type = (image.content_type or "image/jpeg").lower()
        if mime_type not in ALLOWED_IMAGE_MIMES:
            raise HTTPException(
                status_code=400,
                detail="Unsupported image format. Upload JPEG, PNG, or WebP.",
            )
        image_bytes = await image.read(MAX_IMAGE_BYTES + 1)
        if not image_bytes or len(image_bytes) > MAX_IMAGE_BYTES:
            raise HTTPException(status_code=413, detail="Image must be under 5 MB.")

        try:
            result = await services.gemini.generate_vision_phrases(
                image_bytes=image_bytes,
                mime_type=mime_type,
                partner=partner,
                topic=topic,
            )
        except GeminiNotConfiguredError as exc:
            raise HTTPException(status_code=503, detail=str(exc)) from exc
        except ValueError as exc:
            raise HTTPException(status_code=400, detail=str(exc)) from exc
        except Exception as exc:
            raise HTTPException(
                status_code=502,
                detail="Gemini multimodal request failed.",
            ) from exc

        topic_label = topic or "See the Room"
        await services.analytics.record_event(
            mode="vision",
            topic=topic_label,
            engine="gemini-multimodal",
            latency_ms=result["latency_ms"],
            is_emergency=topic_label.strip().lower() == "emergency",
        )
        return VisionPhraseResponse(
            phrases=result["phrases"],
            engine="gemini-multimodal",
            model=result["model"],
            latency_ms=result["latency_ms"],
            scene_summary=result["scene_summary"],
            detected_cues=result["detected_cues"],
        )

    @app.post("/api/voice/tts")
    async def synthesize_tts(
        req: TTSRequest,
        services: AppState = Depends(get_services),
    ) -> Response:
        try:
            audio_bytes, latency_ms = await services.gradium.synthesize_wav(
                text=req.text,
                voice_id=req.voice_id,
            )
        except GradiumNotConfiguredError as exc:
            return JSONResponse(
                status_code=503,
                content={"detail": str(exc), "fallback": "device_tts"},
            )
        except Exception as exc:
            return JSONResponse(
                status_code=502,
                content={"detail": f"Gradium TTS failed: {type(exc).__name__}", "fallback": "device_tts"},
            )

        return Response(
            content=audio_bytes,
            media_type="audio/wav",
            headers={
                "X-Voice-Engine": "gradium",
                "X-Latency-Ms": str(latency_ms),
            },
        )

    @app.post("/api/voice/stt", response_model=STTResponse)
    async def transcribe_stt(
        audio: UploadFile = File(...),
        input_format: str = Form(default="wav"),
        services: AppState = Depends(get_services),
    ) -> STTResponse:
        if input_format not in {"wav", "pcm", "opus"}:
            raise HTTPException(status_code=400, detail="input_format must be wav, pcm, or opus")
        audio_bytes = await audio.read(MAX_AUDIO_BYTES + 1)
        if not audio_bytes or len(audio_bytes) > MAX_AUDIO_BYTES:
            raise HTTPException(status_code=413, detail="Audio must be under 10 MB.")
        try:
            transcript, latency_ms = await services.gradium.transcribe_audio(
                audio_bytes=audio_bytes,
                input_format=input_format,
            )
        except GradiumNotConfiguredError as exc:
            raise HTTPException(status_code=503, detail=str(exc)) from exc
        except Exception as exc:
            raise HTTPException(
                status_code=502,
                detail=f"Gradium STT failed: {type(exc).__name__}",
            ) from exc
        return STTResponse(transcript=transcript, engine="gradium-stt", latency_ms=latency_ms)

    @app.websocket("/ws/stt")
    async def realtime_stt_ws(websocket: WebSocket) -> None:
        """Real-time word-by-word Gradium STT over WebSocket (24kHz mono Int16 PCM in -> live text out)."""
        await websocket.accept()
        services: AppState = websocket.app.state.services
        if not services.gradium.is_configured:
            await websocket.send_json({"type": "error", "detail": "Gradium API key not configured"})
            await websocket.close(code=1011)
            return

        audio_queue: asyncio.Queue[bytes | None] = asyncio.Queue(maxsize=256)
        words: list[str] = []

        async def _recv_audio() -> None:
            try:
                while True:
                    msg = await websocket.receive()
                    if msg.get("type") == "websocket.disconnect":
                        break
                    if msg.get("bytes"):
                        await audio_queue.put(msg["bytes"])
                    elif msg.get("text"):
                        try:
                            ctrl = json.loads(msg["text"])
                            if ctrl.get("type") == "stop":
                                break
                        except Exception:
                            pass
            except WebSocketDisconnect:
                pass
            finally:
                await audio_queue.put(None)

        recv_task = asyncio.create_task(_recv_audio())
        try:
            async for event in services.gradium.stream_realtime_pcm_events(audio_queue):
                await websocket.send_json(event)
                if event.get("type") == "final":
                    break
        except WebSocketDisconnect:
            pass
        except Exception as exc:
            try:
                await websocket.send_json({"type": "error", "detail": f"Live STT error: {type(exc).__name__}"})
            except Exception:
                pass
        finally:
            recv_task.cancel()
            try:
                await websocket.close()
            except Exception:
                pass

    @app.post("/api/events/select")
    async def record_selection(
        req: SelectionEventRequest,
        services: AppState = Depends(get_services),
    ) -> dict:
        event = await services.analytics.record_event(
            mode=req.mode,
            topic=req.topic,
            engine=req.engine,
            latency_ms=req.latency_ms,
            selected_rank=req.selected_rank,
            regenerated=req.regenerated,
            is_emergency=req.is_emergency,
        )
        return {"recorded": True, "event_id": event["event_id"]}

    @app.post("/api/training/phrase", response_model=TypedPhraseResponse)
    async def record_typed_phrase(
        req: TypedPhraseRequest,
        services: AppState = Depends(get_services),
    ) -> TypedPhraseResponse:
        result = services.learner.record_typed_phrase(
            phrase=req.phrase,
            partner_context=req.partner_context,
        )
        await services.analytics.record_event(
            mode="initiate",
            topic="Type" if not result["promoted_to_training"] else "Learned Phrase",
            engine="eye-swipe-keyboard",
            latency_ms=0,
            selected_rank=1,
            is_emergency=False,
        )
        return TypedPhraseResponse(**result)

    @app.get("/api/training/phrases")
    async def list_learned_phrases(
        services: AppState = Depends(get_services),
    ) -> dict:
        items = services.learner.list_frequent_phrases(limit=15)
        return {
            "phrases": items,
            "promoted_count": sum(1 for i in items if i.get("promoted")),
        }

    # --- Explore: Live Core Gemini Q&A + Hands-Free YouTube Search ---
    @app.post("/api/explore/gemini", response_model=ExploreGeminiResponse)
    async def explore_gemini(
        req: ExploreGeminiRequest,
        services: AppState = Depends(get_services),
    ) -> ExploreGeminiResponse:
        try:
            res = None
            if services.nemotron.is_configured:
                try:
                    res = await services.nemotron.explore_answer(
                        query=req.query, prior_context=req.prior_context
                    )
                except Exception:
                    res = None
            if res is None:
                if not services.settings.enable_legacy_partners:
                    raise HTTPException(status_code=502, detail="Nemotron (Nebius) request failed.")
                res = await services.gemini.ask_explore(
                    query=req.query,
                    prior_context=req.prior_context,
                )
        except HTTPException:
            raise
        except GeminiNotConfiguredError as exc:
            raise HTTPException(status_code=503, detail=str(exc)) from exc
        except Exception as exc:
            raise HTTPException(status_code=502, detail="Explore query failed.") from exc

        await services.analytics.record_event(
            mode="explore",
            topic="Explore Gemini",
            engine="gemini-multimodal",
            latency_ms=res["latency_ms"],
            selected_rank=1,
            is_emergency=False,
        )
        return ExploreGeminiResponse(**res)

    @app.post("/api/explore/read", response_model=ExploreGeminiResponse)
    async def explore_read(
        req: ExploreReadRequest,
        services: AppState = Depends(get_services),
    ) -> ExploreGeminiResponse:
        """Explore -> Read: a short, current digest about one of the patient's interest topics."""
        topic = req.topic.strip()
        query = (
            f"What is new and interesting right now about {topic}? Give me a short, upbeat digest of the "
            f"latest news or developments about {topic} that I could chat about with friends today."
        )
        try:
            res = None
            if services.nemotron.is_configured:
                try:
                    headlines = await fetch_headlines(topic)
                    res = await services.nemotron.explore_answer(query=query, headlines=headlines)
                except Exception:
                    res = None
            if res is None:
                if not services.settings.enable_legacy_partners:
                    raise HTTPException(status_code=502, detail="Nemotron (Nebius) request failed.")
                res = await services.gemini.ask_explore(query=query, grounded=True)
        except HTTPException:
            raise
        except GeminiNotConfiguredError as exc:
            raise HTTPException(status_code=503, detail=str(exc)) from exc
        except Exception as exc:
            raise HTTPException(status_code=502, detail="Read digest failed.") from exc
        await services.analytics.record_event(
            mode="explore", topic=f"Read: {topic}"[:120], engine="gemini-multimodal",
            latency_ms=res["latency_ms"], selected_rank=1, is_emergency=False,
        )
        return ExploreGeminiResponse(**res)

    @app.post("/api/social/drafts", response_model=SocialDraftResponse)
    async def social_drafts(
        req: SocialDraftRequest,
        services: AppState = Depends(get_services),
    ) -> SocialDraftResponse:
        """Explore -> Social: 3 ready-to-send posts/messages in the patient's own voice."""
        style = {
            "whatsapp": "a casual WhatsApp message to friends or family (1-2 sentences, may use one emoji)",
            "instagram": "an Instagram caption (1-2 sentences, warm, up to 2 emojis, up to 2 hashtags)",
            "facebook": "a friendly Facebook post for friends and family (1-3 sentences)",
            "x": "a post for X/Twitter (under 200 characters, punchy, at most 1 hashtag)",
        }[req.platform]
        ctx = (req.context or "").strip()
        about = (
            f"It shares or reacts to this thing they just read or watched: {ctx}"
            if ctx
            else "It is a general life update or friendly hello - about their interests, their day, or reconnecting."
        )
        prompt = (
            "You write social media posts for an adult who lives with ALS and uses an eye-tracking app. "
            "They are fully themselves: curious, funny, social - not defined by illness. "
            f"Write 3 different options for {style}. {about} "
            "Write in first person, natural and human, never like an AI or a press release. "
            "Do not mention ALS or illness unless the context does. Vary the tone: one enthusiastic, one witty, one warm. "
            'Return ONLY raw JSON: {"drafts": ["...", "...", "..."]}'
        )
        t0 = time.perf_counter()
        parsed: dict | None = None
        engine = "template"
        engines = []
        if services.nemotron.is_configured:
            engines.append(("nemotron", services.nemotron))
        if services.settings.enable_legacy_partners and services.gemini.is_configured:
            engines.append(("gemini", services.gemini))
        for name, svc in engines:
            try:
                parsed = await svc.generate_json(prompt)
                engine = name
                break
            except Exception:
                continue
        drafts = [
            " ".join(str(d).split())[:280]
            for d in ((parsed or {}).get("drafts") or [])
            if isinstance(d, str) and d.strip()
        ][:3]
        fallbacks = (
            [f"Just came across this and had to share: {ctx[:150]}", "This made my day - what do you think?", "Thinking of you all today!"]
            if ctx
            else ["Hi everyone! Thinking of you today.", "Good day here - what are you all up to?", "Miss you - let's catch up soon!"]
        )
        for fb in fallbacks:
            if len(drafts) >= 3:
                break
            drafts.append(fb)
        latency_ms = int((time.perf_counter() - t0) * 1000)
        await services.analytics.record_event(
            mode="explore", topic=f"Social: {req.platform}", engine=engine,
            latency_ms=latency_ms, selected_rank=1, is_emergency=False,
        )
        return SocialDraftResponse(drafts=drafts, engine=engine, latency_ms=latency_ms)

    @app.post("/api/explore/youtube", response_model=YouTubeSearchResponse)
    async def explore_youtube(
        req: YouTubeSearchRequest,
        services: AppState = Depends(get_services),
    ) -> YouTubeSearchResponse:
        videos, latency_ms = await services.youtube.search(req.query, limit=4)
        await services.analytics.record_event(
            mode="explore",
            topic="Explore YouTube",
            engine="youtube-search",
            latency_ms=latency_ms,
            selected_rank=1,
            is_emergency=False,
        )
        return YouTubeSearchResponse(
            query=req.query,
            videos=[YouTubeVideoItem(**v) for v in videos],
            latency_ms=latency_ms,
        )

    # --- Partner 3: Vonage Verify v2 (4-step Caregiver 2FA) ---
    @app.post("/api/caregiver/auth/start", response_model=CaregiverAuthStartResponse)
    async def caregiver_auth_start(
        req: CaregiverAuthStartRequest,
        services: AppState = Depends(get_services),
    ) -> CaregiverAuthStartResponse:
        try:
            result = await services.vonage.start_verification(
                phone=req.phone,
                channel=req.channel,
            )
            return CaregiverAuthStartResponse(**result)
        except VonageNotConfiguredError as exc:
            raise HTTPException(status_code=503, detail=str(exc)) from exc
        except VonageAuthError as exc:
            raise HTTPException(status_code=exc.status_code, detail=str(exc)) from exc

    @app.post("/api/caregiver/auth/verify", response_model=CaregiverAuthVerifyResponse)
    async def caregiver_auth_verify(
        req: CaregiverAuthVerifyRequest,
        services: AppState = Depends(get_services),
    ) -> CaregiverAuthVerifyResponse:
        try:
            result = await services.vonage.check_verification(
                request_id=req.request_id,
                code=req.code,
            )
            return CaregiverAuthVerifyResponse(**result)
        except VonageNotConfiguredError as exc:
            raise HTTPException(status_code=503, detail=str(exc)) from exc
        except VonageAuthError as exc:
            raise HTTPException(status_code=exc.status_code, detail=str(exc)) from exc

    # --- Protected Caregiver Endpoints (Unlocked only after Vonage 2FA) ---
    @app.get("/api/caregiver/insights")
    async def caregiver_insights(
        _session: dict = Depends(require_caregiver_session),
        services: AppState = Depends(get_services),
    ) -> dict:
        data = await services.analytics.get_insights()
        learned = services.learner.list_frequent_phrases(limit=8)
        data["learned_phrases_count"] = sum(1 for item in learned if item.get("promoted"))
        data["learned_phrases"] = [item["phrase"] for item in learned if item.get("promoted")][:5]
        return data

    @app.get("/api/caregiver/profile", response_model=CaregiverProfile)
    async def get_caregiver_profile(
        _session: dict = Depends(require_caregiver_session),
        services: AppState = Depends(get_services),
    ) -> CaregiverProfile:
        return services.profile

    @app.put("/api/caregiver/profile", response_model=CaregiverProfile)
    async def update_caregiver_profile(
        profile: CaregiverProfile,
        _session: dict = Depends(require_caregiver_session),
        services: AppState = Depends(get_services),
    ) -> CaregiverProfile:
        services.profile = profile
        return services.profile

    return app


app = create_app()
