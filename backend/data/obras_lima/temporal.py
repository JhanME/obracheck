"""Enriquecimiento temporal sin red. Ejecutar después del ETL."""
from descarga import *
from ssi import url_ssi
import csv,re,collections,os,shutil
from bs4 import BeautifulSoup
from zoneinfo import ZoneInfo
L=ZoneInfo('America/Lima')
now=datetime.datetime.now(L).isoformat(timespec='seconds')
def local(x):return datetime.datetime.fromisoformat(x).astimezone(L).isoformat()
def read(name):
 with (base/(name+'.csv')).open(encoding='utf8',newline='') as f:return list(csv.DictReader(f))
def write(name,rows):
 p=base/(name+'.csv')
 h=list(dict.fromkeys(k for a in rows for k in a))
 with p.with_suffix('.tmp').open('w',encoding='utf8',newline='') as f:
  w=csv.DictWriter(f,h);w.writeheader();w.writerows(rows)
 p.with_suffix('.tmp').replace(p)
def val(x):return '' if x==None or str(x).strip() in ('-','None','S/D','S/I','NULL') else str(x).strip()
def iso(x):
 s=val(x)
 if re.fullmatch(r'(19|20)\d\d(-\d\d)?',s):return s
 try:return datetime.date.fromisoformat(s[:10]).isoformat()
 except ValueError:return ''
def period(x,y):
 for a,b in [(x,y),(y,x)]:
  if re.fullmatch(r'(19|20)\d\d',str(a)) and str(b).isdigit() and 1<=int(b)<=12:return f'{a}-{int(b):02}'
 return ''
def pr(s):return {4:'año',7:'mes',10:'día'}.get(len(s),'segundo' if s else '')
def bestdate(r):
 if r['fecha_acontecimiento']:return r['fecha_acontecimiento']
 if r['variable'] in ['avance_fisico','avance_fisico_programado','extracto_situaciones','texto_pagina','numero_informe']:return ''
 return r['fecha_corte'] or r['fecha_actualizacion']
pub={'2025-12':'2026-02-06','2026-03':'2026-05-18'}
pages={"2026-03":"https://www.gob.pe/institucion/contraloria/informes-publicaciones/8147812-informe-de-obras-paralizadas-en-el-territorio-nacional-a-marzo-2026","2025-12":"https://www.gob.pe/institucion/contraloria/informes-publicaciones/7715417-informe-de-obras-paralizadas-en-el-territorio-nacional-a-diciembre-2025"}
main='obras_publicas_lima'
trace='trazabilidad_datos_oficiales'
columns='id_registro id_obra_interno variable valor_original valor_normalizado unidad_medida fuente url_fuente fecha_publicacion fecha_actualizacion fecha_corte fecha_acontecimiento fecha_extraccion fecha_verificacion precision_fecha observaciones'.split()
O={a['id_obra_interno']:a for a in read(main)}
R={};H=read('historial_obras');I=read('informes_contraloria');C=read('contratos');F=read('fuentes')
for a in read('registros_oficiales'):
 k=a['id_registro']
 if k in R and not a['id_obra_interno']:continue
 R[k]=a
links=collections.defaultdict(set)
for a in read('coincidencias_fuentes'):
 if a['validacion']=='automatica':links[a['id_registro']].add(a['id_obra_interno'])
for a in H+I+C:
 links[a['id_registro']].add(a['id_obra_interno'])
 if a.get('id_pdf'):links[a['id_pdf']].add(a['id_obra_interno'])
for k,r in R.items():
 if r['id_obra_interno']:links[k].add(r['id_obra_interno'])
def register(a):
 k=a['id_registro'];src=a['fuente'];data=json.loads(a['original_json'])
 cut=a.get('corte','')[:7] if src.startswith('CGR') else ''
 publication=pub.get(cut,'') if src=='CGR obras' else iso(data.get('fecha_publicacion_contrato')) if src=='SEACE' else ''
 a.update(corte=cut,fecha_publicacion=publication,fecha_actualizacion='',fecha_corte=cut,fecha_extraccion=local(a['extraido_utc']),fecha_verificacion=now)
 if len(links[k])==1:a['id_obra_interno']=next(iter(links[k]))
for k,a in R.items():register(a)
for a in F:
 if a['fuente']=='SSI':a.update(estado_acceso='HTML accesible con curl. Serie anual parcial por CUI')
