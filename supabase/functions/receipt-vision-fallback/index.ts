// Supabase Edge Function: receipt-vision-fallback
// Tier-2 Multimodal Vision LLM fallback for damaged/faded Australian thermal receipts.
// Deploy: supabase functions deploy receipt-vision-fallback
// Secrets: GEMINI_API_KEY

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  if (req.method !== "POST") {
    return new Response(JSON.stringify({ error: "Method not allowed" }), {
      status: 405,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }

  const geminiApiKey = Deno.env.get("GEMINI_API_KEY");
  if (!geminiApiKey) {
    return new Response(
      JSON.stringify({ error: "GEMINI_API_KEY secret is not configured" }),
      {
        status: 503,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  }

  try {
    const body = await req.json();
    const imageBase64 = typeof body?.imageBase64 === "string"
      ? body.imageBase64.trim()
      : "";
    const mimeType = typeof body?.mimeType === "string"
      ? body.mimeType
      : "image/jpeg";

    if (!imageBase64 || imageBase64.length > 10_000_000) {
      return new Response(
        JSON.stringify({ error: "Invalid or oversized imageBase64 payload" }),
        {
          status: 400,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    const prompt =
      `You are an Australian ATO tax-invoice parser. Extract structured fields from this receipt image.
Return ONLY valid JSON with keys:
- merchant (string)
- abn (string, 11 digits formatted XX XXX XXX XXX or empty string)
- total (number, final AUD total paid)
- gst (number or null, GST component if shown)
- date (string YYYY-MM-DD or null)
- currency (string, e.g. "AUD")
- invoiceNumber (string or null)
- category (one of: "fuel", "rego", "insurance", "servicing_tyres", "tolls_parking", "tools_materials", "interest", "other_business")
- hasMixedItems (boolean, true if snacks/drinks/coffee/personal groceries are mixed with work/fuel items)
- confidence (number 0.0 to 1.0)
- lineItems (array of {description: string, amount: number, isPersonal: boolean})`;

    const geminiUrl =
      `https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent?key=${encodeURIComponent(geminiApiKey)}`;

    const upstream = await fetch(geminiUrl, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        contents: [
          {
            parts: [
              { text: prompt },
              {
                inlineData: {
                  mimeType,
                  data: imageBase64,
                },
              },
            ],
          },
        ],
        generationConfig: {
          temperature: 0.1,
          responseMimeType: "application/json",
        },
      }),
    });

    if (!upstream.ok) {
      return new Response(
        JSON.stringify({ error: `Vision provider returned ${upstream.status}` }),
        {
          status: 502,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    const data = await upstream.json();
    const rawText = data?.candidates?.[0]?.content?.parts?.[0]?.text ?? "";
    const parsed = JSON.parse(rawText);

    return new Response(JSON.stringify(parsed), {
      status: 200,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  } catch (err) {
    return new Response(
      JSON.stringify({ error: `Vision parsing failed: ${String(err)}` }),
      {
        status: 500,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  }
});
