#!/usr/bin/env python3
"""Audit read-only endpoints and run original SQL against an in-memory DB copy.

This does not compile or execute the Xamarin application. Python only exercises
SQLite SQL and checks HTTP response compatibility. No telemetry is submitted.
"""

import argparse
import concurrent.futures
import datetime
import hashlib
import json
import pathlib
import re
import shutil
import sqlite3
import subprocess
import tempfile
import xml.etree.ElementTree as ET
from zoneinfo import ZoneInfo


ROOT = pathlib.Path(__file__).resolve().parents[1]


def command(*args):
    proc = subprocess.run(args, cwd=ROOT, capture_output=True, text=True)
    return {"exit_code": proc.returncode, "stdout": proc.stdout.strip(),
            "stderr": proc.stderr.strip()}


def sql_checks():
    source = (ROOT / "iNVEST/iNVESTViewController.cs").read_text(encoding="utf-8-sig")
    stock = (ROOT / "iNVEST/CustomClass/Stock.cs").read_text(encoding="utf-8-sig")
    table = (ROOT / "iNVEST/CustomClass/TableSource.cs").read_text(encoding="utf-8-sig")
    select_sql = re.search(r'new DataAccess \("(select [^"\n]+)"\)', source).group(1)
    buy_sql = re.search(r'string.Format\("(insert into compras [^"\n]+)"', source).group(1)
    quote_sql = re.search(r'string.Format\("(insert into cotacoes [^"\n]+)"', stock).group(1)
    delete_sql = re.search(r'string.Format \("(delete from compras [^"\n]+)"', table).group(1)
    seed = ROOT / "iNVEST/invest.db"
    original_hash = hashlib.sha256(seed.read_bytes()).hexdigest()
    original = sqlite3.connect(seed.as_uri() + "?mode=ro", uri=True)
    db = sqlite3.connect(":memory:")
    original.backup(db)
    result = {
        "sqlite_version": sqlite3.sqlite_version,
        "scope": "Original SQL executed with Python sqlite3, not Mono.Data.Sqlite or the C# UI",
        "integrity": original.execute("pragma integrity_check").fetchone()[0],
        "schema": original.execute("select name, sql from sqlite_master where type='table'").fetchall(),
        "seed_counts": {name: original.execute("select count(*) from " + name).fetchone()[0]
                        for name in ("compras", "cotacoes")},
        "queries": {"select": select_sql, "purchase": buy_sql, "quotation": quote_sql,
                    "delete": delete_sql},
        "checks": [],
    }
    original.close()
    # Synthetic fixtures only; ignore any records a future seed might contain.
    db.execute("delete from compras")
    db.execute("delete from cotacoes")
    checks = result["checks"]
    checks.append({"name": "empty_portfolio", "passed": db.execute(select_sql).fetchall() == []})
    db.execute(buy_sql.format("PETR4", "30.5", 100, "5.25"))
    db.execute(buy_sql.format("PETR4", "32", 50, "2"))
    db.execute(buy_sql.format("VALE3", "60", 10, "0"))
    rows = db.execute(select_sql).fetchall()
    checks.append({"name": "purchase_insert_and_no_quote_left_join", "passed": len(rows) == 3,
                   "rows": rows})
    checks.append({"name": "missing_quote_is_null", "passed": all(r[5:] == (None,) * 4 for r in rows),
                   "impact_in_source": "C# TryParse on empty strings defaults LastValue to zero"})
    db.execute(quote_sql.format("PETR4", "PETROBRAS PN", "0.5", "31", "23/11/2026 17:00"))
    db.execute(quote_sql.format("PETR4", "PETROBRAS PN", "1.2", "33", "24/11/2026 17:00"))
    rows = db.execute(select_sql).fetchall()
    petr = [r for r in rows if r[1] == "PETR4"]
    checks.append({"name": "latest_inserted_quote_and_multiple_lots", "passed":
                   len(rows) == 3 and len(petr) == 2 and all(r[7] == 33 for r in petr), "rows": rows})
    db.execute(quote_sql.format("PETR4", "PETROBRAS PN", "0.1", "29", "20/11/2026 17:00"))
    petr = [r for r in db.execute(select_sql) if r[1] == "PETR4"]
    checks.append({"name": "reproduced_old_timestamp_overwrites_latest_quote", "passed":
                   all(r[7] == 29 for r in petr), "observed_quote": petr[0][7:]})
    bad_name_sql = quote_sql.format("TEST3", "EMPRESA D'EXEMPLO", "0", "10", "24/11/2026 17:00")
    try:
        db.execute(bad_name_sql)
        quote_error = None
    except sqlite3.Error as exc:
        quote_error = str(exc)
    checks.append({"name": "reproduced_apostrophe_breaks_quote_insert", "passed": quote_error is not None,
                   "sqlite_error": quote_error})
    try:
        db.execute(buy_sql.format("D'EXEMPLO", "10", 1, "0"))
        buy_error = None
    except sqlite3.Error as exc:
        buy_error = str(exc)
    checks.append({"name": "reproduced_apostrophe_breaks_purchase_insert", "passed": buy_error is not None,
                   "sqlite_error": buy_error})
    # The UI checks parsing but does not enforce positive values.
    db.execute(buy_sql.format("ZERO3", "0", 0, "-2"))
    invalid = db.execute("select valor, quantidade, taxas from compras where papel='ZERO3'").fetchone()
    checks.append({"name": "reproduced_no_positive_value_constraints", "passed": invalid == (0, 0, -2),
                   "observed": invalid})
    purchase_id = rows[0][0]
    db.execute(delete_sql.format(purchase_id))
    checks.append({"name": "delete_by_id", "passed":
                   db.execute("select count(*) from compras where id=?", (purchase_id,)).fetchone()[0] == 0})
    result["query_plan"] = db.execute("explain query plan " + select_sql).fetchall()
    db.close()
    result["seed_sha256"] = original_hash
    result["seed_unchanged"] = original_hash == hashlib.sha256(seed.read_bytes()).hexdigest()
    assert result["seed_unchanged"] and all(c["passed"] for c in checks)
    return result


