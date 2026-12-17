"""Runtime probe for the Android Python dependency compatibility experiment."""

import json
import sqlite3
import sys


def health_json() -> str:
    import alembic
    import fastapi
    import httpx
    import pydantic
    import pydantic_core
    import sqlalchemy
    import uvicorn

    with sqlite3.connect(":memory:") as connection:
        connection.execute("CREATE TABLE probe (value TEXT NOT NULL)")
        connection.execute("INSERT INTO probe (value) VALUES (?)", ("sqlite-ok",))
        sqlite_value = connection.execute("SELECT value FROM probe").fetchone()[0]

    return json.dumps(
        {
            "status": "ok",
            "python": sys.version.split()[0],
            "sqlite": sqlite3.sqlite_version,
            "sqlite_probe": sqlite_value,
            "fastapi": fastapi.__version__,
            "uvicorn": uvicorn.__version__,
            "sqlalchemy": sqlalchemy.__version__,
            "alembic": alembic.__version__,
            "pydantic": pydantic.__version__,
            "pydantic_core": pydantic_core.__version__,
            "httpx": httpx.__version__,
        },
        separators=(",", ":"),
    )
