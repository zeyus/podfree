import numpy as np
import polars as pl
import pytest
import torch

from podfree_ml import dataset as D
from podfree_ml import evaluate as E
from podfree_ml import export as X
from podfree_ml import postprocess as pp
from podfree_ml.features import FrontendConfig, LogMel, logmel_long, mel_filterbank
from podfree_ml.model import AdDetector, ModelConfig

torch.manual_seed(0)
CFG = FrontendConfig()


def _model(seq="tcn") -> AdDetector:
    m = AdDetector(ModelConfig(seq=seq)).eval()
    # non-trivial BN statistics so the parity tests exercise them
    for mod in m.modules():
        if isinstance(mod, torch.nn.BatchNorm2d | torch.nn.BatchNorm1d):
            mod.running_mean.uniform_(-0.5, 0.5)
            mod.running_var.uniform_(0.5, 2.0)
    return m


def test_logmel_frame_count_and_matches_reference_stft():
    fe = LogMel(CFG)
    pcm = torch.randn(1, CFG.samples_per_step * 6)
    mel = fe(pcm)
    assert mel.shape == (1, CFG.n_mels, 6 * CFG.frames_per_step)
    # reference: torch.stft with the same framing (right-padded, no centring)
    x = torch.nn.functional.pad(pcm, (0, CFG.n_fft - CFG.hop))
    win = torch.hann_window(CFG.n_fft, periodic=True)
    spec = torch.stft(x, CFG.n_fft, CFG.hop, window=win, center=False, return_complex=True)
    ref = torch.log(torch.from_numpy(mel_filterbank(CFG)) @ spec.abs() ** 2 + 1e-6)
    torch.testing.assert_close(mel, ref, atol=1e-3, rtol=1e-3)


def test_logmel_long_chunking_is_exact():
    fe = LogMel(CFG)
    pcm = np.random.default_rng(0).standard_normal(CFG.samples_per_step * 37).astype(np.float32)
    full = fe(torch.from_numpy(pcm)[None])[0].T.numpy()
    chunked = logmel_long(pcm, fe, "cpu", chunk_s=3.0).astype(np.float32)
    np.testing.assert_allclose(chunked, full, atol=2e-2)  # fp16 storage


@pytest.mark.parametrize("seq", ["tcn", "gru"])
def test_output_resolution(seq):
    m = _model(seq)
    with torch.no_grad():
        y = m(m.frontend(torch.randn(2, CFG.samples_per_step * 10)))
    assert y.shape == (2, 3, 10)


def test_chunked_encoding_matches_full_pass():
    m = _model()
    mel = m.frontend(torch.randn(1, CFG.samples_per_step * 50))[0].T.numpy()
    with torch.no_grad():
        full = m.encoder(torch.from_numpy(mel.T.copy())[None])[0]
    chunked = E.embed_mel_chunked(m.encoder, mel, "cpu", chunk_steps=7)
    torch.testing.assert_close(chunked, full, atol=1e-4, rtol=1e-4)


@pytest.mark.parametrize("seq", ["tcn", "gru"])
def test_onnx_export_parity(tmp_path, seq):
    m = _model(seq)
    X.export(m, tmp_path)
    assert X.check_parity(m, tmp_path, seconds=70.0) < 1e-3


def test_ignore_boundaries():
    lab = np.array([0, 0, 0, 1, 1, 1, 1, 0, 0, 0])
    out = D.ignore_boundaries(lab, 1)
    np.testing.assert_array_equal(out, [0, 0, -100, -100, 1, 1, -100, -100, 0, 0])


def test_collate_trims_and_masks():
    ds = D.CropDataset.__new__(D.CropDataset)
    ds.min_steps = ds.max_steps = 4
    ds.fps = 25
    ds.step_seconds = 0.5
    batch = [(torch.randn(64, 6 * 25), torch.arange(6)), (torch.randn(64, 2 * 25), torch.arange(2))]
    mel, lab, mask = ds.collate(batch)
    assert mel.shape == (2, 64, 100) and lab.shape == (2, 4)
    assert mask[1].tolist() == [True, True, False, False]
    assert lab[1, 2:].tolist() == [-100, -100]


class _MemEpisode(D.Episode):
    def mel(self, mmap: bool = True) -> np.ndarray:
        # step i holds the value i, so a crop reveals where it came from
        return np.repeat(np.arange(self.n_steps, dtype=np.float32), 25)[:, None].repeat(64, 1)


