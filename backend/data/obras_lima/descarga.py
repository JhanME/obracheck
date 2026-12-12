import openpyxl, json, pathlib, urllib.request, time, datetime, hashlib, sys
from pathlib import Path
base=Path(__file__).resolve().parent
cache=base/'originales'
cache.mkdir(exist_ok=True)
urls=json.loads((base/'urls.json').read_text())
def fetch(url,name):
 p=cache/name
 if not p.exists():
  time.sleep(.65)
  with urllib.request.urlopen(url,timeout=45) as r:b=r.read()
  if name.endswith('.pdf') and not b.startswith(b'%PDF'):raise ValueError('No PDF')
  if name.endswith('.json') and 'error' in json.loads(b):raise ValueError(str(b[:250]))
  p.write_bytes(b)
 return p
def rows(k):
 return openpyxl.load_workbook(fetch(urls[k],k),read_only=True,data_only=True).active.values
def pdfname(url):return hashlib.sha256(url.encode()).hexdigest()[:22]+'.pdf'
if __name__=='__main__':
 seen=set()
 for cut in ['mar','dic']:
  ids={str(r[1]) for r in rows(cut+'2.xlsx') if r[17:19]==('LIMA','LIMA')}
  for r in rows(cut+'3.xlsx'):
   if str(r[1]) in ids and str(r[20]).startswith('http') and r[20] not in seen:
    seen.add(r[20])
    try:fetch(r[20].replace('http:','https:'),pdfname(r[20]))
    except Exception as e:print(r[16],e,flush=True)
