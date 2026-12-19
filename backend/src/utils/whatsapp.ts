import crypto from 'node:crypto';
import { getDb } from '../db/connection.js';
import { signPublicDocToken } from './pdfEngine.js';

export type WhatsappProvider = 'none' | 'meta_cloud' | 'twilio' | 'custom_webhook';

export interface WhatsappDeliveryRequest {
  provider: Exclude<WhatsappProvider, 'none'>;
  apiUrl: string | null;
  apiToken: string | null;
  phoneNumberId: string | null;
  senderNumber: string | null;
  toPhone: string;
  recipientName?: string | null;
  eventType: string;
  messageBody: string;
  mediaUrl?: string | null;
  mediaFilename?: string | null;
  organizationId: string;
}

export interface WhatsappDeliveryResponse {
  ok: boolean;
  providerMessageId?: string | null;
  error?: string | null;
}

export type WhatsappSenderFn = (req: WhatsappDeliveryRequest) => Promise<WhatsappDeliveryResponse>;

let customSenderForTesting: WhatsappSenderFn | null = null;

/**
 * Registers a mock sender in integration tests to avoid live network calls.
 */
export function setWhatsappSenderForTesting(fn: WhatsappSenderFn | null): void {
  customSenderForTesting = fn;
}

/**
 * Masks sensitive API tokens for safe display in organization configuration responses.
 */
export function maskSecret(value?: string | null): string | null {
  if (!value) return null;
  const trimmed = value.trim();
  if (trimmed.length <= 4) return '****';
  return `****${trimmed.slice(-4)}`;
}

/**
 * Normalizes phone numbers into E.164 format (defaulting 10-digit local numbers to +91).
 */
export function normalizeE164Phone(raw?: string | null, defaultCountryCode = '91'): string | null {
  if (!raw) return null;
  const cleaned = raw.replace(/[\s\-().]/g, '');
  if (!cleaned) return null;
  if (cleaned.startsWith('+')) {
    const digits = cleaned.slice(1).replace(/\D/g, '');
    return digits.length >= 8 && digits.length <= 15 ? `+${digits}` : null;
  }
  const digits = cleaned.replace(/\D/g, '');
  if (digits.length === 10) {
    return `+${defaultCountryCode}${digits}`;
  }
  if (digits.length === 11 && digits.startsWith('0')) {
    return `+${defaultCountryCode}${digits.slice(1)}`;
  }
  if (digits.length >= 8 && digits.length <= 15) {
    return `+${digits}`;
  }
  return null;
}

