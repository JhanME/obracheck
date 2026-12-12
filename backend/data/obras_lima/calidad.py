from descarga import *
import csv,collections,re
def read(name):
 with (base/(name+'.csv')).open(encoding='utf8',newline='') as f:yield from csv.DictReader(f)
t='trazabilidad_datos_oficiales'
main='obras_publicas_lima'
q=json.loads((base/'reporte_calidad.json').read_text('utf8'))
q.update(filas={},faltantes_pct={})
O={r['id_obra_interno']:r for r in read(main)}
R={r['id_registro'] for r in read('registros_oficiales')}
assert len(O)==q['obras']
assert all(all(re.fullmatch(r'1501(0[1-9]|[1-3]\d|4[0-3])',u) for u in a['ubigeo'].split('|')) for a in O.values())
q['clasificacion_diferencias']=collections.Counter(r['clasificacion'] for r in read('discrepancias_oficiales'))
q['contratos_por_fuente']=collections.Counter(r['fuente'] for r in read('contratos'))
q['obras_con_serie_ssi']=sum(bool(a.get('ejercicio_ssi')) for a in O.values())
q['obras_con_pim_cualquier_inversion']=sum(any(a.get(k) for k in ('pim_anual_geo','pim_inversion','pim_inversion_ssi')) for a in O.values())
q['obras_con_monto_o_expediente']=sum(bool(a['monto_obra'] or a['costo_expediente']) for a in O.values())
q['vinculos_unicos_por_fuente']={s:len({r['id_obra_interno'] for r in read('coincidencias_fuentes') if r['fuente']==s and r['validacion']=='automatica'}) for s in q['validaciones_por_fuente']}
q['trazabilidad_por_fuente']=collections.Counter()
q['por_variable']={}
q['verificacion']='Consistencia local, claves, fechas, cobertura de nulos y referencias. No implica nueva consulta remota.'
q['limitaciones']=['Listado sin avance físico utilizable. Fichas individuales y SSI limitados a obras del anexo vinculadas.','Coordenadas y avance financiero en GeoInvierte corresponden a la inversión.','No hay validación humana de las coincidencias. Las fuentes sin fecha oficial no permiten establecer vigencia.','Una obra multidistrital cuenta en cada distrito.']
old={(r['archivo'],r['variable']):r for r in read('diccionario_datos')}
q['cobertura']['avance_fisico']=sum(bool(a.get('avance_fisico')) for a in O.values())
q['cobertura']['avance_fisico_cgr']=sum(bool(a.get('avance_fisico_cgr')) for a in O.values())
q['series_ssi_historial']=len({a['id_obra_interno'] for a in read('historial_obras') if a['fuente']=='SSI'})
defs=dict(avance_fisico_cgr='Último porcentaje del anexo CGR vinculado. Histórico, sin resolver diferencias con la ficha',periodo_avance_cgr='Último mes reportado del avance del anexo de Contraloría',fecha_publicacion='Fecha oficial de publicación del registro o anexo especificado',fecha_actualizacion='Modificación oficial del dato, sin deducir de su descarga',fecha_corte='Periodo cubierto por el informe sin completar día o mes ausente',fecha_acontecimiento='Fecha o periodo del hecho, medición o ejercicio informado',fecha_extraccion='Captura del archivo de origen por el sistema, hora de Lima',fecha_verificacion='Última comprobación local del registro y su procedencia en el procesamiento temporal',precision_fecha='Granularidad de las fechas oficiales disponibles. Las horas técnicas tienen desplazamiento UTC',valor_original='Valor de origen o insumos originales de una derivación',valor_normalizado='Valor procesado en la unidad declarada',id_registro='Clave del registro fuente. Se repite por variable y por obra vinculada',id_obra_interno='UUID estable de la obra. Nulo si no existe asociación validada',variable='Nombre del atributo observado',unidad_medida='Unidad del valor normalizado',fuente='Plataforma o documento de procedencia',url_fuente='URL de la consulta o archivo original',observaciones='Contexto y limitaciones de interpretación',fecha_referencia='Máxima fecha comparable dentro del ámbito, base y precisión indicados',base_temporal='Acontecimiento o corte, sin ordenar por extracción',empate='Más de un registro en la misma fecha máxima',valores_distintos='Número de valores distintos en la fecha máxima',ambito='Contrato e ítem, informe o página según corresponda',corte='Periodo del anexo CGR. Vacío si solo se conoce la consulta',ejercicio_ssi='Último ejercicio presente en el SSI para la inversión',pia_inversion_ssi='PIA de la inversión según serie anual SSI',pim_inversion_ssi='PIM de la inversión según serie anual SSI',devengado_anual_ssi='Devengado del ejercicio para la inversión en el SSI',clasificacion='Comparabilidad temporal de la diferencia. Requiere evaluación de contenido',registro_contratista='Referencia INFOBRAS del nombre del ejecutor vinculado al RUC de pago',fecha_medicion='Mes del último avance reportado, sin día imputado',actualizacion='Calificación de vigencia de INFOBRAS. No equivale a fecha de modificación')
dic=[]
def add(tab,k,src=None,unit=None):
 d=old.get((tab,k),{});u=unit or ('%' if k=='avance_fisico_cgr' else '') or d.get('unidad') or ('PEN' if k.startswith(('monto_','pia_','pim_','devengado_','saldo_','costo_')) else '')
 typ='ISO 8601' if k.startswith(('fecha_','extraccion_')) or k in ('corte','corte_cgr','ejercicio','anio_emision') else 'decimal' if u else d.get('tipo','texto')
 dic.append(dict(archivo=tab,variable=k,definicion=defs.get(k,d.get('definicion',k.replace('_',' ').capitalize()+' según '+tab.replace('_',' '))),tipo=typ,unidad=u,fuente=src or d.get('fuente') or 'Registro identificado en la fila'))
