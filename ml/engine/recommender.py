"""Stable entry point the backend calls for recommendations.

Today this just re-exports the popularity/co-occurrence baseline
(ml/engine/baseline.py). When Reut's trained model (Item2Vec, clustering,
the DAE) is ready, point this import at that instead — backend/app code
never needs to change, only this one line.
"""

from .baseline import recommend

__all__ = ["recommend"]
