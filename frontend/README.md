# Gestão Financeira — Frontend (Flutter)

Aplicativo de gestão financeira pessoal (projeto de extensão — ADS).
UI skeuomórfica azul/branco, integrada ao back-end Node.js/Express + SQLite.

## Funcionalidades

- Login e cadastro com autenticação JWT (sessão persistente)
- Início com o saldo de hoje, o previsto para o fim do mês e para os próximos meses, contas em aberto e gráficos
- Registro de receitas e despesas com categoria, data e parcelamento
- Edição de uma parcela, das próximas ou de todas, e antecipação com desconto
- Contas e receitas que se repetem por semana, mês ou ano, com pausa e encerramento (Perfil)
- Cartões de crédito: fatura de cada compra ou parcela, limite usado e pagamento da fatura inteira (Perfil e Início)
- Exclusão de lançamentos (segurar o item na lista)
- Histórico com filtros por período (este mês, 3 meses, 6 meses, tudo)
- Busca (lupa no Histórico): descrição, categoria, cartão ou valor, sem ligar para acentos, com filtros de tipo, categoria, valor e data; as 5 últimas buscas ficam só no aparelho
- Exportar (Histórico ou resultado da busca): planilha `.xlsx` ou PDF, gerados no aparelho, para enviar ou salvar
- Relatórios (Histórico e Início): período, comparação com o anterior e gráfico por mês e por categoria
- Atalhos "Nova despesa" e "Nova receita" ao segurar o ícone (Android e iPhone) e widget no Android (Perfil → Widget na tela inicial); abrem direto o formulário
- Metas financeiras: criação com ícone, aportes e exclusão
- Perfil: edição de nome/e-mail e alteração de senha
- Lembretes das contas a pagar (Android e iOS): avisos no aparelho, desligados por padrão, com antecedência e horário no Perfil

## Como rodar

1. Suba o back-end primeiro (veja `backend/README.md`):
   ```bash
   cd ../backend
   npm install
   npm run dev
   ```

2. Ajuste a URL da API em `lib/core/api_config.dart`:
   - **Emulador Android**: `http://10.0.2.2:3000` (padrão)
   - **Dispositivo físico**: `http://SEU_IP_LOCAL:3000` (ex.: `http://192.168.0.10:3000`)
   - **Web/desktop**: `http://localhost:3000`

3. Instale as dependências e execute:
   ```bash
   flutter pub get
   flutter create .
   flutter run
   ```

## Estrutura

```
lib/
├── core/         # tema, rotas e configuração da API
├── models/       # LancamentoModel, MetaModel
├── services/     # ApiClient + serviços (auth, lançamentos, categorias, metas)
├── screens/      # telas do app
└── widgets/      # componentes skeuomórficos reutilizáveis
```
