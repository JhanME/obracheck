from descarga import *
def ficha(id):return 'https://infobras.contraloria.gob.pe/InfobrasWeb/Mapa/Sumario?ObraId='+id
if __name__=='__main__':
 ids={str(r[1]) for cut in ['mar','dic'] for r in rows(cut+'2.xlsx') if r[17:19]==('LIMA','LIMA')}
 for id in sorted(ids):
  try:fetch(ficha(id),id+'.html')
  except Exception as e:print(id,e,flush=True)
