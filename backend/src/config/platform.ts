import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

export interface BrandGeneratedConfig {
  appName: string;
  shortName: string;
  tagline: string;
  companyName: string;
  showPoweredBy: boolean;
  poweredByText: string;
  primaryColor: string;
  accentColor: string;
  defaultOrgCode: string;
  supportEmail: string;
}

const fallbackBrand: BrandGeneratedConfig = {
  appName: 'Elvyntra EDU-CMS',
  shortName: 'Elvyntra',
  tagline: 'Unified School & College Management CRM',
  companyName: 'Elvyntra',
  showPoweredBy: true,
  poweredByText: 'Powered by Elvyntra',
  primaryColor: '#15803D',
  accentColor: '#22C55E',
  defaultOrgCode: '',
  supportEmail: 'support@elvyntra.com',
};

export function getPlatformBrand(): BrandGeneratedConfig {
  const localPath = path.join(__dirname, 'brand.generated.json');
  const srcPath = path.resolve(__dirname, '../../src/config/brand.generated.json');
  const generatedPath = fs.existsSync(localPath) ? localPath : srcPath;
  if (!fs.existsSync(generatedPath)) {
    return fallbackBrand;
  }
  try {
    const parsed = JSON.parse(fs.readFileSync(generatedPath, 'utf8'));
    return { ...fallbackBrand, ...parsed };
  } catch {
    return fallbackBrand;
  }
}
