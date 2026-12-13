#!/bin/bash
# recoger.sh <PR> <N> <nodo> — guarda auditoría y respuestas de Hermes/OpenClaw de la ejecución
PR=$1; N=$2; NODO=$3; OUT=~/nodos/evidencias/pruebas/$PR; SM=root@IP_PUBLICA_SERVERMAIN
F=$(grep ^falla= $OUT/ejec-$N.hitos.txt $OUT/ejec-$N.falla.txt 2>/dev/null | head -1 | cut -d= -f2 | cut -d' ' -f1)
V=$(grep ^verificado= $OUT/ejec-$N.hitos.txt | cut -d= -f2 | cut -d' ' -f1); V=${V:-$(date +%s)}
ssh -o BatchMode=yes $SM "cd /tmp; A=\$(date -u -d @${F%.*} +%FT%T); B=\$(date -u -d @\$(( ${V%.*} + 5 )) +%FT%T)
echo '### Auditoría (ops-mcp)'; jq -c --arg a \$A --arg b \$B --arg n $NODO 'select(.ts>\$a and .ts<\$b and .nodo==\$n) | {ts,id,agente,herramienta,resultado,detalle:(.detalle|tostring|.[0:90])}' /var/log/ops-mcp/auditoria.jsonl
echo '### Hermes → Telegram'; sudo -u hermes python3 -c \"
import sqlite3,datetime
c=sqlite3.connect('file:/home/hermes/.hermes/state.db?mode=ro',uri=True)
for (x,) in c.execute(\\\"select content from messages where content like '%$NODO ·%' order by rowid desc limit 2\\\").fetchall()[::-1]: print(x); print('--')\"
echo '### OpenClaw → Telegram'; sudo -u openclaw python3 -c \"
import sqlite3,re
c=sqlite3.connect('file:/home/openclaw/.openclaw/agents/main/agent/openclaw-agent.sqlite?mode=ro',uri=True)
s=str(c.execute('select event_json from transcript_events order by rowid desc limit 15').fetchall())
m=[x for x in re.findall(r'((?:✅ )?(?:Verificado|No coincide)[^\\\\\\\\\\\"]{0,250})',s) if '$NODO' in x]; print(m[0] if m else '(sin texto)')\"
" > $OUT/ejec-$N.respuestas.txt 2>&1
awk -F'[=#]' '/^(falla|firing|recuperado|verificado)=/{t[$1]=$2} END{printf "MTTD=%.1f s  MTTR=%.1f s  verificado=%.1f s\n", t["firing"]-t["falla"], t["recuperado"]-t["falla"], t["verificado"]-t["falla"]}' $OUT/ejec-$N.falla.txt $OUT/ejec-$N.hitos.txt | tee $OUT/ejec-$N.resumen.txt
