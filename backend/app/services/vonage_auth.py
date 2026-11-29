from __future__ import annotations

import base64
import hashlib
import hmac
import json
import time
from typing import Any

import httpx

from app.config import Settings


class VonageNotConfiguredError(RuntimeError):
    pass


class VonageAuthError(RuntimeError):
    def __init__(self, message: str, status_code: int = 400) -> None:
        super().__init__(message)
        self.status_code = status_code


def mask_phone(phone: str) -> str:
    digits = phone.lstrip("+")
    if len(digits) <= 4:
        return "****"
    return f"+{'*' * (len(digits) - 4)}{digits[-4:]}"


class VonageAuthService:
    """Vonage Verify API v2 (4-step 2FA) + signed caregiver session tokens."""

    def __init__(self, settings: Settings) -> None:
        self.settings = settings
        # Track active request_ids to bind verification outcomes cleanly
        self._pending_phones: dict[str, str] = {}

    @property
    def is_configured(self) -> bool:
        return bool(
            self.settings.vonage_api_key.strip()
            and self.settings.vonage_api_secret.strip()
        )

    def _auth_tuple(self) -> tuple[str, str]:
        if not self.is_configured:
            raise VonageNotConfiguredError(
                "VONAGE_API_KEY and VONAGE_API_SECRET must be set in backend .env"
            )
        return (self.settings.vonage_api_key, self.settings.vonage_api_secret)

    async def start_verification(self, *, phone: str, channel: str = "sms") -> dict[str, Any]:
        """Step 1 & 2: Trigger Vonage Verify v2 OTP delivery via SMS or Voice."""
        allowed = self.settings.allowed_phone_set
        if allowed and phone not in allowed:
            raise VonageAuthError("Phone number is not authorized as a caregiver", status_code=403)

        auth = self._auth_tuple()
        url = f"{self.settings.vonage_base_url.rstrip('/')}/v2/verify"
        payload = {
            "brand": self.settings.vonage_brand_name,
            "workflow": [
                {
                    "channel": channel,
                    "to": phone,
                }
            ],
        }
        async with httpx.AsyncClient(timeout=15.0) as client:
            resp = await client.post(url, auth=auth, json=payload)

        if resp.status_code not in (200, 202):
            detail = self._extract_error(resp)
            raise VonageAuthError(f"Vonage OTP delivery failed: {detail}", status_code=502)

        data = resp.json()
        request_id = data.get("request_id")
        if not request_id:
            raise VonageAuthError("Vonage response missing request_id", status_code=502)

        self._pending_phones[request_id] = phone
        return {
            "request_id": request_id,
            "status": "otp_sent",
            "delivery_channel": channel,
            "masked_phone": mask_phone(phone),
        }

    async def check_verification(self, *, request_id: str, code: str) -> dict[str, Any]:
        """Step 3 & 4: Verify OTP with Vonage and issue signed caregiver session token."""
        auth = self._auth_tuple()
        url = f"{self.settings.vonage_base_url.rstrip('/')}/v2/verify/{request_id}"
        async with httpx.AsyncClient(timeout=15.0) as client:
            resp = await client.post(url, auth=auth, json={"code": code})

        if resp.status_code != 200:
            detail = self._extract_error(resp)
            raise VonageAuthError(f"Verification denied: {detail}", status_code=401)

        phone = self._pending_phones.pop(request_id, "caregiver")
        token = self.create_session_token(subject=phone)
        return {
            "verified": True,
            "access_token": token,
            "token_type": "bearer",
            "expires_in": self.settings.session_ttl_seconds,
        }

    def create_session_token(self, *, subject: str) -> str:
        payload = {
            "sub": mask_phone(subject) if subject != "caregiver" else "caregiver",
            "role": "caregiver",
            "iat": int(time.time()),
            "exp": int(time.time()) + self.settings.session_ttl_seconds,
        }
        raw = json.dumps(payload, separators=(",", ":"), sort_keys=True).encode("utf-8")
        body = base64.urlsafe_b64encode(raw).decode("ascii").rstrip("=")
        sig = self._sign(body)
        return f"{body}.{sig}"

    def verify_session_token(self, token: str) -> dict[str, Any]:
        parts = token.split(".")
        if len(parts) != 2:
            raise VonageAuthError("Invalid session token format", status_code=401)
        body, provided_sig = parts
        expected_sig = self._sign(body)
        if not hmac.compare_digest(provided_sig, expected_sig):
            raise VonageAuthError("Invalid session token signature", status_code=401)

        padding = "=" * (-len(body) % 4)
        try:
            payload = json.loads(base64.urlsafe_b64decode(body + padding).decode("utf-8"))
        except Exception as exc:
            raise VonageAuthError("Malformed session token payload", status_code=401) from exc

        if int(payload.get("exp", 0)) < int(time.time()):
            raise VonageAuthError("Caregiver session expired; please re-verify via 2FA", status_code=401)
        return payload

    def _sign(self, data: str) -> str:
        digest = hmac.new(
            self.settings.session_secret.encode("utf-8"),
            data.encode("utf-8"),
            hashlib.sha256,
        ).digest()
        return base64.urlsafe_b64encode(digest).decode("ascii").rstrip("=")

    @staticmethod
    def _extract_error(resp: httpx.Response) -> str:
        try:
            body = resp.json()
            return str(body.get("detail") or body.get("title") or resp.status_code)
        except Exception:
            return f"HTTP {resp.status_code}"