def test_hard_negative_crops_hold_the_span():
    n = 2000
    lab = np.zeros(n, dtype=np.int64)
    lab[100:160] = 1
    hard = _MemEpisode("e", "e", "c", n / 2, lab, [(100, 160)], None, [(1500, 1560)])
    plain = _MemEpisode("p", "p", "c", n / 2, np.zeros(n, dtype=np.int64), [], None)
    ds = D.CropDataset([hard, plain], min_steps=200, max_steps=400, length=1, hard_bias=1.0)
    assert ds.hard == [(0, 1500, 1560)]
    for _ in range(50):
        mel, _ = ds[0]
        steps = mel[0, ::25].numpy()
        assert steps[0] <= 1500 and steps[-1] >= 1559  # the whole span is inside the crop
    # no hard negatives: the bias switches off rather than failing
    assert D.CropDataset([plain], 200, 400, length=1, hard_bias=1.0).hard_bias == 0.0


def _probs(p_ad):
    p_ad = np.asarray(p_ad, dtype=np.float32)
    return np.stack([1 - p_ad, p_ad * 0.8, p_ad * 0.2], 1)


def test_postprocess_hysteresis_merge_and_min_len():
    cfg = pp.PostConfig(hi=0.7, lo=0.4, merge_gap=3.0, min_len=8.0, snap=0)
    p = (
        [0.1] * 10
        + [0.5] * 4
        + [0.9] * 20
        + [0.2] * 4
        + [0.8] * 10
        + [0.1] * 10
        + [0.9] * 6
        + [0.0] * 5
    )
    segs = pp.segments(_probs(p), 0.5, cfg)
    # 0.5-run joins the 0.9-run (hysteresis); a 2 s dip is merged; the final 3 s blip is dropped
    assert [(s.cls, s.start, s.end) for s in segs] == [(1, 5.0, 24.0)]


def test_postprocess_promo_weight():
    """Self-promo counts towards P(skip) by ``promo_weight``; 1 is ``1 - P(content)``."""
    n = 60
    p = np.zeros((n, 3), np.float32)
    p[:, 0] = 1.0
    p[20:40] = [0.1, 0.2, 0.7]  # mostly self-promo, 10 s
    w1 = pp.segments(p, 0.5, pp.PostConfig(snap=0, promo_weight=1.0))
    assert [(s.cls, s.start, s.end) for s in w1] == [(2, 10.0, 20.0)]
    assert pp.segments(p, 0.5, pp.PostConfig(snap=0)) == []  # 0.2 + 0.5 * 0.7 < hi
    assert pp.segments(p, 0.5, pp.PostConfig(snap=0, promo_weight=0.0)) == []


def test_postprocess_snaps_to_quiet_frame():
    p = [0.0] * 20 + [0.9] * 40 + [0.0] * 20  # segment 10 s .. 30 s
    energy = np.zeros(80 * 25, dtype=np.float32) + 5.0
    energy[int(9.0 / 0.02)] = -5.0  # a pause 1 s before the start
    energy[int(31.5 / 0.02)] = -5.0  # and 1.5 s after the end
    segs = pp.segments(_probs(p), 0.5, pp.PostConfig(snap=2.0), energy)
    assert segs[0].start == pytest.approx(9.0) and segs[0].end == pytest.approx(31.5)


def test_score_counts():
    labels = np.array([0] * 10 + [1] * 10 + [2] * 4 + [0] * 16)  # 0.5 s steps, 20 s
    segs = [pp.Segment(1, 6.0, 10.0, 0.9), pp.Segment(1, 15.0, 16.0, 0.9)]
    probs = _probs((labels > 0).astype(float))
    c = E.score(labels, probs, segs, 0.5)
    s = c.summary()
    # self-promo (label 2, 10-12 s) is neither ad nor content: ads are 5-10 s
    assert s["ad_recall"] == pytest.approx(4.0 / 5.0)
    assert s["sponsor_recall"] == pytest.approx(4.0 / 5.0)
    assert s["promo_recall"] == pytest.approx(0.0)
    assert s["promo_hours"] == pytest.approx(2.0 / 3600)
    # 6-10 s is all ad; only 15-16 s is wrongly skipped content
    assert c.content_skipped == pytest.approx(1.0)
    # skipping self-promo is never a false skip
    c2 = E.score(labels, probs, [pp.Segment(2, 10.0, 12.0, 0.9)], 0.5).summary()
    assert c2["promo_recall"] == pytest.approx(1.0)
    assert c2["false_skip_s_per_h"] == pytest.approx(0.0)
    assert s["raw_f1"] == pytest.approx(1.0)
    # no origin given: every ad step counts as SponsorBlock
    assert s["sb_recall"] == pytest.approx(s["ad_recall"])
    assert np.isnan(s["dai_recall"])


