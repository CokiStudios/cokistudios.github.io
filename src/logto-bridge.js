//
//  src/logto-bridge.js
//  Coki Studios CS ID — Logto OIDC <-> Supabase UUID Token Bridge (Cloudflare Workers)
//  Español / English — Preserves existing Supabase UUIDs, RLS policies, Forkar & CSMS sessions
//

const LOGTO_TENANT_ID = "lz8zq0";
const LOGTO_ENDPOINT = "https://lz8zq0.logto.app";
const LOGTO_ISSUER = "https://lz8zq0.logto.app/oidc";
const LOGTO_JWKS_URL = "https://lz8zq0.logto.app/oidc/jwks";
const LOGTO_USERINFO_URL = "https://lz8zq0.logto.app/oidc/me";

const LOGTO_WEB_APP_ID = "ys4w316cm3gankto8ey9l";
const LOGTO_APPLE_APP_ID = "hpfvd713gykmase1zikrz";

const DEFAULT_SUPABASE_URL = "https://cmkumxprmmhuinxfppxl.supabase.co";
const DEFAULT_SUPABASE_ANON_KEY = "sb_publishable_DTeo6ttcqArlWidsQPN46g_Xl2yhD59";

// Namespace UUID for deterministic RFC 4122 UUIDv5 fallback when admin provisioning is unavailable
const CSID_UUID_NAMESPACE = "6ba7b810-9dad-11d1-80b4-00c04fd430c8";

function base64UrlToUint8Array(b64url) {
  const padded = b64url.replace(/-/g, "+").replace(/_/g, "/") + "===".slice((b64url.length + 3) % 4);
  const binary = atob(padded);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes;
}

