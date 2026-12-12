from paginas import *
from seace import contract_url,extract
from fichas import ficha
from rapidfuzz import fuzz
from collections import Counter,defaultdict
from bs4 import BeautifulSoup
import pypdf,csv,re,uuid,unicodedata,io
T=defaultdict(list)
D='Lima|Ancón|Ate|Barranco|Breña|Carabayllo|Chaclacayo|Chorrillos|Cieneguilla|Comas|El Agustino|Independencia|Jesús María|La Molina|La Victoria|Lince|Los Olivos|Lurigancho|Lurín|Magdalena del Mar|Pueblo Libre|Miraflores|Pachacámac|Pucusana|Puente Piedra|Punta Hermosa|Punta Negra|Rímac|San Bartolo|San Borja|San Isidro|San Juan de Lurigancho|San Juan de Miraflores|San Luis|San Martín de Porres|San Miguel|Santa Anita|Santa María del Mar|Santa Rosa|Santiago de Surco|Surquillo|Villa El Salvador|Villa María del Triunfo'.split('|')
def norm(x):
 return ' '.join(re.findall('[A-Z0-9]+',unicodedata.normalize('NFKD',str(x or '').upper()).encode('ascii','ignore').decode())).replace('PUEBLO LIBRE MAGDALENA VIEJA','PUEBLO LIBRE')
ub={norm(d):str(150101+i) for i,d in enumerate(D)}
def clean(v):
 if v is None or str(v).strip() in ('','-','S/D','S/I','NULL'):return None
 return str(v).strip()
def code(x):return clean(x) if re.fullmatch('[1-9][0-9]{6}',str(x)) else None
def date(v):
 if not v:return
 if '/Date' in str(v):
  ms=int(re.search(r'-?\d+',v)[0])
  if -2208988800000<ms<4102444800000:return (datetime.datetime(1970,1,1)+datetime.timedelta(milliseconds=ms,hours=-5)).date().isoformat()
  return
 try:return datetime.datetime.strptime(v,'%d/%m/%Y').date().isoformat()
 except:return None
def stamp(p):return datetime.datetime.fromtimestamp(p.stat().st_mtime,datetime.timezone.utc).isoformat()
def js(d):return json.dumps(d,ensure_ascii=False,default=lambda v:v.isoformat() if hasattr(v,'isoformat') else str(v))
def uid(k):return str(uuid.uuid5(uuid.NAMESPACE_URL,ficha(k)))
def raw(src,p,url,data,cut=None,id=None):
 s=js(data);key=hashlib.sha256((src+p.name+str(cut)+s).encode()).hexdigest()[:24]
 T['registros_oficiales'].append(dict(id_registro=key,id_obra_interno=id,fuente=src,url=url,corte=cut,extraido_utc=stamp(p),original_json=s))
 return key
def score(x,y):
 a,b=norm(x),norm(y)
 return round(.7*fuzz.ratio(a,b)+.3*fuzz.token_sort_ratio(a,b),2) if min(len(a),len(b))>=20 else 0
def link(o,key,src,s,criteria,ok):
 T['coincidencias_fuentes'].append(dict(id_obra_interno=o['id_obra_interno'],id_registro=key,fuente=src,similitud_nombre=s,criterios=criteria,validacion='automatica' if ok else 'revisar'))
def fill(o,key,**vals):
 for k,v in vals.items():
  if v is not None and o.get(k)==None:o[k]=v;o['procedencia'][k]=key
def diff(o,k,a,b,ka,kb,fa,fb):
 if a!=None and b!=None and norm(a)!=norm(b):
  T['discrepancias_oficiales'].append(dict(id_obra_interno=o['id_obra_interno'],variable=k,valor_a=a,valor_b=b,registro_a=ka,registro_b=kb,fecha_a=fa,fecha_b=fb))