def test_score_splits_recall_by_label_origin():
    from podfree_ml.dataset import ORIGIN_DAI, ORIGIN_SB

    labels = np.array([0] * 10 + [1] * 10 + [0] * 10 + [1] * 10)  # ads at 5-10 s and 15-20 s
    origin = np.where(labels > 0, ORIGIN_SB, 0)
    origin[30:] = ORIGIN_DAI  # the second ad was found by the DAI diff
    segs = [pp.Segment(1, 15.0, 20.0, 0.9), pp.Segment(1, 5.0, 6.0, 0.9)]
    s = E.score(labels, _probs((labels > 0).astype(float)), segs, 0.5, origin).summary()
    assert s["dai_recall"] == pytest.approx(1.0)
    assert s["sb_recall"] == pytest.approx(0.2)
    assert s["ad_recall"] == pytest.approx(0.6)
    assert s["dai_hours"] == pytest.approx(5.0 / 3600)


def test_step_stats_contrast_is_invariant_to_gain_and_eq():
    from podfree_ml.model import episode_contrast, step_stats

    m = _model()
    mel = m.frontend(torch.randn(1, CFG.samples_per_step * 20) * 0.1)
    eq = 1.3 + 0.5 * torch.linspace(-1, 1, CFG.n_mels)[None, :, None]  # gain + tilt (log domain)

    def contrast(x):
        st = step_stats(x, m.encoder.norm(x), CFG.frames_per_step)
        return episode_contrast(st, st.shape[1], None)

    n = CFG.n_mels
    # spectrum deviations ignore any fixed per-band EQ
    torch.testing.assert_close(contrast(mel + eq)[:, :n], contrast(mel)[:, :n], atol=1e-3, rtol=0)
    # loudness and dynamics deviations ignore a fixed overall gain
    torch.testing.assert_close(contrast(mel + 1.3)[:, n:], contrast(mel)[:, n:], atol=1e-3, rtol=0)


def test_stats_baseline_learns_a_loudness_jump_and_streams_like_evaluate():
    from podfree_ml import baseline as B

    fps, n = CFG.frames_per_step, 400  # 200 s
    rng = np.random.default_rng(0)

    def episode(i):
        mel = rng.normal(0, 1, (n * fps, CFG.n_mels)).astype(np.float32)
        lab = np.zeros(n, dtype=np.int64)
        a = 100 + 40 * i
        lab[a : a + 60] = 1
        mel[a * fps : (a + 60) * fps] += 3.0  # the "ad" is much louder
        return mel, lab

    data = [episode(i) for i in range(4)]

    class Ep(D.Episode):
        def mel(self, mmap=True):
            return self._mel

    eps = []
    for i, (mel, lab) in enumerate(data):
        e = Ep(f"e{i}", f"v{i}", "c", n * 0.5, lab, [], None)
        e._mel = mel
        eps.append(e)
    model = B.fit(eps, "cpu", epochs=5)
    probs = E.predict(model, data[0][0], "cpu")
    p_ad = 1 - probs[:, 0]
    assert p_ad[110:150].mean() > 0.8 and p_ad[:60].mean() < 0.2
    m = E.evaluate_episodes(model, eps[:1], "cpu")
    assert m["ad_recall"] > 0.8


