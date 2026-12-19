export interface GeofenceBranchConfig {
  id?: string | null;
  name?: string | null;
  latitude: number | null;
  longitude: number | null;
  geofence_radius_meters: number | null;
  geofence_enabled: number | boolean | null;
}

export interface GeofenceEvaluationInput {
  branch: GeofenceBranchConfig | null;
  employeeExempt?: boolean;
  lat?: number | null;
  lng?: number | null;
  isMocked?: boolean;
}

export interface GeofenceEvaluationResult {
  allowed: boolean;
  status: 'inside' | 'outside' | 'exempt' | 'not_enforced' | 'missing_location' | 'blocked_mock_gps';
  distanceMeters: number | null;
  radiusMeters: number | null;
  reason: string | null;
}

const EARTH_RADIUS_METERS = 6371000;

function toRadians(degrees: number): number {
  return (degrees * Math.PI) / 180;
}

/**
 * Computes great-circle distance in meters between two WGS84 coordinates using Haversine.
 */
export function haversineMeters(lat1: number, lng1: number, lat2: number, lng2: number): number {
  const dLat = toRadians(lat2 - lat1);
  const dLng = toRadians(lng2 - lng1);
  const a =
    Math.sin(dLat / 2) * Math.sin(dLat / 2) +
    Math.cos(toRadians(lat1)) * Math.cos(toRadians(lat2)) * Math.sin(dLng / 2) * Math.sin(dLng / 2);
  const c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
  return EARTH_RADIUS_METERS * c;
}

/**
 * Validates employee GPS coordinates against branch geofence configuration.
 */
export function evaluateGeofence(input: GeofenceEvaluationInput): GeofenceEvaluationResult {
  const { branch, employeeExempt = false, lat, lng, isMocked = false } = input;
  const hasCoords = typeof lat === 'number' && typeof lng === 'number' && Number.isFinite(lat) && Number.isFinite(lng);
  const branchConfigured =
    branch !== null &&
    branch.latitude !== null &&
    branch.longitude !== null &&
    Number.isFinite(Number(branch.latitude)) &&
    Number.isFinite(Number(branch.longitude));

  const distance =
    hasCoords && branchConfigured
      ? Math.round(haversineMeters(Number(branch!.latitude), Number(branch!.longitude), lat!, lng!) * 10) / 10
      : null;

  const radius = branch?.geofence_radius_meters ? Number(branch.geofence_radius_meters) : 150;
  const enforced = Boolean(branch && Number(branch.geofence_enabled) === 1 && branchConfigured);

  if (enforced && isMocked) {
    return {
      allowed: false,
      status: 'blocked_mock_gps',
      distanceMeters: distance,
      radiusMeters: radius,
      reason: 'Mock GPS location detected. Disable mock location apps to mark attendance.',
    };
  }

  if (!enforced) {
    return {
      allowed: true,
      status: 'not_enforced',
      distanceMeters: distance,
      radiusMeters: branchConfigured ? radius : null,
      reason: null,
    };
  }

  if (employeeExempt) {
    return {
      allowed: true,
      status: 'exempt',
      distanceMeters: distance,
      radiusMeters: radius,
      reason: null,
    };
  }

  if (!hasCoords) {
    return {
      allowed: false,
      status: 'missing_location',
      distanceMeters: null,
      radiusMeters: radius,
      reason: 'GPS location is required because campus geofencing is active.',
    };
  }

  if (distance !== null && distance <= radius) {
    return {
      allowed: true,
      status: 'inside',
      distanceMeters: distance,
      radiusMeters: radius,
      reason: null,
    };
  }

  const branchLabel = branch?.name ? ` (${branch.name})` : '';
  return {
    allowed: false,
    status: 'outside',
    distanceMeters: distance,
    radiusMeters: radius,
    reason: `You are ${distance ?? 'unknown'}m away from campus${branchLabel}. Allowed radius is ${radius}m.`,
  };
}