states={'Finalizado':'Culminada','En Ejecución':'En ejecución','Sin Ejecución':'No iniciada','Paralizada':'Paralizada','Suspendida':'Suspendida','En Recepción':'En recepción','En Liquidación':'En liquidación'}
O={};byc=defaultdict(list);byd=defaultdict(list);byr=defaultdict(list);errors=Counter()
def make(k,name,dist,cui,src,key):
 ds=[ub[norm(t)] for t in dist.split(',') if norm(t) in ub]
 assert ds
 o=dict(id_obra_interno=uid(k),codigo_infobras=k,nombre=clean(name),departamento='Lima',provincia='Lima',distrito='|'.join(D[int(u[-2:])-1] for u in ds),ubigeo='|'.join(ds),cui=code(cui),fuente_base=src,registro_base=key)
 o['procedencia']={a:key for a,v in o.items() if v!=None}
 O[k]=o
 if o['cui']:byc[o['cui']].append(o)
 for u in ds:byd[u].append(o)
 return o
def hist(o,key,src,cut,**v):
 T['historial_obras'].append(dict(id_obra_interno=o['id_obra_interno'],id_registro=key,fuente=src,corte=cut,**v))
for p,url,aa in pages('ib'):
 for a in aa:
  if a['nombrProvincia']!='LIMA' or a['nombrDepartamento']!='LIMA':continue
  k=str(a['codigoObra']);dist=a['nombrDistrito'] or ''
  if not all(norm(t) in ub for t in dist.split(',')):errors['distrito_no_validado']+=1;continue
  for t in ['dniSupervisor','numdocResidente','nombresResidente','rucResidente']:a.pop(t,None)
  key=raw('INFOBRAS',p,url,a,stamp(p)[:10],uid(k))
  if k in O:errors['duplicado_infobras']+=1;continue
  o=make(k,a['nombrObra'],dist,a['codUniqInv'],'INFOBRAS',key)
  st=a['estObra'];contr=a['nombrModalidad']=='Contrata'
  fill(o,key,estado_original=st,estado_normalizado=states.get(st,'Sin información'),snip=clean(a['codSnip']),tipo_obra=a['nomTipoObra'],subtipo=a['nombrNivel'],entidad_responsable=a['nombreEntidad'],modalidad=a['nombrModalidad'],ejecutor=clean(a['nombreEjecutor']),contratista=clean(a['nombreEjecutor']) if contr else None,ruc_ejecutor=clean(a['rucEjecutor']),supervisor=clean(a['nombresSupervisor']),fecha_inicio=date(a['fechaIniObra']),fecha_fin_reportada=date(a['fechaFinObra']),plazo_obra=a['plazoObra'],monto_obra=a['montoObraSoles'],actualizacion=a['estActualizacion'],url_ficha=ficha(k),consulta_utc=stamp(p))
  if contr and o.get('ruc_ejecutor'):byr[o['ruc_ejecutor']].append(o)
  hist(o,key,'INFOBRAS',stamp(p)[:10],estado_original=st,monto_obra=o.get('monto_obra'))
print('INFOBRAS',len(O),errors,flush=True)
cuts=[('mar','2026-03-31'),('dic','2025-12-31')]
cg={};seen=set()
for f,cut in cuts:
 fn=f+'2.xlsx';it=rows(fn);h=next(it)
 for r in it:
  if r[17:19]!=('LIMA','LIMA'):continue
  k=str(r[1]);key=raw('CGR obras',cache/fn,urls[fn],dict(zip(h,r)),cut)
  if k not in O:make(k,r[5],r[19],r[2],'CGR obras',key)
  o=O[k];s=score(o['nombre'],r[5]);ok=s>=88 and ub[norm(r[19])] in o['ubigeo'] and (not code(r[2]) or not o['cui'] or o['cui']==code(r[2]))
  if o['registro_base']!=key:link(o,key,'CGR obras',s,'nombre, distrito, INFOBRAS y compatibilidad CUI',ok)
  if not ok:continue
  T['registros_oficiales'][-1]['id_obra_interno']=uid(k);cg[f,k]=o
  av=r[24] if isinstance(r[24],(float,int)) and 0<=r[24]<=100 else None
  vals=dict(estado_original='Paralizada',avance_fisico=av,costo_expediente=r[9],costo_inversion=r[10],saldo_inversion=r[13],pim_inversion=r[41],motivo_paralizacion=clean(r[28]))
  vals={a:v for a,v in vals.items() if clean(v)!=None}
  hist(o,key,'CGR obras',cut,**vals)
  if k in seen:continue
  seen.add(k)
  diff(o,'estado',o.get('estado_original'),'Paralizada',o['registro_base'],key,o.get('consulta_utc'),cut)
  fill(o,key,**vals,estado_normalizado='Paralizada',sector=r[27],tipo_obra=r[14],entidad_responsable=r[6],modalidad=r[8],cui=code(r[2]),corte_cgr=cut,descripcion_inversion=r[3])