async function defaultWhatsappSender(req: WhatsappDeliveryRequest): Promise<WhatsappDeliveryResponse> {
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 12000);

  try {
    if (req.provider === 'meta_cloud') {
      if (!req.phoneNumberId || !req.apiToken) {
        return { ok: false, error: 'Meta Cloud Phone Number ID and API Token are required.' };
      }
      const endpoint =
        req.apiUrl?.trim() ||
        `https://graph.facebook.com/v20.0/${encodeURIComponent(req.phoneNumberId)}/messages`;
      const toDigits = req.toPhone.replace(/^\+/, '');
      const payload = req.mediaUrl
        ? {
            messaging_product: 'whatsapp',
            to: toDigits,
            type: 'document',
            document: {
              link: req.mediaUrl,
              caption: req.messageBody.slice(0, 1024),
              filename: req.mediaFilename || 'document.pdf',
            },
          }
        : {
            messaging_product: 'whatsapp',
            to: toDigits,
            type: 'text',
            text: { preview_url: false, body: req.messageBody },
          };

      const res = await fetch(endpoint, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          Authorization: `Bearer ${req.apiToken}`,
        },
        body: JSON.stringify(payload),
        signal: controller.signal,
      });
      const json = (await res.json().catch(() => ({}))) as {
        messages?: Array<{ id?: string }>;
        error?: { message?: string };
      };
      if (!res.ok) {
        return { ok: false, error: json.error?.message || `Meta Cloud HTTP ${res.status}` };
      }
      return { ok: true, providerMessageId: json.messages?.[0]?.id ?? null };
    }

    if (req.provider === 'twilio') {
      const accountSid = req.phoneNumberId?.trim();
      if (!accountSid || !req.apiToken || !req.senderNumber) {
        return {
          ok: false,
          error: 'Twilio Account SID (Phone Number ID field), Auth Token, and Sender Number are required.',
        };
      }
      const endpoint =
        req.apiUrl?.trim() ||
        `https://api.twilio.com/2010-04-01/Accounts/${encodeURIComponent(accountSid)}/Messages.json`;
      const form = new URLSearchParams();
      const fromValue = req.senderNumber.startsWith('whatsapp:') ? req.senderNumber : `whatsapp:${req.senderNumber}`;
      const toValue = req.toPhone.startsWith('whatsapp:') ? req.toPhone : `whatsapp:${req.toPhone}`;
      form.set('From', fromValue);
      form.set('To', toValue);
      form.set('Body', req.messageBody);
      if (req.mediaUrl) {
        form.set('MediaUrl', req.mediaUrl);
      }

      const authHeader = Buffer.from(`${accountSid}:${req.apiToken}`).toString('base64');
      const res = await fetch(endpoint, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/x-www-form-urlencoded',
          Authorization: `Basic ${authHeader}`,
        },
        body: form.toString(),
        signal: controller.signal,
      });
      const json = (await res.json().catch(() => ({}))) as { sid?: string; message?: string };
      if (!res.ok) {
        return { ok: false, error: json.message || `Twilio HTTP ${res.status}` };
      }
      return { ok: true, providerMessageId: json.sid ?? null };
    }

    // custom_webhook (AiSensy, Interakt, Wati, or custom middleware)
    if (!req.apiUrl) {
      return { ok: false, error: 'Custom Webhook URL is required.' };
    }
    const headers: Record<string, string> = { 'Content-Type': 'application/json' };
    if (req.apiToken) {
      headers.Authorization = `Bearer ${req.apiToken}`;
    }
    const res = await fetch(req.apiUrl, {
      method: 'POST',
      headers,
      body: JSON.stringify({
        organizationId: req.organizationId,
        to: req.toPhone,
        recipientName: req.recipientName ?? null,
        senderNumber: req.senderNumber ?? null,
        eventType: req.eventType,
        message: req.messageBody,
        mediaUrl: req.mediaUrl ?? null,
        mediaFilename: req.mediaFilename ?? null,
      }),
      signal: controller.signal,
    });
    const json = (await res.json().catch(() => ({}))) as { id?: string; messageId?: string; message?: string };
    if (!res.ok) {
      return { ok: false, error: json.message || `Webhook HTTP ${res.status}` };
    }
    return { ok: true, providerMessageId: json.messageId ?? json.id ?? null };
  } catch (err) {
    return { ok: false, error: err instanceof Error ? err.message : 'WhatsApp delivery request failed' };
  } finally {
    clearTimeout(timeout);
  }
}

export interface SendOrgWhatsappParams {
  organizationId: string;
  toPhone?: string | null;
  recipientName?: string | null;
  recipientType?: 'student' | 'guardian' | 'employee' | 'custom';
  recipientId?: string | null;
  eventType: string;
  messageBody: string;
  mediaUrl?: string | null;
  mediaFilename?: string | null;
  sentBy?: string | null;
}

export interface SendOrgWhatsappResult {
  logId: string;
  status: 'sent' | 'failed' | 'skipped';
  provider: string;
  providerMessageId: string | null;
  error: string | null;
}

/**
 * Dispatches a WhatsApp message using the organization's own API credentials and logs the result.
 */
