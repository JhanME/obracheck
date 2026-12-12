# Obras públicas de la provincia de Lima

Captura del 12 de diciembre de 2026, zona America/Lima. CSV UTF-8 con coma, cabecera y campos vacíos para nulos. Usar un lector CSV que respete comillas y saltos de línea. Importar identificadores y UBIGEO como texto. No ejecutar fórmulas de celdas provenientes de fuentes externas.

## Consumo

- obras_publicas_lima.csv reúne 11.488 obras. El UUIDv5 se deriva de la URL canónica de la ficha INFOBRAS. Un código nuevo queda como obra separada hasta revisión. Las 97 obras multidistritales tienen valores separados por |. distritos.csv muestra el recuento inclusivo y las exclusivas de cada distrito.
- registros_oficiales.csv tiene una fila por id_registro. original_json conserva los campos seleccionados de origen. El listado omite documentos personales y datos del residente. Los XLSX y las respuestas sin transformar permanecen en la caché local del proyecto. El ZIP omite los archivos departamentales y nacionales en bruto y contiene los insumos locales necesarios para el reprocesamiento temporal.
- trazabilidad_datos_oficiales.csv es una tabla de observaciones. Unir por id_registro y, para vínculos a obras, por id_obra_interno. Un registro puede respaldar varias variables y obras. Los candidatos sin validar conservan la clave de obra nula. El JSON procedencia de la tabla principal apunta a los registros de cada columna. Los campos calculados comparten la referencia de sus insumos.
- ultimos_datos_fechados.csv selecciona máximos por obra, variable, ámbito, tipo de fecha y precisión. Mantiene empates. No mezcla periodos anuales con días o meses. La última observación fechada no garantiza vigencia actual. Para consultar un contrato, filtrar además por contrato e ítem. Los registros sin fecha comparable quedan en la trazabilidad.
- historial_obras.csv contiene observaciones por fuente y ejercicio. discrepancias_oficiales.csv enumera diferencias candidatas. Solo comparar datos con el mismo alcance y periodo. Las filas con periodos distintos o fecha desconocida no son contradicciones confirmadas.
- informes_contraloria.csv contiene el índice del anexo 3 y páginas de las fichas resumen SPIC. La página se refiere al resumen, no al informe completo. Los extractos posteriores al encabezado pueden incluir otros apartados. No se califican hechos como infracciones. Las fechas de emisión no se atribuyen a las situaciones adversas.
- contratos.csv contiene 599 vínculos a ítems SEACE y 52 referencias de fichas. No sumar montos totales repetidos por ítem. La fecha de fin actualizada no constituye evidencia de cuándo se aprobó una ampliación.
- reporte_calidad.json detalla filas, cobertura, faltantes_pct por archivo y por_variable para las fechas. diccionario_datos.csv incluye el catálogo de variables de la tabla larga. fuentes.csv documenta accesos.

## Fechas

Se conservan AAAA, AAAA-MM y AAAA-MM-DD según la fuente. Las marcas técnicas se expresan con desplazamiento de Lima. La captura procede de la escritura inicial del archivo descargado. fecha_verificacion es la comprobación local durante el procesamiento, sin recertificación remota. Las fechas técnicas no determinan vigencia. No se obtuvo una fecha oficial fiable de actualización. El campo actualizacion del listado es una etiqueta.

Los cortes CGR son mensuales. La publicación de los anexos de obras corresponde a la página de gob.pe. El índice de control no acredita la fecha de publicación de cada informe. Los pares mes/año invertidos se recuperan solo cuando son inequívocos. El periodo de avance es el último reporte indicado, no una inspección en día conocido. El inicio de la paralización no se deduce de aparecer en un anexo. La publicación SEACE es la del contrato base, no la de cada modificación. El ejercicio SSI se registra con precisión anual y no acredita cierre. Las fechas de vigencia son las fechas contractuales reportadas.

## Alcance y límites

Se paginó INFOBRAS por departamento y se filtró provincia y distrito. El número de registros anunciado varió durante la paginación. Se retuvieron 11.487 códigos únicos de la provincia y uno adicional de CGR. El total no es un censo certificado. GeoInvierte aportó 20.956 puntos, con 124 exclusiones por ubicación inconsistente o fuera de alcance. El punto WGS84 y el porcentaje calculado de gasto pertenecen a la inversión. No usar como coordenadas ni avance físico de obra. No sumar varias veces el costo de una inversión compartida. monto_obra no equivale a presupuesto inicial ni contrato.

Los anexos de diciembre de 2025 y marzo de 2026 delimitan la muestra de sumarios y series SSI. Las 85 fichas muestran 0 %, posiblemente un valor predeterminado. Consultar avance_fisico_cgr y periodo_avance_cgr para la lectura histórica del anexo. La columna general se deja nula cuando difieren. Para un CUI con dos filas del último ejercicio se conservan ambas en historial sin totalizar. Las fuentes de SEACE son archivos de convocatorias 2018–2026. Se preseleccionaron descripciones con Lima o un código potencial. La cobertura de contratos es parcial.

RapidFuzz pondera 70 % ratio y 30 % token_sort_ratio sobre texto sin tildes ni puntuación. CGR usa nombre desde 88, distrito, código INFOBRAS y CUI compatible. El índice de control requiere código y nombre desde 85. GeoInvierte exige nombre desde 93, mismo distrito, CUI y un solo punto candidato. SEACE exige un candidato, distrito en el texto, CUI o RUC de pago y nombre desde 90 o desde 81 con RUC. No hubo revisión humana ni modelo de similitud semántica. No se aplicó distancia sin coordenadas independientes. La relación con una inversión no fusiona sus obras. Los estados de inversión se mantienen separados.

## Ejecución en Python 3.12

Desde el directorio de la entrega, con curl disponible para SSI, ejecutar

```sh
python -m pip install -r requirements.txt
python actualizar.py
```

El comando anterior procesa localmente una versión nueva en versiones/ sin volver a consultar los portales. Los registros existentes se conservan en su versión. Para consultar nuevamente las fuentes dinámicas usar

```sh
python actualizar.py --consultar
```

Cada ejecución escribe una carpeta independiente. Conservar las versiones para reconstruir cambios por id_obra_interno, variable, fuente, fecha y valor. El id_registro identifica el contenido de origen, no una captura global. Para combinar versiones usar también fecha_extraccion. Para revisión histórica leer las trazas de todas las versiones. Los archivos del último corte no reemplazan las versiones anteriores. Los scripts de etapas internas se ejecutan desde actualizar.py. No ejecutarlos directamente sobre una entrega que se desea conservar.

La búsqueda de nuevos anexos CGR no está automatizada. Al cambiar cortes o ejercicios revisar urls.json, cortes y correspondencias de encabezados en etl.py y temporal.py, así como los años de seace.py. Comprobar fuentes y errores de cada versión antes de publicarla. Los scripts no utilizan Banco de Inversiones, Formato 12-B ni Cuaderno de Incidencias.
