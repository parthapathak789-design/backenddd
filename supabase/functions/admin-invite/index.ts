import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
const publishableKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const allowedOrigins = (Deno.env.get("ALLOWED_ORIGINS") ?? "")
  .split(",")
  .map((origin) => origin.trim())
  .filter(Boolean);

function jsonResponse(body: unknown, status: number, origin: string | null): Response {
  const headers = new Headers({ "Content-Type": "application/json" });
  if (origin && allowedOrigins.includes(origin)) {
    headers.set("Access-Control-Allow-Origin", origin);
    headers.set("Vary", "Origin");
  }
  return new Response(JSON.stringify(body), { status, headers });
}

Deno.serve(async (request: Request) => {
  const origin = request.headers.get("Origin");
  if (request.method === "OPTIONS") {
    if (!origin || !allowedOrigins.includes(origin)) {
      return jsonResponse({ error: "Origin is not allowed." }, 403, null);
    }
    return new Response("ok", {
      headers: {
        "Access-Control-Allow-Origin": origin,
        "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
        "Access-Control-Allow-Methods": "POST, OPTIONS",
        "Vary": "Origin",
      },
    });
  }
  if (request.method !== "POST") {
    return jsonResponse({ error: "Method not allowed." }, 405, origin);
  }
  if (origin && !allowedOrigins.includes(origin)) {
    return jsonResponse({ error: "Origin is not allowed." }, 403, null);
  }
  if (!supabaseUrl || !publishableKey || !serviceRoleKey) {
    console.error("Supabase invitation function is missing required server secrets.");
    return jsonResponse({ error: "Invitation service is not configured." }, 500, origin);
  }

  const authorization = request.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) {
    return jsonResponse({ error: "A signed-in administrator session is required." }, 401, origin);
  }

  const userClient = createClient(supabaseUrl, publishableKey, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: userData, error: userError } = await userClient.auth.getUser();
  if (userError || !userData.user) {
    return jsonResponse({ error: "Administrator session is invalid or expired." }, 401, origin);
  }

  let body: { email?: string; role_id?: string; company_id?: string | null };
  try {
    body = await request.json();
  } catch {
    return jsonResponse({ error: "Request body must be valid JSON." }, 400, origin);
  }

  const email = body.email?.trim().toLowerCase();
  const roleId = body.role_id;
  const companyId = body.company_id ?? null;
  if (!email || email.length > 320 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) || !roleId) {
    return jsonResponse({ error: "Provide a valid email address and role." }, 400, origin);
  }

  const { data: existingUser, error: lookupError } = await userClient.rpc("admin_find_user", {
    p_email: email,
  });
  if (lookupError) {
    return jsonResponse({ error: lookupError.message }, 403, origin);
  }

  if (existingUser) {
    if (!existingUser.email_verified) {
      return jsonResponse({ error: "That account must verify its email before administrator access can be granted." }, 409, origin);
    }
    const { data, error } = await userClient.rpc("admin_assign_role", {
      p_email: email,
      p_role_id: roleId,
      p_company_id: companyId,
    });
    if (error) return jsonResponse({ error: error.message }, 403, origin);
    return jsonResponse({ status: "assigned", assignment: data }, 200, origin);
  }

  const { data: invitation, error: invitationError } = await userClient.rpc("admin_create_invitation", {
    p_email: email,
    p_role_id: roleId,
    p_company_id: companyId,
  });
  if (invitationError) {
    return jsonResponse({ error: invitationError.message }, 403, origin);
  }

  const serviceClient = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const redirectTo = `${origin || Deno.env.get("APP_ORIGIN") || ""}/auth/callback`;
  const { error: sendError } = await serviceClient.auth.admin.inviteUserByEmail(email, { redirectTo });
  if (sendError) {
    const { error: revokeError } = await userClient.rpc("admin_revoke_invitation", {
      p_invitation_id: invitation.id,
    });
    if (revokeError) console.error("Failed to revoke invitation after email delivery failure.", revokeError.message);
    return jsonResponse({ error: sendError.message }, 502, origin);
  }

  return jsonResponse({ status: "invited", invitation }, 201, origin);
});
