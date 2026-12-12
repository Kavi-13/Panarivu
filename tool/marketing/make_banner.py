"""Renders docs/screenshots/banner.png (1280x640: README hero and GitHub social preview).

Run from the repo root after refreshing screenshots:
    python3 tool/marketing/make_banner.py
Needs Pillow. Headline copy follows .agents/product-marketing.md (pain of paying angle).
"""
from PIL import Image, ImageDraw, ImageFont

W, H = 1280, 640
ACCENT = (125, 211, 252)
FONT = 'assets/fonts/Geist-{}.ttf'
SHOTS = 'docs/screenshots/'


def font(weight, size):
    return ImageFont.truetype(FONT.format(weight), size)


def main():
    corners = Image.new('RGB', (2, 2))
    corners.putdata([(10, 30, 66), (22, 78, 140), (14, 44, 92), (30, 105, 175)])
    bg = corners.resize((W, H), Image.BILINEAR)
    d = ImageDraw.Draw(bg)

    mark = Image.open('assets/brand/mark.png').convert('RGBA').resize((92, 92), Image.LANCZOS)
    bg.paste(mark, (56, 52), mark)
    d.text((160, 66), 'Panarivu', font=font('Bold', 44), fill='white')
    d.text((162, 116), 'by TechInsight AI', font=font('Medium', 20), fill=(186, 215, 240))

    for i, (line, colour) in enumerate([('UPI made paying', 'white'), ('painless.', 'white'),
                                         ('Panarivu makes it', ACCENT), ('visible.', ACCENT)]):
        d.text((56, 200 + i * 66 + (10 if i > 1 else 0)), line, font=font('Bold', 58), fill=colour)

    y = 500
    for t in ['Pay from any UPI app and log it as you pay',
              'Know who owes you, and since when',
              'Your data stays on your phone']:
        d.ellipse((58, y + 9, 68, y + 19), fill=ACCENT)
        d.text((82, y), t, font=font('SemiBold', 22), fill=(226, 236, 246))
        y += 36

    def phone(name, x, y, h, rot=0):
        im = Image.open(SHOTS + name).convert('RGB')
        w = int(im.width * h / im.height)
        shot = im.resize((w, h), Image.LANCZOS)
        frame = Image.new('RGBA', (w + 20, h + 20), (0, 0, 0, 0))
        ImageDraw.Draw(frame).rounded_rectangle((0, 0, w + 19, h + 19), 30, fill=(15, 23, 42))
        mask = Image.new('L', (w, h), 0)
        ImageDraw.Draw(mask).rounded_rectangle((0, 0, w - 1, h - 1), 22, fill=255)
        frame.paste(shot, (10, 10), mask)
        if rot:
            frame = frame.rotate(rot, expand=True, resample=Image.BICUBIC)
        shadow = frame.getchannel('A').point(lambda a: 70 if a else 0)
        bg.paste((0, 0, 0), (x + 10, y + 14), shadow)
        bg.paste(frame, (x, y), frame)

    phone('2-pay-any-upi-app.png', 700, 120, 470, rot=6)
    phone('5-people.png', 1010, 150, 450, rot=-5)
    phone('1-home.png', 840, 70, 540)
    bg.save(SHOTS + 'banner.png', optimize=True)


if __name__ == '__main__':
    main()
