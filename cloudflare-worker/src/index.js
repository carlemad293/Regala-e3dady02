import { importX509, jwtVerify } from "jose";

const FIREBASE_ISSUER = (projectId) =>
  `https://securetoken.google.com/${projectId}`;
const FIREBASE_CERTS_URL = "https://www.googleapis.com/identitytoolkit/v3/relyingparty/publicKeys";
let firebaseCertsCache = null;
let firebaseCertsExpiry = 0;
const OAUTH_TOKEN_URL = "https://oauth2.googleapis.com/token";
const FIRESTORE_SCOPE = "https://www.googleapis.com/auth/datastore";
const FCM_SCOPE = "https://www.googleapis.com/auth/firebase.messaging";
const MAX_TITLE_LENGTH = 200;
const MAX_BODY_LENGTH = 2000;
const MAX_RECIPIENTS = 300;

let cachedAccessToken = null;
let cachedAccessTokenExpiry = 0;

function json(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      "content-type": "application/json; charset=utf-8",
      "cache-control": "no-store",
      "access-control-allow-origin": "*",
      "access-control-allow-methods": "POST, OPTIONS",
      "access-control-allow-headers": "Authorization, Content-Type",
    },
  });
}

function base64UrlEncodeBytes(bytes) {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_");
}

function base64UrlEncodeText(value) {
  return base64UrlEncodeBytes(new TextEncoder().encode(value));
}

function pemToArrayBuffer(pem) {
  const body = pem.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\\s/g, "");
  const binary = atob(body);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes.buffer;
}

