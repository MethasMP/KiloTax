import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
};

async function sha256Hex(input: string): Promise<string> {
  const bytes = new TextEncoder().encode(input);
  const digest = await crypto.subtle.digest('SHA-256', bytes);
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }

  try {
    const url = new URL(req.url);
    const token = url.searchParams.get('token')?.trim();
    if (!token) {
      return new Response(JSON.stringify({ error: 'Missing share token' }), {
        status: 400,
        headers: { ...corsHeaders, 'Content-Type': 'application/json' },
      });
    }

    const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? '';
    const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';
    if (!supabaseUrl || !serviceRoleKey) {
      return new Response(JSON.stringify({ error: 'Server configuration error' }), {
        status: 500,
        headers: { ...corsHeaders, 'Content-Type': 'application/json' },
      });
    }

    const admin = createClient(supabaseUrl, serviceRoleKey);
    const tokenHash = await sha256Hex(token);

    const { data: shareRow, error: shareError } = await admin
      .from('accountant_share_tokens')
      .select('id, user_id, fy_label, expires_at, revoked_at, created_at')
      .eq('token_hash', tokenHash)
      .maybeSingle();

    if (shareError || !shareRow) {
      return new Response(JSON.stringify({ error: 'Invalid or unknown share token' }), {
        status: 404,
        headers: { ...corsHeaders, 'Content-Type': 'application/json' },
      });
    }

    if (shareRow.revoked_at) {
      return new Response(JSON.stringify({ error: 'Share token has been revoked' }), {
        status: 403,
        headers: { ...corsHeaders, 'Content-Type': 'application/json' },
      });
    }

    if (new Date(shareRow.expires_at).getTime() <= Date.now()) {
      return new Response(JSON.stringify({ error: 'Share token has expired' }), {
        status: 403,
        headers: { ...corsHeaders, 'Content-Type': 'application/json' },
      });
    }

    const [{ data: trips }, { data: expenses }] = await Promise.all([
      admin.from('trips').select('*').eq('user_id', shareRow.user_id),
      admin.from('expenses').select('*').eq('user_id', shareRow.user_id),
    ]);

    const accept = req.headers.get('accept') ?? '';
    const format = url.searchParams.get('format');
    const tripList = trips ?? [];
    const expenseList = expenses ?? [];

    if (format !== 'json' && accept.includes('text/html')) {
      const html = `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width,initial-scale=1" />
  <title>KiloClaim Accountant Pack — ${shareRow.fy_label}</title>
  <style>
    body{font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif;max-width:720px;margin:40px auto;padding:0 20px;color:#111;background:#fafafa}
    .card{background:#fff;border:1px solid #e5e7eb;border-radius:12px;padding:24px;box-shadow:0 1px 3px rgba(0,0,0,.05)}
    .badge{display:inline-block;background:#ecfdf5;color:#065f46;padding:4px 10px;border-radius:999px;font-size:12px;font-weight:600}
    .grid{display:grid;grid-template-columns:1fr 1fr;gap:12px;margin:20px 0}
    .stat{background:#f9fafb;padding:14px;border-radius:8px}
    .stat strong{display:block;font-size:22px}
    a.btn{display:inline-block;background:#111827;color:#fff;text-decoration:none;padding:10px 16px;border-radius:8px;font-weight:600;font-size:14px}
  </style>
</head>
<body>
  <div class="card">
    <span class="badge">Read-Only · Expires ${new Date(shareRow.expires_at).toDateString()}</span>
    <h1>KiloClaim Tax Pack (${shareRow.fy_label})</h1>
    <div class="grid">
      <div class="stat"><span>Logged Trips</span><strong>${tripList.length}</strong></div>
      <div class="stat"><span>Logged Expenses</span><strong>${expenseList.length}</strong></div>
    </div>
    <a class="btn" href="?token=${encodeURIComponent(token)}&format=json" download="kiloclaim-${shareRow.fy_label}.json">Download Tax Pack JSON</a>
  </div>
</body>
</html>`;
      return new Response(html, {
        status: 200,
        headers: { ...corsHeaders, 'Content-Type': 'text/html; charset=utf-8' },
      });
    }

    return new Response(
      JSON.stringify({
        fy_label: shareRow.fy_label,
        expires_at: shareRow.expires_at,
        trips: tripList,
        expenses: expenseList,
      }),
      {
        status: 200,
        headers: { ...corsHeaders, 'Content-Type': 'application/json' },
      },
    );
  } catch (err) {
    return new Response(
      JSON.stringify({ error: err instanceof Error ? err.message : 'Unexpected error' }),
      {
        status: 500,
        headers: { ...corsHeaders, 'Content-Type': 'application/json' },
      },
    );
  }
});
