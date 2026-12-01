/* 2Gather v39 P1.2 - configuracao publica Supabase-only */
window.V39_CONFIG=Object.freeze({
  supabaseUrl:'https://kybrwsxvdbwjtwakczyj.supabase.co',
  supabaseAnonKey:'sb_publishable_eYAiKCusJIf-mBLiXflj1w_lQw6ALW1',
  churchId:'51ee3c29-8b22-4492-a2ee-b3d7969f5426',
  publicGrowthGroupsRpc:'v39_public_growth_groups',
  publicPrivacyPolicyRpc:'v39_get_public_privacy_policy'
});
window.APP_CONFIG=Object.assign(window.APP_CONFIG||{}, {
  appUrl:'https://2gather.app.br/app/',   // LANDING-1: app em /app/; a raiz do domínio é a página de apresentação. www redireciona para a raiz
  origens:['https://2gather.app.br','https://www.2gather.app.br','https://2gather-e1f.pages.dev'],
  supabaseUrl:window.V39_CONFIG.supabaseUrl,
  supabaseAnonKey:window.V39_CONFIG.supabaseAnonKey,
  version:39,
  build:'P1.2'
});
