# 2Gather — site e app (PWA + Supabase)

Gestão de igrejas e GCs.
- **https://2gather.app.br** → página de apresentação do 2Gather (`index.html` + `landing.js` na raiz).
- **https://2gather.app.br/app/** → o app (pasta `app/`).

Publicado pela Cloudflare Pages a partir da raiz do branch `main`. Os dados ficam no Supabase/PostgreSQL (schema `app`).

A versão anterior (v38: PWA + Google Apps Script + Google Sheets) saiu deste repositório em 01/12/2026. O último estado dela está na tag **`v38-final`**.

## Arquivos principais
| Arquivo | Para que serve |
|---|---|
| `index.html`, `landing.js` | página de apresentação (raiz do site) |
| `_headers` | regras de segurança da Cloudflare para o site todo (CSP, sem iframe, HSTS) |
| `app/index.html` | tela do app; carrega os scripts com `?v=` (versão publicada) |
| `app/config.js` | endereço do Supabase, chave *publishable* (pública por desenho) e endereço oficial do app |
| `app/app.js` | núcleo do app |
| `app/app_v39_*.js` | módulos (Financeiro, Instituto, Kids, Ministérios, LGPD etc.), carregados depois do `app.js` |
| `app/sw.js` | service worker do app (escopo `/app/`): busca sempre na internet primeiro e guarda cópia para uso sem internet. Não guarda dados |
| `app/manifest.webmanifest` | nome, cores e ícones para instalar |
| `app/lib/`, `app/icons/` | mapa (Leaflet) e ícones |
| `supabase/functions/` | Edge Functions (ex.: `auth`) |
| `sql/` | scripts de banco, em par `*_teste_rollback.sql` / `*_aplicar.sql` |
| `.github/workflows/supabase-keepalive.yml` | leitura diária para o Supabase Free não pausar |

## Publicar uma versão do app
1. Mudança em branch próprio, com pull request (o `main` é protegido).
2. Troque o `?v=` do arquivo alterado em `app/index.html` e a `VERSAO` em `app/sw.js`.
3. Depois do merge, a Cloudflare publica sozinha em cerca de 1 minuto.
4. Confira no Console do navegador: `[2Gather] versão ...`.

## Instalar no celular
- **Android (Chrome):** abrir https://2gather.app.br/app/ → menu ⋮ → **Instalar app**.
- **iPhone:** abrir **no Safari** → Compartilhar → **Adicionar à Tela de Início**.

## Regras do projeto
Ver `CLAUDE.md` e `AGENTS.md`.
