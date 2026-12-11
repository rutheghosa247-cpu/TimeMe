import nodemailer from 'nodemailer';
import type { MailConfig } from './config.ts';
import { codeTtlMinutes, type CodePurpose } from './auth/tokens.ts';

export type Mailer = {
  sendCode(to: string, purpose: CodePurpose, code: string): Promise<void>;
};

export function createMailer(config: MailConfig): Mailer {
  const transport = nodemailer.createTransport({
    host: config.host,
    port: config.port,
    secure: config.secure,
    auth: config.user ? { user: config.user, pass: config.password } : undefined,
  });
  return {
    async sendCode(to, purpose, code) {
      const subject =
        purpose === 'verify_email' ? 'Your TimeMe verification code' : 'Your TimeMe password reset code';
      const intro =
        purpose === 'verify_email'
          ? 'Use this code to confirm your email address in TimeMe:'
          : 'Use this code to choose a new TimeMe password:';
      const text =
        `${intro}\n\n    ${code}\n\n` +
        `The code expires in ${codeTtlMinutes} minutes. ` +
        "If you didn't ask for it, you can ignore this email.\n";
      await transport.sendMail({ from: config.from, to, subject, text });
    },
  };
}