async function createServiceAccountAccessToken(serviceAccount, scopes) {
  const now = Math.floor(Date.now() / 1000);
  if (cachedAccessToken && cachedAccessTokenExpiry > now + 60) {
    return cachedAccessToken;
  }

  const header = base64UrlEncodeText(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claims = base64UrlEncodeText(JSON.stringify({
    iss: serviceAccount.client_email,
    scope: scopes.join(" "),
    aud: OAUTH_TOKEN_URL,
    iat: now,
    exp: now + 3600,
  }));
  const unsigned = `${header}.${claims}`;
  const key = await crypto.subtle.importKey(
    "pkcs8",
    pemToArrayBuffer(serviceAccount.private_key),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    key,
    new TextEncoder().encode(unsigned),
  );
  const assertion = `${unsigned}.${base64UrlEncodeBytes(new Uint8Array(signature))}`;

  const response = await fetch(OAUTH_TOKEN_URL, {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  const payload = await response.json();
  if (!response.ok || !payload.access_token) {
    throw new Error("Google service authentication failed.");
  }
  cachedAccessToken = payload.access_token;
  cachedAccessTokenExpiry = now + Number(payload.expires_in || 3600);
  return cachedAccessToken;
}

async function getFirebaseSigningCerts() {
  if (firebaseCertsCache && firebaseCertsExpiry > Date.now()) return firebaseCertsCache;
  const response = await fetch(FIREBASE_CERTS_URL);
  if (!response.ok) throw new Error("Could not retrieve Firebase signing certificates.");
  firebaseCertsCache = await response.json();
  const maxAge = Number((response.headers.get("cache-control") || "").match(/max-age=(\d+)/)?.[1] || 3600);
  firebaseCertsExpiry = Date.now() + maxAge * 1000;
  return firebaseCertsCache;
}

async function verifyFirebaseAdminRequest(request, env) {
  const authorization = request.headers.get("authorization") || "";
  if (!authorization.startsWith("Bearer ")) {
    throw new Error("Sign in is required.");
  }
  const idToken = authorization.slice(7).trim();
  if (!idToken || idToken.length > 10000) {
    throw new Error("Invalid authentication token.");
  }

  const parts = idToken.split(".");
  if (parts.length !== 3) throw new Error("Invalid authentication token.");
  const header = JSON.parse(atob(parts[0].replace(/-/g, "+").replace(/_/g, "/")));
  const certs = await getFirebaseSigningCerts();
  const certificate = certs[header.kid];
  if (!certificate) throw new Error("The sign-in token uses an unknown signing key.");

  const publicKey = await importX509(certificate, "RS256");
  const { payload } = await jwtVerify(idToken, publicKey, {
    algorithms: ["RS256"],
    issuer: FIREBASE_ISSUER(env.FIREBASE_PROJECT_ID),
    audience: env.FIREBASE_PROJECT_ID,
  });
  if (!payload.sub || payload.admin !== true) {
    throw new Error("Administrator access is required.");
  }
  return payload.sub;
}

function firestoreValue(value) {
  if (typeof value === "string") return { stringValue: value };
  if (typeof value === "boolean") return { booleanValue: value };
  if (typeof value === "number" && Number.isInteger(value)) return { integerValue: String(value) };
  return { stringValue: String(value) };
}

function decodeFirestoreValue(value) {
  if (value.stringValue !== undefined) return value.stringValue;
  if (value.integerValue !== undefined) return Number(value.integerValue);
  if (value.booleanValue !== undefined) return value.booleanValue;
  return null;
}

async function listTokenDocuments(env, accessToken) {
  const docs = [];
  let pageToken = "";
  do {
    const url = new URL(
      `https://firestore.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents/user_token`,
    );
    url.searchParams.set("pageSize", "1000");
    if (pageToken) url.searchParams.set("pageToken", pageToken);
    const response = await fetch(url, {
      headers: { authorization: `Bearer ${accessToken}` },
    });
    const result = await response.json();
    if (!response.ok) throw new Error("Could not read registered devices from Firestore.");
    for (const doc of result.documents || []) {
      const fields = doc.fields || {};
      const token = decodeFirestoreValue(fields.token || {});
      const email = decodeFirestoreValue(fields.email || "");
      if (typeof token === "string" && token.length > 0) {
        docs.push({ token, email: String(email || "").toLowerCase(), name: doc.name });
      }
    }
    pageToken = result.nextPageToken || "";
  } while (pageToken && docs.length < 20000);
  return docs;
}

function normalizeData(data) {
  if (!data || typeof data !== "object" || Array.isArray(data)) return {};
  const output = {};
  for (const [key, value] of Object.entries(data).slice(0, 50)) {
    if (!/^(google|gcm|from|message_type)/i.test(key) && value !== null && value !== undefined) {
      output[key] = String(value).slice(0, 1000);
    }
  }
  return output;
}

async function sendFcmMessage(env, accessToken, token, title, body, data) {
  const response = await fetch(
    `https://fcm.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}/messages:send`,
    {
      method: "POST",
      headers: {
        authorization: `Bearer ${accessToken}`,
        "content-type": "application/json",
      },
      body: JSON.stringify({
        message: {
          token,
          notification: { title, body },
          data,
          android: {
            priority: "HIGH",
            notification: {
              channel_id: "high_importance_channel",
              sound: "default",
            },
          },
          apns: { payload: { aps: { sound: "default", badge: 1 } } },
        },
      }),
    },
  );
  if (!response.ok) {
    const error = await response.json().catch(() => ({}));
    const code = error?.error?.details?.[0]?.errorCode || error?.error?.status || "";
    return { success: false, invalid: ["UNREGISTERED", "INVALID_ARGUMENT"].includes(code) };
  }
  return { success: true, invalid: false };
}

async function handleSend(request, env) {
  if (!env.FIREBASE_SERVICE_ACCOUNT_JSON) {
    return json({ success: false, message: "Worker credentials are not configured." }, 503);
  }

  let senderUid;
  try {
    senderUid = await verifyFirebaseAdminRequest(request, env);
  } catch (error) {
    return json({ success: false, message: error.message }, 401);
  }

  let data;
  try {
    data = await request.json();
  } catch {
    return json({ success: false, message: "Request body must be valid JSON." }, 400);
  }

  const title = typeof data.title === "string" ? data.title.trim() : "";
  const body = typeof data.body === "string" ? data.body.trim() : "";
  const sendToAll = data.sendToAll === true;
  const emails = Array.isArray(data.userEmails)
    ? [...new Set(data.userEmails.filter((email) => typeof email === "string")
      .map((email) => email.trim().toLowerCase()).filter(Boolean))]
    : [];

  if (!title || title.length > MAX_TITLE_LENGTH || !body || body.length > MAX_BODY_LENGTH) {
    return json({ success: false, message: "A title and body are required (maximum 200 and 2000 characters)." }, 400);
  }
  if (!sendToAll && (emails.length === 0 || emails.length > MAX_RECIPIENTS)) {
    return json({ success: false, message: "Provide between 1 and 300 recipient emails." }, 400);
  }

  let serviceAccount;
  try {
    serviceAccount = JSON.parse(env.FIREBASE_SERVICE_ACCOUNT_JSON);
    if (serviceAccount.project_id !== env.FIREBASE_PROJECT_ID) {
      throw new Error("Service account project does not match the configured Firebase project.");
    }
  } catch {
    return json({ success: false, message: "Firebase service account secret is invalid." }, 500);
  }

  try {
    const accessToken = await createServiceAccountAccessToken(serviceAccount, [
      FIRESTORE_SCOPE,
      FCM_SCOPE,
    ]);
    const allDevices = await listTokenDocuments(env, accessToken);
    const devices = sendToAll
      ? allDevices
      : allDevices.filter((device) => emails.includes(device.email));

    if (devices.length === 0) {
      return json({ success: false, successCount: 0, failureCount: 0, message: "No registered devices were found." });
    }

    let successCount = 0;
    let failureCount = 0;
    const notificationData = normalizeData(data.notificationData);
    // Sequential batches keep request concurrency and Worker resource use predictable.
    for (let i = 0; i < devices.length; i += 20) {
      const batch = devices.slice(i, i + 20);
      const results = await Promise.all(batch.map((device) =>
        sendFcmMessage(env, accessToken, device.token, title, body, notificationData),
      ));
      successCount += results.filter((result) => result.success).length;
      failureCount += results.filter((result) => !result.success).length;
    }

    return json({
      success: successCount > 0,
      successCount,
      failureCount,
      message: `Sent to ${successCount} device(s); ${failureCount} failed.`,
      sentBy: senderUid,
    });
  } catch (error) {
    return json({ success: false, message: error.message || "Notification delivery failed." }, 500);
  }
}

export default {
  async fetch(request, env) {
    if (request.method === "OPTIONS") {
      return new Response(null, {
        status: 204,
        headers: {
          "access-control-allow-origin": "*",
          "access-control-allow-methods": "POST, OPTIONS",
          "access-control-allow-headers": "Authorization, Content-Type",
          "access-control-max-age": "86400",
        },
      });
    }
    const url = new URL(request.url);
    if (request.method === "GET" && url.pathname === "/health") {
      return json({ ok: true, service: "regala-notifications" });
    }
    if (request.method !== "POST" || url.pathname !== "/send") {
      return json({ success: false, message: "Not found." }, 404);
    }
    return handleSend(request, env);
  },
};
