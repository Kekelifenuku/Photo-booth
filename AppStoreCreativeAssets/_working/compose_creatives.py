from pathlib import Path
import sys
from PIL import Image, ImageDraw, ImageFont, ImageFilter, ImageOps


ROOT = Path(__file__).resolve().parents[1]
PROJECT = ROOT.parent
FONT_BLACK = "/Library/Fonts/SF-Pro-Display-Black.otf"
FONT_MEDIUM = "/Library/Fonts/SF-Pro-Display-Medium.otf"
FONT_BOLD = "/Library/Fonts/SF-Pro-Display-Bold.otf"
APP_ICON = PROJECT / "Photo booth/Assets.xcassets/AppIcon.appiconset/AppIcon1024x1024.png"

DIRECTIONS = [
    {
        "folder": "01-Benefit-Focused",
        "name": "Benefit-focused",
        "screen": "01-Studio-Camera.png",
        "headline": ["GOOD NIGHTS,", "KEPT CLOSE."],
        "body": "Four frames. One good story.",
        "ink": "#F5F0E8",
        "secondary": "#EEE3D3",
        "accent": "#D2A968",
        "stroke": "#E4C987",
    },
    {
        "folder": "02-Premium-Product",
        "name": "Premium product",
        "screen": "04-Premium-Strip-Themes.png",
        "headline": ["YOUR POCKET", "PHOTO BOOTH."],
        "body": "Choose a filter. Style your strip.",
        "ink": "#692629",
        "secondary": "#65574D",
        "accent": "#96383B",
        "stroke": "#B89158",
    },
    {
        "folder": "03-Problem-Solution",
        "name": "Problem to solution",
        "screen": "03-Photo-Strip-Detail.png",
        "headline": ["MORE THAN", "ANOTHER SELFIE."],
        "body": "Make a four-frame keepsake to share.",
        "ink": "#FFF9F2",
        "secondary": "#F1E4D7",
        "accent": "#D2A968",
        "stroke": "#E4C987",
    },
]

TARGETS = [
    {
        "key": "Search-Results-3840x2560",
        "size": (3840, 2560),
        "safe": (836, 765, 2168, 1030),
        "preferred_title": 146,
        "body_size": 62,
        "tag_size": 34,
        "icon_size": 86,
    },
    {
        "key": "Product-Page-Header-3840x1646",
        "size": (3840, 1646),
        "safe": (1097, 493, 1646, 661),
        "preferred_title": 82,
        "body_size": 39,
        "tag_size": 23,
        "icon_size": 56,
    },
    {
        "key": "Universal-5244x2950",
        "size": (5244, 2950),
        "safe": (1921, 660, 1402, 962),
        "preferred_title": 108,
        "body_size": 47,
        "tag_size": 30,
        "icon_size": 78,
    },
]


def hex_rgb(value):
    value = value.lstrip("#")
    return tuple(int(value[index:index + 2], 16) for index in (0, 2, 4))


def text_height(font, text):
    box = font.getbbox(text)
    return box[3] - box[1]


def fit_headline(lines, max_width, preferred):
    for size in range(preferred, 35, -2):
        font = ImageFont.truetype(FONT_BLACK, size)
        if max(font.getlength(line) for line in lines) <= max_width:
            return font
    return ImageFont.truetype(FONT_BLACK, 35)


def wrap_text(text, font, max_width):
    words = text.split()
    lines = []
    current = ""
    for word in words:
        candidate = f"{current} {word}".strip()
        if current and font.getlength(candidate) > max_width:
            lines.append(current)
            current = word
        else:
            current = candidate
    if current:
        lines.append(current)
    return lines


def rounded_mask(size, radius):
    mask = Image.new("L", size, 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        (0, 0, size[0] - 1, size[1] - 1), radius=radius, fill=255
    )
    return mask


