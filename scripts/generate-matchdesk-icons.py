#!/usr/bin/env python3
"""Regenerate the native MatchDesk icons with Pillow."""

from pathlib import Path

from PIL import Image, ImageDraw


ROOT = Path(__file__).resolve().parents[1]
BLUE = '#2355D8'
WHITE = '#FFFFFF'
CANVAS = 1024


def icon(size, background='tile', symbol_scale=1.0):
    art = Image.new('RGBA', (CANVAS, CANVAS))
    draw = ImageDraw.Draw(art)
    bounds = (0, 0, CANVAS - 1, CANVAS - 1)
    if background == 'tile':
        draw.rounded_rectangle(bounds, radius=232, fill=BLUE)
    elif background == 'round':
        draw.ellipse(bounds, fill=BLUE)
    elif background == 'solid':
        draw.rectangle(bounds, fill=BLUE)

    mark = ((.28, .66), (.28, .35), (.5, .56), (.72, .35), (.72, .66))
    points = [tuple(round((.5 + (n - .5) * symbol_scale) * CANVAS) for n in point)
              for point in mark]
    width = round(.084 * symbol_scale * CANVAS)
    draw.line(points, fill=WHITE, width=width, joint='curve')
    radius = width / 2
    for x, y in points:
        draw.ellipse((x - radius, y - radius, x + radius, y + radius), fill=WHITE)

    result = art.resize((size, size), Image.Resampling.LANCZOS)
    return result.convert('RGB') if background == 'solid' else result


def main():
    ico_sizes = [(n, n) for n in (16, 24, 32, 48, 64, 128, 256)]
    icon(256).save(ROOT / 'flutter/assets/matchdesk-mark.png')
    icon(256).save(ROOT / 'flutter/windows/runner/resources/app_icon.ico', sizes=ico_sizes)
    icon(1024).save(ROOT / 'flutter/macos/Runner/AppIcon.icns')
    icon(256).save(ROOT / 'res/icon.ico', sizes=ico_sizes)
    icon(32).save(ROOT / 'res/tray-icon.ico', sizes=[(16, 16), (32, 32)])

    ios = ROOT / 'flutter/ios/Runner/Assets.xcassets/AppIcon.appiconset'
    for image_path in ios.glob('Icon-App-*.png'):
        with Image.open(image_path) as previous:
            size = previous.width
        icon(size, 'solid').save(image_path)
    launch = ios.with_name('LaunchImage.imageset')
    for scale, suffix in ((1, ''), (2, '@2x'), (3, '@3x')):
        icon(72 * scale).save(launch / f'LaunchImage{suffix}.png')

    android = ROOT / 'flutter/android/app/src/main/res'
    for density, size in {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96,
                          'xxhdpi': 144, 'xxxhdpi': 192}.items():
        mipmap = android / f'mipmap-{density}'
        icon(size).save(mipmap / 'ic_launcher.png')
        icon(size, 'round').save(mipmap / 'ic_launcher_round.png')
        icon(size * 9 // 4, None).save(mipmap / 'ic_launcher_foreground.png')
        icon(size // 2, None, 1.6).save(mipmap / 'ic_stat_logo.png')

    for name, size in {'icon.png': 512, '128x128.png': 128, '128x128@2x.png': 256,
                       'mac-icon.png': 1024}.items():
        icon(size).save(ROOT / 'res' / name)
    icon(256).save(ROOT / 'fastlane/metadata/android/en-US/images/icon.png')


if __name__ == '__main__':
    main()
