from typing import Literal
from pydantic import BaseModel, Field, field_validator
import re

CORE_TOPICS: tuple[str, ...] = (
    "Food & Drink",
    "Bathroom",
    "Love & Family",
    "Emergency",
    "Outside",
    "Comfort & Pain",
    "Medicine & Care",
    "Feelings",
    "Entertainment",
    "Small Talk",
)

E164_PATTERN = re.compile(r"^\+?[1-9]\d{6,14}$")


class PhraseRequest(BaseModel):
    mode: Literal["respond", "initiate"]
    partner: str | None = Field(default=None, max_length=600)
    prior: str | None = Field(default=None, max_length=600)
    topic: str | None = Field(default=None, max_length=120)
    context: str | None = Field(default=None, max_length=400)
    prefer_engine: Literal["auto", "nemotron", "local", "gemini"] = Field(default="auto")
    regenerated: bool = Field(default=False)


class PhraseResponse(BaseModel):
    phrases: list[str] = Field(min_length=8, max_length=8)
    engine: str
    model: str
    latency_ms: int
    scene_summary: str | None = None
    fallback_used: bool = False


class VisionPhraseResponse(PhraseResponse):
    detected_cues: list[str] = Field(default_factory=list)


class TTSRequest(BaseModel):
    text: str = Field(min_length=1, max_length=300)
    voice_id: str | None = Field(default=None, max_length=80)


class STTResponse(BaseModel):
    transcript: str
    engine: str
    latency_ms: int


class SelectionEventRequest(BaseModel):
    mode: Literal["respond", "initiate", "vision"]
    topic: str = Field(default="General", max_length=120)
    engine: str = Field(default="local-lfm2.5", max_length=80)
    latency_ms: int = Field(default=0, ge=0, le=60000)
    selected_rank: int = Field(ge=1, le=8)
    regenerated: bool = Field(default=False)
    is_emergency: bool = Field(default=False)


class CaregiverAuthStartRequest(BaseModel):
    phone: str = Field(min_length=7, max_length=20)
    channel: Literal["sms", "voice"] = Field(default="sms")

    @field_validator("phone")
    @classmethod
    def validate_phone(cls, v: str) -> str:
        cleaned = re.sub(r"[\s\-()]", "", v.strip())
        if not E164_PATTERN.match(cleaned):
            raise ValueError("Phone number must be valid E.164 format (e.g. +491701234567)")
        return cleaned.lstrip("+")


class CaregiverAuthStartResponse(BaseModel):
    request_id: str
    status: str
    delivery_channel: str
    masked_phone: str


class CaregiverAuthVerifyRequest(BaseModel):
    request_id: str = Field(min_length=4, max_length=128)
    code: str = Field(min_length=4, max_length=10, pattern=r"^\d{4,10}$")


class CaregiverAuthVerifyResponse(BaseModel):
    verified: bool
    access_token: str
    token_type: str = "bearer"
    expires_in: int


class CaregiverProfile(BaseModel):
    patient_name: str = Field(default="Venkat", max_length=80)
    emergency_contact_name: str = Field(default="Primary Caregiver", max_length=80)
    emergency_contact_phone: str = Field(default="", max_length=25)
    custom_phrases: list[str] = Field(default_factory=list, max_length=20)
    medications: list[str] = Field(default_factory=list, max_length=20)


class TypedPhraseRequest(BaseModel):
    phrase: str = Field(min_length=1, max_length=240)
    partner_context: str | None = Field(default=None, max_length=300)


class TypedPhraseResponse(BaseModel):
    phrase: str
    count: int
    promoted_to_training: bool
    just_promoted: bool
    total_promoted_phrases: int


class ExploreGeminiRequest(BaseModel):
    query: str = Field(min_length=1, max_length=400)
    prior_context: str | None = Field(default=None, max_length=500)


class ExploreGeminiResponse(BaseModel):
    title: str
    summary: str
    key_points: list[str] = Field(default_factory=list)
    follow_ups: list[str] = Field(min_length=3, max_length=3)
    model: str
    latency_ms: int


class YouTubeSearchRequest(BaseModel):
    query: str = Field(min_length=1, max_length=200)


class YouTubeVideoItem(BaseModel):
    video_id: str
    title: str
    channel: str
    duration: str
    thumbnail_url: str


class YouTubeSearchResponse(BaseModel):
    query: str
    videos: list[YouTubeVideoItem]
    latency_ms: int


class ExploreReadRequest(BaseModel):
    topic: str = Field(min_length=1, max_length=80)


SOCIAL_PLATFORMS = ("whatsapp", "instagram", "facebook", "x")


class SocialDraftRequest(BaseModel):
    platform: Literal["whatsapp", "instagram", "facebook", "x"]
    context: str | None = Field(default=None, max_length=500)


class SocialDraftResponse(BaseModel):
    drafts: list[str] = Field(min_length=3, max_length=3)
    engine: str
    latency_ms: int
