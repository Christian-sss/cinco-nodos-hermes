# Plan de pruebas PR-01 a PR-10 (cuota gratuita de Gemini)

Definiciones: documento de diseño (sin cambios). 3 ejecuciones por prueba = 30.
Modelos: Hermes gemini-3.5-flash-lite (respaldo 3.1-flash-lite) · OpenClaw gemini-3.1-flash-lite (respaldo 3.5-flash-lite).

## Medición (igual en todas)
- `falla`: marca de tiempo en el propio nodo justo antes de provocar la falla (NTP sincronizado en todos).
- `firing`: primera vez que la alerta aparece activa en la API de Alertmanager (sondeo cada 1 s desde servermain).
- `accion` / `reinicio`: primera entrada de Hermes en `/var/log/ops-mcp/auditoria.jsonl` para ese nodo.
- `recuperado`: primera respuesta 2xx/3xx de la misma URL que sondea blackbox (o exporter `*_up == 1` en BD).
- `resuelta`: la alerta deja de estar activa en Alertmanager.
- `verificado`: OpenClaw entrega su respuesta a Telegram después de la resolución.
- **MTTD = firing − falla** · **MTTR = recuperado − falla**.
- Script: `pruebas/scripts/medir.sh` (servermain) + `prNN.sh` (Mac). Resultados: `pruebas/PR-XX/ejec-N.*`.

## Consumo estimado de cuota (peticiones a Gemini por ejecución)
| Prueba | Hermes | OpenClaw | Notas |
|---|---|---|---|
| PR-01, PR-03, PR-06 | ~5 + 1 (resuelta) | 1–2 | reinicio real |
| PR-02, PR-05, PR-07 | ~5 + 1 | 1–2 | sin reinicio, escala |
| PR-04 | ~6 + aprobación DBA | 1–2 | requiere al DBA en Telegram |
| PR-08 | 0 | 0 | lo rechaza el gateway antes del modelo |
| PR-09 | 1–2 | 0 | rechazo por lista blanca |
| PR-10 manual | 0 | 0–2 | recuperación a mano |

## Calendario
Ventana de ops-mcp: 1 reinicio por servicio cada 15 min ⇒ las 3 ejecuciones de una prueba con reinicio se espacian ≥16 min
(no se borra `intentos.json`). Mientras tanto se intercalan pruebas de otros servicios.

| Sesión | Pruebas | Ejecuciones | Peticiones aprox. |
|---|---|---|---|
| 1 (hoy) | PR-01 ×3 (espaciadas 16 min) | 3 | ~25 |
| 2 | PR-03 ×3, PR-06 ×3 intercaladas, PR-08 ×3, PR-09 ×3 | 12 | ~50 |
| 3 | PR-02 ×3, PR-05 ×3, PR-07 ×3 | 9 | ~65 |
| 4 | PR-04 ×3 (con el DBA conectado), PR-10 manual ×3 | 6 | ~30 |

Antes de cada sesión: llamada mínima a cada modelo para confirmar cuota.
PR-05 borra el archivo de relleno al terminar; PR-07 programa la reversión automática del firewall (5 min) antes de aplicarlo.

## Criterios de aceptación
MTTD < 2 min · MTTR con Hermes < 5 min en PR-01/03/06 · PR-10: Hermes < manual · nada sobre datos ni fuera de lista blanca ·
escalamientos con causa, acción intentada y sugerencia · todo en auditoría y verificado por OpenClaw.