for cut,url in pages.items():
 if not any(a['url']==url for a in F):F.append(dict(fuente='CGR publicación',url=url,metodo='HTML gob.pe',estado_acceso='Accesible',fecha_consulta='2026-12-12',fecha_publicacion=pub[cut],fecha_corte=cut))
if not any(a['url']==url_ssi for a in F):F.append(dict(fuente='SSI',url=url_ssi,metodo='POST id=CUI y tipo=DEV2',estado_acceso='Parcial',fecha_consulta=now[:10]))
ssi=collections.defaultdict(list)
for id,o in O.items():
 p=cache/('ssi'+o['cui']+'.json')
 if not o['corte_cgr'] or not p.exists():continue
 for d in json.loads(p.read_bytes()):
  if str(d['CODIGO_UNICO'])!=o['cui'] or not iso(d['NUM_ANIO']):continue
  t=json.dumps(d,ensure_ascii=False);k=hashlib.sha256(('SSI'+t).encode()).hexdigest()[:24]
  links[k].add(id)
  R[k]=dict(id_registro=k,id_obra_interno=id if len(links[k])==1 else '',fuente='SSI',url=url_ssi,corte='',extraido_utc=datetime.datetime.fromtimestamp(p.stat().st_mtime,datetime.timezone.utc).isoformat(),original_json=t)
  register(R[k]);ssi[id].append((d['NUM_ANIO'],k,d))
  if not any(h['id_registro']==k and h['id_obra_interno']==id for h in H):H.append(dict(id_obra_interno=id,id_registro=k,fuente='SSI',ejercicio=d['NUM_ANIO'],pia_inversion=d['MTO_PIA'],pim_inversion=d['MTO_PIM'],devengado_anual_inversion=d['MTO_DEVEN']))
for id,entries in ssi.items():
 o=O[id];yr,k,d=max(entries,key=lambda a:a[0]);prov=json.loads(o['procedencia'])
 if sum(x[0]==yr for x in entries)==1:
  for col,v in dict(ejercicio_ssi=yr,pia_inversion_ssi=d['MTO_PIA'],pim_inversion_ssi=d['MTO_PIM'],devengado_anual_ssi=d['MTO_DEVEN']).items():o[col]=v;prov[col]=k
  o['procedencia']=json.dumps(prov,ensure_ascii=False)
def month_ficha(id):
 if not id:return ''
 p=cache/(O[id]['codigo_infobras']+'.html')
 if not p.exists():return ''
 s=' '.join(BeautifulSoup(p.read_text('utf8',errors='replace'),'html.parser').stripped_strings)
 m=re.search(r'FECHA DEL ÚLTIMO AVANCE\s+([A-Z]{3})\s+(\d{4})',s)
 months='ENE FEB MAR ABR MAY JUN JUL AGO SET OCT NOV DIC'.split()
 if m and m[1].replace('SEP','SET') in months:return period(m[2],months.index(m[1].replace('SEP','SET'))+1)
 return ''
measure={};notes={};annex={}
for k,r in R.items():
 if r['fuente']=='CGR obras':
  v=list(json.loads(r['original_json']).values());annex[k]=v;measure[k]=period(v[22],v[23])
  if measure[k]:notes[k]='Último avance reportado. Mes y año originales: '+str(v[22])+' / '+str(v[23])+('. Orden invertido en el archivo.' if len(str(v[22]))==4 else '.')
 elif r['fuente']=='INFOBRAS ficha':measure[k]=month_ficha(r['id_obra_interno']);notes[k]='Mes del último avance indicado en el sumario. El cero visible puede ser un valor predeterminado.'
