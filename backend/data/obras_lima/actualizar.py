"""Ejecuta versiones aisladas. Nunca sustituye una entrega anterior."""
import argparse, pathlib, datetime, shutil, subprocess, sys
from pathlib import Path
from zoneinfo import ZoneInfo
p=argparse.ArgumentParser()
p.add_argument('--consultar',action='store_true',help='Actualizar listados y archivos dinámicos. Sin esta opción solo se procesa la instantánea local.')
a=p.parse_args()
base=Path(__file__).resolve().parent
dest=base/'versiones'/datetime.datetime.now(ZoneInfo('America/Lima')).strftime('%Y%m%d_%H%M%S_%f')
dest.mkdir(parents=True,exist_ok=False)
for f in list(base.glob('*.py'))+[base/'urls.json',base/'requirements.txt',base/'README.md']:shutil.copy2(f,dest/f.name)
def run(s,*args):subprocess.run([sys.executable,str(dest/(s+'.py')),*args],cwd=dest,check=True)
raw=dest/'originales';raw.mkdir()
if a.consultar:
 for f in (base/'originales').glob('*'):
  if f.suffix=='.pdf' or f.name in ('mar2.xlsx','mar3.xlsx','dic2.xlsx','dic3.xlsx'):shutil.copy2(f,raw/f.name)
 for s in ('descarga','fichas','seace'):run(s)
 run('paginas','ib');run('paginas','geo')
 run('etl');run('ssi')
else:
 for f in list(base.glob('*.csv'))+[base/'reporte_calidad.json']:
  if f.stem not in ('trazabilidad_datos_oficiales','ultimos_datos_fechados'):shutil.copy2(f,dest/f.name)
 for f in (base/'originales').glob('*'):
  if f.suffix=='.html' or f.name.startswith('ssi'):shutil.copy2(f,raw/f.name)
 if not list(raw.glob('*.html')):raise RuntimeError('Faltan sumarios locales. Conserve la carpeta originales con las fichas.')
run('temporal');run('calidad')
print('Versión verificada:',dest)
