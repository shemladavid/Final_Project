import os

from dotenv import load_dotenv

load_dotenv()  # searches the current directory and its parents for a .env file

DATABASE_URL = os.environ.get(
    "DATABASE_URL", "postgresql://deckmind:deckmind@localhost:5432/deckmind"
)
