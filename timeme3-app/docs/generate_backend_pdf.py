from html import escape
from pathlib import Path
import re
import subprocess


ROOT = Path(__file__).resolve().parent
SOURCE = ROOT / "BACKEND_AND_APIS.md"
OUTPUT = ROOT / "BACKEND_AND_APIS.pdf"
HTML = ROOT / ".backend_and_apis_print.html"
WORD = Path(r"C:\Program Files\Microsoft Office\root\Office16\WINWORD.EXE")


def inline(text: str) -> str:
    value = escape(text)
    value = re.sub(r"\[([^\]]+)\]\(([^)]+)\)", r'<a href="\2">\1</a>', value)
    value = re.sub(r"`([^`]+)`", r"<code>\1</code>", value)
    value = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", value)
    return value


def render_markdown(source: str) -> str:
    lines = source.splitlines()
    output: list[str] = []
    paragraph: list[str] = []
    list_kind: str | None = None

    def flush_paragraph() -> None:
        if paragraph:
            output.append(f"<p>{inline(' '.join(paragraph))}</p>")
            paragraph.clear()

    def close_list() -> None:
        nonlocal list_kind
        if list_kind:
            output.append(f"</{list_kind}>")
            list_kind = None

    index = 0
    while index < len(lines):
        line = lines[index]
        if line.startswith("```"):
            flush_paragraph()
            close_list()
            language = line[3:].strip()
            code: list[str] = []
            index += 1
            while index < len(lines) and not lines[index].startswith("```"):
                code.append(lines[index])
                index += 1
            if language == "mermaid":
                output.append(
                    '<div class="diagram"><strong>Request and data flow</strong>'
                    '<div class="diagram-line">Flutter app ⇄ local cache and secure session storage</div>'
                    '<div class="diagram-line">Flutter app ⇄ nginx (api-v1-timeme.itecony.net) ⇄ timeme-api ⇄ Postgres</div>'
                    '<div class="diagram-line">timeme-api → SMTP (6-digit codes)</div>'
                    '<div class="diagram-line">timeme-api every 15 min → Open-Meteo → Firebase Cloud Messaging → device</div>'
                    '<div class="diagram-line">Flutter app → OpenStreetMap tiles, Nominatim, and routing API</div>'
                    '</div>'
                )
            else:
                output.append(f"<pre><code>{escape(chr(10).join(code))}</code></pre>")
        elif line.startswith("|"):
            flush_paragraph()
            close_list()
            rows: list[list[str]] = []
            while index < len(lines) and lines[index].startswith("|"):
                cells = [cell.strip() for cell in lines[index].strip("|").split("|")]
                if not all(re.fullmatch(r":?-{3,}:?", cell) for cell in cells):
                    rows.append(cells)
                index += 1
            if rows:
                output.append('<table><thead><tr>')
                output.extend(f"<th>{inline(cell)}</th>" for cell in rows[0])
                output.append("</tr></thead><tbody>")
                for row in rows[1:]:
                    output.append("<tr>")
                    output.extend(f"<td>{inline(cell)}</td>" for cell in row)
                    output.append("</tr>")
                output.append("</tbody></table>")
            continue
        elif line.startswith("### ") or line.startswith("## ") or line.startswith("# "):
            flush_paragraph()
            close_list()
            level = len(line) - len(line.lstrip("#"))
            output.append(f"<h{level}>{inline(line[level + 1:])}</h{level}>")
        elif re.match(r"^\s*[-*] ", line):
            flush_paragraph()
            if list_kind != "ul":
                close_list()
                output.append("<ul>")
                list_kind = "ul"
            output.append(f"<li>{inline(re.sub(r'^\\s*[-*] ', '', line))}</li>")
        elif re.match(r"^\s*\d+\. ", line):
            flush_paragraph()
            if list_kind != "ol":
                close_list()
                output.append("<ol>")
                list_kind = "ol"
            output.append(f"<li>{inline(re.sub(r'^\\s*\\d+\\. ', '', line))}</li>")
        elif not line.strip():
            flush_paragraph()
            close_list()
        else:
            paragraph.append(line.strip())
        index += 1
    flush_paragraph()
    close_list()
    return "\n".join(output)


