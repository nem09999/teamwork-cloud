from pathlib import Path
import json
base=Path(__file__).resolve().parent
src=(base/'gateway.mjs').read_text()
html=(base/'assets/index.html').read_text()
src=src.replace("if(req.method==='GET'&&path==='/'&&env.ASSETS)return env.ASSETS.fetch(req);","if(req.method==='GET'&&path==='/')return new Response(HTML,{headers:{'Content-Type':'text/html; charset=utf-8','Cache-Control':'no-store','X-Content-Type-Options':'nosniff','Referrer-Policy':'no-referrer','Content-Security-Policy':\"default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'self'; base-uri 'none'; frame-ancestors 'none'; form-action 'none'\"}});")
assert "new Response(HTML" in src
print('const HTML='+json.dumps(html,ensure_ascii=False)+';\n'+src)
