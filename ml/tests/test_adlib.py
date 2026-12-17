import numpy as np
import pytest
import torch

from podfree_ml import adlib as A

FPS = A.FPS


def _audio_like(rng, seconds: float) -> np.ndarray:
    """Log-mel-like frames: temporally smooth random spectra, distinct everywhere."""
    n = int(seconds * FPS)
    x = rng.standard_normal((n + 4, 64)).astype(np.float32)
    return (x[:-4] + x[1:-3] + x[2:-2] + x[3:-1] + x[4:]) / 5


def _library(src: np.ndarray, segs: list[tuple[float, float]]) -> A.Library:
    fp = A.fingerprint(torch.from_numpy(src))
    win, hop = round(A.WIN_S * FPS / A.POOL), round(A.HOP_S * FPS / A.POOL)
    kernels, t0, s0, s1 = [], [], [], []
    for a, b in segs:
        fa, fb = round(a * FPS / A.POOL), round(b * FPS / A.POOL) - 1
        for s in range(fa, fb - win + 1, hop):
            kernels.append(fp[s : s + win].T)
            t0.append(s * A.POOL / FPS)
            s0.append(a)
            s1.append(b)
    n = len(kernels)
    return A.Library(
        torch.stack(kernels),
        ["src~a"] * n,
        ["src"] * n,
        ["show1"] * n,
        *map(np.array, (t0, s0, s1)),
    )


@pytest.fixture
def two_shows():
    rng = np.random.default_rng(3)
    spot = _audio_like(rng, 30.04)  # one ad, inserted in two different shows
    show1, show2 = _audio_like(rng, 200), _audio_like(rng, 300)
    # source: a 30 s spot at 50 s (found by the DAI diff there)
    src = np.concatenate([show1[: 50 * FPS], spot, show1[50 * FPS :]])
    # target: another show, with its own mastering (gain + spectral tilt), and the
    # spot at 120.02 s (not on the 0.1 s grid: splices fall on codec frames)
    tilt = np.linspace(-1.5, 1.5, 64, dtype=np.float32)[None]
    pre = show2[: 120 * FPS + 1]
    tgt = np.concatenate([pre, spot + 0.4 * tilt, show2[120 * FPS + 1 :]]) + tilt + 1.1
    tgt = tgt + rng.normal(0, 0.05, tgt.shape).astype(np.float32)  # codec noise
    return src, tgt


def test_spot_is_found_in_another_show_despite_eq_and_gain(two_shows):
    src, tgt = two_shows
    lib = _library(src, [(50.0, 80.04)])
    t = torch.from_numpy(tgt)
    hits = A.window_hits(lib, A.fingerprint_phases(t), np.zeros(len(lib), dtype=bool))
    matches = A.chain(lib, hits)
    assert len(matches) == 1
    m = A.extend(matches[0], A.fingerprint(t), A.fingerprint(torch.from_numpy(src)))
    assert m.start == pytest.approx(120.02, abs=0.25)
    assert m.end == pytest.approx(150.06, abs=0.25)
    assert m.score > 0.8


def test_edges_stop_at_the_spot_when_the_library_segment_is_a_whole_break():
    # The source's DAI segment is a break of two spots (A then B); the target has A alone,
    # followed by its own show. The window straddling A's end still matches (4 of 6 s);
    # the edge must follow the audio, not that window.
    rng = np.random.default_rng(5)
    a, b = _audio_like(rng, 30.04), _audio_like(rng, 20)
    show1, show2 = _audio_like(rng, 200), _audio_like(rng, 300)
    src = np.concatenate([show1[: 50 * FPS], a, b, show1[50 * FPS :]])
    tgt = np.concatenate([show2[: 120 * FPS], a + 0.5, show2[120 * FPS :]])
    lib = _library(src, [(50.0, 100.04)])
    t = torch.from_numpy(tgt)
    hits = A.window_hits(lib, A.fingerprint_phases(t), np.zeros(len(lib), dtype=bool))
    matches = A.chain(lib, hits)
    assert len(matches) == 1
    assert matches[0].end > 151  # the straddling window did chain: the case under test
    m = A.extend(matches[0], A.fingerprint(t), A.fingerprint(torch.from_numpy(src)))
    assert m.start == pytest.approx(120.0, abs=0.25)
    assert m.end == pytest.approx(150.04, abs=0.25)


def test_unrelated_audio_has_no_hits(two_shows):
    src, _ = two_shows
    lib = _library(src, [(50.0, 80.04)])
    other = torch.from_numpy(_audio_like(np.random.default_rng(9), 600))
    hits = A.window_hits(lib, A.fingerprint_phases(other), np.zeros(len(lib), dtype=bool))
    assert len(hits) == 0


def test_alignment_from_ads_maps_sponsorblock_around_hits():
    # 1000 s file: library hits at 0-30 s (pre-roll) and 400-460 s (two back-to-back spots)
    al = A.alignment_from_ads([(0, 30), (400, 431), (432, 460)], 1000)
    assert al.shared == pytest.approx(1000 - 30 - 60)
    from podfree_ml import dai

    labs = dai.labels_for(al, "a", [(1, 500.0, 520.0)])  # host-read, on the labelled timeline
    assert [(round(s), round(e)) for _, s, e, o in labs if o == "dai"] == [(0, 30), (400, 460)]
    # 500 s of episode: 30 s pre-roll, then 370 s, then the 60 s break -> 590 s in the file
    assert [(round(s), round(e)) for _, s, e, o in labs if o == "sb"] == [(590, 610)]
