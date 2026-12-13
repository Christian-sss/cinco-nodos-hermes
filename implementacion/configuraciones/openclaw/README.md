# OpenClaw (supervisor, solo lectura)

- Se instala con el usuario `openclaw` en servermain (`curl -fsSL https://openclaw.ai/install.sh | bash -s -- --no-onboard`, requiere Node 24+).
- Se conecta a ops-mcp por stdio con el lanzador `/usr/local/bin/ops-mcp-openclaw` (OPS_AGENTE=openclaw):
  `openclaw mcp add ops --command /usr/local/bin/ops-mcp-openclaw`
  ops-mcp NO registra `reiniciar_servicio` para OpenClaw, así que aunque lo intente no puede reparar.
- Terminal del agente bloqueada: política de exec con `security: deny` (ninguna orden de shell).
- Telegram: bot propio (distinto del de Hermes), `dmPolicy: allowlist` y `allowFrom` con los IDs autorizados.
- Tarea: cuando Hermes reporta una acción, OpenClaw consulta `auditoria_reciente` y `estado_servicio`
  y responde "Verificado" o "No coincide: ..." en el mismo grupo.

Los comandos exactos de configuración se confirman durante la instalación y se documentan en el manual técnico.