function uint8ArrayToBase64Url(bytes) {
  let binary = "";
  for (let i = 0; i < bytes.length; i++) {
    binary += String.fromCharCode(bytes[i]);
  }
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function encodeJsonBase64Url(obj) {
  return uint8ArrayToBase64Url(new TextEncoder().encode(JSON.stringify(obj)));
}

function decodeJwtParts(token) {
  const parts = String(token || "").trim().split(".");
  if (parts.length !== 3) {
    throw new Error("Malformed JWT format");
  }
  const header = JSON.parse(new TextDecoder().decode(base64UrlToUint8Array(parts[0])));
  const payload = JSON.parse(new TextDecoder().decode(base64UrlToUint8Array(parts[1])));
  const signature = base64UrlToUint8Array(parts[2]);
  const signingInput = new TextEncoder().encode(`${parts[0]}.${parts[1]}`);
  return { header, payload, signature, signingInput };
}

function resolveSubtleVerifyParams(alg, crv) {
  switch (alg) {
    case "ES256":
      return {
        importAlg: { name: "ECDSA", namedCurve: crv || "P-256" },
        verifyAlg: { name: "ECDSA", hash: "SHA-256" }
      };
    case "ES384":
      return {
        importAlg: { name: "ECDSA", namedCurve: crv || "P-384" },
        verifyAlg: { name: "ECDSA", hash: "SHA-384" }
      };
    case "ES512":
      return {
        importAlg: { name: "ECDSA", namedCurve: crv || "P-521" },
        verifyAlg: { name: "ECDSA", hash: "SHA-512" }
      };
    case "RS256":
      return {
        importAlg: { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
        verifyAlg: { name: "RSASSA-PKCS1-v1_5" }
      };
    case "RS384":
      return {
        importAlg: { name: "RSASSA-PKCS1-v1_5", hash: "SHA-384" },
        verifyAlg: { name: "RSASSA-PKCS1-v1_5" }
      };
    case "RS512":
      return {
        importAlg: { name: "RSASSA-PKCS1-v1_5", hash: "SHA-512" },
        verifyAlg: { name: "RSASSA-PKCS1-v1_5" }
      };
    default:
      throw new Error(`Unsupported JWS algorithm: ${alg}`);
  }
}

async function fetchLogtoJwks(forceRefresh = false) {
  const cacheKey = new Request("https://jwks-cache.cokistudios.internal/logto-lz8zq0");
  if (!forceRefresh && typeof caches !== "undefined" && caches.default) {
    const cached = await caches.default.match(cacheKey);
    if (cached) {
      return await cached.json();
    }
  }

  const res = await fetch(LOGTO_JWKS_URL, {
    headers: { Accept: "application/json" }
  });
  if (!res.ok) {
    throw new Error(`Failed to fetch Logto JWKS (${res.status})`);
  }
  const jwks = await res.json();
  if (typeof caches !== "undefined" && caches.default) {
    const cacheRes = new Response(JSON.stringify(jwks), {
      headers: {
        "Content-Type": "application/json",
        "Cache-Control": "public, max-age=3600"
      }
    });
    await caches.default.put(cacheKey, cacheRes).catch(() => {});
  }
  return jwks;
}

function getAllowedAppIds(env) {
  const allowed = new Set([LOGTO_WEB_APP_ID, LOGTO_APPLE_APP_ID]);
  const extra = (env && env.LOGTO_EXTRA_APP_IDS) ? String(env.LOGTO_EXTRA_APP_IDS) : "";
  for (const item of extra.split(",")) {
    const trimmed = item.trim();
    if (trimmed) allowed.add(trimmed);
  }
  return allowed;
}

async function verifyLogtoIdToken(idToken, env) {
  const { header, payload, signature, signingInput } = decodeJwtParts(idToken);
  if (!header.alg || header.alg === "none") {
    throw new Error("Invalid JWT signing algorithm");
  }

  let jwks = await fetchLogtoJwks(false);
  let jwk = Array.isArray(jwks.keys)
    ? jwks.keys.find((k) => (!header.kid || k.kid === header.kid) && (k.use === "sig" || !k.use))
    : null;

  if (!jwk) {
    jwks = await fetchLogtoJwks(true);
    jwk = Array.isArray(jwks.keys)
      ? jwks.keys.find((k) => (!header.kid || k.kid === header.kid) && (k.use === "sig" || !k.use))
      : null;
  }

  if (!jwk) {
    throw new Error("Matching JWK signing key not found for Logto token");
  }

  const { importAlg, verifyAlg } = resolveSubtleVerifyParams(header.alg, jwk.crv);
  const cleanJwk = { ...jwk };
  delete cleanJwk.alg;
  delete cleanJwk.use;
  delete cleanJwk.key_ops;

  const cryptoKey = await crypto.subtle.importKey("jwk", cleanJwk, importAlg, false, ["verify"]);
  const isValid = await crypto.subtle.verify(verifyAlg, cryptoKey, signature, signingInput);
  if (!isValid) {
    throw new Error("Invalid Logto JWT cryptographic signature");
  }

  const expectedIssuer = (env && env.LOGTO_ISSUER) ? String(env.LOGTO_ISSUER) : LOGTO_ISSUER;
  if (payload.iss !== expectedIssuer) {
    throw new Error(`Unexpected token issuer: ${payload.iss}`);
  }

  const allowedAudiences = getAllowedAppIds(env);
  const audList = Array.isArray(payload.aud) ? payload.aud : [payload.aud];
  if (!audList.some((aud) => allowedAudiences.has(aud))) {
    throw new Error("Token audience is not authorized for Coki Studios CS ID");
  }

  const nowSec = Math.floor(Date.now() / 1000);
  if (typeof payload.exp !== "number" || payload.exp < nowSec - 30) {
    throw new Error("Logto token has expired");
  }
  if (typeof payload.iat === "number" && payload.iat > nowSec + 180) {
    throw new Error("Logto token issued-at timestamp is invalid");
  }
  if (!payload.sub || typeof payload.sub !== "string") {
    throw new Error("Logto token missing subject (sub)");
  }

  return payload;
}

async function fetchLogtoUserInfo(accessToken) {
  if (!accessToken) return null;
  const res = await fetch(LOGTO_USERINFO_URL, {
    headers: {
      Authorization: `Bearer ${accessToken}`,
      Accept: "application/json"
    }
  });
  if (!res.ok) return null;
  return await res.json().catch(() => null);
}

async function deterministicUuidV5(name) {
  const hex = CSID_UUID_NAMESPACE.replace(/-/g, "");
  const nsBytes = new Uint8Array(16);
  for (let i = 0; i < 16; i++) {
    nsBytes[i] = parseInt(hex.slice(i * 2, i * 2 + 2), 16);
  }
  const nameBytes = new TextEncoder().encode(`csid:logto:${name}`);
  const combined = new Uint8Array(nsBytes.length + nameBytes.length);
  combined.set(nsBytes, 0);
  combined.set(nameBytes, nsBytes.length);

  const hashBuffer = await crypto.subtle.digest("SHA-1", combined);
  const bytes = new Uint8Array(hashBuffer.slice(0, 16));
  bytes[6] = (bytes[6] & 0x0f) | 0x50; // version 5
  bytes[8] = (bytes[8] & 0x3f) | 0x80; // RFC 4122 variant

  const toHex = Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join("");
  return `${toHex.slice(0, 8)}-${toHex.slice(8, 12)}-${toHex.slice(12, 16)}-${toHex.slice(16, 20)}-${toHex.slice(20, 32)}`;
}

async function signSupabaseHs256Jwt(payload, jwtSecret) {
  const headerB64 = encodeJsonBase64Url({ alg: "HS256", typ: "JWT" });
  const payloadB64 = encodeJsonBase64Url(payload);
  const signingInput = new TextEncoder().encode(`${headerB64}.${payloadB64}`);

  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(jwtSecret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"]
  );
  const sigBuffer = await crypto.subtle.sign("HMAC", key, signingInput);
  const sigB64 = uint8ArrayToBase64Url(new Uint8Array(sigBuffer));
  return `${headerB64}.${payloadB64}.${sigB64}`;
}

async function resolveAndMintSupabaseSession({ logtoSub, email, fullName, avatarUrl, env }) {
  const supabaseUrl = (env && env.SUPABASE_URL) || DEFAULT_SUPABASE_URL;
  const supabaseAnonKey = (env && env.SUPABASE_ANON_KEY) || DEFAULT_SUPABASE_ANON_KEY;
  const serviceRoleKey = env && env.SUPABASE_SERVICE_ROLE_KEY ? String(env.SUPABASE_SERVICE_ROLE_KEY).trim() : "";
  const jwtSecret = env && env.SUPABASE_JWT_SECRET ? String(env.SUPABASE_JWT_SECRET).trim() : "";

  const normalizedEmail = (email || `${logtoSub.toLowerCase()}@csid.cokistudios.com`).trim().toLowerCase();
  const displayName = (fullName || normalizedEmail.split("@")[0] || "Miembro CS").trim();

  let resolvedUuid = null;
  let nativeSession = null;

  // 1. If Service Role / Secret Key (sb_secret_... or eyJ...) is available, resolve/link permanent Supabase UUID cleanly
  if (serviceRoleKey) {
    const isOpaqueSecretKey = serviceRoleKey.startsWith("sb_secret_");
    const adminHeaders = {
      apikey: serviceRoleKey,
      ...(isOpaqueSecretKey ? {} : { Authorization: `Bearer ${serviceRoleKey}` }),
      "User-Agent": "CokiStudios-CSID-EdgeBridge/2.0",
      "Content-Type": "application/json"
    };

    // 1a. Fast path: lookup existing link in cs_logto_identities
    const linkLookupRes = await fetch(
      `${supabaseUrl}/rest/v1/cs_logto_identities?select=supabase_user_id,email&logto_sub=eq.${encodeURIComponent(logtoSub)}&limit=1`,
      { headers: adminHeaders }
    ).catch(() => null);

    if (linkLookupRes && linkLookupRes.ok) {
      const rows = await linkLookupRes.json().catch(() => []);
      if (Array.isArray(rows) && rows.length > 0 && rows[0].supabase_user_id) {
        resolvedUuid = rows[0].supabase_user_id;
      }
    }

    // 1b. Generate magic link via GoTrue Admin API:
    //     - Automatically finds existing Supabase user by email (preserving their exact UUID, posts, chats & eco stats!)
    //     - Or provisions a confirmed auth.users record if this is a brand-new CS ID user
    //     - Also yields hashed_token so we can mint a native Supabase session even if SUPABASE_JWT_SECRET is unset!
    if (!resolvedUuid || !jwtSecret) {
      const genLinkRes = await fetch(`${supabaseUrl}/auth/v1/admin/generate_link`, {
        method: "POST",
        headers: adminHeaders,
        body: JSON.stringify({
          type: "magiclink",
          email: normalizedEmail,
          data: {
            full_name: displayName,
            name: displayName,
            avatar_url: avatarUrl || null,
            company: "Coki Studios",
            role: "user",
            logto_sub: logtoSub,
            provider: "logto"
          }
        })
      }).catch(() => null);

      if (genLinkRes && genLinkRes.ok) {
        const linkData = await genLinkRes.json().catch(() => null);
        const userObj = linkData?.user || linkData;
        if (!resolvedUuid && userObj?.id) {
          resolvedUuid = userObj.id;
        }
        const hashedToken = linkData?.properties?.hashed_token || linkData?.hashed_token;
        if (!jwtSecret && hashedToken) {
          const verifyRes = await fetch(`${supabaseUrl}/auth/v1/verify`, {
            method: "POST",
            headers: {
              apikey: supabaseAnonKey,
              "Content-Type": "application/json"
            },
            body: JSON.stringify({
              type: "magiclink",
              token_hash: hashedToken
            })
          }).catch(() => null);

          if (verifyRes && verifyRes.ok) {
            nativeSession = await verifyRes.json().catch(() => null);
            if (!resolvedUuid && nativeSession?.user?.id) {
              resolvedUuid = nativeSession.user.id;
            }
          }
        }
      }
    }

    // 1c. Persist mapping in cs_logto_identities (idempotent upsert)
    if (resolvedUuid) {
      await fetch(`${supabaseUrl}/rest/v1/cs_logto_identities?on_conflict=logto_sub`, {
        method: "POST",
        headers: {
          ...adminHeaders,
          Prefer: "resolution=merge-duplicates,return=minimal"
        },
        body: JSON.stringify({
          logto_sub: logtoSub,
          supabase_user_id: resolvedUuid,
          email: normalizedEmail,
          full_name: displayName,
          avatar_url: avatarUrl || null,
          provider: "logto",
          updated_at: new Date().toISOString()
        })
      }).catch(() => {});
    }
  }

  // 2. Fallback UUID preservation via public user_device_hashes lookup (by email) or deterministic UUIDv5
  if (!resolvedUuid) {
    const hashLookupRes = await fetch(
      `${supabaseUrl}/rest/v1/user_device_hashes?select=user_id&user_email=eq.${encodeURIComponent(normalizedEmail)}&limit=1`,
      {
        headers: {
          apikey: supabaseAnonKey,
          ...(supabaseAnonKey.startsWith("sb_") ? {} : { Authorization: `Bearer ${supabaseAnonKey}` })
        }
      }
    ).catch(() => null);

    if (hashLookupRes && hashLookupRes.ok) {
      const hashRows = await hashLookupRes.json().catch(() => []);
      if (Array.isArray(hashRows) && hashRows.length > 0 && hashRows[0].user_id) {
        resolvedUuid = hashRows[0].user_id;
      }
    }
  }

  if (!resolvedUuid) {
    resolvedUuid = await deterministicUuidV5(logtoSub);
  }

  const userMetadata = {
    full_name: displayName,
    name: displayName,
    avatar_url: avatarUrl || null,
    picture: avatarUrl || null,
    company: "Coki Studios",
    role: "user",
    logto_sub: logtoSub
  };

  const supabaseUser = nativeSession?.user || {
    id: resolvedUuid,
    aud: "authenticated",
    role: "authenticated",
    email: normalizedEmail,
    email_confirmed_at: new Date().toISOString(),
    app_metadata: {
      provider: "logto",
      providers: ["logto"],
      logto_sub: logtoSub
    },
    user_metadata: userMetadata
  };

  // 3a. Native GoTrue session obtained via Service Role magiclink verification
  if (nativeSession?.access_token) {
    return {
      success: true,
      bridge_mode: "service_role_native_session",
      access_token: nativeSession.access_token,
      refresh_token: nativeSession.refresh_token || "",
      token_type: "bearer",
      expires_in: nativeSession.expires_in || 3600,
      user: supabaseUser,
      logto_sub: logtoSub
    };
  }

  // 3b. Direct edge-minted HS256 Supabase JWT using SUPABASE_JWT_SECRET
  if (jwtSecret) {
    const nowSec = Math.floor(Date.now() / 1000);
    const expiresIn = 3600 * 12; // 12h edge session; refreshed automatically via Logto refresh_token
    const jwtPayload = {
      aud: "authenticated",
      exp: nowSec + expiresIn,
      iat: nowSec,
      iss: `${supabaseUrl}/auth/v1`,
      sub: resolvedUuid,
      email: normalizedEmail,
      phone: "",
      app_metadata: {
        provider: "logto",
        providers: ["logto"],
        logto_sub: logtoSub
      },
      user_metadata: userMetadata,
      role: "authenticated",
      aal: "aal1",
      amr: [{ method: "oidc", timestamp: nowSec }]
    };

    const mintedJwt = await signSupabaseHs256Jwt(jwtPayload, jwtSecret);
    return {
      success: true,
      bridge_mode: "edge_jwt_hs256",
      access_token: mintedJwt,
      refresh_token: `logto_bridge_${logtoSub}`,
      token_type: "bearer",
      expires_in: expiresIn,
      user: supabaseUser,
      logto_sub: logtoSub
    };
  }

  // 3c. Verified Logto OIDC identity when Wrangler secrets haven't been uploaded yet
  return {
    success: true,
    bridge_mode: "verified_oidc_pending_supabase_secret",
    warning: "Configure SUPABASE_JWT_SECRET or SUPABASE_SERVICE_ROLE_KEY in Cloudflare Worker secrets to mint RLS-enabled Supabase JWTs.",
    access_token: null,
    refresh_token: "",
    token_type: "bearer",
    expires_in: 3600,
    user: supabaseUser,
    logto_sub: logtoSub
  };
}

async function exchangeLogtoAuthorizationCode({ code, codeVerifier, redirectUri, clientId }) {
  const tokenBody = new URLSearchParams({
    grant_type: "authorization_code",
    client_id: clientId || LOGTO_WEB_APP_ID,
    redirect_uri: redirectUri,
    code: code,
    code_verifier: codeVerifier
  });

  const tokenRes = await fetch(`${LOGTO_ENDPOINT}/oidc/token`, {
    method: "POST",
    headers: {
      "Content-Type": "application/x-www-form-urlencoded",
      Accept: "application/json"
    },
    body: tokenBody.toString()
  });

  const tokenData = await tokenRes.json().catch(() => ({}));
  if (!tokenRes.ok || (!tokenData.id_token && !tokenData.access_token)) {
    throw new Error(
      tokenData.error_description ||
        tokenData.message ||
        `Logto authorization_code exchange failed (${tokenRes.status})`
    );
  }
  return tokenData;
}

async function exchangeLogtoRefreshToken({ refreshToken, clientId }) {
  const tokenBody = new URLSearchParams({
    grant_type: "refresh_token",
    client_id: clientId || LOGTO_WEB_APP_ID,
    refresh_token: refreshToken,
    scope: "openid profile email offline_access"
  });

  const tokenRes = await fetch(`${LOGTO_ENDPOINT}/oidc/token`, {
    method: "POST",
    headers: {
      "Content-Type": "application/x-www-form-urlencoded",
      Accept: "application/json"
    },
    body: tokenBody.toString()
  });

  const tokenData = await tokenRes.json().catch(() => ({}));
  if (!tokenRes.ok || (!tokenData.id_token && !tokenData.access_token)) {
    throw new Error(
      tokenData.error_description ||
        tokenData.message ||
        `Logto refresh_token exchange failed (${tokenRes.status})`
    );
  }
  return tokenData;
}

function resolveAuthCorsHeaders(request, baseCorsHeaders) {
  const origin = request.headers.get("Origin") || "";
  if (!origin) return baseCorsHeaders;
  try {
    const parsed = new URL(origin);
    const h = parsed.hostname.toLowerCase();
    const isAllowed =
      h === "cokistudios.com" ||
      h.endsWith(".cokistudios.com") ||
      h === "cokistudios.github.io" ||
      h === "localhost" ||
      h === "127.0.0.1";
    if (isAllowed) {
      return {
        ...baseCorsHeaders,
        "Access-Control-Allow-Origin": origin,
        Vary: "Origin"
      };
    }
  } catch (_) {}
  return baseCorsHeaders;
}

export async function handleLogtoBridgeRequest(request, env, corsHeaders) {
  const url = new URL(request.url);
  const hostHeader = (request.headers.get("host") || "").split(":")[0].toLowerCase();
  const effectiveHost =
    (url.hostname === "localhost" || url.hostname === "127.0.0.1") && hostHeader
      ? hostHeader
      : url.hostname.toLowerCase();
  const environment = effectiveHost === "qa.cokistudios.com" ? "qa" : "production";

  const headers = {
    ...resolveAuthCorsHeaders(request, corsHeaders),
    "Cache-Control": "no-store",
    ...(environment === "qa" ? { "X-CS-Environment": "qa", "X-Robots-Tag": "noindex, nofollow" } : {})
  };

  if (url.pathname === "/api/auth/logto-config" && request.method === "GET") {
    return Response.json(
      {
        success: true,
        environment,
        provider: "logto",
        tenantId: LOGTO_TENANT_ID,
        endpoint: LOGTO_ENDPOINT,
        issuer: LOGTO_ISSUER,
        webAppId: LOGTO_WEB_APP_ID,
        appleAppId: LOGTO_APPLE_APP_ID,
        enabledConnectors: ["email", "google", "azuread"],
        bridgeConfigured: Boolean(
          (env && env.SUPABASE_JWT_SECRET) || (env && env.SUPABASE_SERVICE_ROLE_KEY)
        ),
        modesAvailable: {
          edgeJwtHs256: Boolean(env && env.SUPABASE_JWT_SECRET),
          serviceRoleLinking: Boolean(env && env.SUPABASE_SERVICE_ROLE_KEY)
        }
      },
      { headers }
    );
  }

  if (url.pathname === "/api/auth/logto-bridge" && request.method === "POST") {
    try {
      const body = await request.json().catch(() => ({}));
      const authHeader = request.headers.get("Authorization") || "";
      const bearerToken = authHeader.startsWith("Bearer ") ? authHeader.slice(7).trim() : "";

      let idToken = (body.id_token || body.idToken || bearerToken || "").trim();
      let accessToken = (body.access_token || body.accessToken || "").trim();
      let returnedLogtoRefreshToken = "";

      // Optional single-hop PKCE authorization_code exchange at the edge
      if (!idToken && !accessToken && body.code && (body.code_verifier || body.codeVerifier)) {
        const exchanged = await exchangeLogtoAuthorizationCode({
          code: String(body.code).trim(),
          codeVerifier: String(body.code_verifier || body.codeVerifier).trim(),
          redirectUri: String(body.redirect_uri || body.redirectUri || `${url.origin}/oauth-callback`).trim(),
          clientId: body.client_id || body.clientId || LOGTO_WEB_APP_ID
        });
        idToken = (exchanged.id_token || "").trim();
        accessToken = (exchanged.access_token || "").trim();
        returnedLogtoRefreshToken = (exchanged.refresh_token || "").trim();
      } else if (!idToken && !accessToken && (body.logto_refresh_token || body.logtoRefreshToken)) {
        const refreshed = await exchangeLogtoRefreshToken({
          refreshToken: String(body.logto_refresh_token || body.logtoRefreshToken).trim(),
          clientId: body.client_id || body.clientId || LOGTO_WEB_APP_ID
        });
        idToken = (refreshed.id_token || "").trim();
        accessToken = (refreshed.access_token || "").trim();
        returnedLogtoRefreshToken = (refreshed.refresh_token || "").trim();
      }

      let claims = null;
      if (idToken && idToken.split(".").length === 3) {
        claims = await verifyLogtoIdToken(idToken, env);
      }

      let userInfo = null;
      if (accessToken && (!claims || !claims.email || !claims.name)) {
        userInfo = await fetchLogtoUserInfo(accessToken);
      }

      if (!claims && !userInfo?.sub) {
        return Response.json(
          {
            success: false,
            error: "Missing or invalid Logto OIDC token (id_token or access_token required)"
          },
          { status: 401, headers }
        );
      }

      const logtoSub = claims?.sub || userInfo?.sub;
      const email = claims?.email || userInfo?.email || "";
      const fullName =
        claims?.name ||
        userInfo?.name ||
        claims?.username ||
        userInfo?.username ||
        (email ? email.split("@")[0] : "Miembro CS");
      const avatarUrl = claims?.picture || userInfo?.picture || null;

      const sessionResult = await resolveAndMintSupabaseSession({
        logtoSub,
        email,
        fullName,
        avatarUrl,
        env
      });

      return Response.json(
        {
          ...sessionResult,
          environment,
          ...(idToken ? { logto_id_token: idToken } : {}),
          ...(returnedLogtoRefreshToken ? { logto_refresh_token: returnedLogtoRefreshToken } : {})
        },
        { status: 200, headers }
      );
    } catch (err) {
      return Response.json(
        {
          success: false,
          error: err?.message || "Logto token verification failed"
        },
        { status: 401, headers }
      );
    }
  }

  return Response.json({ success: false, error: "Auth route not found" }, { status: 404, headers });
}