print('CGR',len(seen),flush=True)

def gettxt(t,a,b):
 if a not in t:return
 x=t.split(a,1)[1]
 if b in x:return clean(x.split(b,1)[0])
def contract(o,key,src,**vals):
 T['contratos'].append(dict(id_obra_interno=o['id_obra_interno'],id_registro=key,fuente=src,**vals))
for k in seen:
 p=cache/(k+'.html')
 if not p.exists():continue
 t=' '.join(BeautifulSoup(p.read_bytes().decode('utf8','replace'),'html.parser').stripped_strings)
 if 'CÓDIGO INFOBRAS '+k+' ' not in t:continue
 o=O[k];s=gettxt(t,'NOMBRE DE OBRA ','ENTIDAD RESPONSABLE')
 if score(s,o['nombre'])<88:continue
 v=gettxt(t,'PORCENTAJE DE AVANCE FÍSICO ','PRINCIPALES DATOS')
 n=gettxt(t,' CONTRATO CONTRATO ',' FECHA DE CONTRATO')
 if n:n='CONTRATO '+n
 else:n=gettxt(t,' CONTRATO ',' FECHA DE CONTRATO')
 c=gettxt(t,' CONTRATISTA ',' EXPEDIENTE TÉCNICO')
 dr=gettxt(t,' DIRECCIÓN ',' Línea de tiempo')
 dt=date(gettxt(t,' FECHA DE CONTRATO ',' CONTRATISTA'))
 if dr and len(dr)>450:dr=None
 key=raw('INFOBRAS ficha',p,ficha(k),dict(nombre=s,porcentaje=v,contrato=n,contratista=c,direccion=dr,fecha_contrato=dt),stamp(p)[:10],uid(k))
 fill(o,key,direccion=dr,contratista=c)
 if n and len(n)<160:contract(o,key,'INFOBRAS ficha',numero_contrato=n,contratista=c,fecha_suscripcion=dt)
 if re.fullmatch(r'\d+(?:[.,]\d+)?%',v or ''):
  q=float(v[:-1].replace(',','.'))
  if 0<=q<=100:
   hist(o,key,'INFOBRAS ficha',stamp(p)[:10],avance_fisico=q)
   if o.get('avance_fisico')!=None and q!=o['avance_fisico']:
    diff(o,'avance_fisico',o['avance_fisico'],q,o['procedencia']['avance_fisico'],key,o['corte_cgr'],stamp(p))
    o.pop('avance_fisico');o['procedencia'].pop('avance_fisico')
   elif q>0:fill(o,key,avance_fisico=q)
docs=set()
for f,cut in cuts:
 fn=f+'3.xlsx';it=rows(fn);h=next(it)
 for r in it:
  k=str(r[1])
  if (f,k) not in cg or not clean(r[16]):continue
  o=cg[f,k];key=raw('CGR control',cache/fn,urls[fn],dict(zip(h,r)),cut)
  s=score(o['nombre'],r[4])
  if s<85:link(o,key,'CGR control',s,'nombre e INFOBRAS',False);continue
  T['registros_oficiales'][-1]['id_obra_interno']=uid(k)
  if (k,r[16]) in docs:continue
  docs.add((k,r[16]))
  report=dict(id_obra_interno=uid(k),id_registro=key,numero_informe=r[16],tipo_control=r[6],tipo_accion=r[7],titulo=r[17],anio_emision=r[18],entidad_auditada=r[9],url_informe=r[19],url_resumen=r[20])
  p=cache/pdfname(str(r[20]));pp=[]
  if p.exists():
   try:pp=[page.extract_text() for page in pypdf.PdfReader(p).pages]
   except Exception:errors['pdf_ilegible']+=1
  if not pp:T['informes_contraloria'].append(report)
  active=False
  for i,t in enumerate(pp,1):
   m=re.search(r'Fecha de emisión de\s+informe:\s*(\d{2}/\d{2}/\d{4})',t,re.I)
   if m:report['fecha_informe']=date(m[1])
   a=re.search(r'Situaciones adversas\s*:',t,re.I)
   if a:active=True
   text=t[a.end():].strip() if a else t.strip()
   keypdf=raw('SPIC',p,r[20],dict(pagina=i,texto=t),None,uid(k))
   T['informes_contraloria'].append(dict(**report,id_pdf=keypdf,pagina=i,texto_pagina=t,extracto_situaciones=text if active else None))
