from descarga import *
def contract_url(y):return f'https://conosce.osce.gob.pe/buscador/assets/67ae6c4a/reportes/contratos/{y}/CONTRATOS{y}_0.xlsx'
if __name__=='__main__':
 for y in range(2026,2017,-1):
  try:
   p=fetch(contract_url(y),str(y)+'.xlsx');print(y,p.stat().st_size,flush=True)
   if p.read_bytes()[:2]!=b'PK':break
  except Exception as e:print(e,flush=True)
import re
def extract(y):
 p=fetch(contract_url(y),str(y)+'.xlsx')
 out=p.with_suffix('.jsonl')
 if out.exists() and out.stat().st_mtime>=p.stat().st_mtime:return out
 it=openpyxl.load_workbook(p,read_only=True,data_only=True).active.values
 h=[s.lower() for s in next(it)]
 assert h[2]=='descripcion_proceso' and h[14]=='ruc_contratista'
 with out.with_suffix('.tmp').open('w',encoding='utf8') as f:
  for r in it:
   if re.search(r'\bLIMA\b|\b[2-3]\d{6}\b',str(r[2]),re.I):
    f.write(json.dumps(dict(zip(h,r)),ensure_ascii=False,default=str)+'\n')
 out.with_suffix('.tmp').replace(out)
 return out
if __name__=='__main__':
 for y in range(2026,2017,-1):print(extract(y),flush=True)
