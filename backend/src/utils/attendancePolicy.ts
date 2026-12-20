export type AttendancePolicyMode = 'balanced' | 'strict';

export interface BranchPolicyConfig {
  time_window_enabled?: number | null;
  operating_start?: string | null;
  operating_end?: string | null;
  attendance_policy_mode?: string | null;
  check_in_early_minutes?: number | null;
  late_grace_minutes?: number | null;
  late_cutoff_time?: string | null;
  check_in_start?: string | null;
  check_in_end?: string | null;
  check_out_start?: string | null;
  check_out_end?: string | null;
  half_day_enabled?: number | null;
  half_day_check_in_start?: string | null;
  half_day_check_in_end?: string | null;
  half_day_check_out_start?: string | null;
  half_day_check_out_end?: string | null;
}

export interface ResolvedAttendanceWindows {
  enabled: boolean;
  mode: AttendancePolicyMode;
  operatingStart: string;
  operatingEnd: string;
  earlyMinutes: number;
  graceMinutes: number;
  halfDayEnabled: boolean;
  checkInOpen: string;
  onTimeEnd: string;
  lateEnd: string;
  halfDayInEnd: string | null;
  halfDayOutStart: string | null;
  halfDayOutEnd: string | null;
  checkOutOpen: string;
  checkOutClose: string;
  durationMinutes: number;
}

export function toMinutes(hhmm?: string | null): number | null {
  if (!hhmm) return null;
  const m = /^(\d{1,2}):(\d{2})/.exec(hhmm.trim());
  if (!m) return null;
  return Number(m[1]) * 60 + Number(m[2]);
}

export function fromMinutes(total: number): string {
  const clamped = Math.max(0, Math.min(1439, Math.round(total)));
  const h = Math.floor(clamped / 60);
  const m = clamped % 60;
  return `${String(h).padStart(2, '0')}:${String(m).padStart(2, '0')}`;
}

export function fmt12h(hhmm?: string | null): string {
  if (!hhmm) return '-';
  const m = /^(\d{1,2}):(\d{2})/.exec(hhmm.trim());
  if (!m) return hhmm;
  const h24 = Number(m[1]);
  const ampm = h24 >= 12 ? 'PM' : 'AM';
  const h12 = h24 % 12 === 0 ? 12 : h24 % 12;
  return `${h12}:${m[2]} ${ampm}`;
}

/**
 * Single source of truth for organization operating hours & attendance rule bands.
 * Automatically scales Grace / Late / Half-Day windows cleanly for both full-day
 * shifts (e.g. 9:00 AM–3:00 PM) and short college/coaching batches (e.g. 4:00 PM–5:00 PM).
 */