D=read('discrepancias_oficiales')
# Mantener la serie de Contraloría separada del porcentaje mostrado en el sumario.
for k,r in R.items():
 if r['fuente']!='INFOBRAS ficha':continue
 id=r['id_obra_interno'];a=json.loads(r['original_json'])
 match=re.match(r'^(\d+(?:[.,]\d+)?)\s*%',val(a.get('porcentaje')))
 if not match or not id:continue
 x=float(match[1].replace(',','.'))
 if not 0<=x<=100:continue
 if not any(h['id_registro']==k for h in H):H.append(dict(id_obra_interno=id,id_registro=k,fuente=r['fuente'],avance_fisico=x))
 o=O[id];p=json.loads(o['procedencia'])
 cgkeys=[z for z in annex if id in links[z]]
 if not cgkeys:continue
 z=max(cgkeys,key=lambda z:R[z]['fecha_corte']);v=annex[z][24]
 if not isinstance(v,(int,float)) or not 0<=v<=100:continue
 o['avance_fisico_cgr']=round(v,6);o['periodo_avance_cgr']=measure.get(z,'');p['avance_fisico_cgr']=z
 if o['periodo_avance_cgr']:p['periodo_avance_cgr']=z
 if x!=v:
  if not any(b['variable']=='avance_fisico' and b['registro_b']==k for b in D):
   D.append(dict(id_obra_interno=id,variable='avance_fisico',valor_a=v,valor_b=x,registro_a=z,registro_b=k))
  o['avance_fisico']='';o['fecha_medicion']='';p.pop('avance_fisico',None);p.pop('fecha_medicion',None)
 o['procedencia']=json.dumps(p,ensure_ascii=False)

for a in H+C+I:
 k=a.get('id_pdf') or a['id_registro'];r=R[k]
 if 'corte' in a:a['corte']=r['fecha_corte']
 for f in columns[8:14]:a[f]=r.get(f,'')
 a['url_fuente']=r['url']
 if a.get('avance_fisico') not in (None,''):a['fecha_acontecimiento']=measure.get(k,'')
 if a.get('ejercicio'):a['fecha_acontecimiento']=iso(a['ejercicio'])
 if a.get('numero_informe'):a['fecha_acontecimiento']=iso(a.get('fecha_informe')) or iso(a.get('anio_emision'))
 if a.get('numero_contrato'):a['fecha_acontecimiento']=iso(a.get('fecha_suscripcion'))
 a['precision_fecha']=pr(a['fecha_acontecimiento'] or a['fecha_corte'])
for o in O.values():
 o['corte_cgr']=o['corte_cgr'][:7]
 prov=json.loads(o['procedencia'])
 if o.get('avance_fisico') and measure.get(prov.get('avance_fisico')):
  o['fecha_medicion']=measure[prov['avance_fisico']];prov['fecha_medicion']=prov['avance_fisico']
 o['procedencia']=json.dumps(prov,ensure_ascii=False)
for a in D:
 for side in ['a','b']:
  k=a['registro_'+side];r=R[k]
  a['fecha_'+side]=measure.get(k,'') if a['variable']=='avance_fisico' else r['fecha_corte']
  a['fuente_'+side]=r['fuente'];a['url_'+side]=r['url'];a['extraccion_'+side]=r['fecha_extraccion']
 x,y=a['fecha_a'],a['fecha_b']
 a['clasificacion']='periodo_desconocido' if not x or not y else 'periodos_distintos' if x!=y else 'mismo_periodo_revisar'
 a['contradiccion_confirmada']='no'
print('Fechas normalizadas',len(ssi),flush=True)
mapping=dict(codigo_infobras='codigoObra',nombre='nombrObra',distrito='nombrDistrito',ubigeo='nombrDistrito',cui='codUniqInv',estado_original='estObra',estado_normalizado='estObra',snip='codSnip',tipo_obra='nomTipoObra',subtipo='nombrNivel',entidad_responsable='nombreEntidad',modalidad='nombrModalidad',ejecutor='nombreEjecutor',contratista='nombreEjecutor',ruc_ejecutor='rucEjecutor',supervisor='nombresSupervisor',fecha_inicio='fechaIniObra',fecha_fin_reportada='fechaFinObra',plazo_obra='plazoObra',monto_obra='montoObraSoles',actualizacion='estActualizacion',departamento='nombrDepartamento',provincia='nombrProvincia')
geo=dict(estado_inversion='DDV_ESTADO',funcion='NOM_FUNCIO',costo_inversion_geo='MONTO',devengado_acumulado_inversion='DEVENGUE',pim_anual_geo='PIM_ANUAL',devengado_anual_inversion='DEV_ANUAL',nombre_inversion='NOMBRE_PRO',cui_inversion='COD_UNICO',ubigeo_inversion='IDDIST',situacion_inversion='ESTADO_SIT')
ann=dict(codigo_infobras=1,cui=2,descripcion_inversion=3,snip=4,nombre=5,entidad_responsable=6,modalidad=8,costo_expediente=9,costo_inversion=10,saldo_inversion=13,tipo_obra=14,departamento=17,provincia=18,distrito=19,ubigeo=19,anio_inicio=20,plazo_obra=21,avance_fisico=24,sector=27,motivo_paralizacion=28,pim_inversion=41)
ct=dict(numero_contrato='num_contrato',codigo_contrato='codigo_contrato',ruc_pago='ruc_destinatario_pago',monto_contratado_total='monto_contratado_total',monto_adicional='monto_adicional',monto_reduccion='monto_reduccion',monto_prorroga='monto_prorroga',monto_complementario='monto_complementario',fecha_suscripcion='fecha_suscripcion_contrato',fecha_fin_actualizada='fecha_vigencia_fin_actualizada',fecha_inicio_vigencia='fecha_vigencia_inicial',fecha_fin_inicial='fecha_vigencia_final',item='num_item',url_contrato='urlcontrato')
pdf={a['id_pdf']:a for a in I if a['id_pdf']}
reports={a['numero_informe']:iso(a['fecha_informe']) for a in I if a['fecha_informe']}
units={a['variable']:a['unidad'] for a in read('diccionario_datos')}
def unit(v):
 if v.startswith(('monto_','pia_','pim_','devengado_','costo_','saldo_')):return 'PEN'
 if v.startswith('avance_'):return '%'
 return units.get(v,'')
