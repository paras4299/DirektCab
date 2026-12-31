# Our own drawing of a CNG dispenser. python3 pump.py writes pump.svg
G='#0B6B3F'
s=f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 300 300"><defs>
<linearGradient id="b" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#fff"/><stop offset=".7" stop-color="#eef1f3"/><stop offset="1" stop-color="#cfd5da"/></linearGradient>
<linearGradient id="g" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#12834f"/><stop offset="1" stop-color="#085532"/></linearGradient>
<linearGradient id="d" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#2d383f"/><stop offset="1" stop-color="#141a1e"/></linearGradient>
<radialGradient id="s"><stop offset="0" stop-color="#000" stop-opacity=".3"/><stop offset="1" stop-color="#000" stop-opacity="0"/></radialGradient></defs>
<ellipse cx="146" cy="279" rx="132" ry="13" fill="url(#s)"/>
<rect x="42" y="258" width="176" height="20" rx="5" fill="#8d969d"/><rect x="42" y="258" width="176" height="7" rx="3.5" fill="#b9c1c7"/>
<rect x="56" y="30" width="148" height="230" rx="14" fill="url(#b)" stroke="#7d868d" stroke-width="3"/>
<path d="M56 78 V44 a14 14 0 0 1 14 -14 H190 a14 14 0 0 1 14 14 V78 Z" fill="url(#g)"/>
<g fill="none" stroke="#fff" stroke-width="8.5" stroke-linecap="round" stroke-linejoin="round"><path d="M106 46 a12.500 12.500 0 1 0 0 17"/><path d="M120 67 V42 L139 67 V42"/><path d="M172 46 a12.500 12.500 0 1 0 1 12 H163"/></g>
<rect x="72" y="92" width="116" height="60" rx="8" fill="url(#d)"/><rect x="82" y="102" width="96" height="17" rx="3" fill="#b7f0cd"/><rect x="82" y="125" width="60" height="17" rx="3" fill="#b7f0cd"/><rect x="148" y="125" width="30" height="17" rx="3" fill="#FFB800"/>
<path d="M88 110.500 h36 M88 133.500 h26" stroke="#0a3d24" stroke-width="5" stroke-linecap="round"/>
<path d="M130 172 c5 14 24 22 24 43 a24 24 0 0 1 -48 0 c0 -10 5 -17 10 -23 c1 7 4 11 9 13 c-3 -13 0 -24 5 -33 z" fill="{G}"/><path d="M131 208 c3 6 10 10 10 18 a11 11 0 0 1 -22 0 c0 -8 8 -11 12 -18 z" fill="#FFB800"/>
<path d="M204 196 C240 206 262 188 258 150 C256 128 252 118 252 104" fill="none" stroke="#15191c" stroke-width="9" stroke-linecap="round"/>
<path d="M204 62 h22 a8 8 0 0 1 8 8 v24 h-30 z" fill="#59636a" stroke="#3b4349" stroke-width="2.500"/>
<path d="M226 50 h30 a7 7 0 0 1 7 7 v44 a8 8 0 0 1 -8 8 h-12 a8 8 0 0 1 -8 -8 v-20 h-9 z" fill="#23292e" stroke="#0f1315" stroke-width="2.500"/><rect x="241" y="64" width="14" height="26" rx="4" fill="#FFB800"/><rect x="212" y="54" width="18" height="12" rx="3" fill="#9aa3aa"/>
</svg>'''
open('pump.svg','w').write(s.replace('.500','.5'))
