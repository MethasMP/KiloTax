// Supabase Edge Function: inbound-receipt-email
// Dext/Hubdoc-style Email-Forwarding Webhook for receipts+<user_id>@inbound.kiloclaim.com.au
// Accepts inbound email webhook payloads (Postmark / Resend / Mailgun JSON),
// stores PDF/image attachments in Supabase Storage `receipts` bucket with SHA-256 hash,
// and extracts passive trip hints for Linkt/e-TAG/EastLink tolls & ServiceM8/Tradify/Simpro invoices.
// Deploy: supabase functions deploy inbound-receipt-email
// Secrets: INBOUND_EMAIL_WEBHOOK_SECRET, SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type, x-webhook-secret",
};

type PassiveSourceType =
  | "linkt_toll"
  | "etag_toll"
  | "eastlink_toll"
  | "servicem8_invoice"
  | "tradify_invoice"
  | "simpro_invoice"
  | "receipt_email";

interface PassiveTripHint {
  date?: string;
  routeOrAddress: string;
  amountAud?: number;
  jobRef?: string;
}

function extractUserIdFromRecipient(toAddress: string): string | null {
  const match = toAddress.match(/receipts\+([a-zA-Z0-9_-]{8,64})@/i);
  return match ? match[1] : null;
}

async function sha256Hex(bytes: Uint8Array): Promise<string> {
  const hashBuffer = await crypto.subtle.digest("SHA-256", bytes);
  return Array.from(new Uint8Array(hashBuffer))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

function matchPassiveSource(text: string): PassiveSourceType | null {
  const lower = text.toLowerCase();
  if (
    lower.includes("linkt") ||
    lower.includes("citylink") ||
    lower.includes("transurban")
  ) {
    return "linkt_toll";
  }
  if (lower.includes("eastlink")) {
    return "eastlink_toll";
  }
  if (
    lower.includes("e-tag") ||
    lower.includes("etag") ||
    lower.includes("mye-toll") ||
    lower.includes("myetoll") ||
    lower.includes("e-toll")
  ) {
    return "etag_toll";
  }
  if (lower.includes("servicem8")) {
    return "servicem8_invoice";
  }
  if (lower.includes("tradify")) {
    return "tradify_invoice";
  }
  if (lower.includes("simpro")) {
    return "simpro_invoice";
  }
  return null;
}

function classifyPassiveSource(
  fromAddress: string,
  subject: string,
  textBody: string,
): PassiveSourceType {
  return (
    matchPassiveSource(fromAddress) ??
    matchPassiveSource(subject) ??
    matchPassiveSource(textBody) ??
    "receipt_email"
  );
}

function extractDateToken(text: string): string | undefined {
  const dmy = text.match(/\b(\d{1,2}\/\d{1,2}\/\d{4})\b/);
  if (dmy) return dmy[1];
  const dMonY = text.match(/\b(\d{1,2}\s+[A-Za-z]{3,9}\s+\d{4})\b/);
  if (dMonY) return dMonY[1];
  const iso = text.match(/\b(\d{4}-\d{2}-\d{2})\b/);
  if (iso) return iso[1];
  return undefined;
}

function extractAmountAud(text: string): number | undefined {
  const match = text.match(/(?:AUD\s*)?\$\s?([\d,]+(?:\.\d{1,2})?)/i);
  if (!match) return undefined;
  const parsed = Number.parseFloat(match[1].replace(/,/g, ""));
  return Number.isFinite(parsed) ? parsed : undefined;
}

function extractPassiveTripHints(
  sourceType: PassiveSourceType,
  subject: string,
  textBody: string,
): PassiveTripHint[] {
  const hints: PassiveTripHint[] = [];
  const isToll =
    sourceType === "linkt_toll" ||
    sourceType === "etag_toll" ||
    sourceType === "eastlink_toll";

  if (isToll) {
    const lines = textBody.split(/\r?\n/);
    for (const rawLine of lines) {
      const line = rawLine.trim();
      if (!line) continue;
      const date = extractDateToken(line);
      const amountAud = extractAmountAud(line);
      if (!date || amountAud === undefined) continue;

      const cleanedRoute = line
        .replace(date, "")
        .replace(/(?:AUD\s*)?\$\s?[\d,]+(?:\.\d{1,2})?/i, "")
        .replace(/\|/g, " - ")
        .replace(/\s+/g, " ")
        .replace(/^[-–—:\s]+|[-–—:\s]+$/g, "")
        .trim();

      if (cleanedRoute) {
        hints.push({
          date,
          routeOrAddress: cleanedRoute,
          amountAud,
        });
      }
    }
    return hints;
  }

  const combined = `${subject}\n${textBody}`;
  const jobMatch = combined.match(
    /\b(?:Job|Invoice|INV|Quote|WO)[ \t]*(?:#|No\.?|Number)?[ \t]*[:\-]?[ \t]*([A-Z0-9\-]*\d[A-Z0-9\-]{0,17})\b/i,
  );
  const jobRef = jobMatch ? jobMatch[0].trim() : undefined;

  const addressMatch = textBody.match(
    /^\s*(?:Site\s*Address|Job\s*Address|Service\s*Address|Site|Address|Location|Property)\s*[:\-]\s*(.+?)\s*$/im,
  );
  const routeOrAddress = addressMatch ? addressMatch[1].trim() : "";

  const totalMatch = textBody.match(
    /(?:Total|Amount\s*Due|Balance\s*Due|Invoice\s*Total)\s*[:\-]?\s*(?:AUD\s*)?\$\s?([\d,]+(?:\.\d{1,2})?)/i,
  );
  const amountAud = totalMatch
    ? Number.parseFloat(totalMatch[1].replace(/,/g, ""))
    : extractAmountAud(textBody) ?? extractAmountAud(subject);

  const date = extractDateToken(textBody) ?? extractDateToken(subject);

  if (routeOrAddress || jobRef) {
    hints.push({
      ...(date ? { date } : {}),
      routeOrAddress: routeOrAddress || subject.trim() || "Client Job Site",
      ...(amountAud !== undefined && Number.isFinite(amountAud)
        ? { amountAud }
        : {}),
      ...(jobRef ? { jobRef } : {}),
    });
  }

  return hints;
}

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

  const expectedSecret = Deno.env.get("INBOUND_EMAIL_WEBHOOK_SECRET");
  const providedSecret = req.headers.get("x-webhook-secret") ?? "";
  if (!expectedSecret) {
    return new Response(
      JSON.stringify({ error: "INBOUND_EMAIL_WEBHOOK_SECRET is not configured" }),
      {
        status: 503,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  }
  if (providedSecret !== expectedSecret) {
    return new Response(JSON.stringify({ error: "Unauthorized webhook" }), {
      status: 401,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceRoleKey) {
    return new Response(
      JSON.stringify({ error: "Supabase service credentials not configured" }),
      {
        status: 503,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  }

  try {
    const payload = await req.json();
    const toAddress = String(payload?.To ?? payload?.to ?? "");
    const userId = extractUserIdFromRecipient(toAddress);
    if (!userId) {
      return new Response(
        JSON.stringify({ error: "No valid user alias in recipient address" }),
        {
          status: 400,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    const fromAddress = String(payload?.From ?? payload?.from ?? "");
    const subject = String(payload?.Subject ?? payload?.subject ?? "");
    const textBody = String(
      payload?.TextBody ?? payload?.textBody ?? payload?.text ?? "",
    );

    const sourceType = classifyPassiveSource(fromAddress, subject, textBody);
    const passiveTripHints = extractPassiveTripHints(
      sourceType,
      subject,
      textBody,
    );

    const attachments: Array<Record<string, unknown>> = Array.isArray(
      payload?.Attachments ?? payload?.attachments,
    )
      ? (payload.Attachments ?? payload.attachments)
      : [];

    const supabase = createClient(supabaseUrl, serviceRoleKey);
    const storedFiles: Array<{ path: string; sha256: string; contentType: string }> = [];

    for (const att of attachments) {
      const contentType = String(att?.ContentType ?? att?.contentType ?? "");
      if (
        !contentType.startsWith("image/") &&
        contentType !== "application/pdf"
      ) {
        continue;
      }

      const contentBase64 = String(att?.Content ?? att?.content ?? "");
      if (!contentBase64) continue;

      const binary = Uint8Array.from(atob(contentBase64), (c) =>
        c.charCodeAt(0)
      );
      const hash = await sha256Hex(binary);
      const ext = contentType === "application/pdf" ? "pdf" : "jpg";
      const storagePath = `${userId}/inbound/${hash}.${ext}`;

      const { error: uploadError } = await supabase.storage
        .from("receipts")
        .upload(storagePath, binary, {
          contentType,
          upsert: true,
        });

      if (!uploadError) {
        storedFiles.push({ path: storagePath, sha256: hash, contentType });
      }
    }

    let hintsSidecarPath: string | null = null;
    if (passiveTripHints.length > 0) {
      const sidecarPayload = JSON.stringify({
        userId,
        sourceType,
        from: fromAddress,
        subject,
        receivedAt: new Date().toISOString(),
        passiveTripHints,
      });
      const sidecarBytes = new TextEncoder().encode(sidecarPayload);
      const hintsHash = await sha256Hex(sidecarBytes);
      const storagePath = `${userId}/inbound/hints/${hintsHash}.json`;

      const { error: sidecarError } = await supabase.storage
        .from("receipts")
        .upload(storagePath, sidecarBytes, {
          contentType: "application/json",
          upsert: true,
        });

      if (!sidecarError) {
        hintsSidecarPath = storagePath;
      }
    }

    return new Response(
      JSON.stringify({
        ok: true,
        userId,
        ingestedCount: storedFiles.length,
        files: storedFiles,
        sourceType,
        passiveTripHints,
        ...(hintsSidecarPath ? { hintsPath: hintsSidecarPath } : {}),
      }),
      {
        status: 200,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  } catch (err) {
    return new Response(
      JSON.stringify({ error: `Inbound email processing failed: ${String(err)}` }),
      {
        status: 500,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  }
});