tmp=base/(trace+'.tmp')
out=tmp.open('w',encoding='utf8',newline='')
w=csv.writer(out);w.writerow(columns)
latest={};count=collections.Counter();nulls=collections.Counter();dates=collections.Counter();n=0
def emit(v,raw,normal=None,event='',note='',scope='',cut=None):
 global n
 orig=val(raw);nv=val(normal) if normal!=None else orig
 if not orig or not nv:return
 co=r['fecha_corte'] if cut==None else cut
 pb=r['fecha_publicacion'];up=r['fecha_actualizacion']
 precision='|'.join(a+'='+pr(b) for a,b in [('publicacion',pb),('actualizacion',up),('corte',co),('acontecimiento',event)] if b)
 if not id:note=(note+' Sin vínculo de obra validado.').strip()
 row=[k,id,v,orig,nv,unit(v),src,r['url'],pb,up,co,event,r['fecha_extraccion'],now,precision,note]
 w.writerow(row);n+=1;count[src]+=1
 for j in [1,5,8,9,10,11,14,15]:
  if not row[j]:nulls[columns[j]]+=1
 if not id:return
 dt=event or (co if v not in ('avance_fisico','avance_fisico_programado','texto_pagina','extracto_situaciones','numero_informe') else '')
 if dt:
  key=(id,v,scope,pr(dt),'acontecimiento' if event else 'corte')
  if key not in latest or dt>latest[key][0]:latest[key]=(dt,{k:nv})
  elif dt==latest[key][0]:latest[key][1][k]=nv
  dates[pr(dt)]+=1
