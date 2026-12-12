from descarga import *
from urllib.parse import urlencode
ib='https://infobras.contraloria.gob.pe/InfobrasWeb/Mapa/busqueda/obras'
geo='https://ws.mineco.gob.pe/server/rest/services/cartografia_pip_georef_edicion_lectura/MapServer/0/query'
def endpoint(k,i):
 if k=='ib':return ib+'?'+urlencode(dict(page=i,rowsPerPage=300,Parameters=json.dumps(dict(codDepartamento='15'))))
 return geo+'?'+urlencode(dict(where="IDPROV='1501'",outFields='OBJECTID_1,COD_UNICO,CODIGO_PRO,NOMBRE_PRO,NOM_FUNCIO,ESTADO_SIT,DDV_ESTADO,MONTO,DEVENGUE,PIM_ANUAL,DEV_ANUAL,DEPARTAMEN,PROVINCIA,DISTRITO,IDDIST,des_tipologia,LINK_SSI',orderByFields='OBJECTID_1',returnGeometry='true',outSR=4326,resultOffset=i*1000,resultRecordCount=1000,f='json'))
def pages(k):
 for i in range(500):
  url=endpoint(k,i)
  req=urllib.request.Request(url,b'',{'Content-Type':'application/json'}) if k=='ib' else url
  for attempt in range(3):
   try:
    p=fetch(req,k+str(i)+'.json');d=json.loads(p.read_bytes());break
   except Exception:
    if attempt==2:raise
    time.sleep(5)
  a=d['Result'] if k=='ib' else d['features']
  yield p,url,a
  if k=='ib':
   assert len(a)>0
   if (i+1)*300>=int(d['Parameters']['records']):break
   assert len(a)==300
  elif not d.get('exceededTransferLimit'):break
if __name__=='__main__':
 for p,url,a in pages(sys.argv[1]):
  print(p.name,len(a),flush=True)
  if '--piloto' in sys.argv:break

