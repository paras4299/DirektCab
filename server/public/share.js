(() => {
  const $ = i => document.getElementById(i), box = $('map'), token = location.pathname.split('/')[2]; let map, car, timer, ink = '#000';
  const time = t => new Date(t).toLocaleTimeString('en-IN', { timeZone: 'Asia/Kolkata', hour: 'numeric', minute: '2-digit' }).toUpperCase(), ago = t => { const m = Math.round((Date.now() - t) / 6e4); return m < 1 ? 'just now' : `${m} min ago`; }, short = n => n.split(',')[0];
  const dot = (p, fill) => L.circleMarker(p, { radius: 8, color: ink, weight: 4, fillColor: fill, fillOpacity: 1 }).addTo(map);
  async function load() {
    let b; try { const r = await fetch('/api/shared', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ token }) }); b = await r.json(); if (r.status === 404) { clearInterval(timer); $('h').textContent = b.error; $('s').textContent = ''; for (const i of ['off', 'map', 'car', 'gm']) $(i).hidden = true; return; } if (!r.ok) return; } catch { return; }
    $('h').textContent = b.eta ? `Arriving about ${time(b.eta)}` : `${short(b.from)} to ${short(b.to)}`; $('s').textContent = b.pos ? `${short(b.from)} to ${short(b.to)}. ${b.leftKm} km left, updated ${ago(b.pos.at)}.` : 'Waiting for the car location.'; $('off').hidden = !b.offRoute;
    const c = $('car'); if (c.hidden) { c.hidden = false; const p = document.createElement('span'), n = document.createElement('span'); p.className = 'plate'; p.textContent = b.driver.plate; n.textContent = `${b.driver.color} ${b.driver.car}, driven by ${b.driver.name}`; c.append(p, n); }
    if (!map) { map = L.map(box, { zoomControl: false }); L.control.zoom({ position: 'bottomright' }).addTo(map); L.tileLayer(box.dataset.tile, { maxZoom: 19, attribution: box.dataset.credit }).addTo(map); L.polyline(b.route.pts, { color: '#fff', weight: 10 }).addTo(map); const l = L.polyline(b.route.pts, { color: ink, weight: 6, dashArray: b.route.src === 'estimate' ? '8 10' : null }).addTo(map); map.fitBounds(l.getBounds(), { padding: [30, 30] }); dot([b.pickup.lat, b.pickup.lng], '#fff'); dot([b.drop.lat, b.drop.lng], '#ffb800'); }
    if (b.pos) { const p = [b.pos.lat, b.pos.lng], g = $('gm'); g.hidden = false; g.href = `https://www.google.com/maps/search/?api=1&query=${p.join(',')}`; if (car) car.setLatLng(p); else car = L.marker(p, { icon: L.divIcon({ className: '', iconSize: [44, 44], html: '<div style="width:44px;height:44px;border-radius:50%;background:#ffb800;border:3px solid #000;display:grid;place-items:center;font:24px/1 Ph">&#xe902;</div>' }) }).addTo(map); }
  }
  load(); timer = setInterval(load, 10e3);
})();
