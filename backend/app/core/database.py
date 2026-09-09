import datetime
import sqlite3
import warnings

from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine
from sqlalchemy.orm import DeclarativeBase
from sqlalchemy.pool import StaticPool

# Python 3.12 deprecates sqlite3's default datetime adapter. Register explicit
# adapters so aiosqlite/SQLAlchemy datetime binds don't emit DeprecationWarning.
with warnings.catch_warnings():
    warnings.simplefilter("ignore", DeprecationWarning)
    sqlite3.register_adapter(datetime.datetime, lambda val: val.isoformat(sep=" "))
    sqlite3.register_adapter(datetime.date, lambda val: val.isoformat())
    sqlite3.register_converter(
        "timestamp", lambda val: datetime.datetime.fromisoformat(val.decode())
    )


class Base(DeclarativeBase):
    pass


def _is_sqlite_url(url: str) -> bool:
    return url.startswith("sqlite")


class Database:
    def __init__(self, url: str) -> None:
        # Cloud providers often give postgres:// without driver; normalize here too
        # so direct Database("postgres://...") usage (tests/seed) works.
        if url.startswith("postgres://"):
            url = url.replace("postgres://", "postgresql+asyncpg://", 1)
        elif url.startswith("postgresql://"):
            url = url.replace("postgresql://", "postgresql+asyncpg://", 1)
        kwargs: dict[str, object] = {}
        if _is_sqlite_url(url) and ":memory:" in url:
            kwargs["poolclass"] = StaticPool
        # For Postgres/others, keep SQLAlchemy defaults (pool_size, etc.).
        # Add connect_args for asyncpg SSL when needed via URL query params.
        self.engine = create_async_engine(url, **kwargs)
        self.session_factory = async_sessionmaker(self.engine, expire_on_commit=False)

    async def create_all(self) -> None:
        async with self.engine.begin() as conn:
            await conn.run_sync(Base.metadata.create_all)

    async def drop_all(self) -> None:
        async with self.engine.begin() as conn:
            await conn.run_sync(Base.metadata.drop_all)

    async def dispose(self) -> None:
        await self.engine.dispose()
