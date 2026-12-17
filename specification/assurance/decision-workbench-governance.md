# Decision Workbench Governance

El contador no debe revisar cada tarea trivial. Debe intervenir en operaciones materiales, ambiguas, excepcionales, irreversibles o legalmente reservadas.

Cada Decision Case muestra:
- pregunta exacta y scope (entidad, periodo, operación);
- hechos confirmados, inferidos, contradichos y desconocidos;
- evidencia original y calidad de fuente;
- reglas, artículos, vigencia y versión;
- cálculo reproducible e impacto contable/fiscal/caja/reporting;
- opciones, consecuencias, incertidumbre y recomendación explicada;
- roles autorizados y conflictos SoD;
- snapshot hash y vigencia de la decisión.

Acciones: APPROVE, REJECT, REQUEST_INFORMATION, RETURN_FOR_CORRECTION, ESCALATE o DEFER cuando esté permitido.

La decisión queda STALE si cambia evidencia, importe, entidad, beneficiario, regla, configuración, checkpoint o aprobación material. No hay aprobación general para futuras operaciones similares.

IA no puede autoaprobarse, firmar con e.firma, liberar transferencias, alterar asientos posteados, borrar evidencia ni modificar sus propios permisos/umbrales.
