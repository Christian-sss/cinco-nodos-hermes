#!/bin/bash
# recoger2.sh <PR> <N> <nodo> — auditoría y respuestas de Hermes/OpenClaw + resumen de tiempos
PR=$1; N=$2; NODO=$3; OUT=~/nodos/evidencias/pruebas/$PR; SM=root@IP_PUBLICA_SERVERMAIN
F=$(grep -h ^falla= $OUT/ejec-$N.falla.txt | head -1 | cut -d= -f2 | cut -d' ' -f1)
ssh -o BatchMode=yes $SM "cd /tmp; A=\$(date -u -d @${F%.*} +%FT%T); B=\$(date -u -d '+5 sec' +%FT%T)
echo '### Auditoría (ops-mcp)'; jq -c --arg a \$A --arg b \$B --arg n $NODO 'select(.ts>\$a and .ts<\$b and .nodo==\$n) | {ts,id,agente,herramienta,resultado,detalle:(.detalle|tostring|.[0:110])}' /var/log/ops-mcp/auditoria.jsonl
echo '### Hermes → Telegram'; sudo -u hermes python3 -c \"
import sqlite3
c=sqlite3.connect('file:/home/hermes/.hermes/state.db?mode=ro',uri=True)
r=c.execute(\\\"select content from messages where content like '%$NODO%' and role='assistant' order by rowid desc limit 1\\\").fetchall()
print(r[0][0] if r else '(sin mensaje)')\" 2>&1
echo '### OpenClaw → Telegram'; sudo -u openclaw python3 -c \"
import sqlite3,re
c=sqlite3.connect('file:/home/openclaw/.openclaw/agents/main/agent/openclaw-agent.sqlite?mode=ro',uri=True)
s=str(c.execute('select event_json from transcript_events order by rowid desc limit 15').fetchall())
m=[x for x in re.findall(r'((?:✅ |⚠️ )?(?:Verificado|No coincide)[^\\\\\\\\\\\"]{0,300})',s) if '$NODO' in x]; print(m[0] if m else '(sin texto)')\" 2>&1
" > $OUT/ejec-$N.respuestas.txt 2>&1
cat $OUT/ejec-$N.falla.txt $OUT/ejec-$N.hitos.txt | awk -F'[=#]' '/^[a-z_]+=[0-9]/{t[$1]=$2} END{
 f=t["falla"]; o="";
 if(t["firing"])  o=o sprintf("MTTD=%.1f s  ", t["firing"]-f);
 if(t["hermes"])  o=o sprintf("respuesta_Hermes=%.1f s  ", t["hermes"]-f);
 if(t["reinicio"])o=o sprintf("reinicio=%.1f s  ", t["reinicio"]-f);
 if(t["restauracion_manual"]) o=o sprintf("restauracion_manual=%.1f s  ", t["restauracion_manual"]-f);
 if(t["recuperado"]) o=o sprintf("MTTR=%.1f s  ", t["recuperado"]-f);
 if(t["verificado"]) o=o sprintf("verificado=%.1f s  ", t["verificado"]-f);
 if(t["cuota"]) o=o "CUOTA_AGOTADA  "; if(t["timeout"]) o=o "TIMEOUT  ";
 print o}' | tee $OUT/ejec-$N.resumen.txt
