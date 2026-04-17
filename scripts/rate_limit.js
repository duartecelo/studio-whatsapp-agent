// ============================================================
// rate_limit.js — Anti-spam via Redis (nó Code do n8n)
// Cole o conteúdo deste arquivo no campo "JavaScript Code" do nó.
//
// O n8n disponibiliza o módulo $node, $input, etc.
// Para Redis, usamos o nó HTTP Request para o Redis HTTP API,
// OU injetamos via variável de ambiente REDIS_URL e ioredis
// (ioredis está disponível no ambiente Node.js do n8n self-hosted).
//
// LIMITES:
//   - 20 mensagens por hora por número
//   - 80 mensagens por dia por número
// ============================================================

const Redis = require('ioredis');

// REDIS_URL definida no docker-compose como variável de ambiente do n8n
const client = new Redis(process.env.REDIS_URL, {
  lazyConnect: true,
  connectTimeout: 3000,
  maxRetriesPerRequest: 1
});

const LIMITE_MSGS_POR_HORA = 20;
const LIMITE_MSGS_POR_DIA  = 80;

// remoteJid vem do payload da Evolution API
const jid = $input.item.json?.data?.key?.remoteJid
         || $input.item.json?.remoteJid;

if (!jid) {
  // Sem JID identificável — deixa passar (não bloqueia por erro de parse)
  return [{ json: { bloqueado: false, motivo: 'jid_nao_identificado' } }];
}

const agora     = new Date();
const horaKey   = agora.toISOString().slice(0, 13); // ex: 2025-07-10T14
const diaKey    = agora.toISOString().slice(0, 10); // ex: 2025-07-10

const keyHora = `rl:hora:${jid}:${horaKey}`;
const keyDia  = `rl:dia:${jid}:${diaKey}`;

try {
  await client.connect().catch(() => {}); // ignora se já conectado

  const pipeline = client.pipeline();
  pipeline.incr(keyHora);
  pipeline.incr(keyDia);
  const results = await pipeline.exec();

  const countHora = results[0][1]; // [err, value]
  const countDia  = results[1][1];

  // Define TTL apenas na primeira incrementação (evita reset)
  const ttlPipeline = client.pipeline();
  if (countHora === 1) ttlPipeline.expire(keyHora, 3600);
  if (countDia  === 1) ttlPipeline.expire(keyDia,  86400);
  if (countHora === 1 || countDia === 1) await ttlPipeline.exec();

  const bloqueadoPorHora = countHora > LIMITE_MSGS_POR_HORA;
  const bloqueadoPorDia  = countDia  > LIMITE_MSGS_POR_DIA;
  const bloqueado        = bloqueadoPorHora || bloqueadoPorDia;

  return [{
    json: {
      bloqueado,
      jid,
      countHora,
      countDia,
      motivo: bloqueadoPorHora ? 'limite_hora' : bloqueadoPorDia ? 'limite_dia' : null
    }
  }];

} catch (err) {
  // Falha no Redis — deixa passar para não bloquear atendimento real
  console.error('[rate_limit] Redis error:', err.message);
  return [{ json: { bloqueado: false, motivo: 'redis_error', erro: err.message } }];
} finally {
  client.disconnect(false);
}
