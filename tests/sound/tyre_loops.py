"""Cuts the tyre loops out of two recordings (see SOUND.md, both CC0):

    python3 tests/sound/tyre_loops.py <maxima burnout.wav> <screeching tyres.wav> <folder>

Then `make sound-level` on assets/sounds, to match the sounds they replace.
"""
import subprocess
import sys
from pathlib import Path

import numpy as np
from scipy.io import wavfile
from scipy.signal import butter, resample_poly, sosfilt, sosfiltfilt

RATE = 44100


def read(path, start, end):
    raw = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", path, "-ac", "1", "-ar", str(RATE), "-f", "f32le", "-"],
        capture_output=True, check=True).stdout
    return np.frombuffer(raw, "f4").astype(float)[int(start * RATE):int(end * RATE)]


def band(x, low, high):
    x = sosfiltfilt(butter(2, low, "high", fs=RATE, output="sos"), x)
    return sosfiltfilt(butter(2, high, "low", fs=RATE, output="sos"), x)


def level(x, window, share, most):
    """Evens the loudness out: share of every swing goes, lifting by most dB at the most."""
    w = np.hanning(int(window * RATE))
    size = np.sqrt(np.convolve(np.pad(x ** 2, len(w), "reflect"), w / w.sum(), "same")[len(w):-len(w)])
    size = np.maximum(size, np.sqrt(np.mean(x ** 2)) * 10 ** (-most / 20))
    return x / size ** share


def join(x, fade):
    """Fades the tail into the head, so the end runs on into the start."""
    n = int(fade * RATE)
    t = np.linspace(0, np.pi / 2, n)
    head = x[:n] * np.sin(t) + x[-n:] * np.cos(t)
    x = np.concatenate([head, x[n:-n]])
    # Start it where it passes through nothing.
    return np.roll(x, -int(np.argmin(np.abs(x) + np.abs(np.roll(x, 1)))))


def loud(x, rms):
    """To a level, with only the tallest peaks rounded off, as audio.squealData does."""
    x = x * rms / np.sqrt(np.mean(x ** 2))
    size = np.abs(x)
    over = size > 0.6
    x[over] = np.sign(x[over]) * (0.6 + 0.29 * np.tanh((size[over] - 0.6) / 0.29))
    return x


def even(x):
    return x / np.sqrt(np.mean(x ** 2))


def rubbing(n):
    """The dull rub under the notes, which a wet bottle hasn't got: repeats every n samples."""
    noise = np.tile(np.random.default_rng(790).uniform(-1, 1, n), 2)
    out = 0
    for hz, gain in ((1300, 1.0), (210, 0.5)):
        sos = butter(1, [hz * 0.62, hz * 1.6], "band", fs=RATE, output="sos")
        soft = butter(2, 2600, "low", fs=RATE, output="sos")
        out = out + gain * even(sosfilt(soft, sosfilt(sos, noise))[n:])
    return even(out)


# Short squeaks that stand alone, and how long each is kept (s).
CHIRPS = ((7.614, 0.17), (43.437, 0.2), (49.653, 0.2), (63.312, 0.24))


def chirp(x, length):
    """One squeak, at once and dying away over its second half."""
    x = x[:int(length * RATE)].copy()
    n = len(x) // 2
    x[-n:] *= np.cos(np.linspace(0, np.pi / 2, n)) ** 2
    x[:88] *= np.linspace(0, 1, 88)
    return x


def main(maxima, bottle, folder):
    folder = Path(folder)
    folder.mkdir(parents=True, exist_ok=True)

    def write(name, x):
        x = loud(x - x.mean(), 0.16)
        wavfile.write(folder / (name + ".wav"), RATE, np.round(x * 32767).astype("<i2"))

    spin = level(band(read(maxima, 3.62, 5.56), 260, 6000), 0.15, 0.8, 9)
    # 1520 Hz down to about 1120: played slower, like a tyre worked harder.
    write("burnout", join(level(resample_poly(spin, 27, 20), 0.15, 0.3, 9), 0.35))

    def slide(start):
        x = band(read(bottle, start, start + 3.3), 260, 4500)
        return even(join(level(x, 0.09, 0.75, 14), 0.35))

    one, two = slide(51.2), slide(28.0)  # at about 970 and 1020 Hz
    # Real tyres are several rough notes at once, clashing, with rubbing between them.
    write("squeal", one + 0.75 * two + 0.75 * rubbing(len(one)))
    for i, (start, length) in enumerate(CHIRPS, 1):
        write("chirp_%d" % i, chirp(band(read(bottle, start - 0.2, start + 0.6), 300, 5000)[int(0.2 * RATE):], length))


if __name__ == "__main__":
    main(*sys.argv[1:4])
