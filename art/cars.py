# Our own car drawings, seen from the side. python3 cars.py writes the SVG files.
D='''<defs><linearGradient id="b" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff"/><stop offset=".5" stop-color="#f1f3f5"/><stop offset=".78" stop-color="#cfd4d9"/><stop offset="1" stop-color="#9ea5ac"/></linearGradient><linearGradient id="g" x1="0" y1="0" x2=".35" y2="1"><stop offset="0" stop-color="#5b6b78"/><stop offset=".45" stop-color="#2b353d"/><stop offset="1" stop-color="#12181c"/></linearGradient><radialGradient id="s"><stop offset="0" stop-color="#000" stop-opacity=".34"/><stop offset="1" stop-color="#000" stop-opacity="0"/></radialGradient><linearGradient id="l" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#fff"/><stop offset="1" stop-color="#b9d3e6"/></linearGradient></defs>'''
def wheel(x,y,r):
    import math
    sp=''.join(f'<path d="M{x} {y}L{x+(r*.6)*math.cos(a-.17):.1f} {y+(r*.6)*math.sin(a-.17):.1f}L{x+(r*.6)*math.cos(a+.17):.1f} {y+(r*.6)*math.sin(a+.17):.1f}Z" fill="#eef0f2"/>' for a in [i*math.pi*2/8 for i in range(8)])
    return f'<circle cx="{x}" cy="{y}" r="{r+5}" fill="#1a1d20"/><circle cx="{x}" cy="{y}" r="{r}" fill="#23272b"/><circle cx="{x}" cy="{y}" r="{r*.66:.1f}" fill="#7b838a"/><circle cx="{x}" cy="{y}" r="{r*.6:.1f}" fill="#4b5258"/>{sp}<circle cx="{x}" cy="{y}" r="{r*.15:.1f}" fill="#c9ced2"/>'
