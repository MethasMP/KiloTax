// Supabase Edge Function: abr-lookup
// Official Australian Business Register (ABR) ABN & GST registration lookup proxy.
// Deploy: supabase functions deploy abr-lookup
// Secrets: ABR_GUID

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

function isValidAbnMod89(digits: string): boolean {
  if (!/^\d{11}$/.test(digits)) return false;
  const weights = [10, 1, 3, 5, 7, 9, 11, 13, 15, 17, 19];
  let sum = 0;
  for (let i = 0; i < 11; i++) {
    const d = Number(digits[i]) - (i === 0 ? 1 : 0);
    sum += d * weights[i];
  }
  return sum % 89 === 0;
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  const url = new URL(req.url);
  const rawAbn = (url.searchParams.get("abn") ?? "").replace(/\D/g, "");

  if (!isValidAbnMod89(rawAbn)) {
    return new Response(
      JSON.stringify({ error: "Invalid 11-digit Australian Business Number" }),
      {
        status: 400,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  }

  const abrGuid = Deno.env.get("ABR_GUID");
  if (!abrGuid) {
    return new Response(
      JSON.stringify({ error: "ABR_GUID secret is not configured" }),
      {
        status: 503,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  }

  try {
    const abrUrl =
      `https://abr.business.gov.au/json/AbnDetails.aspx?abn=${rawAbn}&guid=${encodeURIComponent(abrGuid)}`;
    const upstream = await fetch(abrUrl, {
      headers: {
        Accept: "application/json",
        "User-Agent": "KiloClaim-ABR-Proxy/1.0 (+https://kiloclaim.com.au)",
      },
      signal: AbortSignal.timeout(5000),
    });

    const rayId = upstream.headers.get("cf-ray");
    const supportId = upstream.headers.get("x-support-id");

    if (!upstream.ok) {
      const errSnippet = (await upstream.text()).slice(0, 300);
      console.error("[abr-lookup] upstream blocked or failed", {
        status: upstream.status,
        rayId,
        supportId,
        body: errSnippet,
      });
      return new Response(
        JSON.stringify({
          error: `ABR upstream returned ${upstream.status}`,
          rayId,
          supportId,
        }),
        {
          status: 502,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    let text = (await upstream.text()).trim();
    if (text.startsWith("callback(") && text.endsWith(")")) {
      text = text.slice("callback(".length, -1).trim();
    }
    const payload = JSON.parse(text);

    if (typeof payload?.Message === "string" && payload.Message.trim().length > 0) {
      console.error("[abr-lookup] upstream returned API message", {
        message: payload.Message,
        rayId,
        supportId,
      });
      return new Response(
        JSON.stringify({
          error: payload.Message,
          rayId,
          supportId,
        }),
        {
          status: 502,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    return new Response(
      JSON.stringify({
        Abn: rawAbn,
        EntityName: payload?.EntityName ?? "",
        AbnStatus: payload?.AbnStatus ?? "",
        Gst: payload?.Gst ?? null,
        isGstRegistered: Boolean(payload?.Gst),
      }),
      {
        status: 200,
        headers: {
          ...corsHeaders,
          "Content-Type": "application/json",
          "Cache-Control": "public, max-age=86400",
        },
      },
    );
  } catch (err) {
    return new Response(
      JSON.stringify({ error: `ABR lookup failed: ${String(err)}` }),
      {
        status: 500,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  }
});
