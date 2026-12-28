const dbAsync = require('../utils/dbAsync');
const {
  HttpError,
  isPositiveNumber,
  isNonNegativeNumber,
  lerChaveEnvio,
  ehEnvioRepetido,
  handleError,
} = require('../utils/validators');

/** Ícones aceitos (mesmas chaves do app). */
const ICONES = ['flag', 'wallet', 'home', 'car', 'flight', 'phone', 'school', 'laptop', 'star', 'trend'];
const ICONE_PADRAO = 'flag';

function validarIcone(icon) {
  if (!ICONES.includes(icon)) {
    throw new HttpError(400, `icon deve ser um destes: ${ICONES.join(', ')}`);
  }
}

/**
 * Responde a uma criação repetida com a meta já gravada (200). Se os dados
 * mudaram desde a primeira tentativa, recusa (409) em vez de duplicar.
 */
function responderRepetida(res, meta, enviada) {
  if (Object.keys(enviada).some((campo) => meta[campo] !== enviada[campo])) {
    throw new HttpError(
      409,
      'Esta meta já foi criada na tentativa anterior, com outros dados. Feche esta tela para conferir na lista.'
    );
  }
  return res.json(meta);
}

const buscarMetaPorEnvio = (chave, userId) =>
  dbAsync.get(`SELECT * FROM goals WHERE user_id = ? AND chave_envio = ?`, [userId, chave]);

// POST /goals
// Campo opcional `chave_envio`: repetir o mesmo envio não cria outra meta.
exports.create = async (req, res) => {
  try {
    const { title, target_amount, current_amount, icon } = req.body;

    if (typeof title !== 'string' || !title.trim()) {
      throw new HttpError(400, 'title é obrigatório');
    }
    if (title.trim().length > 100) throw new HttpError(400, 'title deve ter até 100 caracteres');
    if (!isPositiveNumber(target_amount)) {
      throw new HttpError(400, 'target_amount deve ser um número positivo');
    }
    const atual = current_amount === undefined || current_amount === null ? 0 : current_amount;
    if (!isNonNegativeNumber(atual)) {
      throw new HttpError(400, 'current_amount deve ser um número maior ou igual a zero');
    }
    const icone = icon === undefined || icon === null ? ICONE_PADRAO : icon;
    validarIcone(icone);
    const chave = lerChaveEnvio(req.body);
    const enviada = { title: title.trim(), target_amount, current_amount: atual, icon: icone };

    const existente = chave && (await buscarMetaPorEnvio(chave, req.userId));
    if (existente) return responderRepetida(res, existente, enviada);

    let lastID;
    try {
      ({ lastID } = await dbAsync.run(
        `INSERT INTO goals (title, target_amount, current_amount, icon, user_id, chave_envio)
         VALUES (?, ?, ?, ?, ?, ?)`,
        [...Object.values(enviada), req.userId, chave]
      ));
    } catch (err) {
      // As duas tentativas chegaram juntas: o índice único barrou a segunda.
      if (!chave || !ehEnvioRepetido(err)) throw err;
      return responderRepetida(res, await buscarMetaPorEnvio(chave, req.userId), enviada);
    }

    res.status(201).json({ id: lastID, ...enviada, user_id: req.userId });
  } catch (err) {
    handleError(res, err);
  }
};

// GET /goals
exports.list = async (req, res) => {
  try {
    const rows = await dbAsync.all(
      `SELECT * FROM goals WHERE user_id = ? ORDER BY created_at DESC, id DESC`,
      [req.userId]
    );
    res.json(rows);
  } catch (err) {
    handleError(res, err);
  }
};

// PATCH /goals/:id - atualiza progresso, título, valor alvo e ícone
exports.update = async (req, res) => {
  try {
    const { current_amount, title, target_amount, icon } = req.body;
    const fields = [];
    const params = [];

    if (current_amount !== undefined) {
      if (!isNonNegativeNumber(current_amount)) {
        throw new HttpError(400, 'current_amount deve ser um número maior ou igual a zero');
      }
      fields.push('current_amount = ?');
      params.push(current_amount);
    }
    if (title !== undefined) {
      if (typeof title !== 'string' || !title.trim()) {
        throw new HttpError(400, 'title não pode ser vazio');
      }
      if (title.trim().length > 100) throw new HttpError(400, 'title deve ter até 100 caracteres');
      fields.push('title = ?');
      params.push(title.trim());
    }
    if (target_amount !== undefined) {
      if (!isPositiveNumber(target_amount)) {
        throw new HttpError(400, 'target_amount deve ser um número positivo');
      }
      fields.push('target_amount = ?');
      params.push(target_amount);
    }
    if (icon !== undefined) {
      validarIcone(icon);
      fields.push('icon = ?');
      params.push(icon);
    }

    if (fields.length === 0) throw new HttpError(400, 'Nenhum campo para atualizar');

    params.push(req.params.id, req.userId);
    const { changes } = await dbAsync.run(
      `UPDATE goals SET ${fields.join(', ')} WHERE id = ? AND user_id = ?`,
      params
    );
    if (changes === 0) throw new HttpError(404, 'Meta não encontrada');

    res.json({ message: 'Meta atualizada' });
  } catch (err) {
    handleError(res, err);
  }
};

// POST /goals/:id/aportes - soma um aporte ao valor guardado.
// A soma é feita no banco (gatilho somar_aporte), então dois aportes
// simultâneos não sobrescrevem um ao outro.
// Campo opcional `chave_envio`: repetir o mesmo envio não soma de novo.
exports.aportar = async (req, res) => {
  try {
    const { amount } = req.body;
    if (!isPositiveNumber(amount)) {
      throw new HttpError(400, 'amount deve ser um número positivo');
    }
    const chave = lerChaveEnvio(req.body);

    try {
      const { changes } = await dbAsync.run(
        `INSERT INTO aportes (goal_id, amount, chave_envio)
         SELECT id, ?, ? FROM goals WHERE id = ? AND user_id = ?`,
        [amount, chave, req.params.id, req.userId]
      );
      if (changes === 0) throw new HttpError(404, 'Meta não encontrada');
    } catch (err) {
      if (!chave || !ehEnvioRepetido(err)) throw err;
      const gravado = await dbAsync.get(
        `SELECT amount FROM aportes WHERE goal_id = ? AND chave_envio = ?`,
        [req.params.id, chave]
      );
      if (gravado?.amount !== amount) {
        throw new HttpError(
          409,
          'Este aporte já foi registrado na tentativa anterior, com outro valor. Feche esta tela para conferir na meta.'
        );
      }
    }

    const meta = await dbAsync.get(
      `SELECT * FROM goals WHERE id = ? AND user_id = ?`,
      [req.params.id, req.userId]
    );
    res.json(meta);
  } catch (err) {
    handleError(res, err);
  }
};

// DELETE /goals/:id
exports.remove = async (req, res) => {
  try {
    const { changes } = await dbAsync.run(
      `DELETE FROM goals WHERE id = ? AND user_id = ?`,
      [req.params.id, req.userId]
    );
    if (changes === 0) throw new HttpError(404, 'Meta não encontrada');
    res.status(204).send();
  } catch (err) {
    handleError(res, err);
  }
};
