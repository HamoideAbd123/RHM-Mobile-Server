"""Android-local service facade required by the pinned Core Tool Registry.

The desktop Core RHMService also exposes project creation, memory writes and
model routing. Those methods are intentionally omitted here: Android's
Tool Gateway exposes only the allowlisted read-only project.context tool.
"""

from sqlalchemy.orm import Session

from rhm.core.context import compile_project_context


class RHMService:
    def __init__(self, db: Session) -> None:
        self.db = db

    def project_context(self, name: str) -> dict:
        return compile_project_context(self.db, name)
