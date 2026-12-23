"""Draws the three console displays with headless Chrome: python3 Blender/screens.py"""
import json, math, pathlib, random, subprocess, tempfile
OUT = pathlib.Path(__file__).resolve().parent.parent / "SpaceStation/Assets.xcassets"
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
random.seed(4)
C, A, G, D = "#5fe3ff", "#ffb347", "#6dffa8", "#1c5a78"
def t(x, y, s, size=20, col=C, anchor="start", w=500):
    return f'<text x="{x}" y="{y}" font-size="{size}" fill="{col}" text-anchor="{anchor}" font-weight="{w}">{s}</text>'
def frame(title, body, code):
    grid = "".join(f'<path d="M{x} 0V640" />' for x in range(0, 1025, 32)) + "".join(f'<path d="M0 {y}H1024"/>' for y in range(0, 641, 32))
    return (f'<rect width="1024" height="640" fill="#041019"/><g stroke="#0a2433" stroke-width="1">{grid}</g>'
            f'<rect width="1024" height="54" fill="#0b2f43"/>{t(24,37,title,26,"#dff8ff",w=700)}{t(1000,36,code,18,C,"end")}'
            f'{body}<rect x="3" y="3" width="1018" height="634" fill="none" stroke="{D}" stroke-width="4"/>')
def line(f, x0, x1, y, col, fill=False):
    p = " ".join(f"{x},{y+f(x):.1f}" for x in range(x0, x1 + 1, 6))
    return (f'<polygon points="{x0},{y+60} {p} {x1},{y+60}" fill="{col}" opacity=".15"/>' if fill else "") + f'<polyline points="{p}" fill="none" stroke="{col}" stroke-width="3"/>'
def orbit():
    b = '<circle cx="400" cy="350" r="130" fill="#0b4a78"/><circle cx="400" cy="350" r="130" fill="none" stroke="#5fe3ff" stroke-width="3"/>'
    for k in (-90, -50, 0, 50, 90):
        b += f'<ellipse cx="400" cy="350" rx="{abs(k)*1.44:.0f}" ry="130" fill="none" stroke="{C}" opacity=".35"/><path d="M{400-math.sqrt(130**2-k*k):.0f} {350+k}h{2*math.sqrt(130**2-k*k):.0f}" stroke="{C}" opacity=".35"/>'
    for rx, ry, r, c in ((250, 90, -20, A), (300, 190, 15, D), (215, 215, 0, D)):
        b += f'<ellipse cx="400" cy="350" rx="{rx}" ry="{ry}" transform="rotate({r} 400 350)" fill="none" stroke="{c}" stroke-width="3" stroke-dasharray="{"0" if c==A else "8 8"}"/>'
    b += f'<circle cx="632" cy="262" r="11" fill="{A}"/><circle cx="632" cy="262" r="22" fill="none" stroke="{A}" stroke-width="2"/><path d="M650 246l40-40h84" stroke="{A}" fill="none" stroke-width="2"/>{t(694,198,"STATION",20,A,w=700)}'
    for i, (k, v) in enumerate((("ALT", "412 KM"), ("VEL", "7.66 KM/S"), ("INCL", "51.6°"), ("PERIOD", "92.7 MIN"), ("SUNRISE", "04:12"))):
        b += f'<rect x="768" y="{250+i*70}" width="230" height="58" fill="#0b2f43"/>{t(782,286+i*70,k,18,"#8fc6da")}{t(986,288+i*70,v,24,"#fff","end",700)}'
    return frame("ORBITAL NAVIGATION", b, "NAV-1")
def systems():
    b = ""
    for i, (n, v, c) in enumerate((("OXYGEN", 97, G), ("POWER", 82, C), ("WATER", 64, C), ("THERMAL", 71, A))):
        x, r = 140 + i * 248, 82
        L = 2 * math.pi * r
        b += f'<circle cx="{x}" cy="190" r="{r}" fill="none" stroke="#0b2f43" stroke-width="18"/><circle cx="{x}" cy="190" r="{r}" fill="none" stroke="{c}" stroke-width="18" stroke-dasharray="{L*v/100:.0f} {L:.0f}" transform="rotate(-90 {x} 190)"/>{t(x,204,f"{v}%",40,"#fff","middle",700)}{t(x,312,n,22,c,"middle",700)}'
    b += line(lambda x: 26 * math.sin(x / 40) + 9 * math.sin(x / 11), 30, 640, 440, C, True) + line(lambda x: 18 * math.sin(x / 55 + 1), 30, 640, 545, G, True)
    b += t(30, 380, "CABIN PRESSURE", 18, "#8fc6da") + t(30, 500, "CO2 SCRUBBER", 18, "#8fc6da")
    for i in range(6):
        ok = i != 3
        b += f'<rect x="680" y="{360+i*42}" width="314" height="34" fill="#0b2f43"/><circle cx="700" cy="{377+i*42}" r="7" fill="{G if ok else A}"/>{t(718,384+i*42,("HUB","CORRIDOR","AIRLOCK 01","SOLAR WING B","GARDEN","DOCK")[i],19,"#dff8ff")}{t(984,384+i*42,"OK" if ok else "CHECK",18,G if ok else A,"end",700)}'
    return frame("STATION SYSTEMS", b, "SYS-4")
