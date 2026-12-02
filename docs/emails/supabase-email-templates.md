# Modelos de e-mail do Supabase Auth (2Gather · EMAIL-1)

Onde colar: **Supabase → Authentication → Emails → Templates**. Cada modelo tem *Subject* (assunto) e *Body* (corpo HTML).

Os links usam `token_hash`: abrem a tela certa do app (`app_v39_password_recovery.js`) em **qualquer aparelho**, mesmo que a pessoa abra o e-mail no celular e tenha pedido no computador. `{{ .RedirectTo }}` é o endereço do app (`https://2gather.app.br/app/`), mandado pela Edge `auth`.

Antes de colar, confira em **Authentication → Sign In / Providers → Email** que **"Confirm email"** está **ligado**. Sem isso, a conta nova entra sem confirmar o e-mail.

---

## 1. Confirm signup (confirmação do cadastro)

**Subject:** `Confirme seu e-mail no 2Gather`

```html
<div style="font-family:system-ui,-apple-system,Segoe UI,Roboto,Arial,sans-serif;font-size:15px;line-height:1.6;color:#14213d;max-width:560px">
  <div style="font-weight:800;font-size:18px;color:#0b2a5b;margin-bottom:12px">2Gather</div>
  <p>Olá!</p>
  <p>Recebemos o seu cadastro no 2Gather. Para continuar, confirme que este e-mail é seu:</p>
  <p style="margin:22px 0">
    <a href="{{ .RedirectTo }}?token_hash={{ .TokenHash }}&type=signup"
       style="background:#12a3a3;color:#fff;text-decoration:none;font-weight:700;padding:12px 20px;border-radius:999px;display:inline-block">Confirmar meu e-mail</a>
  </p>
  <p>Depois da confirmação, a liderança da igreja analisa o seu cadastro. Quando o acesso for liberado, você recebe outro e-mail.</p>
  <p style="font-size:12px;color:#6b778c">Se você não fez este cadastro, ignore este e-mail.</p>
</div>
```

## 2. Reset password (nova senha)

**Subject:** `Crie uma nova senha no 2Gather`

```html
<div style="font-family:system-ui,-apple-system,Segoe UI,Roboto,Arial,sans-serif;font-size:15px;line-height:1.6;color:#14213d;max-width:560px">
  <div style="font-weight:800;font-size:18px;color:#0b2a5b;margin-bottom:12px">2Gather</div>
  <p>Olá!</p>
  <p>Recebemos um pedido para criar uma nova senha no 2Gather. Toque no botão para definir a senha nova:</p>
  <p style="margin:22px 0">
    <a href="{{ .RedirectTo }}?token_hash={{ .TokenHash }}&type=recovery"
       style="background:#12a3a3;color:#fff;text-decoration:none;font-weight:700;padding:12px 20px;border-radius:999px;display:inline-block">Criar nova senha</a>
  </p>
  <p>O link vale por pouco tempo e só pode ser usado uma vez.</p>
  <p style="font-size:12px;color:#6b778c">Se você não pediu, ignore este e-mail: sua senha atual continua valendo.</p>
</div>
```

---

## E-mail de "acesso liberado"

Não é modelo do Supabase. Sai pela Edge `auth` (ação `despacharEmails`), com a API do **Resend**, quando a liderança libera o cadastro.
Segredos da Edge (Supabase → Edge Functions → Secrets), **nunca** no código ou no chat:

| Segredo | Valor |
|---|---|
| `RESEND_API_KEY` | a chave da API do Resend |
| `MAIL_FROM` | ex.: `2Gather <nao-responda@2gather.app.br>`. O domínio precisa estar verificado no Resend |

Sem esses dois segredos, a liberação funciona normalmente e o e-mail fica guardado na fila (`app.outbound_messages`), que é enviada quando eles forem configurados (a rotina diária do keep-alive também tenta enviar).
