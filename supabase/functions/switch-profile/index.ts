// Switch Profile: moves the app between a person's own account and their
// business accounts (see migrations/20261118140000_business_accounts.sql and
// migrations/20261201100000_multiple_businesses.sql).
//
// A person can have up to 5 businesses, one account each.
//
// POST { "to": "business", "business_id": "<application id>" }
//        called by the person (owner) or by one of their other business
//        accounts. Without business_id (older apps) it is the first business.
// POST { "to": "individual" } called by a business account
// POST { "to": "prepare" }    creates the accounts of all approved businesses
//                             ahead of time (called by the owner)
//
// The answer is a one-time sign-in token for the other account
// ({ token_hash }), which the app exchanges with verifyOTP(type: magiclink).
// When the owner has no email address (phone sign-in), going back answers
// { restore: true } and the app restores the session it kept on the device.
//
// A business account has no password and is never signed into any other way:
// only its owner, signed in, can get a token for it.
import { createClient } from "jsr:@supabase/supabase-js@2";

const MAX_BUSINESSES = 5;

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function reply(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}

const admin = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  { auth: { persistSession: false, autoRefreshToken: false } },
);

/** A one-time sign-in token for [email] (nothing is sent by email). */
async function tokenFor(email: string) {
  const { data, error } = await admin.auth.admin.generateLink({
    type: "magiclink",
    email,
  });
  if (error || !data?.properties?.hashed_token) {
    throw new Error(error?.message ?? "Could not prepare the sign-in.");
  }
  return { token_hash: data.properties.hashed_token, user_id: data.user?.id };
}

/**
 * The sign-in address of a NEW business account: internal, never emailed.
 * Accounts made before several businesses were allowed keep the address they
 * were created with (it is read back from their auth user).
 */
function newBusinessEmail(submissionId: string) {
  return `business-${submissionId}@accounts.towris.invalid`;
}

/** The sign-in address of an existing account. */
async function emailOfUser(userId: string): Promise<string> {
  const { data, error } = await admin.auth.admin.getUserById(userId);
  if (error || !data?.user?.email) {
    throw error ?? new Error("Business account not found.");
  }
  return data.user.email;
}

/** The owner's approved businesses (Get Involved applications), oldest first. */
async function approvedBusinesses(ownerId: string): Promise<{ id: string }[]> {
  const { data, error } = await admin
    .schema("services")
    .from("get_involved_submissions")
    .select("id")
    .eq("user_id", ownerId)
    .eq("status", "approved")
    .order("created_at", { ascending: true })
    .order("id", { ascending: true })
    .limit(MAX_BUSINESSES);
  if (error) throw error;
  return data ?? [];
}

/**
 * Creates the account for one business the first time (auth user, then its
 * profile, wallets, address, ...) and returns the account's user id.
 */
async function ensureBusinessAccount(
  ownerId: string,
  submissionId: string,
): Promise<string> {
  const { data: existing } = await admin
    .from("business_account")
    .select("business_user_id")
    .eq("submission_id", submissionId)
    .maybeSingle();
  if (existing) return existing.business_user_id as string;

  const email = newBusinessEmail(submissionId);
  const created = await admin.auth.admin.createUser({
    email,
    email_confirm: true,
    app_metadata: { business_of: ownerId, submission_id: submissionId },
  });
  let businessUserId = created.data?.user?.id;
  if (created.error) {
    // A retry after a half-finished first attempt: the user is already there.
    if (!/already|registered|exists/i.test(created.error.message)) throw created.error;
    businessUserId = (await tokenFor(email)).user_id;
  }
  const { data: accountId, error } = await admin.rpc("provision_business_account", {
    _owner: ownerId,
    _business_user_id: businessUserId,
    _submission_id: submissionId,
  });
  if (error) throw error;
  return (accountId as string | null) ?? businessUserId!;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return reply({ error: "Use POST." }, 405);

  const jwt = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  const { data: who, error: whoError } = await admin.auth.getUser(jwt);
  const caller = who?.user;
  if (whoError || !caller) return reply({ error: "Please sign in again." }, 401);

  let to = "";
  let businessId: string | null = null;
  try {
    const body = await req.json();
    to = String(body?.to ?? "").toLowerCase();
    businessId = body?.business_id ? String(body.business_id) : null;
  } catch (_) {
    // handled below
  }

  try {
    // Is the caller a business account? Then its owner is the person.
    const { data: link } = await admin
      .from("business_account")
      .select("owner_user_id, submission_id")
      .eq("business_user_id", caller.id)
      .maybeSingle();
    const callerIsBusiness = !!link;
    const ownerId: string = link?.owner_user_id ?? caller.id;

    if (to === "prepare") {
      // The person's own account makes sure every approved business has its
      // account, so the first real switch does not wait for it.
      if (callerIsBusiness) return reply({ ok: true });
      for (const business of await approvedBusinesses(ownerId)) {
        await ensureBusinessAccount(ownerId, business.id);
      }
      return reply({ ok: true });
    }

    if (to === "business") {
      const businesses = await approvedBusinesses(ownerId);
      if (businesses.length === 0) {
        return reply({
          error: "Your business profile is available once your Get Involved application is approved.",
        }, 403);
      }
      // No business named (older apps): the first one.
      const target = businessId
        ? businesses.find((b) => b.id === businessId)
        : businesses[0];
      if (!target) return reply({ error: "That business was not found." }, 404);

      if (callerIsBusiness && link?.submission_id === target.id) {
        return reply({ error: "You are already using this business profile." }, 409);
      }

      const accountId = await ensureBusinessAccount(ownerId, target.id);
      const token = await tokenFor(await emailOfUser(accountId));
      return reply({ token_hash: token.token_hash });
    }

    if (to === "individual") {
      if (!callerIsBusiness) {
        return reply({ error: "You are already using your individual profile." }, 409);
      }
      const { data: owner, error: ownerError } = await admin.auth.admin.getUserById(ownerId);
      if (ownerError || !owner?.user) throw ownerError ?? new Error("Owner not found.");
      if (!owner.user.email) return reply({ restore: true });
      const token = await tokenFor(owner.user.email);
      return reply({ token_hash: token.token_hash });
    }

    return reply({ error: "Choose the business or the individual profile." }, 422);
  } catch (e) {
    console.error("switch-profile", e);
    const message = e instanceof Error ? e.message : String((e as { message?: string })?.message ?? e);
    return reply({ error: message || "Could not switch profiles." }, 500);
  }
});