print('Informes',len(docs),flush=True)
G=defaultdict(list)
for p,url,aa in pages('geo'):
 for item in aa:
  a=item['attributes'];u=a['IDDIST']
  if a['DEPARTAMEN']!='LIMA' or a['PROVINCIA']!='LIMA' or ub.get(norm(a['DISTRITO']))!=u or not u:
   errors['geo_fuera_o_inconsistente']+=1;continue
  key=raw('GeoInvierte',p,url,item,stamp(p)[:10])
  if code(a['COD_UNICO']):G[u,a['COD_UNICO']].append((a,item.get('geometry') or {},key,stamp(p)))
for o in O.values():
 if not o['cui'] or '|' in o['ubigeo']:continue
 u=o['ubigeo'];options=G[u,o['cui']]
 for a,xy,key,ts in options:
  s=score(o['nombre'],a['NOMBRE_PRO'])
  ok=s>=93 and len(options)==1
  link(o,key,'GeoInvierte',s,'nombre, distrito, CUI, punto único' if len(options)==1 else 'varios puntos para el distrito y CUI',ok)
  if not ok:continue
  x,y=xy.get('x'),xy.get('y')
  if not (x and y and -77.4<x<-76.45 and -12.6<y<-11.4):x=y=None
  cost,dev=a['MONTO'],a['DEVENGUE']
  pct=round(100*dev/cost,4) if cost and dev!=None and 0<=dev<=cost else None
  diff(o,'costo_inversion',o.get('costo_inversion'),cost,o['procedencia'].get('costo_inversion'),key,o.get('corte_cgr'),ts)
  fill(o,key,latitud_inversion=y,longitud_inversion=x,estado_inversion=a['DDV_ESTADO'],funcion=a['NOM_FUNCIO'],costo_inversion_geo=cost,devengado_acumulado_inversion=dev,pim_anual_geo=a['PIM_ANUAL'],devengado_anual_inversion=a['DEV_ANUAL'],avance_financiero_inversion=pct)
  hist(o,key,'GeoInvierte',ts[:10],costo_inversion=cost,devengado_acumulado_inversion=dev,avance_financiero_inversion=pct)
print('Geo listo',flush=True)
def stripped(v):
 return re.sub(r'^.*?EJECUCION (?:DE )?(?:LA )?OBRA (?:DENOMINADA )?','',norm(v))
for y in range(2026,2017,-1):
 p=cache/(str(y)+'.xlsx')
 if not p.exists():continue
 for line in extract(y).open(encoding='utf8'):
  a=json.loads(line);name=a['descripcion_proceso'];txt=norm(name)
  if re.search(r'\b(SUPERVISION|CONSULTORIA|ADQUISICION|ELABORACION DEL EXPEDIENTE|SUMINISTRO)\b',txt):continue
  ruc=clean(a.get('ruc_destinatario_pago'));pool={o['codigo_infobras']:o for o in byr.get(ruc,[])}
  for cui in re.findall(r'\b[23]\d{6}\b',txt):
   for o in byc.get(cui,[]):pool[o['codigo_infobras']]=o
  candidates=[]
  for o in pool.values():
   if '|' in o['distrito'] or norm(o['distrito']) not in txt:continue
   s=score(stripped(name),stripped(o['nombre']))
   if s>=70:candidates.append((s,o))
  for s,o in candidates:
   same=bool(ruc and ruc==o.get('ruc_ejecutor'))
   ok=len(candidates)==1 and (s>=90 or (same and s>=81)) and a.get('moneda')=='Soles'
   key=raw('SEACE',p,contract_url(y),a,str(y),o['id_obra_interno'] if ok else None)
   link(o,key,'SEACE',s,'nombre, distrito, '+('RUC pago=ejecutor' if same else 'CUI en descripción'),ok)
   if ok:
    contract(o,key,'SEACE',numero_contrato=a.get('num_contrato'),codigo_contrato=a.get('codigo_contrato'),item=a.get('num_item'),ruc_pago=ruc,contratista=o.get('contratista') if same else None,monto_contratado_total=a.get('monto_contratado_total'),monto_adicional=a.get('monto_adicional'),fecha_suscripcion=a.get('fecha_suscripcion_contrato'),fecha_fin_actualizada=a.get('fecha_vigencia_fin_actualizada'),url_contrato=a.get('urlcontrato'))
