import numpy as np
import pytest

from podfree_ml import dai

FPS = dai.FINE_FPS


def _audio_like(rng, seconds: float) -> np.ndarray:
    """Log-mel-like frames: temporally smooth random spectra, distinct everywhere."""
    n = int(seconds * FPS)
    x = rng.standard_normal((n + 4, 64)).astype(np.float32)
    x = (x[:-4] + x[1:-3] + x[2:-2] + x[3:-1] + x[4:]) / 5  # smooth over 0.1 s
    return x + np.linspace(-2, 2, 64, dtype=np.float32)[None]  # a typical spectral tilt


@pytest.fixture
def episode():
    rng = np.random.default_rng(1)
    content = _audio_like(rng, 300)  # the labelled edit: 5 min
    # Ad lengths that are not whole 0.1 s fingerprint frames: real ad servers splice at
    # codec-frame boundaries (MP3: 26.1 ms), so shared audio is shifted by fractions.
    lengths = {"a1": 30.04, "a2": 45, "b0": 20.06, "b1": 60}
    ad = {k: _audio_like(rng, s) for k, s in lengths.items()}
    c = lambda s, e: content[int(s * FPS) : int(e * FPS)]
    # A: mid-rolls at 100 s and 200 s. B: a pre-roll and a different mid-roll at 100 s.
    mel_a = np.concatenate([c(0, 100), ad["a1"], c(100, 200), ad["a2"], c(200, 300)])
    mel_b = np.concatenate([ad["b0"], c(0, 100), ad["b1"], c(100, 300)])
    # second download: different gain and a little codec noise
    mel_b = mel_b + 0.7 + rng.normal(0, 0.05, mel_b.shape).astype(np.float32)
    # Re-encoding makes quiet passages disagree for a moment (0.3 s every 20 s,
    # away from the ad boundaries).
    for t in range(45, len(mel_b) // FPS - 5, 20):
        mel_b[t * FPS : t * FPS + 15] = rng.standard_normal((15, 64))
    return mel_a, mel_b


def test_alignment_recovers_inserted_ads(episode):
    al = dai.align_mels(*episode)
    assert al.shared == pytest.approx(300, abs=1.0)
    ins_a, ins_b = al.inserted("a"), al.inserted("b")
    assert len(ins_a) == 2 and len(ins_b) == 2
    np.testing.assert_allclose(ins_a, [(100, 130), (230, 275)], atol=0.3)
    np.testing.assert_allclose(ins_b, [(0, 20), (120, 180)], atol=0.3)


def test_sponsorblock_labels_are_mapped_through_inserts(episode):
    al = dai.align_mels(*episode)
    # a host-read sponsor at 150-170 s on the labelled timeline
    labs_a = dai.labels_for(al, "a", [(1, 150.0, 170.0)])
    labs_b = dai.labels_for(al, "b", [(1, 150.0, 170.0)])
    sb_a = [(s, e) for _, s, e, o in labs_a if o == "sb"]
    sb_b = [(s, e) for _, s, e, o in labs_b if o == "sb"]
    np.testing.assert_allclose(sb_a, [(180, 200)], atol=0.3)  # shifted by A's 30 s mid-roll
    np.testing.assert_allclose(sb_b, [(230, 250)], atol=0.3)  # shifted by B's 20 + 60 s
    assert sum(o == "dai" for *_, o in labs_a) == 2


def test_identical_downloads_have_no_inserts():
    rng = np.random.default_rng(2)
    mel = _audio_like(rng, 200)
    al = dai.align_mels(mel, mel.copy())
    assert al.inserted("a") == [] and al.inserted("b") == []
    assert al.shared == pytest.approx(200, abs=0.5)


def test_repeated_jingle_is_not_mistaken_for_an_insert():
    rng = np.random.default_rng(3)
    jingle = _audio_like(rng, 20)  # long enough that edge refinement alone cannot cover it
    parts = [_audio_like(rng, 60), jingle, _audio_like(rng, 60), jingle, _audio_like(rng, 60)]
    content = np.concatenate(parts)  # the jingle appears twice: anchors there aren't unique
    ad = _audio_like(rng, 40)
    mel_a = np.concatenate([content[: 100 * FPS], ad, content[100 * FPS :]])
    mel_b = content + 0.3
    al = dai.align_mels(mel_a, mel_b)
    np.testing.assert_allclose(al.inserted("a"), [(100, 140)], atol=0.3)
    assert al.inserted("b") == []
    assert al.shared == pytest.approx(len(content) / FPS, abs=0.5)
