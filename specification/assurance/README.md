# Assurance Framework

Esta capa define cómo NODALTRA demuestra que cada requisito, módulo, regla, agente, workflow y operación cumple su contrato.

## Cinco niveles

1. Diseño: requisitos verificables, propietario, riesgos y contratos aprobados.
2. Construcción: el código implementa las precondiciones, invariantes y postcondiciones.
3. Integración: servicios, DB, colas, documentos y adaptadores funcionan juntos.
4. Runtime: controles, reconciliaciones, alertas y recuperación siguen operando.
5. Evaluación independiente: un tercero competente revisa el alcance y la evidencia.

## Principio

Una afirmación crítica debe incluir claim, argumento, evidencia, alcance, versión, periodo, ambiente, owner y limitaciones. No existe PASS general sin alcance.

Documentos: strict-contracts.md, logic-invariants.md, test-strategy-release-gates.md y v4-audit-findings.md.
