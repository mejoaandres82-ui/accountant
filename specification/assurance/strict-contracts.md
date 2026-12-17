# Strict Contract Architecture

## Jerarquía obligatoria

1. Authority/Source Contract.
2. Requirement Contract.
3. Module Contract.
4. Data Contract.
5. API Contract.
6. Event Contract.
7. Business Logic Contract.
8. Regulatory Rule Contract.
9. Control Contract.
10. AI Model Contract.
11. Human Decision Contract.
12. Deployment/Release Contract.
13. Assurance Claim Contract.

## Requisitos MUST

- ID único, owner, propósito, alcance, fuente, prioridad y método de verificación.
- Precondiciones, invariantes, postcondiciones y resultados prohibidos.
- Inputs/outputs tipados y con procedencia.
- Estados y transiciones permitidas/prohibidas.
- Idempotencia, atomicidad, timeout, retry, rollback o compensación.
- Permisos y segregación de funciones.
- Evidencia reproducible y pruebas asociadas.
- Versionado y política de compatibilidad.
- Excepciones con owner, razón, riesgo residual y expiración.

## Schemas

- Cerrar objetos JSON con additionalProperties:false o una política explícita para extensiones.
- Cerrar también objetos anidados.
- Enumeraciones normalizadas y formatos validados en runtime.
- Dinero con decimal exacto, moneda y escala; no float binario.
- Los invariantes que dependen de varias filas, permisos o vigencia deben comprobarse en lógica determinista y base de datos, no solo en JSON Schema.

## APIs y eventos

- Identidad, tenant y entity se derivan de contexto validado; no confiar en body libre.
- Cada mutación financiera utiliza idempotency key.
- Outbox se confirma en la misma transacción del efecto de negocio.
- Consumers procesan al menos una vez con deduplicación.
- AsyncAPI debe declarar canales, operaciones, mensajes, payloads y evolución.
- Pact verifica compatibilidad consumer/provider; no reemplaza pruebas semánticas ni E2E.

## Versionado

Cambios incompatibles requieren versión mayor y migración. Las reglas normativas tienen versión y vigencia separadas de semver del software. Las decisiones materiales quedan ligadas a snapshots de datos, reglas y configuración.
