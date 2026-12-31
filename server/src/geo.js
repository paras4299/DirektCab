// Distances and route matching.
const rad = d => d * Math.PI / 180;
export function km(a, b) {
  const s = Math.sin(rad(b[0] - a[0]) / 2) ** 2 + Math.cos(rad(a[0])) * Math.cos(rad(b[0])) * Math.sin(rad(b[1] - a[1]) / 2) ** 2;
  return 12742 * Math.asin(Math.min(1, Math.sqrt(s)));
}
/** Nearest point of a route: how far off it the place is, and how far along it. */
export function project(p, pts) {
  let best = { off: Infinity, along: 0 }, run = 0; const k = Math.cos(rad(p[0]));
  for (let i = 1; i < pts.length; i++) {
    const a = pts[i - 1], b = pts[i], len = km(a, b), bx = (b[1] - a[1]) * k, by = b[0] - a[0], px = (p[1] - a[1]) * k, py = p[0] - a[0];
    const t = Math.max(0, Math.min(1, (px * bx + py * by) / (bx * bx + by * by || 1)));
    const off = km(p, [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t]);
    if (off < best.off) best = { off, along: run + len * t };
    run += len;
  }
  return { ...best, total: run };
}
export function thin(pts, max = 400) { if (pts.length <= max) return pts; const s = (pts.length - 1) / (max - 1); return Array.from({ length: max }, (_, i) => pts[Math.round(i * s)]); }
/** Does a driver's trip pass near both places, in the right direction? Part of a route costs less, never below half. */
export function match(trip, pickup, drop, detour) {
  const pts = trip.route.pts, a = project([pickup.lat, pickup.lng], pts), b = project([drop.lat, drop.lng], pts);
  if (a.off > detour || b.off > detour || b.along - a.along < 5) return null;
  const share = Math.min(1, (b.along - a.along) / a.total), full = share > .85;
  return { off: Math.round(a.off + b.off), km: Math.round(trip.route.km * share), full, fare: full ? trip.price : Math.max(1, Math.round(trip.price * Math.max(.5, share) / 10) * 10), at: trip.leave + Math.round(trip.route.min * 6e4 * a.along / a.total) };
}
export const istDay = ms => new Date(ms + 198e5).toISOString().slice(0, 10);
