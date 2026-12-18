import re
from functools import lru_cache
from pathlib import Path

from pydantic import SecretStr, ValidationInfo, field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )

    rhm_env: str = "development"
    rhm_app_name: str = "RHM"
    rhm_log_level: str = "INFO"
    rhm_device_api_enabled: bool = False
    rhm_api_token_file: Path | None = None
    rhm_api_token: SecretStr | None = None
    rhm_github_token: SecretStr | None = None
    database_url: str = "postgresql+psycopg://rhm:rhm@127.0.0.1:5432/rhm"

    openai_api_key: str | None = None
    gemini_api_key: str | None = None
    anthropic_api_key: str | None = None
    deepseek_api_key: str | None = None

    openai_base_url: str | None = None
    gemini_base_url: str | None = None
    deepseek_base_url: str | None = None
    ollama_base_url: str = "http://127.0.0.1:11434"
    ollama_default_model: str | None = None
    ollama_timeout_seconds: int = 480
    ollama_connect_timeout_seconds: int = 10
    ollama_num_ctx: int = 2048
    ollama_num_predict: int = 384
    ollama_keep_alive: str = "5m"
    rhm_preferred_provider: str | None = None
    rhm_preferred_model: str | None = None
    rhm_provider_priority: str = "gemini,openai,deepseek"
    rhm_cloud_fallback_enabled: bool = False

    @field_validator("rhm_api_token", mode="before")
    @classmethod
    def load_api_token_file(
        cls,
        value: str | SecretStr | None,
        info: ValidationInfo,
    ) -> str | SecretStr | None:
        # An explicitly configured token always takes precedence over a token file.
        if value is not None and value != "":
            return value

        token_file = info.data.get("rhm_api_token_file")
        if token_file is None:
            return value

        try:
            return Path(token_file).read_text(encoding="utf-8").strip()
        except OSError:
            raise ValueError("Unable to read RHM_API_TOKEN_FILE") from None

    @field_validator("rhm_api_token")
    @classmethod
    def validate_api_token(cls, value: SecretStr | None) -> SecretStr | None:
        if value is None or value.get_secret_value() == "":
            return None
        if not re.fullmatch(r"[A-Za-z0-9_-]{32,}", value.get_secret_value()):
            raise ValueError(
                "RHM_API_TOKEN must contain at least 32 URL-safe characters"
            )
        return value


@lru_cache
def get_settings() -> Settings:
    return Settings()


settings = get_settings()
