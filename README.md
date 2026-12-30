<h1 align="center">💙 FinUp — Gestão Financeira Pessoal</h1>

<p align="center">Aplicativo de gestão financeira pessoal para organizar receitas, despesas, metas e acompanhar a vida financeira em um só lugar.</p>

<p align="center">
  <img src="https://img.shields.io/badge/Flutter-Dart-02569B?style=flat&logo=flutter&logoColor=white" alt="Flutter"/>
  <img src="https://img.shields.io/badge/Node.js-Backend-339933?style=flat&logo=nodedotjs&logoColor=white" alt="Node.js"/>
  <img src="https://img.shields.io/badge/SQLite-Database-003B57?style=flat&logo=sqlite&logoColor=white" alt="SQLite"/>
</p>

---

## 🎯 Sobre o projeto

O **FinUp** é um projeto de extensão acadêmica desenvolvido no curso de Análise e Desenvolvimento de Sistemas. A proposta é oferecer uma experiência simples e acessível para pessoas que desejam organizar suas finanças pessoais.

O aplicativo mobile é desenvolvido em Flutter e se comunica com uma API em Node.js, responsável pelas regras de negócio, autenticação e persistência dos dados em SQLite.

## ✨ Funcionalidades

- **Autenticação:** cadastro e login com JWT.
- **Dashboard:** visão geral do saldo, receitas, despesas e gráficos.
- **Receitas:** registro de entradas financeiras.
- **Despesas:** controle de gastos por categoria, data e parcelamento.
- **Histórico:** consulta de movimentações com filtro por período.
- **Metas financeiras:** criação de objetivos e registro de aportes.
- **Perfil:** edição de informações e alteração de senha.

## 🏗️ Arquitetura

```text
ProjetoFinUp/
├── frontend/   # Aplicativo mobile em Flutter
├── backend/    # API em Node.js + Express
├── deploy/     # Arquivos relacionados à implantação
└── testes/     # Materiais e recursos de testes
```

## 🧰 Tecnologias

| Camada | Tecnologia |
|---|---|
| Aplicativo | Flutter / Dart |
| API | Node.js / Express |
| Banco de dados | SQLite |
| Autenticação | JWT e bcrypt |

## ⚙️ Como executar

### Pré-requisitos

- Flutter SDK instalado.
- Node.js e npm instalados.
- Emulador Android, dispositivo físico ou ambiente Flutter compatível.

### 1. Backend

```bash
cd backend
npm install
cp .env.example .env
npm run dev
```

Configure as variáveis de ambiente necessárias antes de iniciar a API. Por padrão, o backend utiliza a porta `3000`.

### 2. Frontend

Em outro terminal:

```bash
cd frontend
flutter pub get
flutter run
```

Antes de executar no emulador ou dispositivo, confira o endereço da API em `lib/core/api_config.dart`, conforme as instruções do README específico do frontend.

## 🔒 Autenticação e dados

O backend centraliza a autenticação e o acesso ao banco de dados. As senhas são protegidas com bcrypt e a autenticação das requisições utiliza JWT.

## 🧭 Evolução do projeto

O FinUp é desenvolvido de forma incremental, com foco em uma experiência intuitiva para o controle financeiro pessoal e uma arquitetura que permite evoluir os recursos do aplicativo.

## 📚 Contexto acadêmico

Projeto desenvolvido como parte das atividades de extensão do curso de Análise e Desenvolvimento de Sistemas.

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

<p align="center">Desenvolvido por <a href="https://github.com/millanzz">Gustavo Millan</a></p>