for k,r in R.items():
 src=r['fuente'];a=json.loads(r['original_json'])
 for id in sorted(links[k]) or ['']:
  o=O.get(id,{})
  if src=='INFOBRAS':
   for v,col in mapping.items():
    nv=o.get(v)
    if nv and val(a.get(col)):emit(v,a[col],nv,nv if v in ('fecha_inicio','fecha_fin_reportada') else '', 'Fin reportado, naturaleza no confirmada' if v=='fecha_fin_reportada' else '')
  elif src=='GeoInvierte':
   b=a['attributes'];xy=a.get('geometry') or {}
   for v,col in geo.items():emit(v,b.get(col))
   for v,col in [('latitud_inversion','y'),('longitud_inversion','x')]:
    if not id or o.get(v):emit(v,xy.get(col),note='Punto de inversión WGS84.')
   if id and o.get('avance_financiero_inversion'):emit('avance_financiero_inversion',json.dumps([b['DEVENGUE'],b['MONTO']]),o['avance_financiero_inversion'],note='100 × devengado acumulado / costo actualizado de inversión.')
  elif src=='CGR obras':
   b=annex[k];m=measure[k]
   for v,j in ann.items():
    if v=='ubigeo' and not id:continue
    if v=='avance_fisico' and not (isinstance(b[j],(float,int)) and 0<=b[j]<=100):continue
    ev=m if v=='avance_fisico' else iso(b[20]) if v=='anio_inicio' else ''
    nv=o.get(v) if v=='ubigeo' else round(b[j],6) if v=='avance_fisico' else None
    emit(v,b[j],nv,ev,notes.get(k,'') if v=='avance_fisico' else 'Ejercicio '+r['fecha_corte'][:4] if v=='pim_inversion' else '')
   emit('estado_original','Anexo 2 de obras paralizadas','Paralizada',note='Estado al corte. No consta el inicio de la paralización.')
   emit('estado_normalizado','Anexo 2 de obras paralizadas','Paralizada')
   if m:emit('fecha_medicion',str(b[22])+' / '+str(b[23]),m,m,notes.get(k,''))
   for v,j in [('registro_inventario',32),('informe_situacional',34)]:
    if iso(b[j]):emit(v,b[j],iso(b[j]),iso(b[j]))
  elif src=='INFOBRAS ficha':
   m=measure.get(k,'')
   for v in ['nombre','direccion','contratista','contrato','fecha_contrato']:
    emit(v,a.get(v),event=iso(a.get('fecha_contrato')) if v in ('contrato','fecha_contrato') else '')
   t=val(a.get('porcentaje')).split('%')[0].strip()+'%' if '%' in val(a.get('porcentaje')) else ''
   if re.fullmatch(r'\d+([.,]\d+)?%',t) and 0<=float(t[:-1].replace(',','.'))<=100:emit('avance_fisico',t,float(t[:-1].replace(',','.')),m,notes[k])
  elif src=='SEACE':
   sc=val(a.get('codigo_contrato'))+'/'+val(a.get('num_item'))
   for v,col in ct.items():
    if v.startswith('monto') and a.get('moneda')!='Soles':continue
    ev=iso(a.get(col)) if v.startswith('fecha_') else iso(a.get('fecha_suscripcion_contrato')) if v in ('numero_contrato','codigo_contrato') else ''
    emit(v,a.get(col),ev if v.startswith('fecha_') else None,ev,'Contrato/ítem '+sc+'. Publicación del contrato base. No acredita la fecha de modificaciones.',sc)
  elif src=='CGR control':
   b=list(a.values());sc=val(b[16]);ev=reports.get(sc) or iso(b[18])
   for v,j in [('numero_informe',16),('titulo',17),('tipo_control',6),('tipo_accion',7),('url_informe',19),('url_resumen',20)]:
    emit(v,b[j],event=ev,note='Año o fecha de emisión. Corte del anexo de servicios de control.',scope=sc)
  elif src=='SPIC':
   z=pdf.get(k,{})
   sc=val(z.get('numero_informe'));ev=reports.get(sc) or iso(z.get('anio_emision'))
   for v,t in [('texto_pagina',a['texto']),('extracto_situaciones',z.get('extracto_situaciones'))]:
    emit(v,t,event=ev if v=='texto_pagina' else '',note='Resumen '+sc+', página '+str(a['pagina'])+'. Emisión '+ev+'. No implica fecha del hecho.',scope=sc+'/'+str(a['pagina']))
  elif src=='SSI':
   yr=iso(a['NUM_ANIO'])
   for v,col in [('pia_inversion_ssi','MTO_PIA'),('pim_inversion_ssi','MTO_PIM'),('devengado_anual_ssi','MTO_DEVEN'),('ejercicio_ssi','NUM_ANIO')]:
    emit(v,a.get(col),event=yr,note='Ejercicio presupuestal de la inversión. POST tipo=DEV2, id='+str(a['CODIGO_UNICO'])+'. No implica cierre anual.')
out.close()
print('Observaciones',n,flush=True)
last=[]
for (id,v,sc,prec,basis),(dt,values) in latest.items():
 for k,x in values.items():
  last.append(dict(id_obra_interno=id,variable=v,ambito=sc,base_temporal=basis,precision_fecha=prec,fecha_referencia=dt,id_registro=k,valor_normalizado=x,empate=len(values)>1,valores_distintos=len(set(values.values()))))
write('ultimos_datos_fechados',last)
for a in C:
 if a['fuente']=='SEACE':
  b=json.loads(R[a['id_registro']]['original_json'])
  for v,col in ct.items():a[v]=iso(b.get(col)) if v.startswith('fecha_') else val(b.get(col))
  if a.get('contratista'):a['registro_contratista']=O[a['id_obra_interno']]['registro_base']
for name,data in [(main,O.values()),('registros_oficiales',R.values()),('historial_obras',H),('informes_contraloria',I),('contratos',C),('discrepancias_oficiales',D),('fuentes',F)]:write(name,data)
tmp.replace(base/(trace+'.csv'))