export async function sendOrgWhatsappMessage(params: SendOrgWhatsappParams): Promise<SendOrgWhatsappResult> {
  const db = getDb();
  const org = await db.queryOne<{
    id: string;
    whatsapp_provider: WhatsappProvider;
    whatsapp_api_url: string | null;
    whatsapp_api_token: string | null;
    whatsapp_phone_number_id: string | null;
    whatsapp_sender_number: string | null;
    whatsapp_enabled: number;
  }>(
    `SELECT id, whatsapp_provider, whatsapp_api_url, whatsapp_api_token, whatsapp_phone_number_id,
            whatsapp_sender_number, whatsapp_enabled
     FROM organizations WHERE id = $1`,
    [params.organizationId],
  );

  const logId = crypto.randomUUID();
  const provider = org?.whatsapp_provider || 'none';
  const normalizedPhone = normalizeE164Phone(params.toPhone);

  if (!org || Number(org.whatsapp_enabled) !== 1 || provider === 'none') {
    const error = 'Organization WhatsApp API is not enabled or configured.';
    await db.run(
      `INSERT INTO whatsapp_logs
       (id, organization_id, recipient_phone, recipient_name, recipient_type, recipient_id, event_type,
        provider, message_body, media_url, status, error_message, sent_by)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, 'skipped', $11, $12)`,
      [
        logId,
        params.organizationId,
        normalizedPhone || params.toPhone || 'missing',
        params.recipientName ?? null,
        params.recipientType || 'custom',
        params.recipientId ?? null,
        params.eventType,
        provider,
        params.messageBody,
        params.mediaUrl ?? null,
        error,
        params.sentBy ?? null,
      ],
    );
    return { logId, status: 'skipped', provider, providerMessageId: null, error };
  }

  if (!normalizedPhone) {
    const error = 'Invalid or missing recipient phone number.';
    await db.run(
      `INSERT INTO whatsapp_logs
       (id, organization_id, recipient_phone, recipient_name, recipient_type, recipient_id, event_type,
        provider, message_body, media_url, status, error_message, sent_by)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, 'failed', $11, $12)`,
      [
        logId,
        params.organizationId,
        params.toPhone || 'missing',
        params.recipientName ?? null,
        params.recipientType || 'custom',
        params.recipientId ?? null,
        params.eventType,
        provider,
        params.messageBody,
        params.mediaUrl ?? null,
        error,
        params.sentBy ?? null,
      ],
    );
    return { logId, status: 'failed', provider, providerMessageId: null, error };
  }

  const sender = customSenderForTesting ?? defaultWhatsappSender;
  const response = await sender({
    provider,
    apiUrl: org.whatsapp_api_url,
    apiToken: org.whatsapp_api_token,
    phoneNumberId: org.whatsapp_phone_number_id,
    senderNumber: org.whatsapp_sender_number,
    toPhone: normalizedPhone,
    recipientName: params.recipientName ?? null,
    eventType: params.eventType,
    messageBody: params.messageBody,
    mediaUrl: params.mediaUrl ?? null,
    mediaFilename: params.mediaFilename ?? null,
    organizationId: params.organizationId,
  });

  const status = response.ok ? 'sent' : 'failed';
  await db.run(
    `INSERT INTO whatsapp_logs
     (id, organization_id, recipient_phone, recipient_name, recipient_type, recipient_id, event_type,
      provider, message_body, media_url, status, provider_message_id, error_message, sent_by)
     VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14)`,
    [
      logId,
      params.organizationId,
      normalizedPhone,
      params.recipientName ?? null,
      params.recipientType || 'custom',
      params.recipientId ?? null,
      params.eventType,
      provider,
      params.messageBody,
      params.mediaUrl ?? null,
      status,
      response.providerMessageId ?? null,
      response.error ?? null,
      params.sentBy ?? null,
    ],
  );

  return {
    logId,
    status,
    provider,
    providerMessageId: response.providerMessageId ?? null,
    error: response.error ?? null,
  };
}

/**
 * Automatically dispatches the organization's Academic Calendar PDF link via WhatsApp on new student admission.
 */
export async function triggerAdmissionCalendarWhatsapp(params: {
  organizationId: string;
  studentId: string;
  studentName: string;
  admissionNo: string;
  phone?: string | null;
  sessionId?: string | null;
  sentBy?: string | null;
  baseUrl?: string | null;
}): Promise<SendOrgWhatsappResult | null> {
  const db = getDb();
  const org = await db.queryOne<{
    name: string;
    whatsapp_enabled: number;
    whatsapp_notify_admission: number;
  }>(
    'SELECT name, whatsapp_enabled, whatsapp_notify_admission FROM organizations WHERE id = $1',
    [params.organizationId],
  );
  if (!org || Number(org.whatsapp_enabled) !== 1 || Number(org.whatsapp_notify_admission) !== 1) {
    return null;
  }

  let recipientPhone = params.phone || null;
  if (!recipientPhone) {
    const g = await db.queryOne<{ phone: string | null }>(
      'SELECT phone FROM student_guardians WHERE student_id = $1 ORDER BY is_primary DESC LIMIT 1',
      [params.studentId],
    );
    recipientPhone = g?.phone ?? null;
  }
  if (!recipientPhone) return null;

  const token = signPublicDocToken({
    kind: 'calendar',
    organizationId: params.organizationId,
    sessionId: params.sessionId ?? null,
  });
  const origin = (params.baseUrl || '').replace(/\/$/, '');
  const pdfUrl = origin
    ? `${origin}/api/v1/public/calendar-pdf/${token}`
    : `/api/v1/public/calendar-pdf/${token}`;

  return sendOrgWhatsappMessage({
    organizationId: params.organizationId,
    toPhone: recipientPhone,
    recipientName: params.studentName,
    recipientType: 'student',
    recipientId: params.studentId,
    eventType: 'admission_welcome_calendar',
    messageBody: `Welcome to ${org.name}! Admission confirmed for ${params.studentName} (ID: ${params.admissionNo}). Download the full-year Academic Calendar PDF here: ${pdfUrl}`,
    mediaUrl: origin ? pdfUrl : null,
    mediaFilename: `${params.admissionNo}_Academic_Calendar.pdf`,
    sentBy: params.sentBy ?? null,
  });
}
