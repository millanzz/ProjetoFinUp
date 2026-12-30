# Sistema de Gestão Financeira

Projeto de extensão — Análise e Desenvolvimento de Sistemas.
Aplicativo de gestão financeira pessoal, full stack.

| Camada    | Tecnologia                          |
|-----------|-------------------------------------|
| Frontend  | Flutter (UI skeuomórfica azul/branco) |
| Backend   | Node.js + Express                   |
| Banco     | SQLite                              |
| Auth      | JWT + bcrypt                        |

## Como rodar

### 1. Backend
```bash
cd backend
npm install
cp .env.example .env   # ajuste o JWT_SECRET se quiser
npm run dev            # sobe em http://localhost:3000
```

### 2. Frontend
```bash
cd frontend
flutter pub get
# ajuste lib/core/api_config.dart conforme o dispositivo (ver README do frontend)
flutter run
```

## Funcionalidades

- Cadastro e login com JWT (sessão persistente no app)
- Início com o saldo de hoje, o previsto para o fim do mês e para os próximos meses, contas em aberto e gráficos
- Receitas e despesas com categoria, data, parcelamento (com antecipação) e repetição (semanal, mensal ou anual)
- Cartões de crédito com fechamento, vencimento e limite: cada compra ou parcela cai na fatura certa
- Histórico com filtro por período
- Busca de lançamentos por descrição, categoria, cartão, valor e data
- Exportação dos lançamentos em planilha (Excel) ou PDF
- Relatórios por mês, trimestre, semestre, ano ou datas livres, com a evolução de cada categoria e a comparação com o período anterior
- Nova despesa ou receita direto da tela inicial do celular: atalho ao segurar o ícone do app e widget (o widget, só no Android)
- Metas financeiras com aportes e ícones
- Perfil com edição de dados e troca de senha
- Lembretes das contas a pagar (Android e iOS): avisos no aparelho, desligados por padrão, com antecedência e horário no Perfil

Detalhes de cada camada nos READMEs em `backend/` e `frontend/`.
