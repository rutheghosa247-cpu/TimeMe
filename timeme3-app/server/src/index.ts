import { buildApp } from './app.ts';
import { loadConfig } from './config.ts';
import { createPool } from './db.ts';
import { createPush } from './fcm.ts';
import { createMailer } from './mail.ts';
import { scheduleWeatherAlerts } from './weather.ts';

const config = loadConfig();
const db = createPool(config.databaseUrl);
const mailer = config.mail ? createMailer(config.mail) : undefined;
const app = await buildApp({ config, db, mailer });

if (!mailer) {
  app.log.warn('SMTP is not configured: new accounts skip email verification and password reset is unavailable.');
}
const stopWeather =
  config.fcm && config.weatherAlerts ? scheduleWeatherAlerts(db, createPush(config.fcm), app.log) : undefined;
if (!stopWeather) app.log.warn('Firebase is not configured: server weather alerts are off.');

async function shutdown(signal: string) {
  app.log.info(`${signal} received, shutting down`);
  stopWeather?.();
  await app.close();
  await db.end();
  process.exit(0);
}
process.on('SIGINT', () => void shutdown('SIGINT'));
process.on('SIGTERM', () => void shutdown('SIGTERM'));

await app.listen({ host: config.host, port: config.port });
