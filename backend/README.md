# Backend - API Financeira

API REST em Node.js + Express + SQLite com autenticação JWT.

## Como rodar

```bash
# 1. Instalar dependências
npm install

# 2. Criar o .env a partir do exemplo
cp .env.example .env

# 3. Rodar em modo de desenvolvimento (auto-reload ao salvar)
npm run dev

# OU rodar em modo normal
npm start
```

O servidor sobe em `http://localhost:3000`.

## Estrutura

```
backend/
├── server.js                 # entrada da aplicação
├── .env                      # variáveis de ambiente (não commitar!)
├── .env.example              # template do .env
└── src/
    ├── app.js                # configuração do Express (CORS, JSON, rotas)
    ├── database/
    │   └── db.js             # conexão, schema e migrações do SQLite
    ├── controllers/          # lógica de negócio
    ├── middlewares/
    │   └── authMiddleware.js # validação do JWT
    └── routes/               # definição das rotas
```

## Endpoints

### Autenticação e usuário

| Método | Rota | Descrição | Auth |
|--------|------|-----------|------|
| POST | `/users` | Cadastrar usuário (já cria as categorias padrão) | ❌ |
| POST | `/auth/login` | Login (retorna token) | ❌ |
| GET | `/users/me` | Dados do usuário logado | ✅ |
| PUT | `/users/me` | Atualizar nome/email | ✅ |
| PUT | `/users/me/password` | Trocar senha (exige a atual); encerra as outras sessões e devolve um token novo | ✅ |
| DELETE | `/users/me` | Excluir a conta e todos os dados (corpo: `{ "password": "..." }`) | ✅ |
| POST | `/auth/forgot-password` | Pedir código de recuperação por e-mail | ❌ |
| POST | `/auth/reset-password` | Redefinir a senha com o código (encerra as sessões) | ❌ |
| GET | `/privacidade` | Política de Privacidade (página pública) | ❌ |
| GET | `/privacidade.json` | Política de Privacidade (para o app) | ❌ |

Limites de tentativas (respondem `429`): 10 logins errados por IP + e-mail e 10 pedidos de código por IP a cada 15 min; 20 redefinições por IP + e-mail a cada 15 min; 50 cadastros por IP por hora; 5 senhas erradas ao excluir a conta a cada 15 min.

### Categorias (`/categories`)

| Método | Rota | Descrição |
|--------|------|-----------|
| POST | `/` | Criar categoria |
| GET | `/` | Listar (use `?type=income` ou `?type=expense`) |
| DELETE | `/:id` | Deletar |

### Receitas (`/incomes`) e Despesas (`/expenses`)

| Método | Rota | Descrição |
|--------|------|-----------|
| POST | `/` | Criar (aceita `parcelado: true/false`, `parcelas`, `repetir`, `pago` e `chave_envio`). Ver abaixo |
| GET | `/` | Listar, paginado (inclui `category_name`). Ver abaixo |
| PUT | `/:id` | Atualizar |
| DELETE | `/:id` | Deletar |
| DELETE | `/grupo/:grupo` | Excluir todas as parcelas de uma compra |
| PUT | `/grupo/:grupo/antecipar` | Pagar hoje parcelas que ainda vão vencer (`ids` e `valor`). Ver abaixo |
| PUT | `/grupo/:grupo/desfazer-antecipacao` | Devolver o valor e o vencimento originais (`ids`) |

`amount` aceita no máximo 2 casas decimais. Com `chave_envio` (16 a 64 letras, números ou hífens, uma por lançamento), repetir o mesmo envio não duplica: a API devolve `200` com o que já foi gravado, ou `409` se os dados mudaram desde a primeira tentativa.

`pago` (`true`/`false`) diz se a despesa foi paga ou a receita, recebida; em aberto, `date` é o vencimento. Sem o campo, vale a data: até hoje conta como pago, depois fica em aberto. Num parcelamento, `true` vale para a primeira parcela, as demais seguem a data, e `false` deixa todas em aberto. Para mudar depois: `PUT /:id` com `{ "pago": true }`.

`repetir` (`"semana"`, `"mes"` ou `"ano"`) cria um lançamento que se repete, começando no máximo 1 ano atrás; não combina com `parcelas`. Cada repetição é um lançamento comum: a API cria as que vão até o fim do 3º mês seguinte e, conforme o tempo passa, completa as que faltam nas consultas. Nos itens, `repete` traz a frequência (`null` se não se repete ou já foi encerrada). Num lançamento assim, `PUT /:id` com `"alcance": "proximos"` muda também os seguintes em aberto e os que ainda serão criados (`pago` vale só para o próprio), `DELETE /:id?alcance=proximos` encerra a repetição e exclui este e os seguintes em aberto, e `?alcance=todos` exclui a repetição inteira. Sem `alcance`, muda ou exclui só aquele.

