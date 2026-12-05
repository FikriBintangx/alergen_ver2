#!/usr/bin/env python3
"""
AlergiQ Spreadsheet Bridge API (Python stdlib, zero dependencies).
Run: python3 api/server.py --port 8787
Endpoints:
  GET  /api/health
  GET  /api/dataset   -> live fetch 6 tab dari Google Sheet (fallback: assets/data/allergens.json)
"""
import argparse
import csv
import io
import json
import os
import urllib.parse
import urllib.request
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

SPREADSHEET_ID = os.environ.get(
    "ALERG_SHEET_ID", "1N23TQyJFGvwqf0WLE_Nwf0Xw2KGg9F9lveWksO1vGo4"
)
FALLBACK_JSON = Path(__file__).resolve().parent.parent / "assets" / "data" / "allergens.json"

SHEETS = {
    "skin_conditions": "1_Penyakit_Kulit_Alergi",
    "indicators": "2_Indikator_Gejala",
    "food_triggers": "3_Makanan_Pemicu",
    "skincare_inci": "4_Skincare_INCI",
    "rules": "5_Rules_Forward_Chaining",
    "red_flags": "6_Red_Flags_Darurat",
}


def fetch_live_dataset():
    data = {}
    for key, sheet_name in SHEETS.items():
        url = (
            f"https://docs.google.com/spreadsheets/d/{SPREADSHEET_ID}"
            f"/gviz/tq?tqx=out:csv&sheet={urllib.parse.quote(sheet_name)}"
        )
        with urllib.request.urlopen(url, timeout=15) as resp:
            text = resp.read().decode("utf-8")
        reader = csv.DictReader(io.StringIO(text))
        data[key] = [dict(row) for row in reader]
    data["metadata"] = {
        "source": "google_sheets_live",
        "spreadsheet_id": SPREADSHEET_ID,
        "synced_at": datetime.now(timezone.utc).isoformat(),
    }
    return data


class Handler(BaseHTTPRequestHandler):
    def _send(self, code, obj):
        body = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_OPTIONS(self):
        self.send_response(200)
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, OPTIONS")
        self.end_headers()

    def do_GET(self):
        if self.path.startswith("/api/health"):
            return self._send(200, {"ok": True, "spreadsheet_id": SPREADSHEET_ID})
        if self.path.startswith("/api/dataset"):
            try:
                return self._send(200, fetch_live_dataset())
            except Exception as e:
                if FALLBACK_JSON.exists():
                    fallback = json.loads(FALLBACK_JSON.read_text(encoding="utf-8"))
                    fallback["metadata"] = {
                        "source": "local_fallback",
                        "warning": f"Live sheet gagal ({e}); memakai fallback lokal.",
                    }
                    return self._send(200, fallback)
                return self._send(502, {"error": str(e)})
        return self._send(404, {"error": "Not found"})


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("--port", type=int, default=8787)
    args = p.parse_args()
    print(f"AlergiQ Spreadsheet API running on http://0.0.0.0:{args.port}/api/dataset")
    HTTPServer(("0.0.0.0", args.port), Handler).serve_forever()
