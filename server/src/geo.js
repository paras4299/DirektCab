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
/** Leaves out points that do not change the shape of the road. A long road gets a little coarser, never jagged. */
export function thin(pts, max = 700) {
  if (pts.length <= 2) return pts; const cos = Math.cos(pts[0][0] * Math.PI / 180);
  for (let tol = .00012; ; tol *= 1.6) {
    const keep = new Uint8Array(pts.length), todo = [[0, pts.length - 1]]; keep[0] = keep[pts.length - 1] = 1; let n = 2;
    while (todo.length) { const [a, b] = todo.pop(), ax = pts[a][1] * cos, ay = pts[a][0], dx = pts[b][1] * cos - ax, dy = pts[b][0] - ay, len = dx * dx + dy * dy; let far = 0, at = 0;
      for (let i = a + 1; i < b; i++) { const px = pts[i][1] * cos - ax, py = pts[i][0] - ay, t = len ? Math.max(0, Math.min(1, (px * dx + py * dy) / len)) : 0, d = Math.hypot(px - t * dx, py - t * dy); if (d > far) { far = d; at = i; } }
      if (far > tol) { keep[at] = 1; n++; todo.push([a, at], [at, b]); } }
    if (n <= max) return pts.filter((_, i) => keep[i]);
  }
}
/** Does a driver's trip pass near both places, in the right direction? Part of a route costs less, never below half. */
export function match(trip, pickup, drop, detour) {
  const pts = trip.route.pts, a = project([pickup.lat, pickup.lng], pts), b = project([drop.lat, drop.lng], pts);
  if (a.off > detour || b.off > detour || b.along - a.along < 5) return null;
  const share = Math.min(1, (b.along - a.along) / a.total), full = share > .85;
  return { off: Math.round(a.off + b.off), km: Math.round(trip.route.km * share), full, fare: full ? trip.price : Math.max(1, Math.round(trip.price * Math.max(.5, share) / 10) * 10), at: trip.leave + Math.round(trip.route.min * 6e4 * a.along / a.total) };
}
export const istDay = ms => new Date(ms + 198e5).toISOString().slice(0, 10);
