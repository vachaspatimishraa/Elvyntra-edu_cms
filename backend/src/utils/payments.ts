import crypto from 'node:crypto';

export type PaymentGatewayProvider = 'none' | 'upi_intent' | 'razorpay' | 'cashfree';

export interface OrgPaymentConfig {
  upi_id: string | null;
  upi_payee_name: string | null;
  payment_gateway_provider: PaymentGatewayProvider;
  payment_gateway_key: string | null;
  payment_gateway_secret: string | null;
  payment_webhook_secret: string | null;
  name?: string | null;
}

/**
 * Generates an RFC-compliant UPI deep link (`upi://pay?...`) using the org's own UPI VPA.
 */
export function buildUpiIntentUrl(params: {
  upiId: string;
  payeeName: string;
  amount: number;
  invoiceNumber: string;
  note?: string;
}): string | null {
  const pa = params.upiId.trim();
  if (!pa || params.amount <= 0) return null;
  const pn = params.payeeName.trim() || 'Institution';
  const tn = (params.note || `Fee Invoice ${params.invoiceNumber}`).slice(0, 80);
  const query = new URLSearchParams({
    pa,
    pn,
    tr: params.invoiceNumber,
    tn,
    am: params.amount.toFixed(2),
    cu: 'INR',
  });
  return `upi://pay?${query.toString()}`;
}

export interface PaymentLinkInfo {
  provider: PaymentGatewayProvider;
  upiId: string | null;
  payeeName: string;
  amountDue: number;
  invoiceNumber: string;
  upiIntentUrl: string | null;
}

/**
 * Produces payment instructions/UPI Intent URL for a student fee invoice.
 */
export function createOrgUpiPaymentLink(params: {
  organization: OrgPaymentConfig;
  invoiceNumber: string;
  amountDue: number;
  studentName?: string | null;
}): PaymentLinkInfo {
  const payeeName =
    params.organization.upi_payee_name?.trim() || params.organization.name?.trim() || 'Institution';
  const upiId = params.organization.upi_id?.trim() || null;
  const upiIntentUrl =
    upiId && params.amountDue > 0
      ? buildUpiIntentUrl({
          upiId,
          payeeName,
          amount: params.amountDue,
          invoiceNumber: params.invoiceNumber,
          note: params.studentName
            ? `${params.invoiceNumber} - ${params.studentName}`
            : `Fee ${params.invoiceNumber}`,
        })
      : null;

  return {
    provider: params.organization.payment_gateway_provider || 'none',
    upiId,
    payeeName,
    amountDue: Math.round(params.amountDue * 100) / 100,
    invoiceNumber: params.invoiceNumber,
    upiIntentUrl,
  };
}

/**
 * Verifies an HMAC-SHA256 webhook signature (hex or base64) in constant time.
 */
export function verifyPaymentWebhookSignature(params: {
  rawBody: string;
  signature: string | undefined | null;
  secret: string | undefined | null;
  timestamp?: string | undefined | null;
}): boolean {
  const sig = params.signature?.trim();
  const secret = params.secret?.trim();
  if (!sig || !secret) return false;

  const signedPayload = params.timestamp ? `${params.timestamp}${params.rawBody}` : params.rawBody;
  const expectedHex = crypto.createHmac('sha256', secret).update(signedPayload).digest('hex');
  const expectedBase64 = crypto.createHmac('sha256', secret).update(signedPayload).digest('base64');

  for (const candidate of [expectedHex, expectedBase64]) {
    const a = Buffer.from(sig);
    const b = Buffer.from(candidate);
    if (a.length === b.length && crypto.timingSafeEqual(a, b)) {
      return true;
    }
  }
  return false;
}
