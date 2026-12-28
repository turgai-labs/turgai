"""Mixes the narration with the music, and puts both on a film: the two-minute one, with --short the one-minute one,
or with --story the one that tells what Turgai is for.

Run from the repo root after ConceptMotion film dist/film/picture124.mp4, film --short dist/film/picture-short.mp4
or film --story dist/film/picture-story.mp4.
"""
from pathlib import Path
import array
import math
import re
import subprocess
import sys

film = Path('dist/film')
# The uncompressed export. The picture was timed to an MP3 of it, which starts 24 ms later.
song = Path.home() / 'Desktop/Project - 28.12.26, 21.33.aif'
late = 24
beat = 60 / 124

# Each paragraph's take, and the beat it starts on, counted from zero. Each is kept whole: cut into phrases set on
# beats of their own, the reading loses its rhythm.
if '--story' in sys.argv:
    name, takes, picture, length = 'story', film / 'story-takes', film / 'picture-story.mp4', 86
    paragraphs = [
        ('daysc', 4), ('n2a', 22.5), ('p3b', 52.5), ('n4b', 71), ('s1b', 92), ('n6a', 111), ('h1c', 122.5),
        ('z7a', 135.5), ('8a', 165),
    ]
elif '--short' in sys.argv:
    name, takes, picture, length = 'short', film / 'one-minute-takes', film / 'picture-short.mp4', 60
    paragraphs = [
        ('01b', 4.5), ('02c', 16), ('03c', 28.5), ('04c', 42), ('05c', 51), ('08a', 71.5), ('09b', 80.5), ('06c', 96),
        ('07b', 114.5),
    ]
else:
    name, takes, picture, length = 'thomas', film / 'two-minute-takes/thomas', film / 'picture124.mp4', 120
    paragraphs = [
        ('01b', 5), ('02a', 17.25), ('03b', 34.5), ('04b', 53), ('05b', 73), ('06b', 95), ('07a', 109),
        ('08p', 130), ('09p', 145.5), ('10a', 165), ('11a', 184.5), ('12b', 209.5), ('13a', 231),
    ]

# How loud things are, in LUFS and dB.
spoken = -20
finished = -18
under, between, open_ = -14.5, -10, -5.5


def ffmpeg(*arguments, **options):
    return subprocess.run(['ffmpeg', '-hide_banner', '-nostats', '-y', *map(str, arguments)], check=True,
                          capture_output=True, **options)


def loudness(path):
    said = ffmpeg('-i', path, '-af', 'ebur128=framelog=quiet', '-f', 'null', '-').stderr.decode()
    return float(re.findall(r'I: +(-[\d.]+)', said)[-1])


def lasts(path):
    return float(subprocess.check_output(['ffprobe', '-v', 'error', '-show_entries', 'format=duration', '-of',
                                          'csv=p=0', path]))


# The voice, as it was read: one volume for all of it, and its harshness, from 2 kHz up, softened by tone.
# Only the few syllables that still jump out there, or in its S sounds, are held.
inputs, graph, speech = [], '', []
read = [(lasts(path), loudness(path)) for path in (takes / f'{take}.wav' for take, _ in paragraphs)]
as_read = 10 * math.log10(sum(long * 10 ** (loud / 10) for long, loud in read) / sum(long for long, _ in read))
for index, (take, count) in enumerate(paragraphs):
    path = takes / f'{take}.wav'
    start = 0.025 + count * beat
    speech.append((start, start + lasts(path)))
    assert index == 0 or start > speech[-2][1] + 0.3, take
    inputs += ['-i', path]
    graph += (f'[{index}:a]volume={spoken - as_read:.2f}dB,'
              f'adelay={round(start * 1000)}[p{index}];')