def test_end_epoch_keeps_the_best_f1_while_no_threshold_meets_the_target(
    tmp_path, monkeypatch, capsys
):
    from podfree_ml import train as T

    monkeypatch.setattr(T, "RUNS", tmp_path)
    run = T._Runner(T.TrainConfig(name="t"), _model(), "cpu")
    metrics = iter([0.30, 0.50, 0.40])

    def fake_eval(*_a, **_k):
        f1 = next(metrics)
        keys = ("ad_recall", "sb_recall", "dai_recall", "false_skip_s_per_h")
        return {**dict.fromkeys(keys, 0.5), "raw_f1": f1, "recall_at_target": 0.0}

    monkeypatch.setattr(T.E, "evaluate_episodes", fake_eval)
    for epoch in range(3):
        run.end_epoch(epoch, 1.0, ["val"], 0.0)
    best = torch.load(tmp_path / "t" / "best.pt", weights_only=False)
    assert best["epoch"] == 1
    assert "recall@target 0.000" in capsys.readouterr().out


def test_dai_only_ignores_host_read_ads_in_training_and_scoring():
    lab = np.zeros(100, dtype=np.int64)
    lab[10:20] = 1  # host-read (SponsorBlock)
    lab[50:70] = 1  # inserted (DAI diff)
    origin = np.zeros(100, dtype=np.int8)
    origin[10:20], origin[50:70] = D.ORIGIN_SB, D.ORIGIN_DAI
    (ep,) = D.dai_only([D.Episode("e~a", "e", "c", 50.0, lab, [(10, 20), (50, 70)], origin)])
    assert (ep.labels[10:20] == D.IGNORE).all() and (ep.labels[50:70] == 1).all()
    assert ep.ad_spans == [(50, 70)]
    # a model that skips both: the host-read skip is neither a hit nor a false skip
    p = np.zeros(100)
    p[10:20] = p[50:70] = 1.0
    segs = [pp.Segment(1, 5.0, 10.0, 1.0), pp.Segment(1, 25.0, 35.0, 1.0)]
    c = E.score(ep.labels, _probs(p), segs, 0.5, ep.origin)
    assert c.ad == pytest.approx(10.0) and c.ad_hit == pytest.approx(10.0)
    assert c.content_skipped == pytest.approx(0.0)
    assert c.seconds == pytest.approx(45.0)  # the 5 ignored seconds don't count as audio
    assert c.raw_fp == 0


def test_ignore_spans_ignores_only_content_steps(tmp_path):
    lab = np.zeros(100, dtype=np.int64)
    lab[30:40] = 1
    spans = tmp_path / "gaps.parquet"
    pl.DataFrame({"episode_id": ["e", "other"], "start": [20, 0], "end": [35, 5]}).write_parquet(
        spans
    )
    ep = D.Episode("e", "e", "c", 50.0, lab, [(30, 40)])
    untouched = D.Episode("f", "f", "c", 50.0, lab.copy(), [(30, 40)])
    (out, kept), n = D.ignore_spans([ep, untouched], spans)
    assert n == 10
    assert (out.labels[20:30] == D.IGNORE).all() and (out.labels[30:40] == 1).all()
    assert (out.labels[:20] == 0).all() and (out.labels[40:] == 0).all()
    assert (ep.labels[20:30] == 0).all()  # the input episode is not modified
    assert kept is untouched


# --- student (distilled whisper) encoder: fixed windows, no context, padded last window ---

STUDENT = ModelConfig(
    encoder="student",
    student_dim=32,
    student_layers=2,
    student_heads=2,
    student_out=24,
    student_window=8,
    seq_dim=16,
    tcn_dilations=(1, 2, 4, 8),
    dropout=0.0,
)


def _student() -> AdDetector:
    m = AdDetector(STUDENT).eval()
    with torch.no_grad():  # non-trivial input normalisation, as a trained model has
        m.encoder.student.mel_mean.uniform_(-12, -4)
        m.encoder.student.mel_std.uniform_(1.5, 3.0)
    return m


def test_student_output_resolution_any_length():
    m = _student()
    with torch.no_grad():
        for steps in (8, 13, 24):  # whole windows and a padded partial one
            y = m(m.frontend(torch.randn(2, CFG.samples_per_step * steps)))
            assert y.shape == (2, 3, steps)
            assert m.embed(m.frontend(torch.randn(1, CFG.samples_per_step * steps))).shape == (
                1,
                STUDENT.enc_dim,
                steps,
            )


