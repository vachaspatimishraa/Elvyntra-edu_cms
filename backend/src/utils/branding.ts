import { getPlatformBrand } from '../config/platform.js';

export interface OrganizationRow {
  id: string;
  name: string;
  code: string;
  crm_title: string;
  short_name: string | null;
  institution_type: 'school' | 'college' | 'both';
  affiliation_board: string | null;
  custom_domain: string | null;
  logo_path: string | null;
  student_app_name?: string | null;
  student_app_logo_path?: string | null;
  primary_color: string;
  accent_color: string;
  receipt_footer: string | null;
  show_vendor_branding: number;
  email: string | null;
  phone: string | null;
  address: string | null;
  website: string | null;
  status: string;
}

export function formatDualBranding(org?: OrganizationRow | null) {
  const platform = getPlatformBrand();
  return {
    vendor: {
      companyName: platform.companyName,
      productName: platform.appName,
      shortName: platform.shortName,
      tagline: platform.tagline,
      showPoweredBy: org ? Boolean(org.show_vendor_branding) && platform.showPoweredBy : platform.showPoweredBy,
      poweredByText: platform.poweredByText,
      supportEmail: platform.supportEmail,
    },
    tenant: org
      ? {
          id: org.id,
          code: org.code,
          name: org.name,
          crmTitle: org.crm_title,
          shortName: org.short_name || org.code,
          institutionType: org.institution_type,
          affiliationBoard: org.affiliation_board,
          customDomain: org.custom_domain,
          logoUrl: org.logo_path ? `/api/v1/branding/logo/${org.id}` : null,
          studentAppName: org.student_app_name || 'EDU-CSM',
          studentAppLogoUrl: org.student_app_logo_path ? `/api/v1/branding/student-logo/${org.id}` : null,
          primaryColor: org.primary_color || platform.primaryColor,
          accentColor: org.accent_color || platform.accentColor,
          receiptFooter: org.receipt_footer,
          showVendorBranding: Boolean(org.show_vendor_branding),
          email: org.email,
          phone: org.phone,
          address: org.address,
          website: org.website,
          status: org.status || 'active',
        }
      : null,
  };
}