export function resolveAttendanceWindows(branch?: BranchPolicyConfig | null): ResolvedAttendanceWindows {
  const enabled = Number(branch?.time_window_enabled) === 1;
  const mode: AttendancePolicyMode = branch?.attendance_policy_mode === 'strict' ? 'strict' : 'balanced';

  const startMinRaw = toMinutes(branch?.operating_start) ?? toMinutes(branch?.check_in_start) ?? 9 * 60;
  const endMinRaw = toMinutes(branch?.operating_end) ?? toMinutes(branch?.check_out_start) ?? 15 * 60;
  const startMin = startMinRaw;
  const endMin = endMinRaw > startMin ? endMinRaw : Math.min(1439, startMin + 60);
  const duration = Math.max(30, endMin - startMin);

  const earlyMin =
    branch?.check_in_early_minutes !== undefined && branch?.check_in_early_minutes !== null
      ? Math.max(0, Math.min(120, Number(branch.check_in_early_minutes)))
      : 15;
  const graceMin =
    branch?.late_grace_minutes !== undefined && branch?.late_grace_minutes !== null
      ? Math.max(0, Math.min(60, Number(branch.late_grace_minutes)))
      : 5;

  const isShort = duration < 180;
  const defaultLateEnd = isShort
    ? startMin + Math.max(graceMin + 5, Math.min(30, Math.round(duration * 0.25)))
    : startMin + Math.max(graceMin + 10, 30);
  const explicitLateEnd = toMinutes(branch?.late_cutoff_time);
  const lateEndMin = Math.min(
    endMin - 10,
    Math.max(startMin + graceMin, explicitLateEnd !== null && explicitLateEnd >= startMin + graceMin ? explicitLateEnd : defaultLateEnd),
  );

  const halfDayEnabled = mode === 'balanced' && (branch?.half_day_enabled === undefined || branch?.half_day_enabled === null || Number(branch.half_day_enabled) === 1);

  const defaultHdInEnd = isShort
    ? startMin + Math.round(duration * 0.5)
    : startMin + Math.min(150, Math.round(duration * 0.45));
  const explicitHdInEnd = toMinutes(branch?.half_day_check_in_end);
  const hdInEndMin = halfDayEnabled
    ? Math.min(
        endMin - 5,
        Math.max(lateEndMin + 1, explicitHdInEnd !== null && explicitHdInEnd > lateEndMin ? explicitHdInEnd : defaultHdInEnd),
      )
    : null;

  const defaultHdOutStart = isShort ? startMin + Math.round(duration * 0.5) : endMin - Math.min(180, Math.round(duration * 0.5));
  const defaultHdOutEnd = isShort ? startMin + Math.round(duration * 0.75) : defaultHdOutStart + 60;
  const hdOutStartMin = halfDayEnabled
    ? Math.min(endMin - 10, toMinutes(branch?.half_day_check_out_start) ?? defaultHdOutStart)
    : null;
  const hdOutEndMin = halfDayEnabled && hdOutStartMin !== null
    ? Math.min(endMin - 6, Math.max(hdOutStartMin + 5, toMinutes(branch?.half_day_check_out_end) ?? defaultHdOutEnd))
    : null;

  const checkInOpenMin = toMinutes(branch?.check_in_start) !== null && !branch?.operating_start
    ? toMinutes(branch?.check_in_start)!
    : Math.max(0, startMin - earlyMin);
  const onTimeEndMin = startMin + graceMin;

  const checkOutOpenMin = Math.max(startMin + 15, endMin - 5);
  const defaultOutClose = endMin + (isShort ? Math.min(60, Math.round(duration * 0.5)) : 60);
  const explicitOutClose = toMinutes(branch?.check_out_end);
  const checkOutCloseMin = Math.min(
    1439,
    Math.max(endMin + 10, explicitOutClose !== null && explicitOutClose >= endMin ? explicitOutClose : defaultOutClose),
  );

  return {
    enabled,
    mode,
    operatingStart: fromMinutes(startMin),
    operatingEnd: fromMinutes(endMin),
    earlyMinutes: earlyMin,
    graceMinutes: graceMin,
    halfDayEnabled,
    checkInOpen: fromMinutes(checkInOpenMin),
    onTimeEnd: fromMinutes(onTimeEndMin),
    lateEnd: fromMinutes(lateEndMin),
    halfDayInEnd: hdInEndMin !== null ? fromMinutes(hdInEndMin) : null,
    halfDayOutStart: hdOutStartMin !== null ? fromMinutes(hdOutStartMin) : null,
    halfDayOutEnd: hdOutEndMin !== null ? fromMinutes(hdOutEndMin) : null,
    checkOutOpen: fromMinutes(checkOutOpenMin),
    checkOutClose: fromMinutes(checkOutCloseMin),
    durationMinutes: duration,
  };
}

export function evaluateCheckInTime(
  nowTime: string,
  w: ResolvedAttendanceWindows,
): { allowed: true; status: 'present' | 'late' | 'half_day' } | { allowed: false; message: string } {
  if (!w.enabled) return { allowed: true, status: 'present' };
  const nowMin = toMinutes(nowTime) ?? 0;
  const open = toMinutes(w.checkInOpen)!;
  const onTimeEnd = toMinutes(w.onTimeEnd)!;
  const lateEnd = toMinutes(w.lateEnd)!;
  const hdInEnd = w.halfDayInEnd ? toMinutes(w.halfDayInEnd)! : null;

  if (nowMin < open) {
    return {
      allowed: false,
      message: `Check-in is not open yet (${fmt12h(nowTime)}). Check-in opens at ${fmt12h(w.checkInOpen)}.`,
    };
  }
  if (nowMin <= onTimeEnd) {
    return { allowed: true, status: 'present' };
  }
  if (nowMin <= lateEnd) {
    return { allowed: true, status: 'late' };
  }
  if (w.halfDayEnabled && hdInEnd !== null && nowMin <= hdInEnd) {
    return { allowed: true, status: 'half_day' };
  }
  const lastAllowed = w.halfDayEnabled && w.halfDayInEnd ? w.halfDayInEnd : w.lateEnd;
  return {
    allowed: false,
    message: `Check-in closed (${fmt12h(nowTime)}). Last allowed check-in was ${fmt12h(lastAllowed)}. Please contact HR/Admin.`,
  };
}

