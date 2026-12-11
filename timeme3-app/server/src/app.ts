import Fastify, { type FastifyInstance } from 'fastify';
import cors from '@fastify/cors';
import rateLimit from '@fastify/rate-limit';
import { HttpError, sendError, type Deps } from './http.ts';
import { authRoutes } from './routes/auth.ts';
import { meRoutes } from './routes/me.ts';

export async function buildApp(deps: Deps, options: { logger?: boolean } = {}): Promise<FastifyInstance> {
  const app = Fastify({
    logger: options.logger ?? true,
    // Behind nginx on the same host: trust its X-Forwarded-For only.
    trustProxy: deps.config.trustProxy,
    // A full trip-history sync can be large (sampled GPS paths).
    bodyLimit: 20 * 1024 * 1024,
  });

  await app.register(cors, {
    // Native apps send no Origin header; only the web build needs CORS.
    origin: deps.config.corsOrigins.length > 0 ? deps.config.corsOrigins : false,
    methods: ['GET', 'POST', 'PUT', 'DELETE'],
    allowedHeaders: ['Authorization', 'Content-Type'],
    maxAge: 86400,
  });
  await app.register(rateLimit, { global: true, max: 300, timeWindow: '1 minute' });

  app.setErrorHandler((error, request, reply) => {
    if (error instanceof HttpError) return sendError(reply, error);
    const status = (error as { statusCode?: number }).statusCode;
    if (status === 429) {
      return reply.status(429).send({ error: 'rate_limited', message: 'Too many attempts. Wait a minute and try again.' });
    }
    if (status && status >= 400 && status < 500) {
      return reply.status(status).send({ error: 'invalid_request', message: (error as Error).message });
    }
    request.log.error({ err: error }, 'request failed');
    return reply.status(500).send({ error: 'server_error', message: 'Something went wrong on the server.' });
  });

  app.get('/v1/health', async () => {
    await deps.db.query('select 1');
    return { ok: true, mail: Boolean(deps.mailer), time: new Date().toISOString() };
  });

  authRoutes(app, deps);
  meRoutes(app, deps);
  return app;
}