def make_screen_card(source_path, outer_height, stroke_color):
    source = Image.open(source_path).convert("RGB")
    bezel = max(12, round(outer_height * 0.024))
    inner_height = outer_height - bezel * 2
    inner_width = round(inner_height * source.width / source.height)
    outer_width = inner_width + bezel * 2
    radius = round(outer_height * 0.068)
    screen_radius = max(18, round(inner_width * 0.06))

    card = Image.new("RGBA", (outer_width, outer_height), (0, 0, 0, 0))
    draw = ImageDraw.Draw(card)
    draw.rounded_rectangle(
        (0, 0, outer_width - 1, outer_height - 1),
        radius=radius,
        fill=(17, 16, 16, 255),
        outline=hex_rgb(stroke_color) + (255,),
        width=max(2, round(outer_height * 0.003)),
    )
    inner = source.resize((inner_width, inner_height), Image.Resampling.LANCZOS)
    inner_rgba = inner.convert("RGBA")
    inner_rgba.putalpha(rounded_mask((inner_width, inner_height), screen_radius))
    card.alpha_composite(inner_rgba, (bezel, bezel))
    return card


def draw_tracking(draw, position, text, font, fill, spacing):
    x, y = position
    for character in text:
        draw.text((x, y), character, font=font, fill=fill)
        x += draw.textlength(character, font=font) + spacing