print('SEACE listo',flush=True)

main='obras_publicas_lima'
for o in O.values():
 o['procedencia']=js(o['procedencia'])
 T[main].append(o)
for name in ['latitud','longitud','presupuesto_inicial','presupuesto_actualizado','pia','avance_financiero','avance_fisico_programado','fecha_medicion','fecha_culminacion_real','fecha_suspension','fecha_reactivacion','trabajos_ejecutados','actividades_pendientes','monto_contractual_inicial','monto_contractual_actualizado']:
 T[main][0].setdefault(name,None)
for name in ['riesgos','irregularidades_documentadas','presuntas_irregularidades','medidas_correctivas','periodo_evaluado','recomendaciones','observaciones']:
 T['informes_contraloria'][0].setdefault(name,None)
for k,v in states.items():
 T['catalogo_estados'].append(dict(fuente='INFOBRAS',estado_original=k,estado_normalizado=v,nivel='obra',observado=any(o.get('estado_original')==k for o in O.values())))
T['catalogo_estados'].append(dict(fuente='CGR obras',estado_original='Paralizada',estado_normalizado='Paralizada',nivel='obra según inclusión en anexo 2',observado=True))
for st in sorted({a['DDV_ESTADO'] for opts in G.values() for a,_,_,_ in opts if a['DDV_ESTADO']}):
 T['catalogo_estados'].append(dict(fuente='GeoInvierte',estado_original=st,estado_normalizado=None,nivel='inversión',observado=True))
def source(name,url,method,status,p=None):
 T['fuentes'].append(dict(fuente=name,url=url,metodo=method,estado_acceso=status,fecha_consulta=stamp(p)[:10] if p else '2026-12-12'))
source('INFOBRAS','https://apps.contraloria.gob.pe/infobras/','HTML','Redirección al mapa público')
source('INFOBRAS',ib,'POST paginado de 300','Accesible',cache/'ib0.json')
source('GeoInvierte',geo,'ArcGIS GET 1000','Accesible',cache/'geo0.json')
source('Contraloría','https://www.gob.pe/contraloria','GET','Accesible')
for fn,u in urls.items():
 if fn.endswith('xlsx'):source('CGR',u,'GET XLSX','Accesible',cache/fn)
source('SPIC','https://apps8.contraloria.gob.pe/SPIC/srvDownload/ViewPDF','GET por URL de resumen del anexo 3','Parcial, ver id_pdf')
source('SSI','https://ofi5.mef.gob.pe/ssi/Ssi/Indexm','GET','Error de validación del certificado TLS en urllib')
source('OECE','https://www.datosabiertos.gob.pe/dataset/contratos-de-las-entidades-organismo-especializado-para-las-contrataciones-p%C3%BAblicas','GET','HTTP 418')
for y in range(2018,2027):
 p=cache/(str(y)+'.xlsx')
 if p.exists():source('SEACE',contract_url(y),'GET XLSX','Accesible',p)
for i,d in enumerate(D):
 u=str(150101+i);a=[o for o in O.values() if u in o['ubigeo']]
 T['distritos'].append(dict(distrito=d,ubigeo=u,obras=len(a),solo_este_distrito=sum(o['ubigeo']==u for o in a)))