document = f"""<!doctype html>
<html><head><meta charset="utf-8"><title>TimeMe APIs and backend</title>
<style>
@page {{ size: A4 portrait; margin: 12mm 12mm 13mm; }}
* {{ box-sizing: border-box; }}
body {{ font-family: Arial, Helvetica, sans-serif; color: #152338; font-size: 9.25pt; line-height: 1.42; }}
h1 {{ color: #091729; font-size: 26pt; line-height: 1.1; margin: 0 0 12pt; }}
h2 {{ color: #091729; font-size: 16pt; margin: 21pt 0 7pt; padding-bottom: 4pt; border-bottom: 1.3pt solid #e8873a; page-break-after: avoid; }}
h3 {{ color: #a9551c; font-size: 11.5pt; margin: 13pt 0 4pt; page-break-after: avoid; }}
p {{ margin: 5pt 0 8pt; }}
a {{ color: #a9551c; text-decoration: underline; }}
ul, ol {{ margin: 4pt 0 9pt 18pt; padding: 0; }}
li {{ margin: 2pt 0; }}
table {{ width: 100%; border-collapse: collapse; margin: 8pt 0 12pt; font-size: 8pt; page-break-inside: auto; }}
tr {{ page-break-inside: avoid; page-break-after: auto; }}
th {{ background: #091729; color: #fffdf7; text-align: left; padding: 6pt; }}
td {{ border: 0.5pt solid #c8d1db; padding: 5pt; vertical-align: top; }}
tbody tr:nth-child(even) {{ background: #f4f6f8; }}
code, pre {{ font-family: Consolas, monospace; font-size: 7.5pt; }}
code {{ color: #8d461c; background: #f6f0e8; padding: 1pt 2pt; }}
pre {{ white-space: pre-wrap; overflow-wrap: anywhere; background: #f4f6f8; padding: 8pt; border-left: 2pt solid #e8873a; }}
.diagram {{ margin: 10pt 0 14pt; border: 1pt solid #d6dde5; border-radius: 5pt; padding: 9pt; background: #f7f8fa; page-break-inside: avoid; }}
.diagram strong {{ display: block; color: #091729; margin-bottom: 6pt; }}
.diagram-line {{ margin: 4pt 0; padding: 5pt 7pt; border-radius: 3pt; background: #fffdf7; border-left: 2pt solid #e8873a; }}
</style></head><body>{render_markdown(SOURCE.read_text(encoding='utf-8'))}</body></html>"""
HTML.write_text(document, encoding="utf-8")
if not WORD.exists():
    raise SystemExit(f"Microsoft Word was not found at {WORD}")
html_path = str(HTML).replace("'", "''")
pdf_path = str(OUTPUT).replace("'", "''")
powershell = (
    "$word = New-Object -ComObject Word.Application; "
    "$word.Visible = $false; $word.DisplayAlerts = 0; "
    f"$document = $word.Documents.Open('{html_path}', $false, $true); "
    "$document.PageSetup.PaperSize = 7; $document.PageSetup.Orientation = 0; "
    "$document.PageSetup.TopMargin = $word.CentimetersToPoints(1.2); "
    "$document.PageSetup.BottomMargin = $word.CentimetersToPoints(1.3); "
    "$document.PageSetup.LeftMargin = $word.CentimetersToPoints(1.2); "
    "$document.PageSetup.RightMargin = $word.CentimetersToPoints(1.2); "
    f"$document.ExportAsFixedFormat('{pdf_path}', 17); "
    "$document.Close(0); $word.Quit()"
)
OUTPUT.unlink(missing_ok=True)
subprocess.run(
    [
        "powershell.exe",
        "-NoProfile",
        "-Command",
        powershell,
    ],
    check=True,
    timeout=60,
)
HTML.unlink(missing_ok=True)
print(f"Created {OUTPUT}")
