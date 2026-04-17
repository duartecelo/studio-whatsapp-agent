// ============================================================
// check_4h.js — Verificação da regra de cancelamento (4h de antecedência)
// Nó "Code" do n8n — cole o conteúdo deste arquivo no campo "JavaScript Code"
//
// Entrada esperada:  $input.item.json.entities.data_aula  (string ISO 8601)
// Saída:             objeto com { valido, motivo, horas_antecedencia, ... }
//
// IMPORTANTE: o nó Code do n8n NÃO suporta require() de módulos externos.
// A chamada ao Google Calendar é feita via nó HTTP Request separado no workflow.
// Este script realiza apenas a verificação temporal — o lookup no Calendar
// é feito pelo nó "Google Calendar Check" que precede este nó no workflow.
// ============================================================

const ANTECEDENCIA_MINIMA_MS = 4 * 60 * 60 * 1000; // 4 horas em milissegundos

const dataAulaISO = $input.item.json?.entities?.data_aula
  || $input.item.json?.data_aula;

if (!dataAulaISO) {
  return [{
    json: {
      valido: false,
      motivo: 'data_nao_extraida',
      mensagem_usuario: 'Não consegui identificar a data e horário da aula. Poderia confirmar novamente?'
    }
  }];
}

const agora = new Date();
const dataAula = new Date(dataAulaISO);

if (isNaN(dataAula.getTime())) {
  return [{
    json: {
      valido: false,
      motivo: 'data_invalida',
      data_recebida: dataAulaISO,
      mensagem_usuario: 'O formato da data informada não foi reconhecido. Por favor, informe no formato: DD/MM/AAAA às HH:MM.'
    }
  }];
}

if (dataAula < agora) {
  return [{
    json: {
      valido: false,
      motivo: 'aula_no_passado',
      dataAula: dataAula.toISOString(),
      mensagem_usuario: 'Esta aula já ocorreu ou está no passado. Se precisar de ajuda com outra aula, é só me dizer! 😊'
    }
  }];
}

const diferencaMs = dataAula.getTime() - agora.getTime();
const horasRestantes = diferencaMs / 1000 / 60 / 60;

if (diferencaMs < ANTECEDENCIA_MINIMA_MS) {
  const horasFormatado = horasRestantes.toFixed(1);
  return [{
    json: {
      valido: false,
      motivo: 'antecedencia_insuficiente',
      horas_restantes: parseFloat(horasFormatado),
      dataAula: dataAula.toISOString(),
      mensagem_usuario: `Infelizmente não é possível cancelar esta aula — faltam apenas ${horasFormatado}h para o horário marcado. Nossa política exige no mínimo 4 horas de antecedência. A aula será contabilizada normalmente. Qualquer dúvida, posso conectar você com a responsável. 🙏`
    }
  }];
}

// Antecedência suficiente — retorna OK para o nó seguinte confirmar no Calendar
return [{
  json: {
    valido: true,
    motivo: 'antecedencia_ok',
    horas_antecedencia: parseFloat(horasRestantes.toFixed(1)),
    dataAula: dataAula.toISOString(),
    mensagem_usuario: null // será definida após confirmar no Calendar
  }
}];