def count(k):return sum(o.get(k)!=None for o in O.values())
q=dict(obras=len(O),multidistritales=sum('|' in o['ubigeo'] for o in O.values()),por_distrito={r['distrito']:r['obras'] for r in T['distritos']},cobertura={k:count(k) for k in 'latitud latitud_inversion monto_obra costo_expediente pim_anual_geo pim_inversion avance_fisico avance_financiero avance_financiero_inversion'.split()},con_pim_inversion=sum(o.get('pim_anual_geo')!=None or o.get('pim_inversion')!=None for o in O.values()),informes_unicos=len({x['numero_informe'] for x in T['informes_contraloria']}),resumenes_leidos=len({x['numero_informe'] for x in T['informes_contraloria'] if x.get('id_pdf')}),validaciones_por_fuente=Counter(x['fuente'] for x in T['coincidencias_fuentes'] if x['validacion']=='automatica'),obras_vinculadas=len({x['id_obra_interno'] for x in T['coincidencias_fuentes'] if x['validacion']=='automatica'}),estados=Counter(o.get('estado_normalizado') for o in O.values()),incidencias=errors,filas={},faltantes_pct={})
print(js({k:v for k,v in q.items() if k!='por_distrito'}))
def save(tab,rs):
 fields=list(dict.fromkeys(k for r in rs for k in r))
 with (base/(tab+'.csv')).open('w',encoding='utf8',newline='') as f:
  w=csv.DictWriter(f,fields);w.writeheader();w.writerows(rs)
 q['filas'][tab]=len(rs)
 q['faltantes_pct'][tab]={k:round(100*sum(r.get(k) in (None,'') for r in rs)/len(rs),3) for k in fields}
 return fields
defs={'id_obra_interno':'UUIDv5 estable de la ficha INFOBRAS','registro_base':'Clave del registro que identifica la obra','procedencia':'Mapa JSON de campo a id_registro, incluye derivados','ubigeo':'Código distrital INEI, separador | si hay varios','cui':'Código único de inversión de siete dígitos','original_json':'Contenido de origen por fila o página, sin documentos personales de supervisores y residentes del listado','avance_financiero_inversion':'100 por devengado acumulado dividido entre costo de inversión GeoInvierte, solo si está entre 0 y 100','monto_obra':'Monto de obra informado en el listado, sin atribución contractual','avance_fisico':'Porcentaje reportado, sin inferir por gasto','fecha_fin_reportada':'Fin del listado, sin asumir cierre real','pim_anual_geo':'Presupuesto institucional modificado de la inversión en GeoInvierte, ejercicio no declarado','pim_inversion':'PIM del ejercicio de la columna del anexo CGR','costo_expediente':'Costo de obra según expediente técnico en anexo 2','extracto_situaciones':'Texto a partir del encabezado de situaciones adversas, puede contener otros apartados','pagina':'Página de la ficha resumen SPIC, numerada desde 1','similitud_nombre':'70 % ratio y 30 % token_sort_ratio de RapidFuzz','corte':'Cierre del periodo publicado o fecha de captura según fuente','latitud_inversion':'Latitud del punto de inversión, no certifica ubicación física de obra','longitud_inversion':'Longitud del punto de inversión, no certifica ubicación física de obra','estado_original':'Etiqueta de origen o pertenencia al anexo de paralizadas','plazo_obra':'Plazo del listado sin confirmar unidad contractual','id_pdf':'Clave de la página en registros oficiales','id_registro':'Clave de procedencia en registros oficiales','actualizacion':'Calificación de vigencia de INFOBRAS, independiente del estado físico'}
dictionary=[]
for tab,rs in T.items():
 fields=save(tab,rs)
 for k in fields:
  unit='PEN' if re.match('monto|costo|pim|pia$|presupuesto|saldo|devengado',k) else '%' if k.startswith('avance') else 'grados WGS84' if k.startswith(('latitud','longitud')) else None
  typ='decimal' if unit else 'ISO 8601' if k.startswith('fecha') or k.endswith('utc') else 'JSON' if k in ('procedencia','original_json') else 'texto'
  src=sorted({str(r.get('fuente') or 'Ver procedencia o registro asociado') for r in rs if r.get(k)!=None})
  dictionary.append(dict(archivo=tab,variable=k,definicion=defs.get(k,k.replace('_',' ').capitalize()+' en '+tab.replace('_',' ')),tipo=typ,unidad=unit,fuente=' | '.join(src) or 'Sin dato'))
save('diccionario_datos',dictionary)
assert len({o['id_obra_interno'] for o in O.values()})==len(O)
assert len(T['distritos'])==43
(base/'reporte_calidad.json').write_text(json.dumps(q,ensure_ascii=False,indent=2),encoding='utf8')
