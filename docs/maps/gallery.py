import json, pathlib, glob, os, html as H
R = pathlib.Path('/home/naik/Dev/AdvanceProtocol/docs/maps')
out = pathlib.Path('/home/naik/Dev/AdvanceProtocol/docs/maps/gallery.html')
def md(p): return pathlib.Path(p).read_text() if pathlib.Path(p).exists() else ''
sections = []
imgs = sorted(glob.glob(str(R / '**/*.jpg'), recursive=True) + glob.glob(str(R / '**/*.png'), recursive=True))
if imgs:
    sections.append('<h2>Зображення</h2><div class="g">' + ''.join(
        f'<figure><a href="file://{i}"><img src="file://{i}"></a><figcaption>{H.escape(os.path.relpath(i, R))}</figcaption></figure>' for i in imgs) + '</div>')
for d in sorted(R.glob('*/design.md')):
    sections.append(f'<h2>Дизайн: {d.parent.name}</h2><div class="md" data-md="{H.escape(json.dumps(md(d)))}"></div>')
sections.append(f'<h2>Вердикт судді (Claude)</h2><div class="md" data-md="{H.escape(json.dumps(md(R/"concepts/judge_verdict.md")))}"></div>')
cards = json.loads(md(R/'concepts/panel_concepts.json') or '[]')
c_html = ''.join(f'''<details><summary><b>{H.escape(c["name_uk"])} / {H.escape(c["name_en"])}</b> — {c["slot"]}, джерело: {c["source"]}</summary>
<p><b>Розмір:</b> {H.escape(c["size"])}</p><p><b>Ґрунт:</b> {H.escape(c["ground"])}</p><p>{H.escape(c["pitch"])}</p>
<p><b>Макет:</b> {H.escape(c["layout"])}</p><ul>{"".join(f"<li><b>Місце {s['seat']}:</b> {H.escape(s['advantage'])} <i>[{H.escape(s['rule_used'])}]</i> — слабкість: {H.escape(s['weakness'])}</li>" for s in c["seats"])}</ul>
<p><b>Ключові бої:</b> {H.escape(c["key_fights"])}</p><p><b>3 гравці:</b> {H.escape(c["three_player_dynamics"])}</p><p><b>Атмосфера:</b> {H.escape(c["atmosphere"])}</p><p><b>Ризики:</b> {H.escape(c["risks"])}</p></details>''' for c in cards)
sections.append('<h2>Усі пітчі панелі (Claude ×3 кути + Codex)</h2>' + c_html)
sections.append('<p class="note">Пітчі agy neon прийшли після судді. Як їх використано: «Шхерна дамба» — не обрано (місце 0 має виходи лише мостами, тож його можна замкнути підривом; море вже є в «Лимані»), острів на дамбах запропоновано «Лиману»; «Крижана улоговина» перетинається з «Ополонкою» — звідти дамба й торф\'яне болото; «Залізний перевал» — ідеї для «Трьох перевалів»; «Плавні дельти» — ідеї для «Лиману».</p>')
sections.append(f'<h2>Пітч agy neon</h2><div class="md" data-md="{H.escape(json.dumps(md(R/"concepts/agy/pitch.md")))}"></div>')
out.write_text(f'''<!DOCTYPE html><html lang="uk"><head><meta charset="utf-8"><title>Нові карти — концепти</title>
<script src="https://cdn.jsdelivr.net/npm/marked/marked.min.js"></script><style>
body{{font:16px/1.55 system-ui,sans-serif;max-width:1200px;margin:2rem auto;padding:0 1rem;background:#1b1d1a;color:#ddd}}
h1,h2{{color:#e8c46a}} h2{{border-top:1px solid #444;padding-top:1rem;margin-top:2.5rem}} h3{{color:#a9c48a}}
table{{border-collapse:collapse}} td,th{{border:1px solid #444;padding:4px 8px}} code{{background:#2a2c28;padding:1px 4px}}
details{{background:#232521;margin:.5rem 0;padding:.5rem 1rem;border-radius:6px}} summary{{cursor:pointer}}
.g{{display:grid;grid-template-columns:repeat(auto-fill,minmax(520px,1fr));gap:1rem}} img{{width:100%;border-radius:4px}} figure{{margin:0}} figcaption{{font-size:13px;color:#999}}
p.note{{background:#2a2c28;padding:.8rem 1rem;border-left:4px solid #e8c46a}} pre{{background:#111;padding:.5rem;overflow:auto;line-height:1.05}}</style></head><body><h1>Нові карти: 2 × 3 гравці + 1 × 2 гравці</h1>
{"".join(sections)}<script>for(const e of document.querySelectorAll('.md'))e.innerHTML=marked.parse(JSON.parse(e.dataset.md));</script></body></html>''')
print(out)
