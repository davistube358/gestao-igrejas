#!/usr/bin/env bash
# 2Gather — check-tokens.sh (v1.3)
# Varredura estática: encontra estilos que fogem do Design System.
# Uso: bash design/scripts/check-tokens.sh [pasta_ou_arquivo]   (padrão: .)
# Saída: lista de ocorrências + código de saída 1 se houver FAIL.
#
# v1.2 — regra de fontes reescrita:
#   * avalia a PRIMEIRA fonte de cada declaração (font-family, font:, fontFamily, font-family="")
#   * aceita: var(--g-font-display|ui), Manrope, Inter, inherit/initial/unset/revert
#   * fallbacks depois da primeira fonte (system-ui, Roboto, sans-serif...) são permitidos
#
# v1.3 — exceções explícitas:
#   * pastas de bibliotecas de terceiros (lib/, vendor/) ficam fora da varredura
#   * a linha que contém o marcador  ds-exception: <motivo>  é ignorada (o motivo é obrigatório)
#   * a seção final lista todas as exceções marcadas, para revisão

ROOT="${1:-.}"
EXCLUDE=(--exclude-dir=node_modules --exclude-dir=.git --exclude-dir=design --exclude-dir=dist --exclude-dir=build --exclude-dir=_qa --exclude-dir=lib --exclude-dir=vendor)
FILES=(--include=*.html --include=*.htm --include=*.css --include=*.js --include=*.jsx --include=*.ts --include=*.tsx --include=*.gs --include=*.svg)
FAIL=0

section() { printf '\n\033[1m%s\033[0m\n' "$1"; }
pass()    { printf '\033[32m[PASS]\033[0m %s\n' "$1"; }
report() { # $1=titulo $2=nivel $3=saida
  if [ -n "$3" ]; then
    section "[$2] $1 ($(printf '%s\n' "$3" | wc -l) ocorrências)"; printf '%s\n' "$3" | head -200
    [ "$2" = "FAIL" ] && FAIL=1
  else
    pass "$1"
  fi
}
# v1.3: descarta ocorrências cuja linha de origem tem o marcador "ds-exception: <motivo>"
skip_marked() {
  local keys
  if [ -f "$ROOT" ]; then keys=$(grep -nE 'ds-exception: *[^ ]' "$ROOT" 2>/dev/null | cut -d: -f1)
  else keys=$(grep -RnE "${EXCLUDE[@]}" "${FILES[@]}" 'ds-exception: *[^ ]' "$ROOT" 2>/dev/null | cut -d: -f1,2); fi
  [ -z "$keys" ] && { cat; return; }
  awk -v single="$([ -f "$ROOT" ] && echo 1)" 'NR==FNR { k[$0]=1; next }
    { split($0, p, ":"); key = single ? p[1] : p[1] ":" p[2]; if (!(key in k)) print }' <(printf '%s\n' "$keys") -
}
scan() { grep -RnoE "${EXCLUDE[@]}" "${FILES[@]}" "$1" "$ROOT" 2>/dev/null | grep -v 'tokens\.css:' | skip_marked; }
check() { report "$1" "$3" "$(scan "$2")"; }

# ---------- Cores ----------
check "Cores HEX literais (use var(--g-*))"   '(^|[^&A-Za-z0-9_-])#[0-9a-fA-F]{6}\b|[:( ,]#[0-9a-fA-F]{3}\b'   FAIL
check "Cores rgb()/hsl() literais"            '(rgb|rgba|hsl|hsla)\([^)v]*\)'                                   FAIL
check "Estilos inline com cor"                'style="[^"]*(color|background)[^"]*#'                            FAIL

# ---------- Fontes (v1.2) ----------
OK_FIRST="^(var\(--g-font-(display|ui)\)|['\"]?(Manrope|Inter)['\"]?|inherit|initial|unset|revert)([ ,;]|$)"
fonts_bad=$(
  {
    # font-family: X, ...   |  font-family="X, ..."  |  fontFamily: 'X, ...'
    scan "(font-family|fontFamily)[\"']?\s*[:=]\s*[^;}>]+" | while IFS= read -r line; do
      val=$(printf '%s' "$line" | sed -E "s/.*(font-family|fontFamily)[\"']?[[:space:]]*[:=][[:space:]]*//; s/^[\"'\`]//")
      first=$(printf '%s' "$val" | cut -d, -f1 | sed -E "s/^[[:space:]\"'\`]+//; s/[[:space:]\"'\`]+\$//")
      printf '%s' "$first" | grep -qE "$OK_FIRST" || printf '%s\n' "$line"
    done
    # font: <estilo/peso/tamanho> X  (shorthand) — exige var(--g-font-*) ou Manrope/Inter
    scan "(^|[^-a-zA-Z])font\s*:\s*[^;}]+" | grep -vE "font\s*:\s*(inherit|initial|unset|revert)\b" \
      | grep -vE "var\(--g-font-(display|ui)\)|Manrope|Inter" | grep -E "[0-9.]+(px|rem|em|%)\s*(/\s*[0-9.]+(px|rem|em|%)?)?\s+[\"'A-Za-z]"
  } | sort -u
)
report "Fontes fora do padrão (1ª fonte deve ser Manrope/Inter ou var(--g-font-*))" FAIL "$fonts_bad"

# ---------- Outros ----------
check "Gradientes"                                     '(linear|radial|conic)-gradient'                                 FAIL
check "Texto branco em botão coral"                    'g-btn--primary[^>]*color:\s*(#fff|white)'                      FAIL
check "Classes de UI antigas sem prefixo g- (revisar)"  'class="([^"]* )?(btn|button|card|badge|input|table)( [^"]*)?"' WARN
check "!important (revisar)"                           '!important'                                                     WARN
check "Raios em px literais (use --g-r-*)"             'border-radius:\s*[0-9]+px'                                      WARN
check "Sombras literais (use --g-shadow)"              'box-shadow:\s*[0-9]'                                            WARN
check "Emojis como ícone de UI"                        '(📅|👤|👥|💰|🔔|📊|✅)'                                         WARN

# ---------- Exceções marcadas (v1.3) ----------
EXC=$(grep -RnE "${EXCLUDE[@]}" "${FILES[@]}" 'ds-exception: *[^ ]' "$ROOT" 2>/dev/null | sed -E 's/^([^:]*:[0-9]+:).*ds-exception: *([^*]*).*/ /' )
[ -n "$EXC" ] && { section "[INFO] Exceções marcadas com ds-exception ($(printf '%s
' "$EXC" | wc -l))"; printf '%s
' "$EXC"; }

# ---------- Carregamento ----------
grep -RqlE "${EXCLUDE[@]}" --include=*.html 'tokens\.css' "$ROOT" && pass "tokens.css referenciado" || { section "[FAIL] tokens.css não referenciado em nenhum HTML"; FAIL=1; }
grep -RqlE "${EXCLUDE[@]}" --include=*.html 'family=Manrope' "$ROOT" && grep -RqlE "${EXCLUDE[@]}" --include=*.html 'family=Inter|&family=Inter' "$ROOT" \
  && pass "Manrope e Inter carregadas (Google Fonts)" || { section "[FAIL] Google Fonts (Manrope e Inter) não carregadas"; FAIL=1; }

echo
[ $FAIL -eq 0 ] && echo "RESULTADO: APROVADO" || echo "RESULTADO: REPROVADO — corrija os itens [FAIL]"
exit $FAIL

