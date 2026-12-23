# NODALTRA Accounting OS

**Estado:** foundation técnico ejecutable en GitHub; todavía no es un producto contable completo ni está habilitado para producción.

## Qué funciona en el repositorio

- API Cloudflare Worker con autenticación OIDC/JWKS, contexto de organización y autorización basada en membresía/permisos.
- Descubrimiento de membresías y entidades legales.
- API de documentos: referencias HTTPS privadas al almacenamiento del cliente, listado filtrado y consulta de metadatos con permisos `document.read` / `document.read_own`.
- Portal web en `apps/portal`: login OIDC/PKCE, workbench documental y circuito de alta de clientes por enlace de un solo uso, checklist inicial de 7 documentos, recepción por referencia externa, revisión del despacho y centro de alertas interno con vencimientos y escalamiento.
- Migraciones PostgreSQL 0001–0009, incluyendo Continuous Update Intelligence (M27), Day Zero / ciclo de negocio (M28) y base de seguridad/runtime.
- Pruebas PostgreSQL 17 de migraciones, esquema, RLS, aislamiento entre tenants, auditoría append-only y despacho idempotente de notificaciones.
- Pruebas unitarias y typecheck de la API, más assertions PostgreSQL para invitaciones, notificaciones, RLS y privilegios mínimos.
- Workflow de despliegue manual protegido por preflight de base dedicada, Hyperdrive y OIDC; R2 está fuera del alcance activo.

## Qué no está terminado

El portal actual es una primera superficie documental, no el sistema contable completo. El onboarding de clientes por invitación y checklist documental está integrado en main y validado por CI. Todavía faltan la provisión inicial de la organización y del personal del despacho, envío automático de correo/WhatsApp/SMS y confirmaciones de entrega, verificación de permisos del proveedor de archivos, OCR/lectura documental, contabilización/asientos, cierres, impuestos, nómina y conectores SAT/CFDI/bancos/IMSS. La identidad real, base dedicada, Hyperdrive y hosting de producción aún no están conectados. Las alertas de vencimiento y revisión se entregan dentro del portal cada 15 minutos; la invitación se comparte copiando el enlace o abriendo WhatsApp. No se afirma que exista envío externo automático. R2 está deliberadamente desactivado y no es requisito del primer modo: el cliente conserva los archivos en su proveedor y Accountant OS registra únicamente referencias y metadatos. No usar enlaces públicos ni cargar datos reales hasta cerrar las puertas de identidad, base de datos, permisos y privacidad.

## Fuentes y especificaciones

- `specification/v4/`: especificación de trabajo y migraciones incorporadas.
- `specification/assurance/`: invariantes, verificación y puertas de release.
- `specification/trust-integrity/`: controles, privacidad, exactitud financiera y recuperación.
- `history/v2/` y `history/v3/`: historia de especificaciones.
- `specification/IMPORT_STATUS.md`: estado de importación íntegra de los paquetes fuente originales.

## Ejecutar verificaciones locales

Desde `apps/api/`:

```bash
npm install
npm run typecheck
npm test
```

En PostgreSQL 17, consulta el workflow `.github/workflows/postgres-migrations.yml` para la secuencia ordenada y pruebas de aislamiento.

## Despliegue controlado

Consulta [docs/PRODUCTION_LAUNCH.md](docs/PRODUCTION_LAUNCH.md). El deploy de producción es manual; necesita un PostgreSQL dedicado vacío, Hyperdrive dedicado y un proveedor OIDC real; el modo actual no usa R2. No reutilizar la base de otro Worker. CI verde no equivale a certificación contable ni autorización de producción.


## Estrategia de startup 2027–2028

- [Blueprint de startup, mercado y modelo de negocio](docs/STARTUP_BLUEPRINT_2027_2028.md)
- [Mapa de producto y 28 capacidades](docs/PRODUCT_MAP_2027_2028.md)
- [Tendencias de mercado y regulatorias 2027–2028](docs/MARKET_TRENDS_2027_2028.md)
- [Roadmap, gates de lanzamiento y validación](docs/ROADMAP_AND_GATES_2027_2028.md)

Estos documentos son estrategia y especificación. No cambian el estado operativo descrito en este README ni autorizan el uso con datos reales.

- [Conexión del portal, OIDC y runbook de release](docs/PORTAL_SETUP.md)

## Integración NODALTRA Agro\n\n- [Contrato operativo y runbook de conexión Agro → Accountant](docs/AGRO_ACCOUNTING_INTEGRATION.md)\n- [OpenAPI de la integración](specification/extensions/nodaltra-agro-accounting-integration.openapi.yaml)\n\n## Seguimiento automático

- El Worker ejecuta `platform.dispatch_due_client_notifications` mediante un Cron Trigger cada 15 minutos.
- El motor genera alertas internas para clientes por vencimiento próximo, vencimiento alcanzado y retrasos de 1, 3 y 7 días; para el despacho genera escalamiento de vencimientos y recordatorios de revisión documental atrasada.
- Las alertas son idempotentes y visibles únicamente para su destinatario dentro del centro de alertas.
- El portal actualiza la bandeja al abrir la organización y cada minuto mientras permanece visible.
- No hay envío de correo, SMS ni WhatsApp Business. El outbox no se presenta como entrega. Consulta [docs/NOTIFICATION_ENGINE_OPERATING_MODEL.md](docs/NOTIFICATION_ENGINE_OPERATING_MODEL.md).
