# Current reference update snapshot — 2026-12-17

This is a dated snapshot for engineering and test fixtures, not a production legal opinion. M27 must keep monitoring these sources after this date.

| Area | Observed official update | Date/effect | NODALTRA treatment |
|---|---|---|---|
| SAT RMF/RGCE 2026 | SAT index lists the base RMF and four modifications published in DOF (09 Jul, 01 Oct, 02 Oct, 30 Oct 2026). It also lists later anticipated versions. | Published status must be resolved against DOF; anticipated versions remain non-binding candidates until publication/effective rules are verified. | Track each document separately; do not activate from anticipated text. The SAT page itself says compiled versions are provided and legal support should consult DOF. |
| Minimum wage 2027 | CONASAMI announced MXN $348.12/day in the general zone and $462.91/day in the ZLFN; the official 2027 minimum-wage tables are published, including professional minimum wages. | Announcement and official table published 07 Dec 2026; stated effect 01 Jan 2027. | Stage the official table with geography/occupation scope. Before production activation, link the exact DOF resolution, verify each worker’s applicable zone/occupation and rule scope, then require payroll/legal-owner approval and regression tests. |
| UMA 2026 | Daily $117.31; monthly $3,566.22; annual $42,794.64. | Effective 01 Feb 2026. | Store a typed, effective-dated parameter. Do not invent/extrapolate UMA 2027 before INEGI publishes it. |
| Labor workweek phase-in | Federal decree schedules weekly hours: 48 (2026), 46 (2027), 44 (2028), 42 (2029), 40 (2030). Overtime phase schedule: 9, 9, 10, 11, 12 hours for those years. | Decree entered into force 01 May 2026; yearly stages apply from 01 Jan of each year. | Create future-effective labor rules, link to shift planning, payroll and contracts, and require labor-specialist review of scope and exceptions. |
| CINIF NIF 2026 | Promulgation notice identifies NIF B-1 and B-3 as effective 01 Jan 2028, with early application permitted in 2027; Improvements to NIF 2026 effective 01 Jan 2026. | Individual standards have different vigencies. | Store metadata and licensed source references; no extraction/reproduction of licensed full text without license. |
| CONAC | Official current-normativity page lists Manual de Contabilidad Gubernamental updates dated 08 Dec 2026. | Publication date 08 Dec 2026; analyze chapters/matrices per public entity. | Create impact assessment for government profile and pin exact manual, DOF citation, matrices and effective rules. |
| IMSS SUA | IMSS lists SUA 3.7.1 available from 02 Mar 2026 and related adjustments. | Available 02 Mar 2026. | Track installer/version/checksum, import/export format and compatibility; do not assume software update alone changes every employer rule. |
| Technology security | Node.js published a security release on 09 Dec 2026 affecting release lines 22.x, 24.x and 26.x; Cloudflare Workers changelog contains platform/runtime updates. | Current as of 17 Dec 2026. | Match against NODALTRA SBOM and deployed versions, assess exposure, patch and canary. |
| Economic series | INEGI INPC and Banxico SIE remain source families for indices and financial series. | Periodic. | Monitor series ID, units, base, frequency, revision and timestamp; never use a series without scope metadata. |

## Verified links

- SAT RMF/RGCE 2026 index: https://www.sat.gob.mx/minisitio/NormatividadRMFyRGCE/normatividad_rmf_rgce2026.html
- CONASAMI 2027 minimum-wage announcement (07 Dec 2026): https://www.gob.mx/conasami/prensa/salario-minimo-aumenta-10-5-en-2027-y-alcanza-10-588-pesos-mensuales-avanza-la-recuperacion-del-poder-adquisitivo-442558
- CONASAMI official 2027 minimum-wage tables: https://www.gob.mx/conasami/documentos/tabla-de-salarios-minimos-generales-y-profesionales-por-areas-geograficas?idiom=es
- INEGI UMA 2026: https://inegi.org.mx/contenidos/saladeprensa/boletines/2026/uma/UMA2026.pdf
- DOF/SIDOF labor reform: https://sidof.segob.gob.mx/notas/docFuente/5786537
- CINIF NIF 2026 promulgation: https://www.cinif.org.mx/uploads/NIF_2026_Carta_PROMULGACION.pdf
- CONAC current normativity: https://www.conac.gob.mx/es/CONAC/Normatividad_Vigente
- IMSS SUA update: https://www.imss.gob.mx/patrones/sua/actualizacion/
- INEGI INPC: https://www.inegi.org.mx/programas/inpc/
- Banxico SIE API: https://www.banxico.org.mx/SieAPIRest/swagger/index.html
- Cloudflare Workers changelog: https://developers.cloudflare.com/workers/platform/changelog/
- Node.js security releases (09 Dec 2026): https://nodejs.org/en/blog/vulnerability/december-2026-security-releases
- PostgreSQL security: https://www.postgresql.org/support/security/
- GitHub Advisory Database: https://github.com/advisories/

## Update-engine policy

This snapshot is not a substitute for ongoing monitoring. Every observation must include raw artifact hash, canonical source, observed time, publication date, effective date, status, jurisdiction, version, license and verification.
