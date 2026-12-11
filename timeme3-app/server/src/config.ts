import { existsSync } from 'node:fs';

// Settings come from the environment. On the VPS they live in a .env file
// outside the git checkout; TIMEME_ENV_FILE points at it.
const envFile = process.env.TIMEME_ENV_FILE ?? '.env';
if (existsSync(envFile)) process.loadEnvFile(envFile);

function required(name: string): string {
  const value = process.env[name]?.trim();
  if (!value) throw new Error(`Missing required setting ${name}`);
  return value;
}

function optional(name: string): string | undefined {
  const value = process.env[name]?.trim();
  return value ? value : undefined;
}

function integer(name: string, fallback: number): number {
  const raw = optional(name);
  if (raw === undefined) return fallback;
  const value = Number.parseInt(raw, 10);
  if (!Number.isFinite(value)) throw new Error(`${name} must be a whole number`);
  return value;
}

export type MailConfig = {
  host: string;
  port: number;
  secure: boolean;
  user?: string;
  password?: string;
  from: string;
};

export type FcmConfig = {
  projectId: string;
  clientEmail: string;
  privateKey: string;
};

export type Config = {
  host: string;
  port: number;
  databaseUrl: string;
  jwtSecret: Uint8Array;
  accessTokenTtlSeconds: number;
  refreshTokenTtlDays: number;
  corsOrigins: string[];
  trustProxy: string;
  mail?: MailConfig;
  fcm?: FcmConfig;
  weatherAlerts: boolean;
};

export function loadConfig(): Config {
  const jwtSecret = required('JWT_SECRET');
  if (jwtSecret.length < 32) throw new Error('JWT_SECRET must be at least 32 characters');

  const smtpHost = optional('SMTP_HOST');
  const mail: MailConfig | undefined = smtpHost
    ? {
        host: smtpHost,
        port: integer('SMTP_PORT', 587),
        secure: optional('SMTP_SECURE') === 'true',
        user: optional('SMTP_USER'),
        password: optional('SMTP_PASSWORD'),
        from: required('MAIL_FROM'),
      }
    : undefined;

  const fcmProject = optional('FCM_PROJECT_ID');
  const fcm: FcmConfig | undefined = fcmProject
    ? {
        projectId: fcmProject,
        clientEmail: required('FCM_CLIENT_EMAIL'),
        privateKey: required('FCM_PRIVATE_KEY').replace(/\\n/g, '\n'),
      }
    : undefined;

  return {
    host: optional('HOST') ?? '127.0.0.1',
    port: integer('PORT', 4300),
    databaseUrl: required('DATABASE_URL'),
    jwtSecret: new TextEncoder().encode(jwtSecret),
    accessTokenTtlSeconds: integer('ACCESS_TOKEN_TTL_SECONDS', 15 * 60),
    refreshTokenTtlDays: integer('REFRESH_TOKEN_TTL_DAYS', 60),
    corsOrigins: (optional('CORS_ORIGINS') ?? '')
      .split(',')
      .map((origin) => origin.trim())
      .filter(Boolean),
    trustProxy: optional('TRUST_PROXY') ?? '127.0.0.1',
    mail,
    fcm,
    weatherAlerts: optional('WEATHER_ALERTS') !== 'off',
  };
}