def compose_one(direction, target):
    width, height = target["size"]
    safe_x, safe_y, safe_w, safe_h = target["safe"]
    folder = ROOT / direction["folder"]
    background = Image.open(folder / "Generated-Background.png").convert("RGB")
    canvas = ImageOps.fit(
        background,
        (width, height),
        method=Image.Resampling.LANCZOS,
        centering=(0.5, 0.5),
    ).convert("RGBA")

    margin = max(28, round(min(safe_w, safe_h) * 0.045))
    phone_height = safe_h - margin
    screen_path = PROJECT / "Screenshots" / "iPhone-Light" / direction["screen"]
    phone = make_screen_card(screen_path, phone_height, direction["stroke"])
    phone_width = phone.width
    phone_x = safe_x + safe_w - phone_width - margin
    phone_y = safe_y + (safe_h - phone_height) // 2

    text_x = safe_x + margin
    text_width = phone_x - text_x - margin
    icon_size = target["icon_size"]
    tag_font = ImageFont.truetype(FONT_BOLD, target["tag_size"])
    title_font = fit_headline(
        direction["headline"], text_width, target["preferred_title"]
    )
    body_font = ImageFont.truetype(FONT_MEDIUM, target["body_size"])
    body_lines = wrap_text(direction["body"], body_font, text_width)
    title_heights = [text_height(title_font, line) for line in direction["headline"]]
    body_heights = [text_height(body_font, line) for line in body_lines]
    title_gap = max(7, round(target["preferred_title"] * 0.07))
    body_gap = max(7, round(target["body_size"] * 0.18))
    block_height = (
        icon_size
        + max(18, round(target["preferred_title"] * 0.15))
        + sum(title_heights)
        + title_gap * (len(title_heights) - 1)
        + max(22, round(target["body_size"] * 0.45))
        + max(4, round(target["body_size"] * 0.07))
        + max(12, round(target["body_size"] * 0.28))
        + sum(body_heights)
        + body_gap * (len(body_heights) - 1)
    )
    text_y = safe_y + (safe_h - block_height) // 2

    icon = Image.open(APP_ICON).convert("RGBA").resize(
        (icon_size, icon_size), Image.Resampling.LANCZOS
    )
    icon.putalpha(rounded_mask((icon_size, icon_size), round(icon_size * 0.2)))
    canvas.alpha_composite(icon, (text_x, text_y))

    tag_box = tag_font.getbbox("PHOTO BOOTH")
    tag_y = text_y + (icon_size - (tag_box[3] - tag_box[1])) // 2 - tag_box[1]
    draw = ImageDraw.Draw(canvas)
    draw_tracking(
        draw,
        (text_x + icon_size + max(14, round(icon_size * 0.22)), tag_y),
        "PHOTO BOOTH",
        tag_font,
        hex_rgb(direction["ink"]) + (255,),
        max(1, round(target["tag_size"] * 0.08)),
    )

    y = text_y + icon_size + max(18, round(target["preferred_title"] * 0.15))
    for line, line_height in zip(direction["headline"], title_heights):
        box = title_font.getbbox(line)
        draw.text(
            (text_x, y - box[1]),
            line,
            font=title_font,
            fill=hex_rgb(direction["ink"]) + (255,),
        )
        y += line_height + title_gap

    y += max(10, round(target["body_size"] * 0.25))
    rule_width = max(52, round(target["body_size"] * 1.12))
    rule_height = max(4, round(target["body_size"] * 0.07))
    draw.rounded_rectangle(
        (text_x, y, text_x + rule_width, y + rule_height),
        radius=rule_height // 2,
        fill=hex_rgb(direction["accent"]) + (255,),
    )
    y += rule_height + max(12, round(target["body_size"] * 0.28))
    for line, line_height in zip(body_lines, body_heights):
        box = body_font.getbbox(line)
        draw.text(
            (text_x, y - box[1]),
            line,
            font=body_font,
            fill=hex_rgb(direction["secondary"]) + (255,),
        )
        y += line_height + body_gap

    shadow = Image.new("RGBA", (width, height), (0, 0, 0, 0))
    shadow.alpha_composite(phone, (phone_x + margin // 3, phone_y + margin // 3))
    shadow = shadow.filter(ImageFilter.GaussianBlur(max(12, round(phone_height * 0.025))))
    canvas = Image.alpha_composite(canvas, shadow)
    canvas.alpha_composite(phone, (phone_x, phone_y))

    # Keep all primary elements inside Apple's placement-specific art safe area.
    assert phone_x >= safe_x and phone_y >= safe_y
    assert phone_x + phone.width <= safe_x + safe_w
    assert phone_y + phone.height <= safe_y + safe_h
    assert text_x >= safe_x and text_x + text_width <= phone_x
    assert text_y >= safe_y and y <= safe_y + safe_h

    output = folder / f"{target['key']}.png"
    canvas.convert("RGB").save(output, "PNG", optimize=True)
    return output


def paste_rounded(destination, source, box, radius):
    x, y, width, height = box
    image = source.resize((width, height), Image.Resampling.LANCZOS).convert("RGBA")
    image.putalpha(rounded_mask((width, height), radius))
    destination.alpha_composite(image, (x, y))


def draw_preview_boards():
    icon = Image.open(APP_ICON).convert("RGBA")
    screen_paths = [
        PROJECT / "Screenshots" / "iPhone-Light" / "01-Studio-Camera.png",
        PROJECT / "Screenshots" / "iPhone-Light" / "03-Photo-Strip-Detail.png",
        PROJECT / "Screenshots" / "iPhone-Light" / "04-Premium-Strip-Themes.png",
    ]
    directions = DIRECTIONS
    labels = ["01  BENEFIT-FOCUSED", "02  PREMIUM PRODUCT", "03  PROBLEM → SOLUTION"]
    board_bg = hex_rgb("#F5F0E8")
    ink = hex_rgb("#201B19")
    secondary = hex_rgb("#65574D")
    card_fill = hex_rgb("#FFFCF7")

    # Search-results placement preview: three alternative result cards.
    board = Image.new("RGBA", (3600, 1940), board_bg + (255,))
    draw = ImageDraw.Draw(board)
    title_font = ImageFont.truetype(FONT_BLACK, 68)
    sub_font = ImageFont.truetype(FONT_MEDIUM, 32)
    label_font = ImageFont.truetype(FONT_BOLD, 26)
    app_font = ImageFont.truetype(FONT_BOLD, 48)
    meta_font = ImageFont.truetype(FONT_MEDIUM, 29)
    draw.text((100, 58), "SEARCH RESULTS", font=title_font, fill=ink)
    draw.text(
        (105, 150),
        "Illustrative placement preview  ·  query intent: photo booth",
        font=sub_font,
        fill=secondary,
    )
    search_box = (100, 230, 3500, 314)
    draw.rounded_rectangle(search_box, radius=42, fill=(255, 255, 255, 255), outline=(224, 217, 208, 255), width=2)
    draw.ellipse((145, 249, 171, 275), outline=secondary, width=4)
    draw.line((167, 271, 181, 285), fill=secondary, width=4)
    draw.text((198, 248), "photo booth", font=sub_font, fill=secondary)
    card_xs = [100, 1260, 2420]
    card_y = 380
    card_w = 1080
    card_h = 1430
    for index, (direction, label, x) in enumerate(zip(directions, labels, card_xs)):
        draw.rounded_rectangle(
            (x, card_y, x + card_w, card_y + card_h),
            radius=26,
            fill=card_fill + (255,),
            outline=(224, 217, 208, 255),
            width=2,
        )
        draw.text((x + 34, card_y + 24), label, font=label_font, fill=secondary)
        asset = Image.open(
            ROOT / direction["folder"] / "Search-Results-3840x2560.png"
        ).convert("RGB")
        paste_rounded(board, asset, (x + 30, card_y + 72, 1020, 680), 18)
        icon_size = 100
        row_y = card_y + 790
        mark = icon.resize((icon_size, icon_size), Image.Resampling.LANCZOS)
        mark.putalpha(rounded_mask((icon_size, icon_size), 20))
        board.alpha_composite(mark, (x + 42, row_y))
        draw.text((x + 166, row_y + 5), "Photo Booth", font=app_font, fill=ink)
        draw.text((x + 168, row_y + 62), "Photo & Video", font=meta_font, fill=secondary)
        draw.text((x + 42, row_y + 150), "App Store creative asset", font=meta_font, fill=secondary)
    footer_font = ImageFont.truetype(FONT_MEDIUM, 22)
    draw.text((100, 1860), "Illustrative mockup only — final artwork stays within Apple’s Search Results safe area.", font=footer_font, fill=secondary)
    board.convert("RGB").save(ROOT / "Previews/Search-Results-Preview-Board.png", "PNG", optimize=True)

    # Product-page placement preview: header art above the real screenshot carousel.
    board = Image.new("RGBA", (3600, 1940), board_bg + (255,))
    draw = ImageDraw.Draw(board)
    draw.text((100, 58), "PRODUCT PAGE HEADER", font=title_font, fill=ink)
    draw.text(
        (105, 150),
        "Illustrative product-page context  ·  real app screenshots below each header",
        font=sub_font,
        fill=secondary,
    )
    card_y = 280
    card_h = 1540
    for direction, label, x in zip(directions, labels, card_xs):
        draw.rounded_rectangle(
            (x, card_y, x + card_w, card_y + card_h),
            radius=26,
            fill=card_fill + (255,),
            outline=(224, 217, 208, 255),
            width=2,
        )
        draw.text((x + 34, card_y + 22), label, font=label_font, fill=secondary)
        asset = Image.open(
            ROOT / direction["folder"] / "Product-Page-Header-3840x1646.png"
        ).convert("RGB")
        paste_rounded(board, asset, (x + 22, card_y + 70, 1036, 446), 16)
        icon_size = 90
        mark = icon.resize((icon_size, icon_size), Image.Resampling.LANCZOS)
        mark.putalpha(rounded_mask((icon_size, icon_size), 18))
        row_y = card_y + 550
        board.alpha_composite(mark, (x + 44, row_y))
        draw.text((x + 158, row_y + 4), "Photo Booth", font=app_font, fill=ink)
        draw.text((x + 160, row_y + 58), "Photo & Video", font=meta_font, fill=secondary)
        thumb_y = card_y + 690
        thumb_w, thumb_h = 132, 286
        gap = 38
        total_w = thumb_w * 3 + gap * 2
        start_x = x + (card_w - total_w) // 2
        for thumb_index in range(3):
            thumb_source = Image.open(screen_paths[thumb_index]).convert("RGB")
            paste_rounded(
                board,
                thumb_source,
                (start_x + thumb_index * (thumb_w + gap), thumb_y, thumb_w, thumb_h),
                14,
            )
        draw.text((x + 44, card_y + 1040), "App interface shown from the existing app.", font=meta_font, fill=secondary)
    draw.text((100, 1860), "Illustrative mockup only — verify final crop in App Store Connect before upload.", font=footer_font, fill=secondary)
    board.convert("RGB").save(ROOT / "Previews/Product-Page-Preview-Board.png", "PNG", optimize=True)


def main():
    for direction in DIRECTIONS:
        for target in TARGETS:
            print(compose_one(direction, target))
    draw_preview_boards()
    print(ROOT / "Previews/Search-Results-Preview-Board.png")
    print(ROOT / "Previews/Product-Page-Preview-Board.png")


if __name__ == "__main__":
    if "--previews-only" in sys.argv:
        draw_preview_boards()
        print(ROOT / "Previews/Search-Results-Preview-Board.png")
        print(ROOT / "Previews/Product-Page-Preview-Board.png")
    else:
        main()
