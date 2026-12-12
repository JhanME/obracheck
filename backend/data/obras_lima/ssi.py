from descarga import *
import subprocess,csv,re
url_ssi='https://ofi5.mef.gob.pe/inviertews/Dashboard/traeDevengSSI'
if __name__=='__main__':
 for cui in sorted({a['cui'] for a in csv.DictReader((base/'obras_publicas_lima.csv').open(encoding='utf8')) if a['corte_cgr'] and re.fullmatch('[1-9][0-9]{6}',a['cui'])}):
  p=cache/('ssi'+cui+'.json')
  if p.exists():continue
  time.sleep(1)
  try:
   b=subprocess.check_output(['curl.exe' if sys.platform=='win32' else 'curl','-fsS','--max-time','25','-d','id='+cui+'&tipo=DEV2',url_ssi])
   assert isinstance(json.loads(b),list)
   p.write_bytes(b)
  except Exception as e:print(cui,e,flush=True)