Numa parcela, `PUT /:id` aceita `"alcance": "proximos"` (as seguintes em aberto) ou `"todos"` (a compra inteira, inclusive as pagas). Só passa adiante o que mudou de fato naquela parcela, e uma data nova leva as outras junto, mês a mês.

`antecipar` recebe em `valor` o total pago, já com o desconto (sem ele, a soma das parcelas), e o divide entre elas. Cada uma passa a ter a data de hoje, com o vencimento e o valor originais em `antecipada_de` e `antecipada_valor`. Ou antecipa todas, ou nenhuma: `409` se alguma já foi paga ou venceu. Repetir o mesmo pedido não muda nada. Voltar a parcela para em aberto (`"pago": false`) também devolve o original.

A listagem devolve **no máximo 500 itens por padrão**, do mais recente para o mais antigo. Parâmetros: `?limit=` (0 a 1000), `?offset=`, `?month=AAAA-MM`, `?from=` e `?to=` (AAAA-MM-DD, inclusive). O total do filtro vem no cabeçalho `X-Total-Count` e, se houver mais páginas, o offset da próxima vem em `X-Next-Offset`.

### Extrato (`/lancamentos`)

| Método | Rota | Descrição |
|--------|------|-----------|
| GET | `/` | Receitas e despesas juntas, paginadas. Mesmos parâmetros da listagem acima, mais `?tipo=receita\|despesa`, `?situacao=aberto\|pago` e os da busca, abaixo |
| GET | `/meses` | Meses (`AAAA-MM`) que têm lançamentos, do mais recente ao mais antigo |
| GET | `/evolucao` | Somas por mês, tipo e categoria entre `?from=` e `?to=` (obrigatórios, até 120 meses): `[{ mes, tipo, categoria, total, aberto }]` |

Resposta de `GET /lancamentos`: `itens` (cada um com `tipo`), `total`, `proximo_offset` (`null` na última página), `receitas`, `despesas`, `saldo`, `receitas_abertas`, `despesas_abertas` (a parte ainda em aberto) e, na primeira página, `categorias` (`[{ tipo, categoria, total }]`). Os totais são do **período inteiro**, não só da página. Com `limit=0` vêm só os totais.

Busca (todos os filtros se somam):

| Parâmetro | O que faz |
|-----------|-----------|
| `q` | Texto (até 100 caracteres). Todas as palavras precisam aparecer na descrição, na categoria, no nome do cartão ou no valor, sem diferenciar acentos nem maiúsculas. Um número procura o valor: `189` acha de 189,00 a 189,99, e `189,90`, só esse valor |
| `categoria` | Nome exato da categoria; repita para mais de uma. `Sem categoria` também vale |
| `min`, `max` | Faixa de valor, com ponto e até 2 casas decimais |
| `por_mes=1` | Inclui `meses` (`[{ mes, receitas, despesas }]`) na primeira página |

### Repetições (`/recorrencias`)

| Método | Rota | Descrição |
|--------|------|-----------|
| GET | `/` | O que se repete e não foi encerrado, com o próximo vencimento em `proxima` (`null` se pausada) |
| PUT | `/:id` | `{ "pausada": true }` exclui as que ainda vão vencer e para de criar; `{ "pausada": false }` retoma da próxima data em diante; `{ "encerrada": true }` encerra de vez |

### Cartões (`/cartoes`)

| Método | Rota | Descrição |
|--------|------|-----------|
| GET | `/` | Cartões com o limite `usado`, a `fatura_atual` (`AAAA-MM`) e as `faturas` |
| POST | `/` | Cadastrar (`nome`, `fechamento` e `vencimento` de 1 a 31, `limite` opcional e `chave_envio`) |
| PUT | `/:id` | Atualizar; `{ "arquivado": false }` volta a usar |
| DELETE | `/:id` | Excluir; com compras ou repetições, só arquiva (`{ "arquivado": true }`) |
| PUT | `/:id/faturas/:mes` | `{ "pago": true }` marca como pagas as compras já feitas daquela fatura, `false` reabre. `ids` limita a algumas. Devolve `alteradas` |