export function evaluateCheckOutTime(
  nowTime: string,
  existingStatus: string | null | undefined,
  w: ResolvedAttendanceWindows,
): { allowed: true; status: 'present' | 'late' | 'half_day' } | { allowed: false; message: string } {
  if (!w.enabled) {
    return {
      allowed: true,
      status: existingStatus === 'half_day' ? 'half_day' : existingStatus === 'late' ? 'late' : 'present',
    };
  }
  const nowMin = toMinutes(nowTime) ?? 0;
  const outOpen = toMinutes(w.checkOutOpen)!;
  const outClose = toMinutes(w.checkOutClose)!;
  const hdOutStart = w.halfDayOutStart ? toMinutes(w.halfDayOutStart)! : null;
  const hdOutEnd = w.halfDayOutEnd ? toMinutes(w.halfDayOutEnd)! : null;

  if (w.halfDayEnabled && hdOutStart !== null && hdOutEnd !== null && nowMin >= hdOutStart && nowMin <= hdOutEnd) {
    return { allowed: true, status: 'half_day' };
  }
  if (nowMin >= outOpen && nowMin <= outClose) {
    return {
      allowed: true,
      status: existingStatus === 'half_day' ? 'half_day' : existingStatus === 'late' ? 'late' : 'present',
    };
  }
  const hdNote = w.halfDayEnabled && w.halfDayOutStart && w.halfDayOutEnd
    ? ` or Half-Day (${fmt12h(w.halfDayOutStart)} - ${fmt12h(w.halfDayOutEnd)})`
    : '';
  return {
    allowed: false,
    message: `Check-out is closed (${fmt12h(nowTime)}). Allowed: ${fmt12h(w.checkOutOpen)} - ${fmt12h(w.checkOutClose)}${hdNote}.`,
  };
}

export function serializeGeofencePolicy(branch?: (BranchPolicyConfig & {
  id?: string | null;
  name?: string | null;
  latitude?: number | null;
  longitude?: number | null;
  geofence_radius_meters?: number | null;
  geofence_enabled?: number | boolean | null;
}) | null) {
  if (!branch) return null;
  const policy = resolveAttendanceWindows(branch);
  return {
    branchId: branch.id ?? null,
    branchName: branch.name ?? null,
    enabled: Number(branch.geofence_enabled) === 1,
    latitude: branch.latitude ?? null,
    longitude: branch.longitude ?? null,
    radiusMeters: branch.geofence_radius_meters || 150,
    timeWindowEnabled: policy.enabled,
    attendancePolicyMode: policy.mode,
    operatingStart: policy.operatingStart,
    operatingEnd: policy.operatingEnd,
    checkInEarlyMinutes: policy.earlyMinutes,
    lateGraceMinutes: policy.graceMinutes,
    lateCutoffTime: policy.lateEnd,
    halfDayEnabled: policy.halfDayEnabled,
    checkInStart: policy.checkInOpen,
    onTimeEnd: policy.onTimeEnd,
    checkInEnd: policy.lateEnd,
    halfDayCheckInEnd: policy.halfDayInEnd,
    halfDayCheckOutStart: policy.halfDayOutStart,
    halfDayCheckOutEnd: policy.halfDayOutEnd,
    checkOutStart: policy.checkOutOpen,
    checkOutEnd: policy.checkOutClose,
    attendancePolicy: policy,
  };
}
