from functools import lru_cache
import secrets
from pydantic import Field
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )

    # Local fine-tuned LFM2.5 SLM (llama.cpp server)
    llama_server_url: str = Field(default="http://127.0.0.1:8089")
    local_slm_model_name: str = Field(default="speak-aac-lfm2.5-1.2b-q4_k_m")

    # Partner 1: Gradium (Real-time Voice TTS & STT)
    gradium_api_key: str = Field(default="")
    gradium_voice_id: str = Field(default="POBHtemksfWQbng0")
    gradium_tts_model: str = Field(default="default")
    gradium_stt_model: str = Field(default="default")

    # Partner 2: Google DeepMind (Gemini Multimodal in live core path)
    gemini_api_key: str = Field(default="")
    gemini_model: str = Field(default="gemini-3.8-flash")

    # Partner 3: Vonage Verify v2 (Caregiver 2FA)
    vonage_api_key: str = Field(default="")
    vonage_api_secret: str = Field(default="")
    vonage_brand_name: str = Field(default="SpeakAAC")
    vonage_base_url: str = Field(default="https://api.nexmo.com")

    # Partner 4: ClickHouse (Real-time Caregiver Insights & AI Observability)
    clickhouse_url: str = Field(default="")
    clickhouse_user: str = Field(default="default")
    clickhouse_password: str = Field(default="")
    clickhouse_database: str = Field(default="default")

    # Security
    session_secret: str = Field(default_factory=lambda: secrets.token_urlsafe(32))
    session_ttl_seconds: int = Field(default=3600)
    allowed_origins: str = Field(default="http://127.0.0.1:8000,http://localhost:8000")
    caregiver_allowed_phones: str = Field(default="")

    @property
    def cors_origins(self) -> list[str]:
        return [o.strip() for o in self.allowed_origins.split(",") if o.strip()]

    @property
    def allowed_phone_set(self) -> set[str]:
        return {
            p.strip().lstrip("+")
            for p in self.caregiver_allowed_phones.split(",")
            if p.strip()
        }

    def partner_status(self) -> dict[str, bool]:
        return {
            "gradium": bool(self.gradium_api_key.strip()),
            "gemini": bool(self.gemini_api_key.strip()),
            "vonage": bool(self.vonage_api_key.strip() and self.vonage_api_secret.strip()),
            "clickhouse": bool(self.clickhouse_url.strip()),
        }


@lru_cache
def get_settings() -> Settings:
    return Settings()
