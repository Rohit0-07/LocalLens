import asyncio
from logging.config import fileConfig

from sqlalchemy import pool
from sqlalchemy.engine import Connection
from sqlalchemy.ext.asyncio import async_engine_from_config

from alembic import context

from app.core.config import get_settings
from app.core.database import Base
from app.features.auth import models as auth_models  # noqa: F401
from app.features.civic import models as civic_models  # noqa: F401
from app.features.gamification import models as gamification_models  # noqa: F401
from app.features.issues import models as issues_models  # noqa: F401
from app.features.media import models as media_models  # noqa: F401
from app.features.notifications import models as notifications_models  # noqa: F401
from app.features.representatives import models as representatives_models  # noqa: F401
from app.features.wards import models as wards_models  # noqa: F401

config = context.config

if config.config_file_name is not None:
    fileConfig(config.config_file_name)

# get_settings() already normalizes postgres:// -> postgresql+asyncpg:// etc.
# For Alembic's offline / sync engine, asyncpg driver must be mapped to sync psycopg
# or plain postgresql, but async migrations use async_engine_from_config with same URL.
# Use the normalized async URL directly; sync offline uses literal_binds so driver mismatch is harmless.
config.set_main_option("sqlalchemy.url", get_settings().database_url)

target_metadata = Base.metadata


def run_migrations_offline() -> None:
    url = config.get_main_option("sqlalchemy.url")
    context.configure(
        url=url,
        target_metadata=target_metadata,
        literal_binds=True,
        dialect_opts={"paramstyle": "named"},
        render_as_batch=True,
    )
    with context.begin_transaction():
        context.run_migrations()


def do_run_migrations(connection: Connection) -> None:
    context.configure(connection=connection, target_metadata=target_metadata, render_as_batch=True)
    with context.begin_transaction():
        context.run_migrations()


async def run_async_migrations() -> None:
    connectable = async_engine_from_config(
        config.get_section(config.config_ini_section, {}),
        prefix="sqlalchemy.",
        poolclass=pool.NullPool,
    )
    async with connectable.connect() as connection:
        await connection.run_sync(do_run_migrations)
    await connectable.dispose()


def run_migrations_online() -> None:
    asyncio.run(run_async_migrations())


if context.is_offline_mode():
    run_migrations_offline()
else:
    run_migrations_online()