def test_student_chunked_encoding_matches_full_pass():
    m = _student()
    mel = m.frontend(torch.randn(1, CFG.samples_per_step * 51))[0].T.numpy()
    with torch.no_grad():
        full = m.embed(torch.from_numpy(mel.T.copy())[None])[0]
    chunked = E.embed_mel_chunked(m.encoder, mel, "cpu", chunk_steps=16, ctx=0, window=8)
    torch.testing.assert_close(chunked, full, atol=1e-4, rtol=1e-4)
    with pytest.raises(AssertionError):  # chunks must start on window boundaries
        E.embed_mel_chunked(m.encoder, mel, "cpu", chunk_steps=12, ctx=0, window=8)


def test_student_windows_are_independent():
    """Each 8-step window is encoded on its own (the streaming contract relies on it)."""
    m = _student()
    mel = m.frontend(torch.randn(1, CFG.samples_per_step * 16))
    with torch.no_grad():
        both = m.embed(mel)
        first = m.embed(mel[:, :, : 8 * 25])
    torch.testing.assert_close(both[:, :, :8], first, atol=1e-5, rtol=1e-5)


def test_student_onnx_export_parity(tmp_path):
    m = _student()
    meta = X.export(m, tmp_path)
    assert meta["context_steps"] == 0 and meta["window_steps"] == 8
    assert meta["chunk_steps"] % 8 == 0
    # 70 s = 140 steps: chunks of 120 + 20, the last one padded to 24
    assert X.check_parity(m, tmp_path, seconds=70.0) < 1e-3


def test_student_streaming_energy_parity_at_chunk_edges(tmp_path):
    """Loud audio right across chunk boundaries: the lookahead must make the chunk's last
    log-mel frame (and its energy) match a single pass."""
    m = _student()
    X.export(m, tmp_path)
    sps = CFG.samples_per_step
    pcm = (np.random.default_rng(3).standard_normal(sps * 140) * 0.3).astype(np.float32)
    ref, ref_energy = X.reference(m, pcm)
    probs, energy = X.run_streaming(tmp_path, pcm, chunk_steps=24)
    assert np.abs(energy - ref_energy).max() < 1e-2
    assert np.abs(probs - ref).max() < 1e-3


def test_weighted_cross_entropy_matches_torch_and_weights_steps():
    import torch.nn.functional as F

    from podfree_ml.train import weighted_cross_entropy

    logits = torch.randn(2, 3, 20)
    lab = torch.randint(0, 3, (2, 20))
    lab[0, :4] = D.IGNORE
    cw = torch.tensor([1.0, 2.0, 3.0])
    ref = F.cross_entropy(logits, lab, weight=cw, ignore_index=D.IGNORE)
    torch.testing.assert_close(weighted_cross_entropy(logits, lab, cw, torch.ones(2, 20)), ref)
    sw = torch.ones(2, 20)
    sw[1, 5] = 4.0  # the same as counting that step four times
    lab2 = torch.cat([lab, lab[:, 5:6].expand(2, 3)], 1)
    lg2 = torch.cat([logits, logits[:, :, 5:6].expand(2, 3, 3)], 2)
    lab2[0, 20:] = D.IGNORE
    want = F.cross_entropy(lg2, lab2, weight=cw, ignore_index=D.IGNORE)
    torch.testing.assert_close(weighted_cross_entropy(logits, lab, cw, sw), want)


def test_confuser_mask_covers_content_steps_only():
    lab = np.zeros(10, dtype=np.int64)
    lab[4:6] = 1
    ep = D.Episode("e", "e", "c", 5.0, lab, [(4, 6)], confuser_spans=[(2, 7)])
    assert ep.confuser_mask().tolist() == [0, 0, 1, 1, 0, 0, 1, 0, 0, 0]


def test_questions_are_the_unsure_stretches_outside_skips():
    p = np.full(600, 0.05, np.float32)
    p[100:160] = 0.97  # skipped
    p[160:170] = 0.8  # touches the skip: part of it, not a question
    p[300:360] = 0.8  # never above hi: asked about
    p[500:510] = 0.8  # too short for either
    cfg = pp.PostConfig(hi=0.95, lo=0.4, snap=0, promo_weight=1.0, ask_hi=0.7)
    assert [(s.start, s.end) for s in pp.segments(_probs(p), 0.5, cfg)] == [(50.0, 85.0)]
    assert [(s.start, s.end) for s in pp.questions(_probs(p), 0.5, cfg)] == [(150.0, 180.0)]
    assert pp.questions(_probs(p), 0.5, pp.PostConfig(hi=0.95, snap=0, ask_hi=0)) == []