def radar():
    b = ""
    for r in (70, 140, 210, 270):
        b += f'<circle cx="330" cy="350" r="{r}" fill="none" stroke="{D}" stroke-width="2"/>'
    b += f'<path d="M60 350H600M330 80V620" stroke="{D}" stroke-width="2"/><path d="M330 350L560 210A270 270 0 0 0 440 104Z" fill="{G}" opacity=".22"/><path d="M330 350L560 210" stroke="{G}" stroke-width="4"/>'
    for x, y, c in ((420, 200, A), (250, 290, G), (380, 470, G), (180, 440, A), (470, 330, G)):
        b += f'<circle cx="{x}" cy="{y}" r="8" fill="{c}"/><circle cx="{x}" cy="{y}" r="16" fill="none" stroke="{c}" opacity=".5" stroke-width="2"/>'
    b += t(650, 110, "PROXIMITY CONTACTS", 20, "#8fc6da")
    for i in range(5):
        b += f'{t(650,156+i*38,f"TGT-{i+1:02d}",22,"#fff",w=700)}{t(810,156+i*38,f"{random.uniform(.4,9):.2f} KM",22,C)}{t(990,156+i*38,"CLEAR" if i%2 else "TRACK",20,G if i%2 else A,"end")}'
    for i in range(22):
        h = random.randint(20, 210)
        b += f'<rect x="{650+i*15.6:.0f}" y="{600-h}" width="11" height="{h}" fill="{A if h>170 else C}"/>'
    return frame("TRAFFIC AND COMMS", b, "OPS-2")
def touch():
    """Glass control strip: soft blocks of blue, amber and teal."""
    b = '<rect width="1500" height="300" fill="#03070d"/>'
    tones = ["#2f7fd6", "#58b7f0", "#1f4f94", "#f0a04b", "#e8c07a", "#3fb8a8", "#7f8fd9"]
    x = 24
    for w, kind in ((250, "pads"), (330, "wave"), (240, "dial"), (330, "bars"), (250, "pads")):
        if kind == "pads":
            for i in range(4):
                for j in range(3):
                    b += f'<rect x="{x+i*w/4:.0f}" y="{26+j*86}" width="{w/4-10:.0f}" height="74" rx="{30 if (i+j)%3==0 else 14}" fill="{random.choice(tones)}" opacity="{random.uniform(.55,1):.2f}"/>'
        elif kind == "wave":
            b += f'<rect x="{x}" y="26" width="{w-14}" height="246" rx="22" fill="#0a1a30"/>' + "".join(line(lambda q, k=k: (26 - k * 6) * math.sin(q / (22 + 9 * k) + k), int(x + 14), int(x + w - 28), 90 + 60 * k, tones[k]) for k in range(3))
        elif kind == "dial":
            c = x + w / 2 - 6
            for r_, col, f in ((112, tones[1], .8), (88, tones[3], .55), (64, tones[5], .7)):
                L = 2 * math.pi * r_
                b += f'<circle cx="{c}" cy="149" r="{r_}" fill="none" stroke="#0f2440" stroke-width="15"/><circle cx="{c}" cy="149" r="{r_}" fill="none" stroke="{col}" stroke-width="15" stroke-linecap="round" stroke-dasharray="{L*f:.0f} {L:.0f}" transform="rotate(-90 {c} 149)"/>'
            b += f'<circle cx="{c}" cy="149" r="40" fill="{tones[0]}"/>'
        else:
            for i in range(8):
                h = random.randint(60, 230)
                b += f'<rect x="{x+i*(w-10)/8:.0f}" y="26" width="30" height="246" rx="15" fill="#0a1a30"/><rect x="{x+i*(w-10)/8:.0f}" y="{272-h}" width="30" height="{h}" rx="15" fill="{tones[i%7]}"/>'
        x += w + 16
    return b
W, H = 1024, 640
for i, s in enumerate((orbit(), systems(), radar(), touch())):
    W, H = (1500, 300) if i == 3 else (1024, 640)
    d = OUT / f"screen{i}.imageset"
    d.mkdir(parents=True, exist_ok=True)
    (d / "Contents.json").write_text(json.dumps({"images": [{"filename": f"screen{i}.png", "idiom": "universal"}], "info": {"author": "xcode", "version": 1}}, indent=2))
    with tempfile.TemporaryDirectory() as tmp:
        p = pathlib.Path(tmp) / "s.html"
        p.write_text(f'<meta charset="utf-8"><style>*{{margin:0}}svg{{display:block;font-family:"DIN Condensed","Helvetica Neue";letter-spacing:.04em}}</style><svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}">{s}</svg>')
        subprocess.run([CHROME, "--headless", "--disable-gpu", "--hide-scrollbars", f"--user-data-dir={tmp}/p", "--force-device-scale-factor=1", f"--window-size={W},{H}", f"--screenshot={d}/screen{i}.png", p.as_uri()], check=True, capture_output=True, timeout=40)
