import { importPKCS8, SignJWT } from 'jose';
import type { FcmConfig } from './config.ts';

export type PushResult = 'sent' | 'invalid_token' | 'failed';

export type Push = {
  send(token: string, title: string, body: string): Promise<PushResult>;
};

const timeoutMs = 10_000;

/** Firebase Cloud Messaging (HTTP v1) using a service account. */
export function createPush(config: FcmConfig): Push {
  let cached: { token: string; expiresAt: number } | null = null;

  async function accessToken(): Promise<string> {
    if (cached && cached.expiresAt > Date.now() + 60_000) return cached.token;
    const key = await importPKCS8(config.privateKey, 'RS256');
    const assertion = await new SignJWT({ scope: 'https://www.googleapis.com/auth/firebase.messaging' })
      .setProtectedHeader({ alg: 'RS256', typ: 'JWT' })
      .setIssuer(config.clientEmail)
      .setAudience('https://oauth2.googleapis.com/token')
      .setIssuedAt()
      .setExpirationTime('1h')
      .sign(key);
    const response = await fetch('https://oauth2.googleapis.com/token', {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion }),
      signal: AbortSignal.timeout(timeoutMs),
    });
    if (!response.ok) throw new Error(`Firebase authentication failed (${response.status})`);
    const json = (await response.json()) as { access_token: string; expires_in: number };
    cached = { token: json.access_token, expiresAt: Date.now() + json.expires_in * 1000 };
    return cached.token;
  }

  return {
    async send(token, title, body) {
      const response = await fetch(`https://fcm.googleapis.com/v1/projects/${config.projectId}/messages:send`, {
        method: 'POST',
        headers: { Authorization: `Bearer ${await accessToken()}`, 'Content-Type': 'application/json' },
        body: JSON.stringify({
          message: {
            token,
            notification: { title, body },
            android: { priority: 'high' },
            apns: { payload: { aps: { sound: 'default' } } },
            webpush: { notification: { title, body, icon: '/icons/Icon-192.png' } },
          },
        }),
        signal: AbortSignal.timeout(timeoutMs),
      });
      if (response.ok) return 'sent';
      // 404 UNREGISTERED / 400 INVALID_ARGUMENT: the app was uninstalled or
      // the token is stale, so it should be forgotten.
      if (response.status === 404 || response.status === 400) return 'invalid_token';
      return 'failed';
    },
  };
}