A compra no cartão é uma despesa com `cartao_id` e `compra_em` (o dia da compra), sem `date` nem `pago`: a API calcula `date`, o vencimento da fatura, e a situação é a da fatura. Pagar a fatura não cria outra despesa. `fatura` (`AAAA-MM`, o mês do vencimento) escolhe outra. No dia do fechamento, a compra já vai para a fatura seguinte; num mês mais curto, o dia 31 vira o último. Uma compra numa fatura já vencida entra como paga. `PUT /expenses/:id` aceita `cartao_id` (ou `null`, para tirar do cartão), `compra_em` e `fatura`; numa parcela, só `fatura`. `antecipar` traz as parcelas para a fatura atual, em aberto. Em `/lancamentos`, `?cartao=ID&month=AAAA-MM` lista uma fatura.

### Metas (`/goals`)

| Método | Rota | Descrição |
|--------|------|-----------|
| POST | `/` | Criar meta (title, target_amount, current_amount, icon e `chave_envio`) |
| GET | `/` | Listar metas |
| PATCH | `/:id` | Atualizar (title, target_amount, current_amount, icon) |
| POST | `/:id/aportes` | Somar um aporte à meta (`amount` e `chave_envio`); devolve a meta atualizada |
| DELETE | `/:id` | Deletar |

`chave_envio` é opcional e funciona como nos lançamentos: repetir o mesmo envio não cria outra meta nem soma o aporte de novo.

### Dashboard (`/dashboard`)

| Método | Rota | Descrição |
|--------|------|-----------|
| GET | `/` | Resumo: saldo, totais, por categoria e evolução mensal. Aceita `?month=YYYY-MM` |

Resposta do dashboard:

```json
{
  "balance": 3555,
  "total_incomes": 3800,
  "total_expenses": 245,
  "expenses_by_category": [{ "category": "Alimentação", "total": 120 }],
  "incomes_by_category": [{ "category": "Salário", "total": 3000 }],
  "monthly": [{ "month": "2026-07", "incomes": 3800, "expenses": 245 }]
}
```

## Como autenticar

Todas as rotas protegidas exigem o header:

```
Authorization: Bearer <token>
```

O token você obtém ao fazer login.

## Exemplos com cURL

### 1. Cadastro

```bash
curl -X POST http://localhost:3000/users \
  -H "Content-Type: application/json" \
  -d '{"name":"João","email":"joao@email.com","password":"123456"}'
```

### 2. Login

```bash
curl -X POST http://localhost:3000/auth/login \
  -H "Content-Type: application/json" \
  -d '{"email":"joao@email.com","password":"123456"}'
```

### 3. Criar despesa (autenticado)

```bash
curl -X POST http://localhost:3000/expenses \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer SEU_TOKEN_AQUI" \
  -d '{"amount":120.50,"description":"Mercado","date":"2026-07-11","category_id":1}'
```

### 4. Ver o dashboard

```bash
curl http://localhost:3000/dashboard \
  -H "Authorization: Bearer SEU_TOKEN_AQUI"
```

## Integração com o Flutter

O CORS já está liberado. No app, o `baseUrl` fica em
`frontend/lib/core/api_config.dart`:

- **Emulador Android:** `http://10.0.2.2:3000`
- **Dispositivo físico:** `http://SEU_IP_NA_REDE:3000` (ex: `http://192.168.0.10:3000`)
- **Web/desktop:** `http://localhost:3000`

## Produção (HTTPS obrigatório)

Com `NODE_ENV=production` a API **recusa acessos em HTTP** (403) e **não sobe** sem HTTPS configurado, porque senha e token não podem trafegar sem criptografia. Duas formas:

1. **A hospedagem faz o HTTPS** (Render, Railway, Fly.io, Nginx com Let's Encrypt…): defina `TRUST_PROXY=1`. A API confia no cabeçalho `X-Forwarded-Proto` enviado pelo proxy.
2. **HTTPS direto no Node**: defina `TLS_CERT` e `TLS_KEY` com os arquivos do certificado (ex.: Let's Encrypt).

Em HTTPS a API envia `Strict-Transport-Security` (HSTS). Para testar HTTPS na sua máquina: `bash scripts/gerar-certificado-dev.sh` e use `TLS_CERT=certs/dev-cert.pem` e `TLS_KEY=certs/dev-key.pem` (certificado autoassinado: só para desenvolvimento).

O app em **build de produção** só aceita endereço `https://`:

```bash
flutter build apk --release --dart-define=API_URL=https://api.seudominio.com.br
```

**Hospedagem grátis pronta:** o passo a passo para a Oracle Cloud Free (servidor 24 h, HTTPS automático com Caddy e Let's Encrypt, banco em `DB_PATH` fora do código e backup diário) está em [`../deploy/oracle/LEIA-ME.md`](../deploy/oracle/LEIA-ME.md).

Antes de publicar, preencha `PRIVACIDADE_CONTATO` no `.env` (aparece na Política de Privacidade) e use um `JWT_SECRET` longo e aleatório.
