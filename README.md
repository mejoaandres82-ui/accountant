# NODALTRA Accounting OS

**Estado:** foundation técnica ejecutable en GitHub; todavía no es un producto contable completo ni está certificado para uso productivo con expedientes reales.

## Qué funciona en el repositorio

- API Cloudflare Worker con autenticación OIDC/JWKS compatible con el Supabase Auth de NODALTRA.
- Membresías y entidades legales protegidas por contexto de tenant y permisos en PostgreSQL.
- Recepción de PDF, XML, JPEG y PNG con validación de firma, tamaño, SHA-256, idempotencia, auditoría y outbox.
- Almacenamiento de bytes dentro de PostgreSQL (sin dependencia de Cloudflare R2), máximo 10 MiB por documento.
- Listado y descarga de documentos con control `document.read` / `document.read_own`, RLS y verificación SHA-256.
- Migraciones 0001–0007, incluida la nueva tabla R2-free para contenido binario.
- Pruebas PostgreSQL 17 para esquema, RLS, aislamiento de tenants, permisos y auditoría append-only.
- Typecheck, pruebas unitarias y pipeline manual de despliegue.

## Qué no está terminado

No se ha implementado todavía el producto completo de 28 módulos, el portal cliente/contador, el posting de pólizas, cierres, impuestos, nómina, conectores SAT/CFDI/bancos/IMSS ni el proceso antimalware y revisión documental. Los archivos ingresados siguen en cuarentena: no se aceptan ni contabilizan automáticamente.

## Fuentes y especificaciones

- `specification/v4/`: especificación de trabajo y migraciones incorporadas.
- `specification/assurance/`: invariantes, verificación y puertas de release.
- `specification/trust-integrity/`: controles, privacidad, exactitud financiera y recuperación.
- `specification/source-archive-provenance/`: hashes de los dos ZIP originales y de sus 106 archivos.
- `specification/IMPORT_STATUS.md`: estado de importación íntegra de los paquetes originales.

## Verificación local

Desde `apps/api/`:

```bash
npm install
npm run typecheck
npm test
```

Las migraciones y pruebas PostgreSQL 17 están en `.github/workflows/postgres-migrations.yml`.

## Despliegue controlado sin R2

Consulta [docs/PRODUCTION_LAUNCH.md](docs/PRODUCTION_LAUNCH.md). El workflow manual usa el Hyperdrive NODALTRA existente y Supabase Auth ya configurado. Antes de migrar, comprueba que los esquemas de aplicación NODALTRA estén vacíos o tengan un ledger válido; si detecta tablas previas no inventariadas, se detiene sin modificar la base.

El contenido documental se guarda en PostgreSQL. Esto evita R2, pero limita cada archivo a 10 MiB y depende de las políticas de cifrado, backup y restore del proveedor de base de datos. CI verde no equivale a certificación contable ni autorización para incorporar clientes reales.
