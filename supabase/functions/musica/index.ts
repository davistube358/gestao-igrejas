// REP-1: busca de música para o repertório.
// iTunes: nome, artista, álbum, capa e duração. Deezer: BPM (quando existe).
// GetSongBPM: BPM e tom, só se o segredo GETSONGBPM_KEY existir (exige link para getsongbpm.com no app).
// Só recebe o texto da busca; não lê nem grava nada no banco.
const cors = {
  'Access-Control-Allow-Origin': 'https://2gather.app.br',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, 'Content-Type': 'application/json' } });

async function get(url: string, headers: Record<string, string> = {}) {
  try {
    const r = await fetch(url, { headers, signal: AbortSignal.timeout(6000) });
    return r.ok ? await r.json() : null;
  } catch {
    return null;
  }
}
const norm = (s: string) => String(s || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/\(.*?\)|\[.*?\]/g, '').trim();

async function bpmTom(nome: string, artista: string) {
  const out: { bpm?: number; tom?: string; fonte?: string } = {};
  const q = encodeURIComponent(`artist:"${artista}" track:"${norm(nome)}"`);
  const d = await get(`https://api.deezer.com/search?limit=3&q=${q}`);
  for (const t of d?.data ?? []) {
    if (norm(t.title) !== norm(nome)) continue;
    const full = await get(`https://api.deezer.com/track/${Number(t.id)}`);
    if (full?.bpm > 0) { out.bpm = Math.round(full.bpm); out.fonte = 'Deezer'; break; }
  }
  const key = Deno.env.get('GETSONGBPM_KEY');
  if (key) {
    const s = await get(`https://api.getsong.co/search/?type=both&lookup=${encodeURIComponent(`song:${nome} artist:${artista}`)}`, { 'X-API-KEY': key });
    const hit = Array.isArray(s?.search) ? s.search.find((x: any) => norm(x.title) === norm(nome) && norm(x.artist?.name) === norm(artista)) : null;
    if (hit) {
      if (Number(hit.tempo) > 0) { out.bpm = Number(hit.tempo); out.fonte = 'GetSongBPM'; }
      if (hit.key_of) out.tom = String(hit.key_of);
    }
  }
  return out;
}

// posição de popularidade no Deezer (0 quando a música não é encontrada)
async function popularidade(nome: string, artista: string) {
  const d = await get(`https://api.deezer.com/search?limit=3&q=${encodeURIComponent(`artist:"${artista}" track:"${norm(nome)}"`)}`);
  const hit = (d?.data ?? []).find((t: any) => norm(t.title) === norm(nome));
  return Number(hit?.rank) || 0;
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return json({ erro: 'metodo' }, 405);
  // só usuário logado: o token é conferido no Auth (publicada com verify_jwt = false, como as demais)
  const auth = req.headers.get('authorization') || '';
  const user = await get(`${Deno.env.get('SUPABASE_URL')}/auth/v1/user`, { authorization: auth, apikey: Deno.env.get('SUPABASE_ANON_KEY') ?? '' });
  if (!user?.id) return json({ erro: 'sem acesso' }, 401);

  const body = await req.json().catch(() => ({}));
  if (Array.isArray(body.pop)) {
    const l = body.pop.slice(0, 40);
    const ranks: number[] = [];
    for (let i = 0; i < l.length; i += 8) {   // em grupos, para respeitar o limite do Deezer
      ranks.push(...await Promise.all(l.slice(i, i + 8).map((x: any) => popularidade(String(x?.nome || '').slice(0, 200), String(x?.artista || '').slice(0, 200)))));
    }
    return json({ ranks });
  }
  if (body.nome && body.artista) return json(await bpmTom(String(body.nome).slice(0, 200), String(body.artista).slice(0, 200)));

  const q = String(body.q || '').trim().slice(0, 120);
  if (q.length < 3) return json({ itens: [] });
  const r = await get(`https://itunes.apple.com/search?country=br&entity=song&limit=8&term=${encodeURIComponent(q)}`);
  if (!r) return json({ erro: 'A busca está indisponível agora.' }, 502);
  return json({
    itens: (r.results ?? []).map((x: any) => ({
      nome: x.trackName, artista: x.artistName, album: x.collectionName ?? '',
      capa: String(x.artworkUrl100 ?? '').replace('100x100', '300x300'),
      duracao: x.trackTimeMillis ? Math.round(x.trackTimeMillis / 1000) : null,
    })),
  });
});
