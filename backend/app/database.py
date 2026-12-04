from psycopg.rows import dict_row
from psycopg_pool import ConnectionPool

from .config import DATABASE_URL

pool = ConnectionPool(
    DATABASE_URL, kwargs={"row_factory": dict_row}, min_size=1, max_size=5, open=True
)


def get_conn():
    with pool.connection() as conn:
        yield conn