def profile(tab):
 z=collections.Counter();n=0
 for a in read(tab):
  n+=1
  for k,x in a.items():
   if x=='':z[k]+=1
  if tab==t:
   assert a['id_registro'] in R and (not a['id_obra_interno'] or a['id_obra_interno'] in O)
   assert a['fecha_extraccion'].endswith('-05:00') and a['fecha_verificacion'].endswith('-05:00')
   assert a['url_fuente'] and a['valor_original'] and a['valor_normalizado']
   s=a['fuente'];q['trazabilidad_por_fuente'][s]+=1
   b=q['por_variable'].setdefault(a['variable'],collections.Counter())
   b['total']+=1
   for k in ('fecha_publicacion','fecha_actualizacion','fecha_corte','fecha_acontecimiento','fecha_extraccion','fecha_verificacion'):
    if a[k]:b[k]+=1
   src[a['variable']].add(s);units[a['variable']]=a['unidad_medida']
   if a['id_obra_interno'] and a['variable']=='avance_fisico':physical.add(a['id_obra_interno'])
  elif tab=='ultimos_datos_fechados':assert a['id_registro'] in R and a['id_obra_interno'] in O
 q['filas'][tab]=n;q['faltantes_pct'][tab]={k:round(100*z[k]/n,4) for k in a}
 if tab!='diccionario_datos':
  for k in a:add(tab,k)
src=collections.defaultdict(set);units={};physical=set()
for p in sorted(base.glob('*.csv')):
 if p.stem!='diccionario_datos':profile(p.stem)
for v in sorted(src):
 add(t+'.variable',v,' | '.join(sorted(src[v])),units[v])
 b=q['por_variable'][v]
 b['faltantes_pct']={k:round(100*(1-b[k]/b['total']),3) for k in ('fecha_publicacion','fecha_actualizacion','fecha_corte','fecha_acontecimiento','fecha_extraccion','fecha_verificacion')}
q['obras_con_observacion_fisica']=len(physical)
with (base/'diccionario_datos.csv').open('w',encoding='utf8',newline='') as f:
 w=csv.DictWriter(f,dic[0]);w.writeheader();w.writerows(dic)
profile('diccionario_datos')
assert q['filas']['registros_oficiales']==len(R)
(base/'reporte_calidad.json').write_text(json.dumps(q,ensure_ascii=False,indent=2),'utf8')
print({k:q[k] for k in ['filas','clasificacion_diferencias','vinculos_unicos_por_fuente','obras_con_serie_ssi','obras_con_observacion_fisica']})
