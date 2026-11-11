import json
import sys

from app.db import supabase as db


def main() -> int:
    try:
        counts = db.rpc("backup_counts")
    except (db.StoreUnavailable, db.Refused):
        print("Backup comparison unavailable.", file=sys.stderr)
        return 1
    print(json.dumps(counts, sort_keys=True, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
