#!/usr/bin/env python3
"""Read-only contract smoke checks for iNVEST 2.0; stores no account data."""
import datetime
import json
from pathlib import Path
import urllib.error
import urllib.request
from zoneinfo import ZoneInfo

root = Path(__file__).resolve().parents[1]
now = datetime.datetime.now(ZoneInfo("America/Sao_Paulo"))
checks = []
for name, url, kind in [
    ("PETR4", "https://brapi.dev/api/v2/stocks/quote?symbols=PETR4", "quote"),
    ("Selic meta", "https://api.bcb.gov.br/dados/serie/bcdata.sgs.432/dados/ultimos/1?formato=json", "macro"),
    ("IPCA mensal", "https://api.bcb.gov.br/dados/serie/bcdata.sgs.433/dados/ultimos/1?formato=json", "macro"),
]:
    check = {"name": name, "url": url, "checked_at": now.isoformat()}
    try:
        with urllib.request.urlopen(url, timeout=20) as response:
            data = json.loads(response.read(2_000_000))
            check["http_status"] = response.status
            if kind == "quote":
                entry = data["results"][0]
                quote = entry["data"]
                timestamp = datetime.datetime.fromisoformat(quote["regularMarketTime"].replace("Z", "+00:00"))
                check["accepted_by_contract"] = (entry["symbol"] == "PETR4" and not entry["changed"]
                    and quote["currency"] == "BRL" and quote["regularMarketPrice"] > 0
                    and timestamp <= now + datetime.timedelta(minutes=5))
                check["data_timestamp"] = timestamp.isoformat()
            else:
                entry = data[-1]
                date = datetime.datetime.strptime(entry["data"], "%d/%m/%Y").date()
                check["accepted_by_contract"] = date <= now.date()
                check["data_date"] = date.isoformat()
                check["rejection_reason"] = None if date <= now.date() else "Future reference date"
    except Exception as error:
        check["accepted_by_contract"] = False
        check["error"] = str(error)
    checks.append(check)
output = root / "audit/current-services.json"
output.write_text(json.dumps(checks, ensure_ascii=False, indent=2) + "\n")
print(output)
for check in checks:
    print(check["name"], check.get("http_status"), "accepted:", check["accepted_by_contract"])