graph += ''.join(f'[p{index}]' for index in range(len(paragraphs)))
graph += f'amix=inputs={len(paragraphs)}:normalize=0,apad=whole_dur={length},atrim=end={length},'
graph += 'equalizer=f=3400:t=q:w=0.6:g=-3.5,treble=f=6000:t=q:w=0.5:g=-6,'
graph += '''acrossover=split=1800 5500:order=4th[body][edge][air];
[edge]acompressor=threshold=-27dB:ratio=2:attack=8:release=150:knee=6dB[edge2];
[air]acompressor=threshold=-34dB:ratio=2:attack=4:release=100:knee=6dB[air2];
[body][edge2][air2]amix=inputs=3:normalize=0,pan=stereo|c0=c0|c1=c0[out]'''
voice = film / f'voice-{name}.wav'
ffmpeg(*inputs, '-filter_complex', graph, '-map', '[out]', '-c:a', 'pcm_s24le', voice)


# The music's level: open before the voice and after it, up a little where it rests, and down in time for each paragraph.
def eased(amount):
    return (1 - math.cos(math.pi * min(1, max(0, amount)))) / 2


def level(time):
    before = max((end for _, end in speech if end <= time), default=None)
    after = min((start for start, _ in speech if start > time), default=None)
    if any(start <= time < end for start, end in speech):
        return under
    if before is None:
        return under + (open_ - under) * eased((after - time) / (3 * beat))
    if after is None:
        return under + (open_ - under) * eased((time - before - 0.2) / (4 * beat))
    rise = eased((time - before - 0.15) / (2 * beat))
    fall = eased((after - time) / (1.5 * beat))
    return under + (between - under) * min(rise, fall, eased((after - before - 0.6) / 1.2))


ride = array.array('h', (round(32767 * 10 ** (level(tick / 1000) / 20)) for tick in range(length * 1000)))
# Its tone: deep but muted, its top rolled off, and less where the voice's warmth is, so the two don't blur. It's wider
# than it was, but for its bass, and a wide, soft hall gives it space; the bass stays out of that, or it would blur. It
# goes out over the last five seconds.
music = film / f'music-{name}.wav'
ffmpeg('-i', song, '-f', 's16le', '-ar', '1000', '-ac', '1', '-i', '-', '-filter_complex', f"""
[0:a]aresample=48000:resampler=soxr,adelay={late}:all=1,atrim=end={length},pan=stereo|c0=0.5*c0+0.5*c1|c1=0.5*c0-0.5*c1,
highpass=f=120:c=FR,pan=stereo|c0=c0+2*c1|c1=c0-2*c1,
bass=f=90:t=q:w=0.7:g=-1,equalizer=f=320:t=q:w=0.8:g=-2,lowpass=f=1400:p=1,asplit[near][far];
aevalsrc='(random(0)-0.5)*exp(-3.2*t)|(random(1)-0.5)*exp(-3.2*t)':s=48000:d=2,lowpass=f=2500,adelay=30|37[hall];
[far]highpass=f=180[far2];[far2][hall]afir=irnorm=2:irgain=0.25[space];
[near][space]amix=inputs=2:normalize=0:duration=first[wide];
[1:a]aresample=48000,pan=stereo|c0=c0|c1=c0[ride];
[wide][ride]amultiply,afade=t=out:st={length - 5}:d=5:curve=hsin[out]""", '-map', '[out]', '-c:a', 'pcm_s24le', music,
       input=ride.tobytes())

# Both together, brought close to the loudness online video has, with only its highest peaks held.
rough = film / f'rough-{name}.wav'
ffmpeg('-i', voice, '-i', music, '-filter_complex', '[0][1]amix=inputs=2:normalize=0', '-c:a', 'pcm_f32le', rough)
mix = film / f'mix-{name}.wav'
ffmpeg('-i', rough, '-af', f'volume={finished - loudness(rough):.2f}dB,aresample=192000,'
       'alimiter=limit=0.82:attack=4:release=80:level=false:latency=true,aresample=48000', '-c:a', 'pcm_s24le', mix)
rough.unlink()
ffmpeg('-i', picture, '-i', mix, '-map', '0:v', '-map', '1:a', '-c:v', 'copy', '-c:a', 'aac',
       '-b:a', '320k', '-movflags', '+faststart', film / f'turgai-{name}.mp4')