def network_probe(item):
    name, url, expects_xml = item
    with tempfile.TemporaryDirectory(prefix="invest-audit-") as directory:
        body_path = pathlib.Path(directory) / "body"
        header_path = pathlib.Path(directory) / "headers"
        proc = subprocess.run([
            "curl", "--silent", "--show-error", "--location", "--max-redirs", "5",
            "--connect-timeout", "10", "--max-time", "25", "--max-filesize", "2000000",
            "--output", str(body_path), "--dump-header", str(header_path),
            "--write-out", "%{json}", url,
        ], capture_output=True, text=True)
        metadata = json.loads(proc.stdout) if proc.stdout else {}
        body = body_path.read_bytes() if body_path.exists() else b""
        header_text = header_path.read_text(errors="replace") if header_path.exists() else ""
        result = {"name": name, "url": url, "method": "GET", "curl_exit_code": proc.returncode,
                  "http_status": metadata.get("http_code"), "effective_url": metadata.get("url_effective"),
                  "content_type": metadata.get("content_type"),
                  "duration_seconds": metadata.get("time_total"),
                  "status_chain": re.findall(r"^HTTP/\S+\s+(\d+)", header_text, re.M),
                  "error": proc.stderr.strip(), "response_bytes": len(body),
                  "response_sha256": hashlib.sha256(body).hexdigest(),
                  "response_excerpt": body[:300].decode("utf-8", errors="replace")}
        if expects_xml:
            result["contract"] = "ComportamentoPapeis/Papel: Codigo, Nome, Oscilacao, Ultimo, Data"
            try:
                root = ET.fromstring(body)
                nodes = root.findall("Papel") if root.tag == "ComportamentoPapeis" else []
                required = {"Codigo", "Nome", "Oscilacao", "Ultimo", "Data"}
                result["compatible_xml"] = (metadata.get("http_code") == 200 and bool(nodes)
                                            and all(required <= set(n.attrib) for n in nodes))
            except ET.ParseError:
                result["compatible_xml"] = False
        return result


def environment():
    project = ET.parse(ROOT / "iNVEST/iNVEST.csproj").getroot()
    ns = {"m": "http://schemas.microsoft.com/developer/msbuild/2003"}
    missing = []
    for kind in ("Compile", "BundleResource", "InterfaceDefinition", "ImageAsset"):
        for node in project.findall(".//m:" + kind, ns):
            relative = node.attrib["Include"].replace("\\", "/").replace("%40", "@")
            if not (ROOT / "iNVEST" / relative).exists():
                missing.append(relative)
    binaries = [str(p.relative_to(ROOT)) for p in (ROOT / "iNVEST/bin").glob("**/*.app/iNVEST")]
    return {"git_head": command("git", "rev-parse", "HEAD")["stdout"],
            "branches": command("git", "branch", "-a")["stdout"],
            "default_last_commit": command("git", "log", "-1", "--format=%h %aI %s")["stdout"],
            "alternate_last_commit": command("git", "log", "origin/1.1.0", "-1", "--format=%h %aI %s")["stdout"],
            "xcode": command("xcodebuild", "-version"),
            "tools": {name: shutil.which(name) for name in ("dotnet", "mono", "msbuild", "xbuild", "mcs")},
            "xamarin_framework_present": pathlib.Path("/Library/Frameworks/Xamarin.iOS.framework").exists(),
            "missing_project_files": missing,
            "binaries": command("file", *binaries)["stdout"].splitlines()}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--offline", action="store_true", help="Skip read-only HTTP probes")
    parser.add_argument("--output", type=pathlib.Path, default=ROOT / "audit/evidence.json")
    args = parser.parse_args()
    evidence = {"checked_at": datetime.datetime.now(ZoneInfo("America/Sao_Paulo")).isoformat(),
                "environment": environment(), "sqlite": sql_checks()}
    if not args.offline:
        base = "www.bmfbovespa.com.br/Pregao-Online/ExecutaAcaoAjax.asp?CodigoPapel="
        probes = [("ticker_original_http", "http://" + base + "PETR4", True),
                  ("portfolio_original_http", "http://" + base + "PETR4|VALE3|IBOV", True),
                  ("ticker_https", "https://" + base + "PETR4", True),
                  ("ibov_original_http", "http://" + base + "IBOV", True),
                  ("same_path_b3_diagnostic_only", "https://www.b3.com.br/Pregao-Online/ExecutaAcaoAjax.asp?CodigoPapel=PETR4", True),
                  ("insights_base_get_only", "https://xaapi.xamarin.com/api", False),
                  ("readme_website", "http://www.investbovespa.com.br", False)]
        with concurrent.futures.ThreadPoolExecutor(max_workers=7) as executor:
            evidence["network"] = list(executor.map(network_probe, probes))
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(evidence, ensure_ascii=False, indent=2) + "\n")
    print("Evidence:", args.output)
    print("SQLite checks:", len(evidence["sqlite"]["checks"]), "passed; seed unchanged:",
          evidence["sqlite"]["seed_unchanged"])
    for result in evidence.get("network", []):
        print(result["name"], "HTTP", result["http_status"], "curl", result["curl_exit_code"],
              "compatible XML:", result.get("compatible_xml", "not applicable"))


if __name__ == "__main__":
    main()
