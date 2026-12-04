import os

from dotenv import load_dotenv
from psycopg.rows import dict_row
from psycopg_pool import ConnectionPool

load_dotenv()

DATABASE_URL = os.environ.get(
    "DATABASE_URL", "postgresql://deckmind:deckmind@localhost:5432/deckmind"
)

pool = ConnectionPool(
    DATABASE_URL, kwargs={"row_factory": dict_row}, min_size=1, max_size=5, open=True
)


def get_conn():
    with pool.connection() as conn:
        yield conn
