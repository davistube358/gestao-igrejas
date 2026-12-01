# 2Gather — app (PWA + Supabase)

App instalável de gestão de igrejas e GCs. Endereço oficial: **https://2gather.app.br**.
A tela fica aqui (Cloudflare Pages, publicada a partir da raiz do branch `main`). Os dados ficam no Supabase/PostgreSQL (schema `app`).

A versão anterior (v38: PWA + Google Apps Script + Google Sheets) saiu deste repositório em 01/12/2026. O último estado dela está na tag **`v38-final`**.

## Arquivos principais
| Arquivo | Para que serve |
|---|---|
| `index.html` | tela do app; carrega os scripts com `?v=` (versão publicada) |
| `config.js` | endereço do Supabase, chave *publishable* (pública por desenho) e endereço oficial do app |
| `app.js` | núcleo do app |
| `app_v39_*.js` | módulos (Financeiro, Instituto, Kids, Ministérios, LGPD etc.), carregados depois do `app.js` |
| `sw.js` | service worker: busca sempre na internet primeiro e guarda cópia para uso sem internet. Não guarda dados |
| `manifest.webmanifest` | nome, cores e ícones para instalar |
| `_headers` | regras de segurança da Cloudflare (CSP, sem iframe, HSTS) |
| `lib/` | mapa (Leaflet) |
| `icons/` | ícones |
| `supabase/functions/` | Edge Functions (ex.: `auth`) |
| `sql/` | scripts de banco, em par `*_teste_rollback.sql` / `*_aplicar.sql` |
| `.github/workflows/supabase-keepalive.yml` | leitura diária para o Supabase Free não pausar |

## Publicar uma versão
1. Mudança em branch próprio, com pull request (o `main` é protegido).
2. Troque o `?v=` do arquivo alterado no `index.html` e a `VERSAO` no `sw.js`.
3. Depois do merge, a Cloudflare publica sozinha em cerca de 1 minuto.
4. Confira no Console do navegador: `[2Gather] versão ...`.

## Instalar no celular
- **Android (Chrome):** abrir https://2gather.app.br → menu ⋮ → **Instalar app**.
- **iPhone:** abrir **no Safari** → Compartilhar → **Adicionar à Tela de Início**.

## Regras do projeto
Ver `CLAUDE.md` e `AGENTS.md`.