def car(name,body,glass,lines,handles,w1,w2,y,r,front,back,extra='',sill=None):
    s=f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 600 300">{D}<ellipse cx="300" cy="{y+r+3}" rx="285" ry="15" fill="url(#s)"/><path d="{body}" fill="url(#b)" stroke="#8b9299" stroke-width="2.2" stroke-linejoin="round"/>'
    s+=''.join(f'<path d="{g}" fill="url(#g)" stroke="#14191d" stroke-width="3" stroke-linejoin="round"/>' for g in glass)
    s+=f'<path d="{lines}" fill="none" stroke="#a3aab1" stroke-width="2.2" stroke-linecap="round"/>'+''.join(f'<rect x="{x}" y="{yy}" width="25" height="6" rx="3" fill="#fff" stroke="#8b9299" stroke-width="1.5"/>' for x,yy in handles)
    s+=f'<path d="{sill}" fill="#2b3035"/>' if sill else ''
    s+=f'<path d="{front}" fill="url(#l)" stroke="#6f7a84" stroke-width="2"/><path d="{back}" fill="#c8261c" stroke="#8d1610" stroke-width="1.6"/>{extra}{wheel(w1,y,r)}{wheel(w2,y,r)}</svg>'
    open(name+'.svg','w').write(s)
# front of every car is on the right
car('hatchback','M62 226 C52 224 48 212 49 196 C50 168 56 146 72 132 C92 104 116 84 146 77 C196 67 286 66 326 76 C360 86 394 116 420 141 C462 146 506 153 528 168 C543 178 547 196 545 214 C544 223 538 227 528 228 Z',
 ['M97 136 C110 110 128 96 152 92 L212 88 L212 138 Z','M224 88 C262 85 292 86 314 92 L330 139 L224 138 Z','M326 95 C350 104 374 124 389 141 L342 140 Z'],
 'M218 86 L218 214 M338 142 C346 170 342 196 330 214 M112 214 L112 170 M74 150 C200 156 380 152 470 158 M118 216 L432 216',[(182,154),(296,154)],138,452,222,36,
 'M486 162 C510 164 526 170 534 182 C518 186 498 180 486 162 Z','M58 150 L84 148 C82 164 74 172 55 176 Z','<path d="M336 132 q-2 -13 12 -13 q13 1 13 14 z" fill="#e3e7ea" stroke="#8b9299" stroke-width="2"/><path d="M508 206 L544 204 L542 216 L510 217 Z" fill="#30363b"/>',sill='M186 224 L404 224 L400 233 L190 233 Z')
car('sedan','M34 224 C26 220 24 204 27 188 C31 168 44 157 64 152 C88 147 108 146 126 142 C158 112 186 92 220 85 C262 77 312 77 346 87 C380 98 408 122 434 143 C482 147 532 153 556 168 C572 178 577 196 575 212 C574 222 567 226 557 227 Z',
 ['M150 140 C172 116 194 101 218 96 L254 93 L254 141 Z','M266 93 C296 91 320 93 338 99 L354 142 L266 141 Z','M350 102 C374 112 392 128 406 144 L366 143 Z'],
 'M260 91 L260 214 M362 145 C372 172 366 196 354 214 M168 214 L168 172 M46 168 C200 160 400 156 498 162 M146 216 L452 216',[(222,157),(322,157)],128,476,221,35,
 'M512 162 C538 164 556 170 564 182 C548 187 526 181 512 162 Z','M34 172 L68 164 C68 178 60 186 29 190 Z','<path d="M358 135 q-2 -13 12 -13 q13 1 13 14 z" fill="#e3e7ea" stroke="#8b9299" stroke-width="2"/><path d="M536 204 L574 202 L572 214 L538 215 Z" fill="#30363b"/>',sill='M176 223 L428 223 L424 232 L180 232 Z')
car('suv','M40 224 C32 220 30 206 31 188 C32 158 38 136 50 118 C58 94 74 76 100 70 C180 58 316 58 362 70 C394 80 418 106 438 129 C486 134 536 142 556 158 C570 170 573 192 571 210 C570 221 564 226 554 226 Z',
 ['M66 124 C74 102 86 88 106 83 L156 80 L156 127 Z','M168 79 L258 77 L258 128 L168 127 Z','M270 77 C308 76 336 78 354 85 L368 130 L270 128 Z','M366 88 C388 98 404 114 416 131 L380 130 Z'],
 'M162 76 L162 206 M264 76 L264 212 M376 133 C386 164 380 194 368 212 M44 146 C200 148 400 144 498 152 M150 214 L450 214',[(226,144),(338,144)],128,474,216,40,
 'M514 150 C540 152 556 160 562 174 C546 178 524 172 514 150 Z','M38 132 L56 130 C58 152 52 170 33 172 Z','<path d="M100 66 L350 64" stroke="#5b646c" stroke-width="5" stroke-linecap="round"/><path d="M372 122 q-2 -14 13 -14 q14 1 14 15 z" fill="#e3e7ea" stroke="#8b9299" stroke-width="2"/><path d="M530 196 L571 194 L569 210 L532 211 Z" fill="#30363b"/>',sill='M182 218 L420 218 L416 229 L186 229 Z')
car('tempo','M30 232 C24 228 23 214 23 196 L26 78 C27 54 40 42 64 40 L404 38 C436 40 456 58 474 92 L496 134 C528 140 556 148 566 166 C575 184 576 204 574 220 C573 229 567 233 557 233 Z',
 ['M44 66 L118 63 L118 122 L43 122 Z','M130 63 L206 62 L206 122 L130 122 Z','M218 62 L294 61 L294 122 L218 122 Z','M306 61 L366 60 L366 122 L306 122 Z','M382 62 C414 60 432 68 446 94 L464 134 L382 132 Z'],
 'M374 52 L374 218 M300 132 L300 218 M472 136 C476 170 470 200 460 218 M32 150 L488 150 M32 218 L460 218',[(334,160),(388,160)],124,486,226,36,
 'M528 152 C548 156 562 166 566 180 C550 182 534 174 528 152 Z','M25 158 L39 158 L39 196 L24 196 Z','<path d="M462 128 l16 -2 l3 22 l-15 2 z" fill="#30363b"/><path d="M534 202 L575 200 L573 216 L536 217 Z" fill="#30363b"/>',sill='M170 226 L438 226 L434 238 L174 238 Z')
