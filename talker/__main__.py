"""Run the talker: `python -m talker` or `uvicorn talker.app:app`."""

from __future__ import annotations

import argparse
import logging

import uvicorn

from .config import load


def main() -> None:
    parser = argparse.ArgumentParser(description="Run the Slaw Bot talker service.")
    parser.add_argument("--config", help="KEY=value config file (optional)")
    parser.add_argument("--host", help="bind host")
    parser.add_argument("--port", type=int, help="bind port")
    args = parser.parse_args()

    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
    config = load(args.config)
    uvicorn.run(
        "talker.app:app",
        host=args.host or config.host,
        port=args.port or config.port,
        log_level="info",
    )


if __name__ == "__main__":
    main()
