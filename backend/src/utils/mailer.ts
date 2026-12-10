import nodemailer from 'nodemailer';
import { env } from '../config/env.js';
import { getPlatformBrand } from '../config/platform.js';

export interface OtpMailPayload {
  to: string;
  fullName: string;
  otp: string;
  brandName?: string;
}

type MailSenderFn = (payload: OtpMailPayload) => Promise<void>;
let customMailSender: MailSenderFn | null = null;

export function setMailSenderForTesting(fn: MailSenderFn | null): void {
  customMailSender = fn;
}

export function isSmtpConfigured(): boolean {
  if (customMailSender) return true;
  return Boolean(env.smtpHost && env.smtpUser && env.smtpPass);
}

function escapeHtml(str: string): string {
  return str
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

export async function sendPasswordResetOtpEmail(payload: OtpMailPayload): Promise<void> {
  if (customMailSender) {
    await customMailSender(payload);
    return;
  }

  const brand = payload.brandName || getPlatformBrand().appName;
  const safeBrand = escapeHtml(brand);
  const safeName = escapeHtml(payload.fullName);
  const fromAddress = env.smtpFrom || env.smtpUser;
  const transporter = nodemailer.createTransport({
    host: env.smtpHost,
    port: env.smtpPort,
    secure: env.smtpSecure,
    auth: {
      user: env.smtpUser,
      pass: env.smtpPass,
    },
  });

  const textBody = [
    `Hello ${payload.fullName},`,
    '',
    `Your 6-digit password reset OTP for ${brand} is: ${payload.otp}`,
    '',
    'This code expires in 10 minutes. If you did not request this reset, you can safely ignore this email.',
  ].join('\n');

  const htmlBody = `
    <div style="font-family: Arial, sans-serif; max-width: 520px; margin: 0 auto; border: 1px solid #d1e7d6; border-radius: 10px; overflow: hidden; background: #ffffff; color: #0a0f0b;">
      <div style="background: #15803d; color: #ffffff; padding: 16px 20px; font-weight: 700; font-size: 16px;">
        ${safeBrand} — Password Reset OTP
      </div>
      <div style="padding: 20px;">
        <p style="margin: 0 0 12px;">Hello <strong>${safeName}</strong>,</p>
        <p style="margin: 0 0 16px;">Use the following 6-digit verification code to reset your password:</p>
        <div style="background: #f1f8f3; border: 1px solid #15803d; border-radius: 8px; padding: 14px; text-align: center; font-size: 28px; font-weight: 800; letter-spacing: 6px; color: #15803d;">
          ${payload.otp}
        </div>
        <p style="margin: 16px 0 0; font-size: 13px; color: #3e5243;">
          This code expires in <strong>10 minutes</strong>. If you did not request a password reset, please ignore this email.
        </p>
      </div>
    </div>
  `;

  await transporter.sendMail({
    from: fromAddress,
    to: payload.to,
    subject: `${brand}: Password Reset OTP (${payload.otp})`,
    text: textBody,
    html: htmlBody,
  });
}
